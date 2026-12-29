-- Rex Browser: open a File Browser pane, or reveal in Finder, for the directory
-- the calling block is working in.
--
-- Path resolution (see docs/design.md): `path=`/`value=` wins, else what the
-- block reports (a terminal's cwd, a browser's selected entry or folder), else
-- the home directory. Missing paths walk up to the nearest ancestor that exists.

local BROWSER = "com.superlogical.fs.browser"

-- Filesystem helpers. Rex 1.1.0+ adds `rex.fs` (still undocumented in the
-- 1.0.x line); on servers without it, fall back to `test`(1) via rex.exec so
-- the plugin works on Rex 1.0.x (API revision 31) too.
local function home()
  if rex.fs ~= nil and rex.fs.home_dir ~= nil then
    local ok, dir = pcall(rex.fs.home_dir)
    if ok and type(dir) == "string" and dir ~= "" then return dir end
  end
  local env = os.getenv("HOME")
  if type(env) == "string" and env ~= "" then return env end
  return "/"
end

local function test(flag, path)
  local r = rex.exec{ "test", flag, path }
  if r == nil then r = rex.exec{ "/bin/test", flag, path } end
  return r ~= nil and r.ok == true
end

local function exists(path)
  if type(path) ~= "string" or path == "" then return false end
  if rex.fs ~= nil and rex.fs.exists ~= nil then
    local ok, found = pcall(rex.fs.exists, path)
    if ok then return found == true end
  end
  return test("-e", path)
end

local function stat(path)
  if type(path) ~= "string" or path == "" then return nil end
  if rex.fs ~= nil and rex.fs.stat ~= nil then
    local ok, st = pcall(rex.fs.stat, path)
    if ok then return type(st) == "table" and st or nil end
  end
  if not test("-e", path) then return nil end
  return { kind = test("-d", path) and "directory" or "file" }
end

local function trim(s)
  return (tostring(s or "")):gsub("^%s+", ""):gsub("%s+$", "")
end

local function basename(path)
  path = tostring(path or "")
  if path == "/" then return "/" end
  return path:match("([^/]+)/*$") or path
end

local function dirname(path)
  path = tostring(path or ""):gsub("/+$", "")
  local d = path:match("^(.*)/[^/]*$")
  return (d == nil or d == "") and "/" or d
end

local function expand(path)
  if path == "~" then return home() end
  if path:sub(1, 2) == "~/" then return home() .. "/" .. path:sub(3) end
  if path:sub(1, 1) == "/" then return path end
  return home() .. "/" .. path
end

local function is_dir(path)
  local st = stat(path)
  return st ~= nil and st.kind == "directory", st
end

-- `file://host/path` (OSC 7) -> `/path`. The host part is non-empty on macOS.
local function url_to_path(u)
  if type(u) ~= "string" or u == "" then return nil end
  if u:sub(1, 7) == "file://" then return (u:gsub("^file://[^/]*", "")) end
  return u
end

local function describe(block_id)
  if block_id == nil or block_id == "" then return nil end
  local ok, d = pcall(rex.session.describe_block, { block_id = block_id })
  if ok and type(d) == "table" and d.block then return d.block end
  return nil
end

local function flavor_of(block_id)
  local block = describe(block_id)
  return block and block.flavor or nil
end

-- Inside an action the context is `ctx`; `rex.block_id`/`rex.session_id` are
-- script globals and are nil in the configuration file.
local function current_block_id(ctx)
  local id = ctx and ctx.block_id
  if id == nil or id == "" then id = rex.block_id end
  return id
end

local function current_session_id(ctx)
  local id = ctx and ctx.session_id
  if id == nil or id == "" then id = rex.session_id end
  return id
end

