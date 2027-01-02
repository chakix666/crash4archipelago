-- SMALL HELPERS shared by the game-side mod files.

local function try(f)
  local ok, v = pcall(f)
  if ok then return tostring(v) end
  return "ERR " .. tostring(v)
end

local function text_of(v)
  if type(v) == "userdata" and v.ToString then return v:ToString() end
  return tostring(v)
end
local function norm_name(s) return (tostring(s):lower():gsub("[^%w]", "")) end

-- The level a map node holds, as its save key ("3-2"), for the log and for comparing.
local function node_name(n)
  if not n then return "nil" end
  local ok, v = pcall(function() return n:IsValid() and n.TargetLevel.RowName:ToString() or "invalid" end)
  return ok and v or "?"
end
-- Any value as text for the log (a game text or name as what it says).
local function val(v)
  local ok, s = pcall(function()
    if type(v) ~= "userdata" then return tostring(v) end
    local ok2, t = pcall(function() return v:ToString() end)
    if ok2 then return tostring(t) end
    return tostring(v)
  end)
  return ok and s or "?"
end
local function valid(o)
  local ok = false
  pcall(function() ok = o ~= nil and o:IsValid() end)
  return ok
end

-- A whole step of the mod, run so that an error in it does not stop the steps after it, and is logged ("[error] ...",
-- with the file and line). A step can run several times a second, so an error is logged once, and at most three
-- different ones for one function. Used like pcall, and returns the same.
-- (A plain pcall is for what may fail in normal play: reading a game object that may be going.)
local errors_of, report_error = {}, nil
local function note_error(fn, text)
  local about = fn and debug.getinfo(fn, "S") -- (by its place in the file: a function written inside another one is a new
  local key = about and (about.short_src .. ":" .. about.linedefined) or "nil" -- value each time)
  local seen = errors_of[key] or { n = 0 }
  errors_of[key] = seen
  if seen[text] or seen.n >= 3 then return end
  seen[text], seen.n = true, seen.n + 1
  if fn == nil then -- (a function that does not exist: say who called it)
    local at = debug.getinfo(3, "Sl")
    text = text .. " at " .. tostring(at and at.short_src) .. ":" .. tostring(at and at.currentline)
  end
  if report_error then pcall(report_error, text) end
end
local function guard(fn, ...)
  local res = table.pack(pcall(fn, ...))
  if not res[1] then note_error(fn, tostring(res[2])) end
  return table.unpack(res, 1, res.n)
end

-- Do a step of the mod later, on the game's own thread: U.later(200, fn, ...). An error in it is logged (guard).
local function later(ms, fn, ...)
  local args = table.pack(...)
  ExecuteWithDelay(ms, function()
    ExecuteInGameThread(function() guard(fn, table.unpack(args, 1, args.n)) end)
  end)
end

-- GAME OBJECTS BY NAME (the crash rule in docs/FINDING_HOOKS.md: never keep a game object between uses, keep its
-- name and look it up again; StaticFindObject finds nothing once the game has deleted it).
-- Names that were asked for and not found: a miss costs 35-45 ms EVERY time (only a found name is fast from then on), and
-- the loops ask several times a second while a screen is being taken down. So a slow miss is not repeated for GONE_S,
-- unless the mod is handed an object of that name again (path_of) or a new game flow starts (forget_gone).
local gone = {}
local GONE_S, GONE_SLOW_MS = 5, 5
local function forget_gone() gone = {} end
local function path_of(o)
  local p
  pcall(function() p = o:GetFullName():match("^%S+%s+(.+)$") end)
  if p then gone[p] = nil end
  return p
end
-- The name of an object's class, e.g. a Blueprint class whose functions are to be hooked
local function path_of_class(o)
  local ok, class = pcall(function() return o:GetClass() end)
  return ok and class and path_of(class) or nil
end
-- (A slow lookup is reported to `slow_find` (set by main.lua: logs `[time] slow lookup by name`), so a slow kind of
-- name shows in the log.)
local M = {}
local function raw_find(path)
  if not path then return nil end
  if gone[path] and os.clock() < gone[path] then return nil end
  local t0 = os.clock() -- (wall time on Windows, where the game runs; CPU time in the Linux tests)
  local o
  pcall(function() o = StaticFindObject(path) end)
  local ok = valid(o)
  local ms = (os.clock() - t0) * 1000
  if ms >= 20 and M.slow_find then guard(M.slow_find, path, ms, ok) end
  if ok then gone[path] = nil; return o end
  if ms >= GONE_SLOW_MS then gone[path] = os.clock() + GONE_S end
  return nil
end

