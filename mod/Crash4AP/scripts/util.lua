-- SMALL HELPERS shared by the game-side mod files (moved here from diagnostics.lua, 2026-11-28).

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

return { try = try, text_of = text_of, norm_name = norm_name, val = val, valid = valid, node_name = node_name }
