-- Rex Browser: quickly open a File Browser pane for the current directory.
--
-- Uses the official file browser flavor (com.superlogical.fs.browser), split
-- next to the block the action ran in. The directory comes from what the
-- calling block already knows: a terminal's foreground process cwd, then its
-- shell's cwd, then the directory the program reported with OSC 7; a file
-- browser's selected entry. `path=` overrides all of it.

local BROWSER = "com.superlogical.fs.browser"
local SHELL   = "com.superlogical.terminal.shell"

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

local function expand(path, base)
  if path == "~" then return rex.fs.home_dir() end
  if path:sub(1, 2) == "~/" then return rex.fs.home_dir() .. "/" .. path:sub(3) end
  if path:sub(1, 1) == "/" then return path end
  return (base or rex.fs.home_dir() or "/") .. "/" .. path
end

local function is_dir(path)
  local st = rex.fs.stat(path)
  return st ~= nil and st.kind == "directory", st
end

local function flavor_of(block_id)
  if block_id == nil or block_id == "" then return nil end
  local ok, d = pcall(rex.session.describe_block, { block_id = block_id })
  if ok and type(d) == "table" and d.block then return d.block.flavor end
  return nil
end

-- Convert an OSC 7 style file:// URL (file://host/path, file:///path) into a path.
local function url_to_path(u)
  if type(u) ~= "string" or u == "" then return nil end
  local rest = u:match("^file://(.*)$")
  if rest == nil then return u end
  if rest:sub(1, 1) ~= "/" then rest = rest:match("^[^/]*(/.*)$") or "/" end
  return rest
end

-- The first entry selected in a file browser block, if it still exists.
-- A stale selection (the file was moved or renamed) is ignored, so callers fall
-- back to the directory the browser is actually showing.
local function browser_selection(block_id)
  if flavor_of(block_id) ~= BROWSER then return nil end
  local ok, sel = pcall(function() return rex.block(block_id):call("selected", {}) end)
  local item = ok and type(sel) == "table" and sel.items and sel.items[1] or nil
  if item and item.path and item.path ~= "" and rex.fs.exists(item.path) then return item end
  return nil
end

-- The directory a file browser block is showing, from its OSC 7 pwd.
local function browser_pwd(block_id)
  local ok, r = pcall(function() return rex.block(block_id):call("pwd", {}) end)
  if ok and type(r) == "table" then return url_to_path(r.pwd) end
  return nil
end

-- Where the calling block is. Returns a path or nil.
local function block_dir(block_id)
  local flavor = flavor_of(block_id)
  if flavor == nil then return nil end
  if flavor:find("com.superlogical.terminal", 1, true) then
    local ok, proc = pcall(function() return rex.block(block_id):call("process", {}) end)
    if ok and type(proc) == "table" then
      if proc.foreground and proc.foreground.cwd and proc.foreground.cwd ~= "" then
        return proc.foreground.cwd
      end
      for _, a in ipairs(proc.ancestors or {}) do
        if a.cwd and a.cwd ~= "" then return a.cwd end
      end
    end
    local okp, r = pcall(function() return rex.block(block_id):call("pwd", {}) end)
    if okp and type(r) == "table" then return url_to_path(r.pwd) end
  elseif flavor == BROWSER then
    local item = browser_selection(block_id)
    if item ~= nil then
      if item.kind == "directory" or is_dir(item.path) then return item.path end
      return dirname(item.path)
    end
    return browser_pwd(block_id)
  end
  return nil
end

-- The path the block points at: a terminal's directory, or the exact entry
-- selected in a file browser (file included).
local function block_target(block_id)
  local item = browser_selection(block_id)
  if item ~= nil then return item.path end
  return block_dir(block_id)
end

-- Nearest path that exists, walking up to the parent when the leaf is gone.
local function existing_path(path)
  local cur = path
  for _ = 1, 64 do
    if cur == nil or cur == "" then break end
    if rex.fs.exists(cur) then return cur end
    if cur == "/" then break end
    cur = dirname(cur)
  end
  return nil
end

