-- The Journal (the map's "Level Stats" screen, UI_SP_Journal_Screen_C; the pause menu in a level has it too): it
-- lists every level by dimension and can start any of them (issue #20: levels locked in the seed could be started
-- there, and the mod then took the level to be the last one entered from the map).
--
-- Its "on launch level" step gets an event (FUIEvent) whose text (_data._dataString) is the chosen level's row,
-- e.g. "3-2". The mod's hook runs just BEFORE that step (a pre-hook), so:
--   * a level that is OPEN in the seed starts as normal, and the mod takes it as the level being played
--     (Diag.entered_level), so its checks go to the right level;
--   * a level that is LOCKED in the seed is pointed at a missing row ("Locked"), the same trick that blocks a locked
--     spot on the map, so it does not start; the screen says what it needs.
-- The crash rule: the Journal is never kept; the hook reads the object and the event it is given, at once.
local Diag = require("diag")
local U = require("util")

local Journal = {}
Journal.hooked = false
Journal.BLANK = "Locked" -- a row the level table does not have (as on the map)

-- The map spot that holds a level in this seed (the shuffle: spot -> level); bosses and levels not shuffled sit on
-- their own spot.
function Journal.node_of(key)
  local sh = Diag.seed_mode() and Diag.AP.slot.shuffle
  if type(sh) == "table" then
    for node, lv in pairs(sh) do
      if lv == key then return node end
    end
  end
  return key
end

-- Is this level open in the seed right now (the map's own rules: its spot's dimension, the level's lock, masks,
-- characters, the final boss keys)? Returns true, or false and what it still needs.
function Journal.level_open(key)
  if not Diag.seed_mode() then return true end
  local node = Journal.node_of(key)
  if not Diag.is_node_locked(node, key) then return true end
  -- (Diag.lock_message writes the map panel's lock lines: they are put back, the map panel is not touched)
  local top, name = Diag.cur_lock_top, Diag.cur_lock_name
  pcall(Diag.lock_message, node, key)
  local why = tostring(Diag.cur_lock_top or "Requires: an item")
  Diag.cur_lock_top, Diag.cur_lock_name = top, name
  why = why:gsub('<img id="(%w+)"/>', "%1")
  return false, why
end

-- The level the launch event names, and the event itself (to change it).
local function launch_row(ev)
  local e
  pcall(function() e = ev:get() end)
  if e == nil then e = ev end
  local row
  pcall(function() row = e._data._dataString:ToString() end)
  return row, e
end

-- Just before the Journal starts a level.
function Journal.on_launch(AP, j, ev)
  local row, e = launch_row(ev)
  if not row or row == "" or row == Journal.BLANK then return end
  local bz
  pcall(function() bz = j.launchAsBizarro end)
  local name = (Diag.key_to_name and Diag.key_to_name[row]) or row
  local open, why = Journal.level_open(row)
  if open then
    Diag.entered_level = row
    AP.log("[journal] starting " .. tostring(name) .. " (" .. row .. (bz and ", N. Verted" or "") ..
      "): open in the seed, its checks count for it")
    Journal.after_launch(AP, U.path_of(j), row, false)
    return
  end
  local ok, err = pcall(function() e._data._dataString = Journal.BLANK end)
  local now = launch_row(ev)
  AP.log("[journal] " .. tostring(name) .. " (" .. row .. ") is locked in the seed (" .. why .. "): start blocked " ..
    (ok and ("(the launch now names " .. tostring(now) .. ")") or ("FAILED: " .. tostring(err))))
  if Diag.ap_say then pcall(Diag.ap_say, "Locked: " .. tostring(name) .. ". " .. why, "red") end
  -- ROUND 5 EXPERIMENT: the Journal's launch step only opens the Play / N. Verted choice, and the level that choice
  -- starts was not the event's text (round 4). So a moment after the launch step, the level names the Journal itself
  -- holds (tempLevelRowName, recentLevelRowName) are logged and, if one names this level, pointed at the missing row.
  Journal.after_launch(AP, U.path_of(j), row, true)
end

local NAME_FIELDS = { "tempLevelRowName", "recentLevelRowName" }
local function names_now(j)
  local out = {}
  for _, f in ipairs(NAME_FIELDS) do
    local v = "?"
    pcall(function() v = j[f]:ToString() end)
    out[#out + 1] = f .. "=" .. v
  end
  local bz
  pcall(function() bz = j.launchAsBizarro end)
  out[#out + 1] = "launchAsBizarro=" .. tostring(bz)
  return table.concat(out, ", ")
end

-- A moment after the launch step (by name: the crash rule): what the Journal holds now; for a locked level, every
-- name field that names it is pointed at the missing row.
function Journal.after_launch(AP, path, row, locked)
  ExecuteWithDelay(150, function() ExecuteInGameThread(function()
    local j = path and U.find(path)
    if not j then return AP.log("[journal] after the launch step: the Journal is gone") end
    AP.log("[journal] after the launch step (" .. row .. "): " .. names_now(j))
    if not locked then return end
    local changed = {}
    for _, f in ipairs(NAME_FIELDS) do
      local v
      pcall(function() v = j[f]:ToString() end)
      if v == row then
        local ok = pcall(function() j[f] = FName(Journal.BLANK) end)
        changed[#changed + 1] = f .. (ok and "" or " FAILED")
      end
    end
    AP.log("[journal] " .. row .. ": pointed at the missing row: " ..
      (#changed > 0 and table.concat(changed, ", ") or "nothing named it") .. "; now " .. names_now(j))
  end) end)
end

-- The Journal was just made (ui_common.lua's new-widget notice). The first time, hook its launch step by the class's
-- own path (a Blueprint class: only known once it is loaded).
function Journal.opened(AP, obj)
  if Journal.hooked then return end
  local cls
  pcall(function() cls = obj:GetClass():GetFullName() end)
  if not cls then return end
  Journal.hooked = true -- (once per game session: the class stays loaded)
  local path = tostring(cls):match("^%S+%s+(.+)$") or tostring(cls) -- (drop "WidgetBlueprintGeneratedClass ")
  -- (the hook is set a moment later, not while the game is still making the widget)
  ExecuteWithDelay(200, function() ExecuteInGameThread(function() Journal.hook(AP, path) end) end)
end

function Journal.hook(AP, path)
  local ok, err = pcall(RegisterHook, path .. ":on launch level", function(self, ev)
    local j
    pcall(function() j = self:get() end)
    if j then pcall(Journal.on_launch, AP, j, ev) end
  end)
  AP.log("[journal] hook on the Journal's level start: " .. (ok and "ok" or ("FAILED " .. tostring(err))))
  -- PROBE (round 5): which of the Journal's steps run after the Play / N. Verted choice, and the level names then
  for _, fn in ipairs({ "on installing confirmation screen closed", "Deactivate", "fillCurrentLevelToBlackboard" }) do
    local okp = pcall(RegisterHook, path .. ":" .. fn, function(self)
      local j
      pcall(function() j = self:get() end)
      if j then AP.log("[journal] step '" .. fn .. "': " .. names_now(j)) end
    end)
    AP.log("[journal] probe hook '" .. fn .. "': " .. tostring(okp))
  end
end

Diag.journal_opened = Journal.opened
return Journal