-- Call a method on a block. `rex.block.call(creator, method, args)` is the
-- documented helper and works on Rex 1.0.x, where `rex.block` is a table and
-- not callable; `block.method` is the version-independent fallback.
local function block_method(block_id, method, args, session_id)
  if block_id == nil or block_id == "" then return nil end
  args = args or {}
  local flavor = flavor_of(block_id)
  local creator = flavor ~= nil and flavor:match("^(.*)%.[^.]*$") or nil
  if creator ~= nil and rex.block ~= nil and type(rex.block) == "table"
      and rex.block.call ~= nil then
    local req = { block_id = block_id }
    if session_id ~= nil and session_id ~= "" then req.session_id = session_id end
    for k, v in pairs(args) do req[k] = v end
    local ok, r = pcall(rex.block.call, creator, method, req)
    if ok and type(r) == "table" then return r end
  end
  local sid = session_id
  if sid == nil or sid == "" then sid = rex.session_id end
  if sid ~= nil and sid ~= "" and rex.call ~= nil then
    local ok, r = pcall(rex.call, "block.method", {
      session_id = sid,
      block_id = block_id,
      method = method,
      args = args,
    })
    if ok and type(r) == "table" then return r end
  end
  if type(rex.block) == "function" then
    local ok, handle = pcall(rex.block, block_id)
    if ok and type(handle) == "table" and handle.call ~= nil then
      local ok2, r = pcall(function() return handle:call(method, args) end)
      if ok2 and type(r) == "table" then return r end
    end
  end
  return nil
end

-- The first entry selected in a file browser block, if it still exists.
-- A stale selection (the entry was moved or renamed) is ignored, so callers
-- fall back to the directory the browser is showing.
local function browser_selection(block_id, session_id)
  if flavor_of(block_id) ~= BROWSER then return nil end
  local sel = block_method(block_id, "selected", {}, session_id)
  local item = type(sel) == "table" and sel.items and sel.items[1] or nil
  if item and item.path and item.path ~= "" and exists(item.path) then return item end
  return nil
end

-- The block's OSC 7 working directory, when the program reports one.
local function block_pwd(block_id, session_id)
  local r = block_method(block_id, "pwd", {}, session_id)
  if type(r) == "table" then return url_to_path(r.pwd) end
  return nil
end

-- Where the calling block is. Returns a path or nil.
local function block_dir(block_id, session_id)
  local flavor = flavor_of(block_id)
  if flavor == nil then return nil end
  if flavor:find("com.superlogical.terminal", 1, true) then
    local proc = block_method(block_id, "process", {}, session_id)
    if type(proc) == "table" then
      if proc.foreground and proc.foreground.cwd and proc.foreground.cwd ~= "" then
        return proc.foreground.cwd
      end
      for _, a in ipairs(proc.ancestors or {}) do
        if a.cwd and a.cwd ~= "" then return a.cwd end
      end
    end
    return block_pwd(block_id, session_id)
  elseif flavor == BROWSER then
    local item = browser_selection(block_id, session_id)
    if item ~= nil then
      if item.kind == "directory" or is_dir(item.path) then return item.path end
      return dirname(item.path)
    end
    return block_pwd(block_id, session_id)
  end
  return nil
end

-- The exact path the block points at: a browser's selected entry (file
-- included), else its or a terminal's directory.
local function block_target(block_id, session_id)
  local item = browser_selection(block_id, session_id)
  if item ~= nil then return item.path end
  return block_dir(block_id, session_id)
end

-- First path at or above `path` for which `check` is true.
local function walk_up(path, check)
  local cur = path
  for _ = 1, 64 do
    if cur == nil or cur == "" then break end
    if check(cur) then return cur end
    if cur == "/" then break end
    cur = dirname(cur)
  end
  return nil
end

local function existing_path(path)
  return walk_up(path, exists)
end

local function existing_dir(path)
  return walk_up(path, is_dir)
end

-- The path an action should act on: `path=`/`value=` if given (file or folder),
-- else the block's selected entry or directory, else home.
local function resolve_target(ctx, args)
  local raw = trim(args and (args.path or args.value) or "")
  if raw ~= "" then
    return existing_path(expand(raw)) or home()
  end
  local target = block_target(current_block_id(ctx), current_session_id(ctx))
  if target ~= nil then
    local found = existing_path(target)
    if found ~= nil then return found end
  end
  return home()
