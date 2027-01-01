-- The Journal (the map's "Level Stats" screen, UI_SP_Journal_Screen_C; the pause menu in a level has it too): it
-- lists every level by dimension and can start any of them (issue #20: levels locked in the seed could be started
-- there, and the mod then took the level to be the last one entered from the map).
--
-- Its "on launch level" step gets an event (FUIEvent) whose text (_data._dataString) is the chosen level's row,
-- e.g. "3-2". The mod's hook runs just BEFORE that step (a pre-hook), so:
--   * a level that is OPEN in the seed starts as normal, and the mod takes it as the level being played
--     (Diag.entered_level), so its checks go to the right level;
--   * a level that is LOCKED in the seed: the screen says what it needs (and the event is pointed at a missing row,
--     which alone does not stop it: the level comes from the Play / N. Verted choice, see below).
-- The crash rule: the Journal is never kept; the hook reads the object and the event it is given, at once.
local Diag = require("diag")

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
    return
  end
  local ok, err = pcall(function() e._data._dataString = Journal.BLANK end)
  local now = launch_row(ev)
  AP.log("[journal] " .. tostring(name) .. " (" .. row .. ") is locked in the seed (" .. why .. "): start blocked " ..
    (ok and ("(the launch now names " .. tostring(now) .. ")") or ("FAILED: " .. tostring(err))))
  if Diag.ap_say then pcall(Diag.ap_say, "Locked: " .. tostring(name) .. ". " .. why, "red") end
end

-- ROUND 6 EXPERIMENT: LOCKED IN THE SAVE WHILE THE JOURNAL IS OPEN. The mod opens every level in the save (the map
-- needs that), and the game refuses to load a level whose save entry is locked (map_shuffle.lua). So when the Journal
-- opens (Activate), each level locked in the seed is locked in the save (in memory); when the Journal closes
-- (Deactivate), they are opened again a few seconds later, after a start from the Journal would have happened. (The
-- map's own start-up pass opens every level again anyway.) The Journal should then show them as locked, and the
-- game should not start them.
Journal.relocked = {}
Journal.uncompleted = {}
Journal.INTRO = { "1-1", "1-2" }
Journal.test_force = {} -- (tests: levels treated as locked whatever the seed says)
Journal.RESTORE_MS = 4000
-- The intro levels are marked completed again at once when the Journal closes.
function Journal.complete_again(AP)
  local sm
  for key in pairs(Journal.uncompleted) do
    sm = sm or Diag.save_manager()
    if sm and pcall(function() sm:SetLevelComplete(key, true) end) then
      Journal.uncompleted[key] = nil
      AP.log("[journal] " .. key .. ": completed again (the Journal closed)")
    end
  end
end
function Journal.lock_in_save(AP)
  if not Diag.seed_mode() then return end
  local D = require("generated_data")
  local t0 = Diag.now_ms and Diag.now_ms() or 0
  local sm = Diag.save_manager()
  if not sm then return AP.log("[journal] no save manager: nothing locked") end
  local done = {}
  for _, lv in ipairs(D.levels) do
    local key = D.game_keys[lv.name]
    if key and not Journal.relocked[key] and (Journal.test_force[key] or not Journal.level_open(key)) then
      local was
      pcall(function() was = sm:GetLevelCompletionData(key).bUnlocked end)
      if was then
        local ok = pcall(function() sm:SetLevelUnocked(key, false) end)
        if ok then Journal.relocked[key] = true; done[#done + 1] = key end
      end
    end
  end
  -- ROUND 7 EXPERIMENT: the Journal still lists (and starts) Rude Awakening with its save entry locked: the two
  -- N. Sanity Island levels are COMPLETED (the mod marks the intro done). So a locked one is also marked not completed
  -- while the Journal is open, and completed again the moment it closes (that flag keeps the intro skipped; the save
  -- scan and the re-sync never count these two levels' clears: AP.intro_levels).
  for _, key in ipairs(Journal.INTRO) do
    if Journal.relocked[key] and not Journal.uncompleted[key] then
      local was
      pcall(function() was = sm:GetLevelCompletionData(key).bCompleted end)
      if was and pcall(function() sm:SetLevelComplete(key, false) end) then
        Journal.uncompleted[key] = true
        AP.log("[journal] " .. key .. " (an intro level, locked in the seed): marked not completed while it is open")
      end
    end
  end
  Journal.restore_gen = (Journal.restore_gen or 0) + 1 -- (a restore still waiting is called off: open again)
  AP.log(string.format("[journal] opened: %d levels locked in the seed are locked in the save while it is open " ..
    "(%.0f ms): %s", #done, (Diag.now_ms and Diag.now_ms() or 0) - t0, table.concat(done, " ")))
end
function Journal.unlock_in_save(AP, why)
  local gen = Journal.restore_gen
  ExecuteWithDelay(Journal.RESTORE_MS, function() ExecuteInGameThread(function()
    if Journal.restore_gen ~= gen then return end
    local sm = Diag.save_manager()
    local keys = {}
    for key in pairs(Journal.relocked) do keys[#keys + 1] = key end
    table.sort(keys)
    local n = 0
    for _, key in ipairs(keys) do
      if sm and pcall(function() sm:SetLevelUnocked(key, true) end) then n = n + 1; Journal.relocked[key] = nil end
    end
    AP.log("[journal] " .. tostring(why) .. ": " .. n .. " levels opened in the save again")
  end) end)
end

-- THE INTRO LEVELS' BUTTONS. The Journal always lists Rude Awakening and N. Sanity Peak, whatever the save says
-- (rounds 7 and 8). Dimension 1's list shows exactly those two, first and second. So a moment after the Journal opens
-- (Activate) and after it fills dimension 1's list (PopulateLevelList), the list widget's own DisableItemAtIndex
-- greys out the button of a locked one (round 12 did it when the list was selected, before Activate: too early). (Not the list's item objects: reading them while the
-- game rebuilt the list crashed the game, rounds 9 and 11.) Each step is logged before it runs.
function Journal.disable_intro(AP, j, why)
  local world
  pcall(function() world = j.worldSelectedIndex end)
  if world ~= 0 then return end -- (dimension 1 is index 0)
  AP.log("[journal] dimension 1 (" .. tostring(why) .. ")")
  local locked = {}
  for i, key in ipairs(Journal.INTRO) do
    if not Journal.level_open(key) then locked[#locked + 1] = { i - 1, key } end
  end
  if #locked == 0 then return end
  AP.log("[journal] dimension 1: finding the list widget")
  local list
  pcall(function() list = j.UI_SP_Journal_LevelList.levelList end)
  if not list then return AP.log("[journal] dimension 1: no list widget") end
  AP.log("[journal] dimension 1: counting its buttons")
  local n
  pcall(function() n = list:GetItemCount() end)
  -- (round 12: 7, not 2: the list keeps spare buttons; the first two are dimension 1's levels)
  AP.log("[journal] dimension 1: " .. tostring(n) .. " buttons")
  if not n or n < #Journal.INTRO then return end
  -- The first button is selected when the list is built, and a selected button can still be pressed (round 13:
  -- moving off it and back was refused, pressing it at once was not). So first the selection moves to an open intro
  -- level (or, if both are locked, nothing stays selected), then the locked ones are disabled.
  local open_i
  for i, key in ipairs(Journal.INTRO) do
    if Journal.level_open(key) then open_i = open_i or (i - 1) end
  end
  if open_i then
    AP.log("[journal] dimension 1: selecting button " .. open_i .. " (an open level)")
    local oks, sel = pcall(function() return list:SelectItemAtIndex(open_i, 0) end)
    AP.log("[journal] dimension 1: selected: " .. tostring(oks) .. " (" .. tostring(sel) .. ")")
  else
    AP.log("[journal] dimension 1: both intro levels locked: clearing the selection")
    local okc = pcall(function() list:ClearAllSelected() end)
    AP.log("[journal] dimension 1: cleared: " .. tostring(okc))
  end
  for _, l in ipairs(locked) do
    AP.log("[journal] " .. l[2] .. ": disabling button " .. l[1])
    local ok, res = pcall(function() return list:DisableItemAtIndex(l[1]) end)
    AP.log("[journal] " .. l[2] .. " (an intro level, locked in the seed): button disabled: " .. tostring(ok) ..
      " (" .. tostring(res) .. ")")
  end
end

-- A moment later (the Journal looked up by name: the crash rule).
Journal.DISABLE_MS = 200
function Journal.disable_later(AP, path, why)
  if not path then return end
  ExecuteWithDelay(Journal.DISABLE_MS, function() ExecuteInGameThread(function()
    local j = require("util").find(path)
    if j then pcall(Journal.disable_intro, AP, j, why) end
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
  local oka = pcall(RegisterHook, path .. ":Activate", function(self)
    pcall(Journal.lock_in_save, AP)
    local j
    pcall(function() j = self:get() end)
    if j then Journal.disable_later(AP, require("util").path_of(j), "it opened") end
  end)
  local okd = pcall(RegisterHook, path .. ":Deactivate", function()
    pcall(Journal.complete_again, AP)
    pcall(Journal.unlock_in_save, AP, "closed " .. Journal.RESTORE_MS / 1000 .. " s ago")
  end)
  local okp = pcall(RegisterHook, path .. ":PopulateLevelList", function(self, world)
    local w, j
    pcall(function() w = world:get():ToString() end)
    pcall(function() j = self:get() end)
    if w == "1" and j then Journal.disable_later(AP, require("util").path_of(j), "its list was filled") end
  end)
  AP.log("[journal] hook PopulateLevelList: " .. tostring(okp))
  -- PROBE: when the Journal reads the save's progress (before or after Activate?)
  local okg = pcall(RegisterHook, path .. ":GetAllLevelProgression", function()
    AP.log("[journal] step 'GetAllLevelProgression' (reads the save's progress)")
  end)
  AP.log("[journal] hooks: Activate " .. tostring(oka) .. ", Deactivate " .. tostring(okd) ..
    ", GetAllLevelProgression " .. tostring(okg))
end

Diag.journal_opened = Journal.opened
return Journal
