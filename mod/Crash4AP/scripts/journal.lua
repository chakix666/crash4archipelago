-- The Journal (the map's "Level Stats" screen, UI_SP_Journal_Screen_C; the pause menu in a level has it too): it
-- lists every level by dimension and can start any of them (issue #20: levels locked in the seed could be started
-- there, and the mod then took the level to be the last one entered from the map).
--
-- HOW THE LIST WORKS: each button (UI_SP_Journal_LevelSelectButton_C) has a data object with named texts. Three matter:
-- "levelRowName" (the level, e.g. "3-2"), "label" (the name shown) and "buttonAction" (the event a press sends,
-- "Nav.Journal.LaunchLevel", which makes the Journal open the Play / N. Verted choice). The list has 7 buttons. The
-- game fills them again each time a dimension is shown (PopulateLevelList); the ones it does not need are disabled.
--
-- Right after that the mod writes its own texts (Journal.list_filled):
--   * THE SEED'S ORDER: a dimension lists the levels that sit on its map spots in this seed, in the order of the spots.
--   * THE CHECKS LEFT: the number of checks that can be done now stands after an open level's name.
--   * LOCKED LEVELS are named as on the map ("Locked: <name>", "Dimension Locked"), and their button gets an action
--     nobody listens to, so pressing it does nothing (the trap is set BEFORE the press, also as on the map).
--   * A LOCKED DIMENSION also hides which levels it has: their picture and details are those of the "random level".
-- A button does not draw a changed name by itself, so the name is also written on its two texts.
--
-- THE DETAILS beside the list (gems, relic, tape): when a level is highlighted the game looks it up by its number in
-- its OWN list, which still has the game's order. So the mod asks the Journal to show the seed's level instead
-- (Journal.highlighted), and draws the gem outlines of the map's panel: red = to do, green = done, purple = not now.
-- Under them goes the map's line of text: "Checks: ..." or "Requires: ...".
--
-- The mod starts no animation here (details.lua says why), and hides whole parts with their opacity. The one call that
-- makes the game animate is the details of another level (Journal.highlighted), made once per highlight, when needed.
--
-- Our hooks run AFTER the game's own step (they are Blueprint functions, docs/FINDING_HOOKS.md), so they can see what
-- happened, not change it. The crash rule: nothing of the Journal is kept, every hook uses only what it is given.
local Diag = require("diag")
local U = require("util")
local Locks = require("locks")
local Details = require("details")

local Journal = {}
Journal.hooked = false
Journal.DEAD_ACTION = "Crash4AP.LevelLocked" -- an event no screen listens to
Journal.LAUNCH_ACTION = "Nav.Journal.LaunchLevel"
-- The game's own "random level" entry: its own picture, no tape, no skin, no relic. A level of a LOCKED DIMENSION is
-- shown as this one, so nothing tells which level it is (the map hides it too).
Journal.HIDDEN = "RandomLevel"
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
-- characters, the final boss keys)? Returns true, or false, what it still needs (plain, for the log), its name line and
-- its "Requires: ..." line with icons, both as on the map.
function Journal.level_open(key)
  if not Diag.level_locked(key) then return true end
  local node = Locks.node_of(key)
  -- (Diag.lock_message writes the map panel's lock lines: they are put back, the map panel is not touched)
  local top, name = Diag.cur_lock_top, Diag.cur_lock_name
  pcall(Diag.lock_message, node, key)
  local why, title = tostring(Diag.cur_lock_top or "Requires: an item"), tostring(Diag.cur_lock_name or "Locked")
  Diag.cur_lock_top, Diag.cur_lock_name = top, name
  return false, (why:gsub('<img id="(%w+)"/>', "%1")), title, why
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
-- place in the list (from 0) -> { row = the level, spot = the level the game put there, show = the level whose picture
-- and details are shown, text = the name the mod wrote }
Journal.at = {}

local function level_name(row) return (Diag.key_to_name and Diag.key_to_name[row]) or row end

-- The name on an open level's button, as the game writes it: picture, NAME, picture ({Tawna} = the game's own code),
-- with the number of checks left in it after the name: "STAY FROSTY (16)". Nothing left = no number.
local function open_label(row)
  local pic, left = Journal.PICTURES[row] or {}, require("level_panel").checks_left(row) or 0
  return (pic[1] and ("{" .. pic[1] .. "} ") or "") .. level_name(row):upper() ..
    (left > 0 and (" (" .. left .. ")") or "") .. (pic[2] and (" {" .. pic[2] .. "}") or "")
