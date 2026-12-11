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
local function find(path)
  if not path then return nil end
  local o
  pcall(function() o = StaticFindObject(path) end)
  if valid(o) then return o end
  return nil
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

return { try = try, text_of = text_of, norm_name = norm_name, val = val, valid = valid, node_name = node_name,
  path_of = path_of, find = find, host = host }
