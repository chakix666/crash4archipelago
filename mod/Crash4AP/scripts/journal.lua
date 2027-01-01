-- The Journal (the map's "Level Stats" screen, UI_SP_Journal_Screen_C; the pause menu in a level has it too): it
-- lists every level by dimension and can start any of them (issue #20: levels locked in the seed could be started
-- there, and the mod then took the level to be the last one entered from the map).
--
-- HOW THE LIST WORKS: each button (UI_SP_Journal_LevelSelectButton_C) has a data object with named texts. Three matter:
-- "levelRowName" (the level, e.g. "3-2"), "label" (the name shown) and "buttonAction" (the event a press sends,
-- "Nav.Journal.LaunchLevel", which makes the Journal open the Play / N. Verted choice). The list has 7 buttons. The game
-- fills them again each time a dimension is shown (PopulateLevelList); the ones it does not need are disabled.
--
-- Right after that the mod writes its own texts (Journal.list_filled):
--   * THE SEED'S ORDER: a dimension lists the levels that sit on its map spots in this seed, in the order of the spots.
--   * LOCKED LEVELS are named as on the map ("Locked: <name>", "Dimension Locked"), and their button gets an action
--     nobody listens to, so pressing it does nothing (the trap is set BEFORE the press, also as on the map).
--
-- Our hooks run AFTER the game's own step (they are Blueprint functions, docs/FINDING_HOOKS.md), so they can see what
-- happened, not change it. The crash rule: nothing of the Journal is kept, every hook uses only what it is given.
local Diag = require("diag")
local U = require("util")
local Locks = require("locks")

local Journal = {}
Journal.hooked = false
Journal.DEAD_ACTION = "Crash4AP.LevelLocked" -- an event no screen listens to
Journal.LAUNCH_ACTION = "Nav.Journal.LaunchLevel"
Journal.is_open = false

local BUTTON = "/UserInterfaceSPProduction/Menus/Widgets/Journal/" ..
  "UI_SP_Journal_LevelSelectButton.UI_SP_Journal_LevelSelectButton_C"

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

-- The characters of a level, drawn by the game as small pictures before and after its name (its level table).
Journal.PICTURES = {
  ["2-3B"] = { "Tawna", "Crash" }, ["3-1B"] = { "Dingo", "Crash" }, ["3-2"] = { nil, "Tawna" },
  ["4-1B"] = { "Tawna", "Crash" }, ["5-2"] = { nil, "Dingo" }, ["5-3B"] = { "Dingo", "Crash" },
  ["6-1B"] = { "Cortex", "Crash" }, ["6-3B"] = { "Tawna", "Crash" }, ["7-2"] = { nil, "Cortex" },
  ["7-3B"] = { "Dingo", "Crash" }, ["8-1B"] = { "Cortex", "Crash" }, ["9-2"] = { "Dingo", "Tawna" },
  ["9-3B"] = { nil, "Cortex" }, ["10-3B"] = { "Cortex", "Crash" },
}

-- Is this level open in the seed right now (the map's own rules: its spot's dimension, the level's lock, masks,
-- characters, the final boss keys)? Returns true, or false, what it still needs and its name line, as on the map.
function Journal.level_open(key)
  if not Diag.level_locked(key) then return true end
  local node = Locks.node_of(key)
  -- (Diag.lock_message writes the map panel's lock lines: they are put back, the map panel is not touched)
  local top, name = Diag.cur_lock_top, Diag.cur_lock_name
  pcall(Diag.lock_message, node, key)
  local why, title = tostring(Diag.cur_lock_top or "Requires: an item"), tostring(Diag.cur_lock_name or "Locked")
  Diag.cur_lock_top, Diag.cur_lock_name = top, name
  why = why:gsub('<img id="(%w+)"/>', "%1")
  return false, why, title
end

-- The levels the game lists for each dimension, in its order (its own level table). These are also the map spots.
Journal.WORLD = {
  ["1"] = { "1-1", "1-2" }, ["2"] = { "2-1", "2-2", "2-3", "2-3B", "2-BOSS" },
  ["3"] = { "3-1", "3-1B", "3-2", "3-3" }, ["4"] = { "4-1", "4-1B", "4-2", "4-3", "4-BOSS" },
  ["5"] = { "5-1", "5-2", "5-3", "5-3B" }, ["6"] = { "6-1", "6-1B", "6-2", "6-3", "6-3B", "6-BOSS" },
  ["7"] = { "7-1", "7-2", "7-3", "7-3B" }, ["8"] = { "8-1", "8-1B", "8-2", "8-3", "8-BOSS" },
  ["9"] = { "9-1", "9-2", "9-3B" }, ["10"] = { "10-1", "10-2", "10-3", "10-3B", "10-BOSS" },
}
Journal.world = nil -- the dimension listed now ("1" to "10", "FB")
Journal.rows = {} -- name of a button -> the level it stands for

local function level_name(row) return (Diag.key_to_name and Diag.key_to_name[row]) or row end

-- The name on an open level's button, as the game writes it: picture, name, picture ({Tawna} = the game's own code).
local function open_label(row)
  local pic = Journal.PICTURES[row] or {}
  return (pic[1] and ("{" .. pic[1] .. "} ") or "") .. level_name(row) .. (pic[2] and (" {" .. pic[2] .. "}") or "")
end

-- Write one button's texts. spot = the map spot it stands for (the level the game put there). Returns the level it
-- stands for now, and a note for the log.
local function write_button(data, spot)
  local function set(what, text) return pcall(function() data:SetStringValue(FName(what), text) end) end
  local row, notes = Locks.level_at(spot), {}
  if row ~= spot and not set("levelRowName", row) then
    row = spot -- (the button still starts the game's level: so it also keeps that level's name and lock)
    notes[#notes + 1] = "LEVEL NOT SET"
  end
  local open, _, title = Journal.level_open(row)
  if not open then
    if not set("label", title) then notes[#notes + 1] = "NAME NOT SET" end
  elseif row ~= spot then
    if not set("label", open_label(row)) then notes[#notes + 1] = "NAME NOT SET" end
  end
  if not set("buttonAction", open and Journal.LAUNCH_ACTION or Journal.DEAD_ACTION) then
    notes[#notes + 1] = "ACTION NOT SET"
  end
  return row, (open and "open" or "locked") .. (#notes > 0 and (" (" .. table.concat(notes, ", ") .. ")") or "")
end

-- The list was just filled by the game: write the seed's levels and locks on its buttons. A button's spot follows from
-- its place in the list (asking the button itself does not work). When the number of buttons in use is not the
-- dimension's number of levels, nothing is touched.
function Journal.list_filled(AP, widget)
  if not Diag.seed_mode() then return end
  local spots = Journal.WORLD[Journal.world or ""]
  local list, n
  pcall(function() list = widget.levelList end)
  if not U.valid(list) then return AP.log("[journal] list filled: no list widget") end
  pcall(function() n = tonumber(list:GetItemCount()) end)
  local used = {}
  for i = 0, (n or 0) - 1 do
    local button, data, spare
    pcall(function() button = list:GetUIListItemFromIndex(i) end)
    pcall(function() data = list:GetItemFromIndex(i) end)
    if U.valid(button) and U.valid(data) then
      pcall(function() spare = button:IsDisabled() end)
      if spare ~= true then used[#used + 1] = { button = button, data = data } end
    end
  end
  local head = "[journal] dimension " .. tostring(Journal.world) .. ": "
  Journal.rows = {}
  if not spots or #used ~= #spots then
    return AP.log(head .. #used .. " buttons in use, " .. (spots and #spots or "no") .. " levels known: left alone")
  end
  AP.log(head .. "writing " .. #used .. " buttons") -- (the last line of the log, should this ever crash)
  local shown = {}
  for at, u in ipairs(used) do
    local row, note = write_button(u.data, spots[at])
    local name = U.path_of(u.button)
    if name then Journal.rows[name] = row end
    shown[#shown + 1] = (row ~= spots[at] and (spots[at] .. " holds ") or "") .. row .. " " .. note
  end
  AP.log(head .. table.concat(shown, ", "))
end

-- A button was pressed: for a locked level, say what it needs (the trap already stopped the press).
function Journal.pressed(AP, button)
  if not (Journal.is_open and Diag.seed_mode()) then return end
  local row = Journal.rows[U.path_of(button) or ""]
  if not row then return end
  local open, why = Journal.level_open(row)
  if open then return end
  AP.log("[journal] pressed " .. level_name(row) .. " (" .. row .. "): locked in the seed (" .. why .. ")")
  if Diag.ap_say then pcall(Diag.ap_say, "Locked: " .. level_name(row) .. ". " .. why, "red") end
end

-- The Journal opened the Play / N. Verted choice for a level (its event names it). Not started yet: the player can
-- still back out. So the level is only remembered here (Journal.chosen), see Journal.level_loaded. What must be ready
-- before the level loads is done now: a tape the save shows only because its item was received is hidden for the run
-- (as on the map, level_results.lua), and shown again when the player backs out.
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
  local ok, hid = pcall(Diag.prepare_level_tape, AP, row)
  Journal.tape_hidden = ok and hid == true and row or nil
end

-- The Journal is open again: the player backed out of the Play choice, so nothing is chosen any more.
function Journal.backed_out(AP)
  local row, tape = Journal.chosen, Journal.tape_hidden
  Journal.chosen, Journal.tape_hidden = nil, nil
  if not row then return end
  local note = ""
  if tape then
    local sm = Diag.save_manager()
    local ok = sm and pcall(function() sm:SetHasVHSFlashbackCollectible(tape, true) end)
    note = ok and "; its received tape is shown again" or "; its received tape comes back on the map"
  end
  AP.log("[journal] backed out of " .. level_name(row) .. " (" .. row .. ")" .. note)
end

-- A level has loaded (core.lua, its game flow's full name). Which one is being played?
--   * the one chosen in the Journal, when its map folder is the one that loaded;
--   * else the one known so far (entered from the map, or a restart), when that folder fits;
--   * else not known (another way into a level): then no level, so nothing can be sent for a wrong one.
function Journal.level_loaded(AP, flow_name)
  local row = Journal.chosen
  Journal.chosen, Journal.tape_hidden = nil, nil
  local folder = tostring(flow_name):match("/(L%d+)/")
  if row and folder == Journal.FOLDER[row] then
    Diag.entered_level = row
    AP.log("[journal] playing " .. level_name(row) .. " (" .. row .. "), started from the Journal")
    pcall(Diag.prepare_level_nsane, AP, row)
    return
  end
  if row then AP.log("[journal] " .. tostring(folder) .. " loaded, not the chosen " .. row) end
  local known = Diag.entered_level
  if known and folder and Journal.FOLDER[known] and Journal.FOLDER[known] ~= folder then
    AP.log("[journal] " .. folder .. " was not started from the map or the Journal (last known: " .. known ..
      "): level not known, so nothing goes to a wrong one")
    Diag.entered_level = nil
  end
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
  hook(path .. ":Activate", function()
    Journal.is_open = true
    pcall(Journal.backed_out, AP)
  end)
  hook(path .. ":Deactivate", function() Journal.is_open = false end)
  hook(path .. ":on launch level", function(_, ev) pcall(Journal.on_launch, AP, ev) end)
  -- (a level is highlighted: its details are shown beside the list. Only logged: which level the game shows)
  hook(path .. ":ChangeLevelInventory", function(_, ev)
    local e, text, int
    pcall(function() e = ev:get() end)
    pcall(function() text = e._data._dataString:ToString() end)
    pcall(function() int = e._data._dataInt end)
    AP.log("[journal] highlighted: '" .. tostring(text) .. "' / " .. tostring(int))
  end)
  -- (the list has been filled by the time this runs)
  hook(path .. ":PopulateLevelList", function(self, world)
    local w
    pcall(function() Journal.world = world:get():ToString() end)
    pcall(function() w = self:get().UI_SP_Journal_LevelList end)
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
