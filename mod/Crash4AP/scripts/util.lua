-- SMALL HELPERS shared by the game-side mod files (moved here from diagnostics.lua).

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


-- F6: open every path between map nodes by setting ALavaOverlandMapPath.bUnlocked.
-- Experiment: can the player then walk to levels that are still locked, and what
-- happens when they try to enter one? (Property write only; no Unlock() call, to
-- avoid triggering cutscenes.)
local function node_name(n)
  if not n then return "nil" end
  local ok, v = pcall(function() return n:IsValid() and n.TargetLevel.RowName:ToString() or "invalid" end)
  return ok and v or "?"
end
-- RESULTS PROBE (read-only, Option A research): at the end of a level, log everything the game knows about
-- what was earned IN THIS RUN, so checks can later come from here instead of from the save.
-- Runs at the moment the finish line is crossed, and again 3 s and 8 s later (results screen up).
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

-- GAME OBJECTS BY NAME (the crash rule in docs/FINDING_HOOKS.md: never keep a game object between uses, keep its
-- name and look it up again; StaticFindObject finds nothing once the game has deleted it).
local function path_of(o)
  local p
  pcall(function() p = o:GetFullName():match("^%S+%s+(.+)$") end)
  return p
end
-- (owner 2026-12-12: F1/F2 slow on the map, one lookup by name seemed to take ~200 ms. A slow lookup is reported
-- to `slow_find` (set by main.lua: logs `[time] slow lookup by name`) so the slow kind of name can be found.)
local M = {}
local function raw_find(path)
  if not path then return nil end
  local t0 = os.clock()
  local o
  pcall(function() o = StaticFindObject(path) end)
  local ok = valid(o)
  local ms = (os.clock() - t0) * 1000
  if ms >= 20 and M.slow_find then pcall(M.slow_find, path, ms, ok) end
  if ok then return o end
  return nil
end

-- KEPT WIDGETS WITH A GUARD (owner 2026-12-12: the FIRST lookup of a new widget's name costs 50-210 ms; F1 took
-- ~850 ms). A widget the mod made (or one inside a game panel) is kept together with the name of the screen part it
-- lives in, its "guard". It is handed out only while the guard is still found by name (a cheap, repeated lookup):
-- the game deletes a screen's widgets together with the screen, so a found guard means the widget is still there.
-- The mod forgets a kept widget the moment it takes it off the screen itself (U.drop), and all of them when the
-- game flow changes (U.drop_all from Diag.forget_map_objects).
local kept = {}
local function keep(o, guard)
  local p = path_of(o)
  if p and guard then kept[p] = { obj = o, guard = guard } end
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
-- has deleted the screen. Kept widgets crashed the game when a level was quit (owner's tests 2026-12-11,
-- UE4SS+87a0d4: the feed checked its kept level-screen widget every 250 ms while the game took the screen down).
local HOST_MT = { __index = function(t, k)
  if k == "overlay" then return find(rawget(t, "overlay_path")) end
  if k == "tree" then return find(rawget(t, "tree_path")) end
  return nil
end }
local function host(overlay, tree, kind, gen)
  return setmetatable({ overlay_path = path_of(overlay), tree_path = path_of(tree), kind = kind, gen = gen }, HOST_MT)
end

-- A table whose GAME OBJECTS are kept by name (Round B, the crash rule): assigning a game object stores its name;
-- reading it looks the object up again (nil once the game has deleted it). Plain values (numbers, text, true/false,
-- Lua tables) are kept as they are. Used for the connect box and the chat box (their widgets and the controller).
local function is_game_object(v)
  local t = type(v)
  if t == "userdata" then return true end
  return t == "table" and getmetatable(v) == nil and v.GetFullName ~= nil and path_of(v) ~= nil
end
local NAMED_MT = {
  __index = function(t, k)
    local p = rawget(t, "_names")[k]
    if p then return find(p) end
    return nil
  end,
  __newindex = function(t, k, v)
    if v ~= nil and is_game_object(v) then
      rawget(t, "_names")[k] = keep(v, rawget(t, "_guard"))
    else
      rawget(t, "_names")[k] = nil
      rawset(t, k, v)
    end
  end,
}
-- guard (optional): the name of the screen part the widgets live in (see KEPT WIDGETS above)
local function named(plain, guard)
  local t = setmetatable({ _names = {}, _guard = guard }, NAMED_MT)
  for k, v in pairs(plain or {}) do t[k] = v end
  return t
end
-- The table's widgets are being taken off the screen: forget them (also in named tables inside it)
local function drop_named(t)
  if type(t) ~= "table" then return end
  for _, p in pairs(rawget(t, "_names") or {}) do drop(p) end
  for k, v in pairs(t) do
    if k ~= "_names" and type(v) == "table" and getmetatable(v) == NAMED_MT then drop_named(v) end
  end
end

local exports = { try = try, text_of = text_of, norm_name = norm_name, val = val, valid = valid, node_name = node_name,
  path_of = path_of, find = find, host = host, named = named, keep = keep, drop = drop, drop_all = drop_all,
  drop_named = drop_named }
-- (the slow-lookup reporter is set through the module table: U.set_slow_find(fn))
function exports.set_slow_find(fn) M.slow_find = fn end
return exports