-- The path an action should act on: `path=`/`value=` if given (file or folder),
-- else the block's selected entry or directory, else home.
local function resolve_target(ctx, args)
  local block_id = (ctx and ctx.block_id) or rex.block_id
  local raw = trim(args and (args.path or args.value) or "")
  if raw ~= "" then
    return existing_path(expand(raw, rex.fs.home_dir())) or (rex.fs.home_dir() or "/")
  end
  local target = block_target(block_id)
  if target ~= nil then
    local found = existing_path(target)
    if found ~= nil then return found end
  end
  return rex.fs.home_dir() or "/"
end

-- The host the action runs on; rex.exec runs on this host, so revealing a path
-- of a block that lives on another host would point at the wrong disk.
local function local_host_matches(block_id)
  if block_id == nil or block_id == "" then return true end
  local ok, d = pcall(rex.session.describe_block, { block_id = block_id })
  if not ok or type(d) ~= "table" or not d.block then return true end
  local host = d.block.host_id
  if host == nil or host == "" then return true end
  local ok2, st = pcall(rex.call, "server.status")
  if not ok2 or type(st) ~= "table" or st.host_id == nil then return true end
  return host == st.host_id
end

-- The directory to show: `path=` if given (a file means its folder), else what
-- the block knows, else the home directory. Walk up to a folder that exists.
local function resolve_dir(ctx, args)
  local block_id = (ctx and ctx.block_id) or rex.block_id
  local raw = trim(args and (args.path or args.value) or "")
  if raw ~= "" then
    raw = expand(raw, rex.fs.home_dir())
    local dir, st = is_dir(raw)
    if st ~= nil and not dir then raw = dirname(raw) end
  end
  if raw == "" or raw == nil then raw = block_dir(block_id) end
  if raw == nil then raw = rex.fs.home_dir() end
  local cur = raw
  for _ = 1, 64 do
    if cur == nil or cur == "" then break end
    if is_dir(cur) then return cur end
    if cur == "/" then break end
    cur = dirname(cur)
  end
  return rex.fs.home_dir() or "/"
end

-- Split a new pane next to the calling block. `options` is the flavor's own
-- options table (working_dir for the browser, cwd for a shell).
local function split_pane(ctx, flavor, label, options)
  local session_id = (ctx and ctx.session_id) or rex.session_id
  local anchor = (ctx and ctx.block_id) or rex.block_id
  local req = {
    session_id = session_id,
    direction = "horizontal",
    side = "after",
    ratio = 0.4,
    focus = true,
    layout = rex.layout.block{
      flavor = flavor,
      label = label,
      options = options,
    },
  }
  if anchor ~= nil and anchor ~= "" then req.anchor_id = anchor end
  local r, err = rex.call("session.new_split", req)
  if r == nil then error(tostring(err or "could not open a pane"), 0) end
  local bid = r.block_id
  if bid == nil and type(r.block_ids) == "table" then bid = r.block_ids[1] end
  return bid
end

rex.action{
  name = "browser_open_pane",
  title = "File Browser: Open Here",
  description = "Split a File Browser pane next to this block, showing the current directory. Pass path=… to show another folder.",
  category = "Rex Browser",
  keywords = "browser file folder directory path fs open pane split",
  args = { path = "string?", value = "string?" },
  run = function(ctx, args)
    local dir = resolve_dir(ctx, args)
    local bid = split_pane(ctx, BROWSER, basename(dir), { working_dir = dir })
    return { dir = dir, block_id = bid }
  end,
}

rex.action{
  name = "browser_open_terminal",
  title = "File Browser: Open Terminal Here",
  description = "Split a terminal pane in the current directory. Useful from a File Browser pane, which the native split does not start in the folder you are looking at.",
  category = "Rex Browser",
  keywords = "browser terminal shell here cwd directory path open pane split",
  args = { path = "string?", value = "string?" },
  run = function(ctx, args)
    local dir = resolve_dir(ctx, args)
    local bid = split_pane(ctx, SHELL, basename(dir), { cwd = dir })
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
    local anchor = (ctx and ctx.block_id) or rex.block_id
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