end

-- The directory to show: `path=` if given (a file means its folder), else what
-- the block knows, else home. Walk up to a folder that exists.
local function resolve_dir(ctx, args)
  local raw = trim(args and (args.path or args.value) or "")
  if raw ~= "" then
    raw = expand(raw)
    if stat(raw) ~= nil and not is_dir(raw) then raw = dirname(raw) end
  else
    raw = block_dir(current_block_id(ctx), current_session_id(ctx))
  end
  return existing_dir(raw) or home()
end

-- rex.exec runs on this host, so revealing a path of a block that lives on
-- another host would point at the wrong disk.
local function local_host_matches(block_id)
  local block = describe(block_id)
  local host = block and block.host_id
  if host == nil or host == "" then return true end
  local ok, st = pcall(rex.call, "server.status")
  if not ok or type(st) ~= "table" or st.host_id == nil then return true end
  return host == st.host_id
end

-- Whether this server offers the File Browser flavor. Rex 1.0.x (API revision
-- 31) ships only the headless `com.superlogical.fs.fs` flavor; the browser
-- pane arrives with Rex 1.1.0. When the list can't be read, let new_split
-- report the server's own error.
local function browser_available()
  local ok, list = pcall(rex.call, "block_creator.list", {})
  if not ok or type(list) ~= "table" or type(list.creators) ~= "table" then
    return true
  end
  for _, creator in ipairs(list.creators) do
    for _, flavor in ipairs(creator.flavors or {}) do
      if flavor.flavor == BROWSER then return true end
    end
  end
  return false
end

rex.action{
  name = "browser_open_pane",
  title = "File Browser: Open Here",
  description = "Split a File Browser pane next to this block, showing the current directory. Pass path=… to show another folder.",
  category = "Rex Browser",
  keywords = "browser file folder directory path fs open pane split",
  args = { path = "string?", value = "string?" },
  run = function(ctx, args)
    if not browser_available() then
      error("this Rex server has no File Browser block (" .. BROWSER
        .. "); update the Rex server to 1.1.0 or newer", 0)
    end
    local dir = resolve_dir(ctx, args)
    local anchor = current_block_id(ctx)
    local req = {
      session_id = current_session_id(ctx),
      direction = "horizontal",
      side = "after",
      ratio = 0.4,
      focus = true,
      layout = rex.layout.block{
        flavor = BROWSER,
        label = basename(dir),
        options = { working_dir = dir },
      },
    }
    if anchor ~= nil and anchor ~= "" then req.anchor_id = anchor end
    local r, err = rex.call("session.new_split", req)
    if r == nil then error(tostring(err or "could not open a browser pane"), 0) end
    local bid = r.block_id
    if bid == nil and type(r.block_ids) == "table" then bid = r.block_ids[1] end
    return { dir = dir, block_id = bid }
  end,
}

rex.action{
  name = "browser_reveal",
  title = "File Browser: Reveal in Finder",
  description = "Reveal the selected item, or the current directory, in Finder. Pass path=… to reveal another file or folder.",
  category = "Rex Browser",
  keywords = "browser file folder directory finder reveal open show path fs",
  args = { path = "string?", value = "string?" },
  run = function(ctx, args)
    local target = resolve_target(ctx, args)
    local anchor = current_block_id(ctx)
    if not local_host_matches(anchor) then
      error("this block runs on another host; Reveal in Finder only works for local paths", 0)
    end
    local r, err = rex.exec{ "open", "-R", target }
    if r == nil then
      error(tostring(err or "could not run `open`") .. " (Reveal in Finder needs macOS)", 0)
    end
    if not r.ok then
      local msg = trim(r.stderr or "")
      error(msg ~= "" and msg or ("could not reveal " .. target), 0)
    end
    return { path = target, revealed = true }
  end,
}