end

-- Show a name on a button: its two texts (normal and highlighted; parts = their names, when not the list's own). Only
-- written when something else is there. Returns whether anything was written, and whether both show the name now.
local function show_name(button, text, parts)
  local wrote, good = false, true
  for _, part in ipairs(parts or { "RichText", "RichText_HL" }) do
    local ok = pcall(function()
      local w = button[part]
      if w:GetText():ToString() ~= text then
        w:SetTextAndRebuild(FText(text))
        wrote = true
      end
      if w:GetText():ToString() ~= text then good = false end
    end)
    good = good and ok
  end
  return wrote, good
end

-- Make one button stand for the level on its spot (spot = the level the game put there). Returns that level, the name
-- written on the button, a note for the log and the level to show.
local function write_button(button, data, spot)
  local function set(what, text) return pcall(function() data:SetStringValue(FName(what), text) end) end
  local row, notes = Locks.level_at(spot), {}
  if row ~= spot and not set("levelRowName", row) then
    row = spot -- (the button still starts the game's level: so it also keeps that level's name and lock)
    notes[#notes + 1] = "LEVEL NOT SET"
  end
  local open, _, title = Journal.level_open(row)
  local text = open and open_label(row) or title:upper()
  set("label", text) -- (for when the game draws the name again)
  local _, good = show_name(button, text)
  if not good then notes[#notes + 1] = "NAME NOT SHOWN" end
  if not set("buttonAction", open and Journal.LAUNCH_ACTION or Journal.DEAD_ACTION) then
    notes[#notes + 1] = "ACTION NOT SET"
  end
  -- a locked dimension: hide which level it is (only once its button surely starts nothing)
  local show = row
  if not open and #notes == 0 and Locks.node_dim_locked(Locks.node_of(row)) then
    if set("levelRowName", Journal.HIDDEN) then show = Journal.HIDDEN else notes[#notes + 1] = "NOT HIDDEN" end
  end
  return row, text, (open and "open" or show ~= row and "hidden" or "locked") ..
    (#notes > 0 and (" (" .. table.concat(notes, ", ") .. ")") or ""), show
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
      if spare ~= true then used[#used + 1] = { i = i, button = button, data = data } end
    end
  end
  local head = "[journal] dimension " .. tostring(Journal.world) .. ": "
  Journal.rows, Journal.at, Journal.highlighted_now = {}, {}, nil
  Journal.turn = (Journal.turn or 0) + 1 -- (delayed drawing for the list before: not any more)
  if not spots or #used ~= #spots then
    return AP.log(head .. #used .. " buttons in use, " .. (spots and #spots or "no") .. " levels known: left alone")
  end
  for at, u in ipairs(used) do -- (the spare ones are at the end; otherwise a button's place would not be its spot)
    if u.i ~= at - 1 then return AP.log(head .. "button " .. at - 1 .. " is not in use, a later one is: left alone") end
  end
  AP.log(head .. "writing " .. #used .. " buttons") -- (the last line of the log, should this ever crash)
  local shown = {}
  for at, u in ipairs(used) do
    local row, text, note, show = write_button(u.button, u.data, spots[at])
    Journal.at[u.i] = { row = row, spot = spots[at], show = show, text = text }
    local name = U.path_of(u.button)
    if name then Journal.rows[name] = row end
    shown[#shown + 1] = (row ~= spots[at] and (spots[at] .. " holds ") or "") .. row .. " " .. note
  end
  Journal.locks_shown = Journal.locks_now()
  AP.log(head .. table.concat(shown, ", "))
end

-- The locks of the listed levels, as one text (to notice when one opens).
function Journal.locks_now()
  local out = {}
  for i = 0, 6 do
    local at = Journal.at[i]
    if at then
      local open, _, title = Journal.level_open(at.row)
      out[#out + 1] = at.row .. " " .. (open and "open" or title)
    end
  end
  return table.concat(out, ", ")
end

-- What is drawn for a highlighted level, as one text.
local function drawn_now(at)
  local open, _, _, needs = Journal.level_open(at.row)
  return Details.signature(at.row, open) .. " " ..
    tostring(open and require("level_panel").level_line(at.row, true) or needs)
end

-- While Level Stats is open (core.lua's watcher, every 2 s): show what has arrived since it was drawn.
--   a listed level opened: the list is filled again, with the game's own steps (as when it opens at a spot);
--   the number of checks left in a level changed: its name is written again;
--   something else changed for the highlighted level (a check sent, 3/5 gems now 4/5): only drawn again.
function Journal.refresh(AP)
  if not (Journal.is_open and Diag.seed_mode() and next(Journal.at)) then return end
  local journal = Journal.path and U.find(Journal.path)
  if not journal then return end
  local locks, place = Journal.locks_now(), Journal.highlighted_now
  if locks ~= Journal.locks_shown then
    AP.log("[journal] a lock changed while open: filling the list again (" .. locks .. ")")
    Journal.locks_shown = locks -- (whatever comes of it: not tried again and again)
    local ok, err = pcall(function()
      journal:SetLevelListToWorld(tonumber(Journal.world) - 1, false)
      if place and place ~= Journal.highlighted_now then journal:ActivateLevelListAndSelectCurrentLevel(place) end
    end)
    if not ok then AP.log("[journal] filling it again FAILED: " .. tostring(err)) end
    return
  end
  for i, a in pairs(Journal.at) do
    local text = Journal.level_open(a.row) and open_label(a.row) or a.text
    if text ~= a.text then
      a.text = text
      pcall(function() show_name(journal.UI_SP_Journal_LevelList.levelList:GetUIListItemFromIndex(i), text) end)
      AP.log("[journal] button " .. i .. " now says " .. text)
    end
  end
  local at = place and Journal.at[place]
  if not at then return end
  local now = drawn_now(at)
  if now ~= Journal.drawn then
    Journal.drawn = now
    AP.log("[journal] " .. at.row .. " changed while open: " .. Journal.draw(AP, journal, at))
  end
end

-- The gems of the details, in the order of the check kinds g1 to g6 / n1 to n6 (UI_SP_Journal_LevelInventory_002_C).
Journal.GEMS = { "GemWumpaMin", "GemWumpaMid", "GemWumpaMax", "GemCrate", "GemDeaths", "GemHidden" }

-- Draw the gems of the details (details.lua). Returns how many were drawn. A boss has none: one in a locked dimension is
-- shown with a level's details, so there they are made invisible (bosses are never shuffled: this gives nothing away).
function Journal.draw_gems(journal, at)
  local row, hidden = at.row, at.show == Journal.HIDDEN
  local boss = row:find("BOSS", 1, true) ~= nil
  if boss or Journal.gems_hidden then
    Journal.gems_hidden = boss
    for _, name in ipairs(Journal.GEMS) do
      pcall(function() journal.UI_SP_Journal_LevelInventory_002[name]:SetRenderOpacity(boss and 0 or 1) end)
    end
  end
  if boss then return 0 end
  local open, saved, n = Journal.level_open(row), Details.saved(row), 0
  for k, name in ipairs(Journal.GEMS) do
    local ok, hint = pcall(function() return journal.UI_SP_Journal_LevelInventory_002[name] end)
    if ok and hint then
      if Details.gem(hint.Normal, row, k, false, saved, open, hidden) then n = n + 1 end
      if Details.gem(hint.nverted, row, k, true, saved, open, hidden) then n = n + 1 end
    end
  end
  return n
end

-- The tape and the relic of the details. Of a hidden level none of these parts is shown: they would be those of another
-- level.
Journal.PARTS = { "UI_SP_Journal_TimeTrial_Hint2", "UI_SP_Journal_Nsane_1", "UI_SP_Journal_VHS",
  "UI_SP_Journal_Skin_Hint_002", "UI_SP_Journal_Gem_Colors" }
function Journal.draw_others(journal, at)
  local inv, hidden = journal.UI_SP_Journal_LevelInventory_002, at.show == Journal.HIDDEN
  for _, name in ipairs(Journal.PARTS) do
    pcall(function() inv[name]:SetRenderOpacity(hidden and 0 or 1) end)
  end
  if hidden then return end
  local err = Details.tape_and_relic(inv, at.row, (Journal.level_open(at.row)), "UI_SP_Journal_Nsane_1")
  if err then error(err) end
end

-- The star on the picture: the level clear check (the game's own star follows the level that sits there without the
-- shuffle).
function Journal.draw_star(journal, at)
  Details.star(journal.UI_SP_Journal_LevelList.UI_SP_Level_Image,
    Diag.check_state(at.row, Diag.check_kind.clear) == "done", at.show ~= Journal.HIDDEN)
end

-- THE LINE under the details: "Checks: ..." of an open level, "Requires: ..." of a locked one, as on the map's panel.
-- It needs a text that can draw the game's icons. Such a text only comes whole inside one of the game's own widgets, so
-- the mod makes one more gem hint (UI_SP_Journal_Gem_Hint_002_C, a gem with a text under it) and hides its gem.
-- Level details and boss details are two panels, each with its own line, made the first time it is needed.
Journal.lines = {} -- name of a panel -> name of its line
Journal.line_failed = {} -- name of a panel -> true: its line could not be made
Journal.line_aside = {} -- is it the boss panel's (true / false) -> how far to the side it was put
-- Where it goes, from the middle of the panel. A short line sits in the middle under the details; a long one moves to
-- the right, beside the sixth button of a full list, which reaches down to it.
Journal.LINE_AT = { level = { X = 0, Y = 323 }, boss = { X = 30, Y = 333 } }
Journal.LINE_ASIDE = 71
-- With five levels or fewer the space under the list is free: then the line sits in the middle of the SCREEN (this much
-- to the left) and can be longer.
Journal.LINE_ROOM, Journal.LINE_MIDDLE, Journal.LINE_LONG_MIDDLE = 5, -361, 2900
-- How long a line is: its letters (an icon counts as 2) x its font size. Measured in the game.
Journal.LINE_SHORT, Journal.LINE_LONG = 1500, 1720
Journal.LINE_FONT, Journal.LINE_FONT_MIN = 26, 14

-- The font size of a line (smaller for a long one, so it fits), and how far to the right (or left) it goes.
-- levels = how many the list has.
function Journal.line_fit(text, levels)
  local letters = math.max(1, #text:gsub("<img [^>]*>", "xx"))
  if levels and levels <= Journal.LINE_ROOM then
    return math.max(Journal.LINE_FONT_MIN, math.min(Journal.LINE_FONT, Journal.LINE_LONG_MIDDLE // letters)),
      Journal.LINE_MIDDLE
  end
  local font = math.max(Journal.LINE_FONT_MIN, math.min(Journal.LINE_FONT, Journal.LINE_LONG // letters))
  return font, letters * font > Journal.LINE_SHORT and Journal.LINE_ASIDE or 0
end

-- The Overlay that holds all of a details panel (only inside one of those a new widget is drawn): up from a part that
-- both panels have.
local function overlay_of(panel)
  local w = panel.UI_SP_Journal_Skin_Hint_002
  for _ = 1, 12 do
    w = w:GetParent()
    if not U.valid(w) then return nil end
    if tostring(U.path_of(w)):lower():match("%.overlay_master$") then return w end
  end
end

local function line_of(AP, journal, boss)
  local panel = boss and journal.UI_SP_Journal_Boss or journal.UI_SP_Journal_LevelInventory_002
  local id = U.path_of(panel)
  local have = id and U.find(Journal.lines[id])
  if have or not id or Journal.line_failed[id] then return have end
  AP.log("[journal] making the text line for the " .. (boss and "boss" or "level") .. " details") -- (should it crash)
  local w
  local ok, err = pcall(function()
    local overlay = overlay_of(panel)
    if not overlay then error("no overlay found") end
    local class = journal.UI_SP_Journal_LevelInventory_002.GemCrate:GetClass()
    w = Diag.ui_input_lib():Create(journal, class, journal:GetOwningPlayer())
    if not U.valid(w) then error("no widget made") end
    w.Normal:SetVisibility(1) -- (its gems: collapsed)
    w.nverted:SetVisibility(1)
    w:SetVisibility(3) -- (shown, but never in the way of the mouse)
    local slot = overlay:AddChildToOverlay(w)
    slot:SetHorizontalAlignment(2) -- (both in the middle)
    slot:SetVerticalAlignment(2)
  end)
  if not ok then
    Journal.line_failed[id] = true -- (not tried again for this panel; the other one has its own line)
    AP.log("[journal] the text line could not be made: " .. tostring(err))
    return nil
  end
  Journal.lines[id] = U.keep(w, U.path_of(journal)) -- (by name, its screen as the guard: util.lua)
  AP.log("[journal] text line made")
  return w
end

function Journal.draw_line(AP, journal, at)
  local boss = at.show:find("BOSS", 1, true) ~= nil
  local w = line_of(AP, journal, boss)
  if not w then return end
  local open, _, _, needs = Journal.level_open(at.row)
  local text = open and (require("level_panel").level_line(at.row, true) or "") or needs
  local font, aside = Journal.line_fit(text, #(Journal.WORLD[Journal.world or ""] or {}))
  if w.HintText:GetText():ToString() ~= text or Journal.line_aside[boss] ~= aside then
    Journal.line_aside[boss] = aside -- (the same text can need another place in another dimension)
    local place = boss and Journal.LINE_AT.boss or Journal.LINE_AT.level
    w:SetRenderTranslation({ X = place.X + aside, Y = place.Y })
    w.HintText:SetFontSizeOverride(font)
    w.HintText:SetTextAndRebuild(FText(text))
    if Journal.line_logged ~= at.row .. text then
      Journal.line_logged = at.row .. text
      AP.log("[journal] line of " .. at.row .. ": " .. text)
    end
  end
end

-- Everything the mod draws for the highlighted level. Returns a note for the log.
function Journal.draw(AP, journal, at)
  local notes = {}
  local function step(name, f)
    local ok, err = pcall(f)
    if not ok then notes[#notes + 1] = name .. " FAILED: " .. tostring(err) end
  end
  if not at.show:find("BOSS", 1, true) then
    step("gems", function() notes[#notes + 1] = Journal.draw_gems(journal, at) .. " gems drawn" end)
    step("tape and relic", function() Journal.draw_others(journal, at) end)
  end
  step("star", function() Journal.draw_star(journal, at) end)
  step("line", function() Journal.draw_line(AP, journal, at) end)
  return table.concat(notes, ", ")
end

-- A level was highlighted (its place in the list; the game has just shown its own idea of the details): show the
-- details of the level the button stands for, with the gems as on the map.
function Journal.highlighted(AP, journal, index)
  Journal.highlighted_now = index
  local turn = (Journal.turn or 0) + 1 -- (delayed drawing for the level before: not any more)
  Journal.turn = turn
  local at = Diag.seed_mode() and Journal.at[index]
  if not at then return end
  local t0, notes = os.clock(), {}
  -- names the game drew again in the meantime
  pcall(function()
    local list = journal.UI_SP_Journal_LevelList.levelList
    for i, b in pairs(Journal.at) do
      if b.text and show_name(list:GetUIListItemFromIndex(i), b.text) then
        notes[#notes + 1] = "name " .. i .. " again"
      end
    end
  end)
  -- The game has just shown the details of the level on the spot. Another level's are asked for only when needed: not
  -- for a level on its own spot, nor for a hidden one (its parts are not shown; but a boss has a panel of its own).
  if at.show ~= at.spot and (at.show ~= Journal.HIDDEN or at.spot:find("BOSS", 1, true)) then
    AP.log("[journal] highlighted " .. index .. ": showing the details of " .. at.show) -- (last line, should it crash)
    local ok, err = pcall(function() journal["Update Level Inventory Widget"](journal, at.show) end)
    if not ok then notes[#notes + 1] = "details FAILED: " .. tostring(err) end
  end
  notes[#notes + 1] = Journal.draw(AP, journal, at)
  Journal.drawn = drawn_now(at)
  -- the details' own animation may draw over it: once more when it is over (looked up by name, the crash rule)
  local path = U.path_of(journal)
  for _, ms in ipairs({ 250, 700 }) do
    ExecuteWithDelay(ms, function() ExecuteInGameThread(function()
      if not Journal.is_open or Journal.turn ~= turn then return end
      local again = path and U.find(path)
      if again then pcall(Journal.draw, AP, again, at) end
    end) end)
  end
  AP.log(string.format("[journal] details of %s: %s (%.0f ms)", at.row, table.concat(notes, ", "),
    (os.clock() - t0) * 1000))
end

-- WHERE IT OPENS. The game opens the Journal at the dimension in the level's own key (3-1 = Salty Wharf), wherever the
-- seed has put that level. So, when it was just opened, go to the map spot instead: the one you stand on, or in a level
-- the one of the level being played.
function Journal.spot_now()
  local spot
  if Diag.on_map() then
    pcall(function() spot = Diag.node_keys(Diag.current_node()) end)
  elseif Diag.entered_level then
    spot = Locks.node_of(Diag.entered_level)
  end
  return type(spot) == "string" and spot:match("^%d+%-") and spot or nil -- (not a flashback tape's spot)
end

-- The place in the list of a spot (nil: not in the dimension shown).
local function place_of(spot)
  for i, at in pairs(Journal.at) do
    if at.spot == spot then return i end
  end
end

function Journal.open_at_spot(AP, journal)
  if not Diag.seed_mode() then return end
  local spot = Journal.spot_now()
  local world = spot and spot:match("^(%d+)%-")
  if not world or not Journal.WORLD[world] then return end
  local from = Journal.world
  if from ~= world then
    -- (the Journal counts the dimensions from 0; the game's own steps when you go to another one. Our hooks on them
    --  write the buttons and the details.)
    local index = tonumber(world) - 1
    AP.log("[journal] opened at dimension " .. tostring(from) .. ": going to " .. world .. " (spot " .. spot .. ")")
    local ok, err = pcall(function()
      journal.worldSelectedIndex = index
      journal:SetWorldSelectorToWorld(index)
      journal:SetLevelListToWorld(index, false)
    end)
    if not ok or Journal.world ~= world then
      return AP.log("[journal] could not go there: " ..
        (ok and ("still at dimension " .. tostring(Journal.world)) or tostring(err)))
    end
    -- the row of dots under the name is a part of its own (it also takes the old dot's light away)
    local dots, why = pcall(function() journal.UI_SP_Journal_WorldLine:selectWorld(index) end)
    AP.log("[journal] dot of dimension " .. world .. ": " .. (dots and "ok" or tostring(why)))
  end
  local place = place_of(spot)
  if place and place ~= Journal.highlighted_now then
    local ok, err = pcall(function() journal:ActivateLevelListAndSelectCurrentLevel(place) end)
    AP.log("[journal] highlighting spot " .. spot .. " (button " .. place .. "): " .. (ok and "ok" or tostring(err)))
  end
end

-- A button was pressed: for a locked level, only logged (the trap already stopped the press, and the line under the
-- details says what it needs).
function Journal.pressed(AP, button)
  if not (Journal.is_open and Diag.seed_mode()) then return end
  local row = Journal.rows[U.path_of(button) or ""]
  if not row then return end
  local open, why = Journal.level_open(row)
  if open then return end
  AP.log("[journal] pressed " .. level_name(row) .. " (" .. row .. "): locked in the seed (" .. why .. ")")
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
  if Diag.tape_hidden_for == row then Diag.tape_hidden_for = nil end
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
  Journal.chosen, Journal.tape_hidden, Journal.is_open = nil, nil, false
  local folder = tostring(flow_name):match("/(L%d+)/")
  if row and folder == Journal.FOLDER[row] then
    Diag.entered_level = row
    AP.log("[journal] playing " .. level_name(row) .. " (" .. row .. "), started from the Journal")
    pcall(Diag.prepare_level_nsane, AP, row)
    return
  end
  if row then AP.log("[journal] " .. tostring(folder) .. " loaded, not the chosen " .. row) end
  local known = Diag.entered_level
  if known and Journal.FOLDER[known] and Journal.FOLDER[known] ~= folder then
    AP.log("[journal] " .. tostring(folder or flow_name) .. " was not started from the map or the Journal (last known: " .. known ..
      "): level not known, so nothing goes to a wrong one")
    Diag.entered_level = nil
    return
  end
  -- played again from the results screen (no Enter on the map): the finish used up the note of how the N. Sane Relic stood
  local noted = require("level_results").nsane_start
  if known and not (noted and noted.key == known) then pcall(Diag.prepare_level_nsane, AP, known) end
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
    AP.log("[journal] hook " .. tostring(what:match("([^:]+)$")) .. ": " ..
      (ok and "ok" or ("FAILED " .. tostring(err))))
  end
  hook(path .. ":Activate", function(self, adding)
    Journal.is_open = true
    local new = Journal.chosen == nil -- (not: back from the Play choice, then it stays where it was)
    pcall(function() new = new and adding:get() ~= false end)
    pcall(Journal.backed_out, AP)
    if not new then return end
    local journal
    pcall(function() journal = self:get() end)
    if not journal then return end
    Journal.path = U.path_of(journal)
    local ok, err = pcall(Journal.open_at_spot, AP, journal)
    if not ok then AP.log("[journal] where it opens: error " .. tostring(err)) end
  end)
  hook(path .. ":Deactivate", function()
    Journal.is_open = false
    Journal.turn = (Journal.turn or 0) + 1 -- (no delayed drawing on a closed Journal)
  end)
  hook(path .. ":on launch level", function(_, ev) pcall(Journal.on_launch, AP, ev) end)
  hook(path .. ":ChangeLevelInventory", function(self, ev)
    local index, journal
    pcall(function() index = tonumber(ev:get()._data._dataInt) end)
    pcall(function() journal = self:get() end)
    if not (index and journal) then return end
    local ok, err = pcall(Journal.highlighted, AP, journal, index)
    if not ok then AP.log("[journal] highlighted: error " .. tostring(err)) end
  end)
  -- (the list has been filled by the time this runs)
  hook(path .. ":PopulateLevelList", function(self, world)
    local w
    pcall(function() Journal.world = world:get():ToString() end)
    pcall(function() w = self:get().UI_SP_Journal_LevelList end)
    if not w then return end
    -- The Journal remembers every level's progress from when it was made (with the map), so items received since, or a
    -- new seed, would not show: let it read the save again.
    if Diag.seed_mode() then
      local okp, errp = pcall(function() self:get():GetAllLevelProgression() end)
      if not okp then AP.log("[journal] reading the progress again: FAILED " .. tostring(errp)) end
    end
    local ok, err = pcall(Journal.list_filled, AP, w)
    if not ok then AP.log("[journal] list filled: error " .. tostring(err)) end
  end)
  hook(BUTTON .. ":Send Activated Signal", function(self)
    local b
    pcall(function() b = self:get() end)
    if b then pcall(Journal.pressed, AP, b) end
  end)
end

-- THE NAME. The game calls this screen "Level Stats"; with the seed on it, it is the "Tracker". The name is on a button of
-- the map's menu and of the pause menu, and on the map's own prompt at the bottom right. All are found by the text they
-- show (a button's data cannot be read: GetStringValue gives garbage), so in another language they keep the game's name.
Journal.GAME_NAME, Journal.MENU_NAME = "LEVEL STATS", "TRACKER"
Journal.MENUS = { -- the screen's class -> its list of buttons
  UI_SP_Map_Menu_Screen_C = function(screen) return screen.UI_SP_CompactMenu.PauseList end,
  UI_SP_Pause_Screen_C = function(screen) return screen.UI_SP_Pause_ButtonList.buttonList end,
}
-- Returns the texts of the buttons, and whether the Tracker is one of them now.
function Journal.name_button(AP, screen, class)
  local list, texts, named = Journal.MENUS[class](screen), {}, false
  for i = 0, (tonumber(list:GetItemCount()) or 0) - 1 do
    local button = list:GetUIListItemFromIndex(i)
    if U.valid(button) then
      local text = button.LabelBase:GetText():ToString()
      texts[#texts + 1] = text
      if text:upper() == Journal.GAME_NAME then
        -- its data too, for when the game draws the text again: "label string" names a text of the game, "label" is the
        -- text itself (used when there is no "label string")
        local data = list:GetItemFromIndex(i)
        if U.valid(data) then
          data:SetStringValue(FName("label string"), "")
          data:SetStringValue(FName("label"), Journal.MENU_NAME)
        end
        show_name(button, Journal.MENU_NAME, { "LabelBase", "LabelHL" })
        AP.log("[menu] " .. class .. ": " .. text .. " is now " .. button.LabelBase:GetText():ToString())
        named = true
      elseif text == Journal.MENU_NAME then named = true end
    end
  end
  return texts, named
end

-- A menu was just made (ui_common.lua's new-widget notice), or opens again: its list is filled around that time, so the
-- button is written a few times in the first moments (only when the game's name is there).
function Journal.menu_opened(AP, obj, class)
  local function soon(screen)
    local path = U.path_of(screen)
    for _, ms in ipairs({ 1, 16, 50, 150, 400 }) do
      ExecuteWithDelay(ms, function() ExecuteInGameThread(function()
        local again = Diag.seed_mode() and path and U.find(path)
        if not again then return end
        local ok, texts, named = pcall(Journal.name_button, AP, again, class)
        local note = not ok and ("FAILED: " .. tostring(texts))
          or ms == 400 and #texts > 0 and not named and ("no Level Stats button: " .. table.concat(texts, ", ")) or nil
        if note and Journal.menu_note ~= note then
          Journal.menu_note = note
          AP.log("[menu] " .. class .. " " .. note)
        end
      end) end)
    end
  end
  soon(obj)
  Journal.hook_class(AP, obj, class, "Activate", function(self) soon(self:get()) end)
end

-- Hook a function of a Blueprint class, once per game session (the class stays loaded), a moment after its first widget
-- was made.
Journal.classes_hooked = {}
function Journal.hook_class(AP, obj, class, what, f)
  if Journal.classes_hooked[class] then return end
  Journal.classes_hooked[class] = true
  local path
  pcall(function() path = obj:GetClass():GetFullName():match("^%S+%s+(.+)$") end)
  if not path then return end
  ExecuteWithDelay(200, function() ExecuteInGameThread(function()
    local ok, err = pcall(RegisterHook, path .. ":" .. what, function(self) pcall(f, self) end)
    AP.log("[menu] hook " .. class .. ": " .. (ok and "ok" or ("FAILED " .. tostring(err))))
  end) end)
end

-- A prompt at the bottom of a screen ("SKINS", "LEVEL STATS"): the game says so each time its text was set.
function Journal.prompt_made(AP, obj, class)
  Journal.hook_class(AP, obj, class, "LabelUpdated", function(self)
    if not Diag.seed_mode() then return end
    local block = self:get().TextBlock
    if block:GetText():ToString():upper() ~= Journal.GAME_NAME then return end
    block:SetText(FText(Journal.MENU_NAME))
    if not Journal.prompt_logged then AP.log("[menu] the prompt says " .. block:GetText():ToString()) end
    Journal.prompt_logged = true
  end)
end

-- (ui_common.lua's new-widget notice: the class -> what to do)
Diag.journal_names = { UI_SP_Map_Menu_Screen_C = Journal.menu_opened, UI_SP_Pause_Screen_C = Journal.menu_opened,
  UI_SP_Footer_Item_C = Journal.prompt_made }
Diag.journal_opened = Journal.opened
Diag.journal_level_loaded = Journal.level_loaded
Diag.journal_refresh = Journal.refresh
function Diag.journal_showing() return Journal.is_open and U.find(Journal.path) ~= nil end
function Diag.journal_choosing() return Journal.chosen ~= nil end -- (a level is chosen and has not loaded yet)
function Diag.journal_forget() Journal.chosen, Journal.tape_hidden = nil, nil end
return Journal
