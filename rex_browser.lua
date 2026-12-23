-- Rex Browser: quickly open a File Browser pane for the current directory.
--
-- Uses the official file browser flavor (com.superlogical.fs.browser), split
-- next to the block the action ran in. The directory comes from what the
-- calling block already knows: a terminal's foreground process cwd, then its
-- shell's cwd, then the directory the program reported with OSC 7; a file
-- browser's selected entry. `path=` overrides all of it.

local BROWSER = "com.superlogical.fs.browser"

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
    if okp and type(r) == "table" and type(r.pwd) == "string" and r.pwd ~= "" then
      return (r.pwd:gsub("^file://", ""))
    end
  elseif flavor == BROWSER then
    local ok, sel = pcall(function() return rex.block(block_id):call("selected", {}) end)
    local item = ok and type(sel) == "table" and sel.items and sel.items[1] or nil
    if item and item.path then
      if item.kind == "directory" or is_dir(item.path) then return item.path end
      return dirname(item.path)
    end
  end
  return nil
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

rex.action{
  name = "browser_open_pane",
  title = "File Browser: Open Here",
  description = "Split a File Browser pane next to this block, showing the current directory. Pass path=… to show another folder.",
  category = "Rex Browser",
  keywords = "browser file folder directory path fs open pane split",
  args = { path = "string?", value = "string?" },
  run = function(ctx, args)
    local dir = resolve_dir(ctx, args)
    local session_id = (ctx and ctx.session_id) or rex.session_id
    local anchor = (ctx and ctx.block_id) or rex.block_id
    local req = {
      session_id = session_id,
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