-- KEPT WIDGETS WITH A GUARD (the FIRST lookup of a new widget's name costs 50-210 ms). A widget the mod made (or one
-- inside a game panel) is kept together with the name of the screen part it lives in, its "guard". It is handed out
-- only while the guard is still found by name (a cheap, repeated lookup): the game deletes a screen's widgets together
-- with the screen, so a found guard means the widget is still there. The mod forgets a kept widget the moment it takes
-- it off the screen itself (U.drop), and all of them when the game flow changes (U.drop_all from
-- Diag.forget_map_objects).
local kept = {}
local function keep(o, guard_path)
  local p = path_of(o)
  if p and guard_path then kept[p] = { obj = o, guard = guard_path } end
  return p
end
local function drop(path) if path then kept[path] = nil end end
local function drop_all() kept = {} end
local function find(path)
  if not path then return nil end
  local e = kept[path]
  if e then
    if raw_find(e.guard) then return e.obj end
    kept[path] = nil -- its screen is gone: so is the widget
    return nil
  end
  return raw_find(path)
end
-- A drawing place (the feed, the status marker, the chat / connect boxes, the items panel): only the NAMES of its
-- overlay and widget tree are kept; host.overlay / host.tree look them up on every read and are nil once the game
-- has deleted the screen. Each FIRST lookup of a name costs about 0.1 s, so as few names as possible are asked for:
-- the tree comes from the overlay (it is the overlay's outer), and for the level screen (host_of_screen) both come from
-- the screen; overlay_path, the guard of the widgets drawn there, is the screen's name then. Kept widgets crashed the game when a level was quit (the feed checked
-- its kept level-screen widget every 250 ms while the game took the screen down).
local HOST_MT = { __index = function(t, k)
  if k ~= "overlay" and k ~= "tree" then return nil end
  local o = find(rawget(t, "overlay_path"))
  if not o then return nil end
  if rawget(t, "is_screen") then
    local ok, part = pcall(function()
      local tree = o.WidgetTree
      return k == "tree" and tree or tree.RootWidget
    end)
    return ok and valid(part) and part or nil
  end
  if k == "overlay" then return o end
  local ok, tree = pcall(function() return o:GetOuter() end)
  if ok and valid(tree) and path_of(tree) == rawget(t, "tree_path") then return tree end
  return find(rawget(t, "tree_path"))
end }
local function host(overlay, tree, kind, gen)
  return setmetatable({ overlay_path = path_of(overlay), tree_path = path_of(tree), kind = kind, gen = gen }, HOST_MT)
end
local function host_of_screen(screen, kind, gen)
  return setmetatable({ overlay_path = path_of(screen), is_screen = true, kind = kind, gen = gen }, HOST_MT)
end

-- A table whose GAME OBJECTS are kept by name (the crash rule): assigning a game object stores its name;
-- reading it looks the object up again (nil once the game has deleted it). Plain values (numbers, text, true/false,
-- Lua tables) are kept as they are, in a second table: a value written into the table itself would be found before these
-- two functions are asked, and a game object put in its place later would be kept as an object. Used for the connect box and the chat box (their widgets and the controller).
local function is_game_object(v)
  local t = type(v)
  if t == "userdata" then return true end
  return t == "table" and getmetatable(v) == nil and v.GetFullName ~= nil and path_of(v) ~= nil
end
local NAMED_MT = {
  __index = function(t, k)
    local p = rawget(t, "_names")[k]
    if p then return find(p) end
    return rawget(t, "_plain")[k]
  end,
  __newindex = function(t, k, v)
    if v ~= nil and is_game_object(v) then
      rawget(t, "_names")[k], rawget(t, "_plain")[k] = keep(v, rawget(t, "_guard")), nil
    else
      rawget(t, "_names")[k], rawget(t, "_plain")[k] = nil, v
    end
  end,
}
-- guard_path (optional): the name of the screen part the widgets live in (see KEPT WIDGETS above)
local function named(plain, guard_path)
  local t = setmetatable({ _names = {}, _plain = {}, _guard = guard_path }, NAMED_MT)
  for k, v in pairs(plain or {}) do t[k] = v end
  return t
end
-- The table's widgets are being taken off the screen: forget them (also in named tables inside it)
local function drop_named(t)
  if type(t) ~= "table" then return end
  for _, p in pairs(rawget(t, "_names") or {}) do drop(p) end
  for _, v in pairs(rawget(t, "_plain") or {}) do
    if type(v) == "table" and getmetatable(v) == NAMED_MT then drop_named(v) end
  end
end

local exports = { try = try, text_of = text_of, norm_name = norm_name, val = val, valid = valid, node_name = node_name,
  path_of = path_of, path_of_class = path_of_class, find = find, forget_gone = forget_gone, host = host,
  host_of_screen = host_of_screen, named = named, keep = keep, drop = drop, drop_all = drop_all, drop_named = drop_named,
  guard = guard, later = later }
-- (where `guard` reports an error: fn(text), set by main.lua)
function exports.set_report_error(fn) report_error = fn end
-- (the slow-lookup reporter is set through the module table: U.set_slow_find(fn))
function exports.set_slow_find(fn) M.slow_find = fn end
return exports
