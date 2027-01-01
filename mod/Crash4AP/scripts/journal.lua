-- The Journal (the map's "Level Stats" screen, UI_SP_Journal_Screen_C; the pause menu in a level has it too): it
-- lists every level by dimension and can start any of them (issue #20: levels locked in the seed could be started
-- there, and the mod then took the level to be the last one entered from the map).
--
-- HOW A PRESS WORKS: each button (UI_SP_Journal_LevelSelectButton_C) has a data object with named texts. Two matter:
-- "levelRowName" (the level, e.g. "3-2") and "buttonAction" (the event a press sends, "Nav.Journal.LaunchLevel", which
-- makes the Journal open the Play / N. Verted choice). The list has 7 buttons that are filled again for each dimension
-- (BuildList); the ones a dimension does not need are disabled.
--
-- LOCKED LEVELS, the same idea as on the map (the trap is set BEFORE the press): each time the list is filled, the
-- button of a level that is locked in the seed gets a buttonAction nobody listens to, so pressing it does nothing. Its
-- name and picture stay. The screen then says what the level needs.
--
-- Hooks on Blueprint functions (all of the Journal's) run AFTER the function, never before: they can see what
-- happened, not change it. The crash rule: nothing of the Journal is kept, every hook uses only what it is given.
local Diag = require("diag")
local U = require("util")

local Journal = {}
Journal.hooked = false
Journal.DEAD_ACTION = "Crash4AP.LevelLocked" -- an event no screen listens to
Journal.LAUNCH_ACTION = "Nav.Journal.LaunchLevel"
Journal.trapped = {} -- name of a button's data object -> true while it has the dead action
Journal.is_open = false

local WIDGETS = "/UserInterfaceSPProduction/Menus/Widgets/Journal/"
local BUTTON = WIDGETS .. "UI_SP_Journal_LevelSelectButton.UI_SP_Journal_LevelSelectButton_C"
local LIST = WIDGETS .. "UI_SP_Journal_LevelList.UI_SP_Journal_LevelList_C"

-- The map folder each level loads (the game's own level table). A and B levels share one.
Journal.FOLDER = {
  ["1-1"] = "L134", ["1-2"] = "L045",
  ["2-1"] = "L077", ["2-2"] = "L062", ["2-3"] = "L078", ["2-3B"] = "L078", ["2-BOSS"] = "L092",
  ["3-1"] = "L057", ["3-1B"] = "L057", ["3-2"] = "L074", ["3-3"] = "L079",
  ["4-1"] = "L113", ["4-1B"] = "L113", ["4-2"] = "L071", ["4-3"] = "L080", ["4-BOSS"] = "L093",
  ["5-1"] = "L127", ["5-2"] = "L068", ["5-3"] = "L082", ["5-3B"] = "L082",
  ["6-1"] = "L038", ["6-1B"] = "L038", ["6-2"] = "L083", ["6-3"] = "L084", ["6-3B"] = "L084", ["6-BOSS"] = "L094",
  ["7-1"] = "L059", ["7-2"] = "L076", ["7-3"] = "L088", ["7-3B"] = "L088",
  ["8-1"] = "L087", ["8-1B"] = "L087", ["8-2"] = "L085", ["8-3"] = "L086", ["8-BOSS"] = "L095",
  ["9-1"] = "L089", ["9-2"] = "L090", ["9-3B"] = "L047",
  ["10-1"] = "L049", ["10-2"] = "L036", ["10-3"] = "L091", ["10-3B"] = "L091", ["10-BOSS"] = "L096",
}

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

local function level_name(row) return (Diag.key_to_name and Diag.key_to_name[row]) or row end

-- The level a button stands for, asked from the button itself (its own Blueprint function; the two answers come back
-- in the tables). nil when it cannot be read.
function Journal.row_of(button, data)
  local found, name, row = {}, {}, nil
  local ok = pcall(function() button["Get level Row Name From Data"](button, data, found, name) end)
  if not ok then return nil end
  for _, v in pairs(name) do pcall(function() row = v:ToString() end) end
  if row == nil or row == "" or row == "None" then return nil end
  return row
end

-- The list was just filled: set the trap on the buttons of locked levels, and take it off a button that now stands for
-- an open one. Each button is logged before it is touched (if the game crashes, the last line says where).
function Journal.list_filled(AP, widget)
  if not Diag.seed_mode() then return end
  local list, n
  pcall(function() list = widget.levelList end)
  if not U.valid(list) then return AP.log("[journal] list filled: no list widget") end
  pcall(function() n = list:GetItemCount() end)
  AP.log("[journal] list filled: " .. tostring(n) .. " buttons")
  local shown = {}
  for i = 0, (tonumber(n) or 0) - 1 do
    AP.log("[journal] button " .. i .. ": reading")
    local button, data, spare
    pcall(function() button = list:GetUIListItemFromIndex(i) end)
    pcall(function() data = list:GetItemFromIndex(i) end)
    if U.valid(button) and U.valid(data) then
      pcall(function() spare = button:IsDisabled() end)
      local row = spare ~= true and Journal.row_of(button, data) or nil
      if row and Diag.key_to_name[row] then
        local open = Journal.level_open(row)
        local id = U.path_of(data)
        local was = id and Journal.trapped[id]
        local action = nil
        if not open then action = Journal.DEAD_ACTION elseif was then action = Journal.LAUNCH_ACTION end
        local note = open and "open" or "locked"
        if action then
          AP.log("[journal] button " .. i .. " (" .. row .. "): setting its action to " .. action)
          local ok, err = pcall(function() data:SetStringValue(FName("buttonAction"), action) end)
          if ok and id then Journal.trapped[id] = (not open) or nil end
          note = note .. (ok and " (action set)" or (" (FAILED: " .. tostring(err) .. ")"))
        end
        shown[#shown + 1] = row .. " " .. note
      else
        shown[#shown + 1] = spare == true and "spare" or ("button " .. i .. ": level not read (" .. tostring(row) .. ")")
      end
    else
      shown[#shown + 1] = "button " .. i .. ": not found"
    end
  end
  AP.log("[journal] list: " .. table.concat(shown, ", "))
end

-- A button was pressed: for a locked level, say what it needs (the trap already stopped the press).
function Journal.pressed(AP, button)
  if not (Journal.is_open and Diag.seed_mode()) then return end
  local data
  pcall(function() data = button:GetData() end)
  local row = U.valid(data) and Journal.row_of(button, data)
  if not (row and Diag.key_to_name[row]) then return end
  local open, why = Journal.level_open(row)
  if open then return end
  AP.log("[journal] pressed " .. level_name(row) .. " (" .. row .. "): locked in the seed (" .. why .. ")")
  if Diag.ap_say then pcall(Diag.ap_say, "Locked: " .. level_name(row) .. ". " .. why, "red") end
end

-- The Journal opened the Play / N. Verted choice for a level (its event names it). Not started yet: the player can
-- still back out. So the level is only remembered here (Journal.chosen), see Journal.level_loaded.
function Journal.on_launch(AP, ev)
  local e, row
  pcall(function() e = ev:get() end)
  if e == nil then e = ev end
  pcall(function() row = e._data._dataString:ToString() end)
  if not row or not (Diag.key_to_name and Diag.key_to_name[row]) then return end
  local open, why = Journal.level_open(row)
  Journal.chosen = row
  AP.log("[journal] chosen: " .. level_name(row) .. " (" .. row .. ")" ..
    (open and "" or (": NOT BLOCKED although locked in the seed (" .. why .. ")")))
end

-- A level has loaded (core.lua, its game flow's full name): if it is the one chosen in the Journal, it is the level
-- being played now, so its checks go to the right level.
function Journal.level_loaded(AP, flow_name)
  local row = Journal.chosen
  Journal.chosen = nil
  if not row then return end
  local folder = tostring(flow_name):match("/(L%d+)/")
  if folder == nil or folder ~= Journal.FOLDER[row] then
    AP.log("[journal] " .. tostring(folder) .. " loaded, not the chosen " .. row .. ": ignored")
    return
  end
  Diag.entered_level = row
  AP.log("[journal] playing " .. level_name(row) .. " (" .. row .. "), started from the Journal")
end

-- The Journal was just made (ui_common.lua's new-widget notice). The first time, hook it by the class's own path (a
-- Blueprint class: only known once it is loaded).
function Journal.opened(AP, obj)
  if Journal.hooked then return end
  local cls
  pcall(function() cls = obj:GetClass():GetFullName() end)
  if not cls then return end
  Journal.hooked = true -- (once per game session: the class stays loaded)
  local path = tostring(cls):match("^%S+%s+(.+)$") or tostring(cls) -- (drop "WidgetBlueprintGeneratedClass ")
  -- (the hooks are set a moment later, not while the game is still making the widget)
  ExecuteWithDelay(200, function() ExecuteInGameThread(function() Journal.hook(AP, path) end) end)
end

function Journal.hook(AP, path)
  local function hook(what, fn)
    local ok, err = pcall(RegisterHook, what, fn)
    AP.log("[journal] hook " .. tostring(what:match("([^:]+)$")) .. ": " .. (ok and "ok" or ("FAILED " .. tostring(err))))
  end
  -- (opened again after backing out of the Play choice: nothing is chosen any more)
  hook(path .. ":Activate", function() Journal.is_open, Journal.chosen = true, nil end)
  hook(path .. ":Deactivate", function() Journal.is_open = false end)
  hook(path .. ":on launch level", function(_, ev) pcall(Journal.on_launch, AP, ev) end)
  hook(LIST .. ":BuildList", function(self)
    local w
    pcall(function() w = self:get() end)
    if not w then return end
    local ok, err = pcall(Journal.list_filled, AP, w)
    if not ok then AP.log("[journal] list filled: error " .. tostring(err)) end
  end)
  hook(BUTTON .. ":Send Activated Signal", function(self)
    local b
    pcall(function() b = self:get() end)
    if b then pcall(Journal.pressed, AP, b) end
  end)
end

Diag.journal_opened = Journal.opened
Diag.journal_level_loaded = Journal.level_loaded
return Journal
