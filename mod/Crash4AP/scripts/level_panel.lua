-- LEVEL INFO PANEL: the map's level panel (title, "Checks:" / "Items:" line, gem outlines coloured by check state),
-- its hooks and the timing helpers. Part of the game-side mod; core.lua loads it.
local D = require("generated_data")
local Diag = require("diag")
-- (This file's own names live in its own table, Panel; only the names other files use stay on the
-- shared Diag table: Diag.apply_level_overlay, Diag.apply_top_text, Diag.char_icons, Diag.clear_top, Diag.hook_panel,
-- Diag.live_panel, Diag.now_ms, Diag.outro_title, Diag.panel_hooked, Diag.title_last, Diag.tmark.
-- Tests reach the rest through require("level_panel").)
local Panel = {}
local U = require("util")
local try, text_of, norm_name, val, valid, node_name = U.try, U.text_of, U.norm_name, U.val, U.valid, U.node_name


-- The game ADDS an outline's colour to what is behind it: pure colours stay themselves the longest, and on the map, where
-- anything can be behind the panel (white ice), each gem also gets a dark edge (Panel.draw_back).
Panel.outline_colors = { todo = { 3.0, 0, 0 }, done = { 0, 1.0, 0 }, off = { 0.35, 0.02, 0.6 } }
Panel.back_scale, Panel.back_opacity = 1.16, 0.85
Panel.outline_scale = 1.10 -- outline drawn slightly larger so it sits outside the white gem fill

-- TOP LINE: the visible top line is drawn twice: plain scramble text plus the rich "WorldName" wrapper at the same spot.
-- We write our text (with <img id=".."/> icons) into WorldName and hide the plain scramble text.
Diag.top_text = nil
-- MASK ICON PICTURES (exported from the game, checked by eye): texture file -> mask. Confirmed by the user.
Panel.mask_textures = {
  ["Lani-Loli"] = "UI_OptionsMasks_001", ["Kupuna-Wa"] = "UI_OptionsMasks_002",
  ["Akano"] = "UI_OptionsMasks_003", ["Ika-Ika"] = "UI_OptionsMasks_004",
}
-- (Reading DataTable rows from Lua is not possible here, and calling DataTableFunctionLibrary:GetDataTableRowNames
--  CRASHES the game. Do not call it.)
Diag.char_icons = { Tawna = "Tawna", Dingodile = "Dingo", Cortex = "Cortex" } -- ids in the game's rich-text icon table

-- The live level-info panel. The crash rule: kept by NAME (Diag.panel_path), looked up on each
-- use, never kept as an object. The game hands us the panel it shows in DataUpdate (hook_panel). PERFORMANCE: no search
-- by default (searching every widget cost 35-95 ms at each return to the map); live_panel(true) may search, once per
-- map load, for the 2 s loop's redraw after coming back when the game has not handed one over yet.
Diag.panel_path = nil
-- (polish of the polish: the FIRST lookup of the panel's name cost ~60 ms at each map visit. The panel and its gems
-- are kept with a guard, util.lua: a screen part of the SAME map screen that the feed or the tracker already looks up
-- all the time, so checking it is cheap. No such part yet: plain names, as before.)
function Panel.guard(path)
  for _, h in ipairs({ Diag.feed_host, Diag.items_host }) do
    local g = type(h) == "table" and rawget(h, "overlay_path")
    local screen = g and g:match("^(.-)%.WidgetTree_0%.")
    if screen and path and path:sub(1, #screen + 1) == screen .. "." then return g end
  end
  return nil
end
local function keep_panel(w)
  local p = U.path_of(w)
  return U.keep(w, Panel.guard(p)) or p
end
function Diag.live_panel(may_search)
  local p = Diag.panel_path and U.find(Diag.panel_path)
  if p then return p end
  Diag.panel_path = nil
  if not may_search or Panel.panel_search_gen == Diag.map_gen then return nil end
  Panel.panel_search_gen = Diag.map_gen
  for _, w in ipairs(FindAllOf("UI_SP_Map_Level_Info_C") or {}) do
    pcall(function()
      if w:IsValid() then
        local fn = w:GetFullName()
        if not fn:find("WidgetArchetype", 1, true) and fn:find("Crash_C_", 1, true) then
          Diag.panel_path = keep_panel(w)
        end
      end
    end)
  end
  return Diag.panel_path and U.find(Diag.panel_path)
end

-- Leaving a node: hide our top line and forget our text at once (called straight from the "player left" hook).
function Diag.clear_top(AP)
  Diag.top_text = nil; Diag.top_last = nil; Diag.lock_title = nil; Diag.title_last = nil; Diag.top_empty = false
  local live = Diag.live_panel()
  if not live then return end
  pcall(function()
    local wn = live.WorldName
    if wn and wn:IsValid() then
      wn:SetTextAndRebuild(FText(""))
      wn:SetVisibility(1)
    end
  end)
end

-- Hide the top line (both the game's scramble text and our rich-text line).
function Panel.hide_top(AP)
  local live = Diag.live_panel()
  if not live then return end
  pcall(function()
    local sw = live.UI_SP_TextScramble_Widget
    if sw and sw:IsValid() then sw:SetVisibility(1) end
  end)
  pcall(function()
    local wn = live.WorldName
    if wn and wn:IsValid() then
      if wn:GetText():ToString() ~= "" then wn:SetTextAndRebuild(FText("")) end
      wn:SetVisibility(1)
    end
  end)
end

function Diag.apply_top_text(AP)
  local text = Diag.top_text
  if not text then
    -- nothing left to do on an open level: keep the top line empty. Without this, coming back to the map on such a
    -- level showed the game's placeholder "Island Name" (Stage Dive).
    if Diag.top_empty then pcall(Panel.hide_top, AP) end
    return
  end
  local live = Diag.live_panel()
  if not live then return end
  if Diag.lock_title then
    pcall(function()
      local ln = live.levelName
      if ln and ln:IsValid() and ln:GetText():ToString() ~= Diag.lock_title then
        ln:SetTextAndRebuild(FText(Diag.lock_title))
        if Diag.timing_on then AP.log("[time] we wrote title '" .. Diag.lock_title .. "' " .. Panel.since_arrive()) end
        Diag.title_last = Diag.lock_title
        Panel.title_widget = ln:GetFullName()
        if Diag.title_logged ~= Diag.lock_title then Diag.title_logged = Diag.lock_title; AP.log("[title] " .. Diag.lock_title) end
      end
    end)
  end
  pcall(function()
    local sw = live.UI_SP_TextScramble_Widget
    if sw and sw:IsValid() then sw:SetVisibility(1) end
  end)
  pcall(function()
    local wn = live.WorldName
    if wn and wn:IsValid() then
      wn:SetVisibility(4)
      -- compare with what the widget REALLY shows (the game may have rewritten it); write only if different
      if wn:GetText():ToString() ~= text then
        wn:SetTextAndRebuild(FText(text))
        if Diag.timing_on then AP.log("[time] we wrote top line '" .. text:sub(1, 40) .. "' " ..
          Panel.since_arrive()) end
        Diag.top_last = text
        Panel.top_widget = wn:GetFullName()
        if Diag.top_logged ~= text then Diag.top_logged = text; AP.log("[top] " .. text) end
      end
    end
  end)
end

local function is_boss(key) return tostring(key):find("BOSS", 1, true) ~= nil end
-- all_state (optional): paint every gem outline in that state's colour and stop (used for locked nodes: "off").
-- The line of text of an open level, e.g. "Checks: <icon>, <icon>   Requires: Triple Spin   Items: 2 <icon>" (the map's
-- top line; the Tracker and the level preview show the same). "All checks done" when that is so; nil = nothing to say.
-- pictures = the screen shows the level's tape and N. Sane Relic with their outlines: the line does not name them then.
function Panel.level_line(key, pictures)
  local left = {}
  if Diag.check_state(key, Diag.check_kind.clear) == "todo" then
    left[#left + 1] = (Diag.use_text_icons and Diag.clear_icon) and ('<img id="' .. Diag.clear_icon .. '"/>') or "Level Clear"
  end
  if not is_boss(key) and Diag.check_state(key, Diag.check_kind.nvclear) == "todo" then
    left[#left + 1] = (Diag.use_text_icons and Diag.nv_clear_icon) and ('<img id="' .. Diag.nv_clear_icon .. '"/>') or "N. Verted Clear"
  end
  if not pictures and Diag.level_has_tape(key) and Diag.check_state(key, Diag.check_kind.tape) == "todo" then left[#left + 1] = Diag.use_text_icons and '<img id="VHS"/>' or "Flashback Tape" end
  if not pictures and Diag.level_has_relic(key) and Diag.check_state(key, Diag.check_kind.nsane) == "todo" then left[#left + 1] = Diag.use_text_icons and '<img id="Nsane"/>' or "N. Sane Relic" end
  if Diag.level_has_relic(key) then
    for t = 1, 4 do
      if Diag.check_state(key, Diag.check_kind["r" .. t]) == "todo" then
        local ic = Diag.relic_tiers[t][1]
        left[#left + 1] = (Diag.use_text_icons and ic) and ('<img id="' .. ic .. '"/>') or (Diag.relic_tiers[t][2] .. " Relic")
      end
    end
  end
  local parts = {}
  if #left > 0 then parts[#parts + 1] = "Checks: " .. table.concat(left, ", ") end
  local needs = Panel.level_requires(key)
  if needs then parts[#parts + 1] = "Requires: " .. needs end
  local items = Diag.show_items and Panel.items_summary(key) or nil
  if items then parts[#parts + 1] = "Items: " .. items end
  if #parts > 0 then return table.concat(parts, "   ") end
  return Panel.all_done(key) and "All checks done" or nil
end
-- Every check this level has in the seed is done (and it has any). The gems count too: they are not in the line, which
-- names only what the outlines do not show.
function Panel.all_done(key)
  local any = false
  for _, ck in ipairs(Diag.check_kinds) do
    local state = Diag.check_state(key, ck, true)
    if state == "todo" then return false end
    any = any or state == "done"
  end
  return any
end
-- How many checks can be done in this level now (the red ones). nil = not known (the server's lists are not here yet).
function Panel.checks_left(key)
  local srv = Diag.AP and Diag.AP.server
  if not srv or not (next(srv.missing or {}) or next(srv.checked or {})) then return nil end
  local n = 0
  for _, ck in ipairs(Diag.check_kinds) do
    if Diag.check_state(key, ck) == "todo" then n = n + 1 end
  end
  return n
end
-- Show a gem picture filled or empty. The game's own SetValue(on) does the same with a short animation, but started by
-- the mod that often, those crashed the game (Level Stats, "Pure virtual function being called"); so the mod only
-- shows or hides the filling itself. In an N. Verted gem only the picture inside the filling can be reached: shown, it
-- is still up to the game's filling around it (so on = "as the game has it" there).
function Panel.fill_gem(w, nverted, on)
  w[nverted and "Icon" or "Overlay_Icon"]:SetVisibility(on and 4 or 1) -- (shown / collapsed)
end
-- The outline of one gem picture (UI_SP_Journal_Gem_C or its N. Verted twin; the map's panel and Level Stats use the
-- same ones): red = check still to do, green = done, purple = not in logic / not a check in this seed.
-- (Level Stats' tape and relic pictures have the same kind of outline; scale: how much larger it is drawn.)
-- colors: another set than the map's.
function Panel.draw_outline(w, state, scale, colors)
  colors = colors or Panel.outline_colors
  local col = colors[state] or colors.todo
  local img = w.OutlineColor
  scale = scale or Panel.outline_scale
  pcall(function() img:SetRenderScale({ X = scale, Y = scale }) end)
  img:SetVisibility(0) -- the game hides the outline on collected gems; the check outline must always show
  local mid = img:GetDynamicMaterial() -- (asked for each time: the game keeps it; never kept by us)
  mid:SetScalarParameterValue(FName("UseGlobal"), 1)
  mid:SetScalarParameterValue(FName("GlobalColorOn"), 1)
  mid:SetScalarParameterValue(FName("TeamColorOn"), 0)
  mid:SetVectorParameterValue(FName("GlobalColor"), { R = col[1], G = col[2], B = col[3], A = 1 })
end
-- The dark shape behind a gem (the game's own, black and half see-through), larger than the outline and darker, so the
-- outline never lies on the map itself. (It is drawn first, so nothing of the gem is covered.)
function Panel.draw_back(w)
  local base = w.Base
  base:SetRenderScale({ X = Panel.back_scale, Y = Panel.back_scale })
  base:SetOpacity(Panel.back_opacity)
end
-- no_gems: the locked spot holds a boss (its key is "Locked" then). A boss has no gems: the whole row is hidden.
-- locked_row: the level on a locked spot, when its name is shown: its received gems are filled.
function Diag.apply_level_overlay(AP, key, force, all_state, no_gems, locked_row)
  -- Cheap path: only touch the 12 gem widgets of the live info panel, and only when something changed.
  local sig = tostring(key)
  for i = 1, #Diag.check_kinds do sig = sig .. (Diag.check_state(key, Diag.check_kinds[i]) or "?"):sub(1, 1) end
  sig = sig .. (Diag.nverted_needs_unlock and Diag.nverted_needs_unlock() and "L" or "")
  sig = sig .. (Diag.triple_spin_needed and Diag.triple_spin_needed() and "T" or "")
  -- (the line too: what is behind the checks can arrive after the panel was drawn)
  if not all_state then sig = sig .. " " .. tostring(Panel.level_line(key)) end
  -- (the panel and its 12 gem widgets are kept by name in Diag.ov_cache, looked up for each draw)
  -- The panel the game is SHOWING is the one its DataUpdate last handed us (Diag.panel_path). Levels of other
  -- characters (e.g. Dingodile's Thar He Blows!) use a different panel than Crash's; drawing on the "Crash" one left
  -- the shown outlines untouched (bug found). So: a different shown panel = rebuild the cache.
  local c = Diag.ov_cache
  local shown = Diag.live_panel()
  if not shown then return end -- no panel handed over yet: the game's DataUpdate will draw it
  local valid = c ~= nil and c.panel_path == Diag.panel_path
  if not force and valid and c.sig == sig then return end
  if not valid then -- (force only redraws; it reuses the cached names instead of finding the widgets again)
    c = { gems = {}, panel_path = Diag.panel_path }
    if c.panel_path ~= Panel.ov_logged_panel then
      Panel.ov_logged_panel = c.panel_path
      AP.log("[overlay] gem outlines drawn on panel ..." .. c.panel_path:sub(-70))
    end
    for n = 1, 6 do
      -- (kept with the panel as guard: the first lookup of each gem's name cost ~57 ms, util.lua)
      local guard = Panel.guard(c.panel_path) or c.panel_path
      pcall(function() c.gems[n] = U.keep(shown["Normal_Gem_00" .. n], guard) end)
      pcall(function() c.gems[6 + n] = U.keep(shown["Nverted_Gem_00" .. n], guard) end)
    end
    Diag.ov_cache = c
  end
  local Details, setv = require("details"), 0
  local saved = locked_row and Details.saved(locked_row)
  no_gems = no_gems or is_boss(key)
  for i = 1, 12 do
    local w = c.gems[i] and U.find(c.gems[i])
    pcall(function()
      if w and no_gems then w:SetVisibility(1) -- (collapsed; the next level with gems shows them again)
      elseif w then
        local state = all_state or Diag.check_state(key, Diag.check_kinds[i + 2])
        w:SetVisibility(4)
        -- locked node: fill every gem ourselves (the game sometimes keeps the fills of the level shown before, because
        -- a locked node hands it an invalid level row).
        -- (an open node: the N. Verted gem's picture is given back to the game)
        if all_state then
          pcall(Panel.fill_gem, w, i > 6,
            locked_row ~= nil and Details.has_gem(locked_row, i > 6 and i - 6 or i, i > 6, saved))
        elseif i > 6 then pcall(Panel.fill_gem, w, true, true) end
        -- The gem fill is left to the game (real save, later synced from received multiworld gems).
        -- Only the OUTLINE shows the location check.
        pcall(Panel.draw_back, w)
        Panel.draw_outline(w, state)
        setv = setv + 1
      end
    end)
  end
  if all_state then c.sig = nil; return end -- outlines only; the next real level is drawn in full again
  local text = Diag.step_off_key == key and Panel.STEP_OFF or Panel.level_line(key)
  Diag.overlay_done_key = key
  Diag.lock_pending = false
  Diag.top_text = text
  Diag.top_empty = (text == nil) -- an open level with nothing left: the top line stays empty
  Diag.lock_title = nil -- unlocked level: the game draws the real name
  Diag.top_last = nil -- force a rewrite
  pcall(Diag.apply_top_text, AP)
  c.text = text
  c.sig = sig
  AP.log("[overlay] " .. tostring(key) .. ": gem widgets=" .. setv .. " left=" .. tostring(text))
end

-- SHOW ANOTHER LEVEL on a panel that is already up (the locked spot you stand on opened). The game does not fill it again
-- by itself then, and its DataUpdate would read the old level once more (from a UI blackboard, which cannot be written
-- from Lua). So: the panel's own two steps for the name and the gems, called ONCE each (the gem step starts the game's
-- animations: never in a loop, docs/FINDING_HOOKS.md), then our drawing, again when those animations are over.
Panel.STEP_OFF = "Now open! Step off and back on to play it" -- (why: map_shuffle.lua, Diag.lock_refresh)
function Diag.refill_panel(AP, key)
  Diag.step_off_key = key -- (until the player walks on)
  local live = Diag.live_panel()
  if not live then return AP.log("[panel] no panel to show " .. key .. " on") end
  AP.log("[panel] showing " .. key .. " on the open panel") -- (should this ever crash)
  local ok, err = pcall(function()
    live.LevelRowName = FName(key)
    live:SetRichTextNames(FName(key))
    live:FillGemInfo()
  end)
  if not ok then AP.log("[panel] the game's steps FAILED: " .. tostring(err)) end
  Diag.overlay_key, Diag.overlay_done_key = key, nil
  pcall(Diag.apply_level_overlay, AP, key, true)
  local gen = Diag.node_gen
  for _, ms in ipairs({ 250, 700 }) do
    ExecuteWithDelay(ms, function() ExecuteInGameThread(function()
      if Diag.overlay_key == key and Diag.node_gen == gen then pcall(Diag.apply_level_overlay, AP, key, true) end
    end) end)
  end
end

-- The items still missing for this level's checks: "N. Brio's Potion" when N. Verted is closed and has a check
-- left here, "Triple Spin" when a Platinum / Developer relic is left here without it. nil = nothing missing.
function Panel.level_requires(key)
  local needs = {}
  if Diag.nverted_needs_unlock and Diag.nverted_needs_unlock() and Panel.level_has_nverted_todo(key) then
    needs[#needs + 1] = "N. Brio's Potion"
  end
  if Diag.triple_spin_needed and Diag.triple_spin_needed() and Panel.level_has_tough_relic_todo(key) then
    needs[#needs + 1] = "Triple Spin"
  end
  return #needs > 0 and table.concat(needs, ", ") or nil
end
-- Does this level have a Platinum or Developer relic check still to do (looking past the Triple Spin)?
function Panel.level_has_tough_relic_todo(key)
  if not Diag.level_has_relic(key) then return false end
  for t = 3, 4 do
    if Diag.check_state(key, Diag.check_kind["r" .. t], true) == "todo" then return true end
  end
  return false
end
-- Does this level have an N. Verted check (clear or gem) still to do?
function Panel.level_has_nverted_todo(key)
  for _, ck in ipairs(Diag.check_kinds) do
    local name = ck[1]
    if (name == "nvclear" or name:match("^n%d$")) and Diag.check_state(key, ck, true) == "todo" then return true end
  end
  return false
end
-- ITEMS BEHIND A LEVEL'S CHECKS (option "show_level_items"). The client scouts every location still to do and
-- passes the answers in the inbox (SCOUT lines -> AP.server.scouts). For the level shown, every check that is still
-- "todo" is looked up and summed into short entries: a game icon where one exists ("2 <gem>", "<Tawna>"), else a
-- short word ("Pass", "2 Masks"); items for other games are "3 for others".
Diag.show_items = true -- from slot data (show_level_items); default on
-- Display groups, in this order. icon = rich-text image id (nil = word). One entry per group, counted.
local ITEM_GROUPS = {
  -- Progressive Dimension Pass and Progressive Final Boss Key (no rich-text icons for them: words)
  { id = "progpass", word = { "Pass", "Passes" } }, { id = "bosskey", word = { "Key", "Keys" } },
  { id = "mask", word = { "Mask", "Masks" } },
  { id = "char_Tawna", icon = "Tawna" }, { id = "char_Dingodile", icon = "Dingo" }, { id = "char_Cortex", icon = "Cortex" },
  { id = "gem", icon = "Gem" }, { id = "nvgem", icon = "GemNverted" }, -- (N. Verted gems told apart)
  { id = "relic1", icon = "RelicT1" }, { id = "relic2", icon = "RelicT2" }, { id = "relic3", icon = "RelicT3" },
  { id = "relic4", icon = "TFB" },
  { id = "nsane", icon = "Nsane" }, { id = "tape", icon = "VHS" },
  -- the unlock items: N. Brio's Potion with the N. Verted
  -- Clear's Wumpa Berry, the Triple Spin as words (no rich-text icon for it)
  { id = "nvunlock", icon = "BERRY" }, { id = "triplespin", word = { "Triple Spin", "Triple Spins" } },
  { id = "filler", icon = "WUMPA" }, -- every filler item (Extra Life, Wumpa Bundle, ...) shown as one Wumpa type
  { id = "trap", icon = "Death" },
  { id = "other", word = { "Item", "Items" } },
}
local function item_group(it)
  if not it then return "other" end
  local k = it.kind
  if k == "character" then return "char_" .. tostring(it.name) end
  if k == "relic" then return "relic" .. tostring((it.loc_kind or 40) - 39) end
  if k == "gem" and (it.loc_kind or 0) > D.nv_gem_offset then return "nvgem" end
  if k == "progpass" or k == "bosskey" then return k end
  if k == "mask" or k == "gem" or k == "nsane" or k == "tape" or k == "trap"
     or k == "filler" or k == "nvunlock" or k == "triplespin" then
    return k
  end
  return "other"
end
function Panel.items_summary(key)
  local AP = Diag.AP
  local scouts = AP and AP.server and AP.server.scouts
  if not scouts or not next(scouts) then return nil end
  local name = Diag.key_to_name[key]
  local idx = name and Diag.level_index_by_norm[norm_name(name)]
  if not idx then return nil end
  local counts, others = {}, 0
  for _, ck in ipairs(Diag.check_kinds) do
    local sc = scouts[D.location_base + idx * 100 + ck[2]]
    if sc and Diag.check_state(key, ck) == "todo" then
      if sc.own then
        local g = item_group(D.items[sc.item])
        counts[g] = (counts[g] or 0) + 1
      else
        others = others + 1
      end
    end
  end
  local out = {}
  for _, g in ipairs(ITEM_GROUPS) do
    local c = counts[g.id]
    if c then
      if g.icon and Diag.use_text_icons then
        out[#out + 1] = (c > 1 and (c .. " ") or "") .. '<img id="' .. g.icon .. '"/>'
      else
        local w = g.word or { g.id, g.id }
        out[#out + 1] = c > 1 and (c .. " " .. w[2]) or w[1]
      end
    end
  end
  if others > 0 then out[#out + 1] = others .. " for others" end
  return #out > 0 and table.concat(out, ", ") or nil
end

-- PANEL HOOKS (speed + polish). The level-info panel is a Blueprint with its own functions:
--   DataUpdate  = the game has (re)filled the panel for the node you stand on  -> write our text right after it
--   PlayOutro   = the panel is going away -> hide our top line at once (or it stays up with no title under it)
-- LevelRowName on the panel is the level key it shows ("1-2", or our blank "Locked" row), so this also covers the
-- first node when the map loads (no "arrived" event happens then).
function Panel.on_panel_update(AP, self)
  if Panel.outro_active() then pcall(Panel.keep_outro_title, AP); return end -- fading out: nothing else to do
  local key
  pcall(function() key = self.LevelRowName:ToString() end)
  if not key then return end
  if key == "Locked" or Diag.lock_pending then
    if Diag.lock_pending then
      pcall(Diag.write_lock_text, AP)
      -- The game writes its own level name a frame or two AFTER this event (seen after entry cutscenes, where
      -- the panel is refilled seconds after arriving): check again quickly. Writes only if the text is wrong.
      local gen = Diag.node_gen
      for _, ms in ipairs({ 8, 16, 33, 50, 75, 100, 250, 500 }) do
        ExecuteWithDelay(ms, function() ExecuteInGameThread(function()
          if Diag.lock_pending and Diag.node_gen == gen then pcall(Diag.write_lock_text, AP) end
        end) end)
      end
    end
    return
  end
  if not key:match("^%d+%-") then return end
  -- Is the node we stand on locked? (Catches arrivals the arrival hook missed, e.g. entry cutscenes.)
  local node = Diag.current_node()
  if node then
    local orig, shown = Diag.node_keys(node)
    if orig and orig:match("^%d+%-") and Diag.is_node_locked(orig, shown) then
      if Diag.timing_on then AP.log("[time] panel: node " .. orig .. " locked, lock text " .. Panel.since_arrive()) end
      -- arrival missed (not blanked yet, not a shuffled node): blank it now so Enter cannot load it
      if not Diag.blanked_now and not Diag.entry_for(node) and key ~= "Locked" then
        pcall(Diag.blank_node, node, orig)
        AP.log("[enter] node " .. orig .. " was not blanked on arrival: blanked from the panel hook")
      end
      Diag.show_lock(AP, orig, shown)
      return
    end
  end
  -- Already drawn for this level: the game has just refilled the panel from the SAVE (e.g. ~2 s after coming back
  -- from a level), which overwrote our gem outlines. Draw them again on top.
  -- (A locked node already returned above. Only without a known node fall back to the level key: with the shuffle
  --  the level key is NOT the node, e.g. level "5-3" shown on node 2-1 must not be judged by Mosquito Marsh's pass.)
  if not node and Diag.is_node_locked(key, key) then return end
  if Diag.overlay_done_key == key then pcall(Diag.apply_level_overlay, AP, key, true); return end
  Diag.overlay_key = key
  AP.log("[panel] DataUpdate for " .. key .. (Diag.arrive_clock and (" +" .. math.floor((os.clock() - Diag.arrive_clock) * 1000) .. "ms after arrival") or " (no arrival event: map load)"))
  pcall(Diag.apply_level_overlay, AP, key, true)
end


-- TIMING HELPERS -------------------------------------------------------------------------------
function Diag.now_ms() return os.clock() * 1000 end
function Diag.tmark(AP, label)
  if Diag.timing_on and Diag.t_arrive then AP.log(string.format("[time]   step '%s' at %.1f ms", label, Diag.now_ms() - Diag.t_arrive)) end
end
function Panel.since_arrive()
  if not Diag.t_arrive then return "(no arrival yet)" end
  return string.format("+%.0f ms after arrival", Diag.now_ms() - Diag.t_arrive)
end

-- While a panel is fading out, put back the title that was on screen when the player left.
-- An outro lasts at most 800 ms (safety: an arrival the hook misses, e.g. a cutscene, must not keep an old title).
function Panel.outro_active()
  if not Diag.outro_title then return false end
  if Diag.now_ms() - (Panel.outro_t or 0) > 800 then Diag.outro_title = nil; return false end
  return true
end
function Panel.keep_outro_title(AP)
  if not Panel.outro_active() then return end
  local t = Diag.outro_title
  if not t or t == "" then return end
  local live = Diag.live_panel()
  local ln = live and live.levelName
  if ln and ln:IsValid() and ln:GetText():ToString() ~= t then
    ln:SetTextAndRebuild(FText(t))
    Panel.kept = { title = t, key = Panel.outro_key }
    if Diag.timing_on then AP.log("[time] kept outro title '" .. t .. "'") end
  end
end

-- ARRIVED at an open level while the title above is still on screen. That happens when the level here is the one whose
-- own spot was just left: the game went to its name during the fade-out (and we put the old one back), so for the game
-- nothing changes now and it does not fill the panel again. So: the panel's own name step, once.
-- last = the last look (then also when the panel does not say which level it is at).
function Panel.fix_kept_title(AP, key, last)
  local kept = Panel.kept
  if not kept or kept.key == key then return end
  local live = Diag.live_panel()
  if not live or live.levelName:GetText():ToString() ~= kept.title then return end
  local row = live.LevelRowName:ToString()
  if row ~= key and not last then return end -- (the game is going to fill it)
  Panel.kept = nil
  AP.log("[name] the panel still says " .. kept.title .. " (the panel is at " .. row .. "): writing the name of " .. key)
  live:SetRichTextNames(FName(key))
end

function Diag.hook_panel(AP)
  if Diag.panel_hooked then return end
  -- (panel timing hooks OFF: registering a second hook on DataUpdate / PlayIntro / SetRichTextNames stopped OUR
  --  hooks on those functions from running, which is why the 5-1 title was not fixed after its cutscene)
  local base = "/UserInterfaceSPProduction/Menus/Widgets/OverlandMap/UI_SP_Map_Level_Info.UI_SP_Map_Level_Info_C:"
  -- PRE hook (runs as DataUpdate starts, i.e. right after the game set the names and gems). The POST hooks we used
  -- before never ran (the log never showed them), so the panel was only fixed by our timers. The game writes the
  -- title a frame later, so on_panel_update also re-checks a few times.
  local ok1 = pcall(RegisterHook, base .. "DataUpdate", function(self)
    local t = Diag.now_ms()
    local panel
    pcall(function() panel = self:get() end)
    if panel then Diag.panel_path = keep_panel(panel); pcall(Panel.on_panel_update, AP, panel) end
    if Diag.timing_on then AP.log(string.format("[time] our DataUpdate work took %.1f ms", Diag.now_ms() - t)) end
  end)
  local ok2 = pcall(RegisterHook, base .. "PlayOutro", function(self)
    pcall(function()
      local live = Diag.live_panel()
      local wn = live and live.WorldName
      if wn and wn:IsValid() then wn:SetVisibility(1) end
      -- LEAVING a node: the game refreshes the panel with the node's REAL level while it fades out, which flashed
      -- the wrong name. Remember the title that is on screen now and keep it until the fade-out is over.
      local ln = live and live.levelName
      if ln and ln:IsValid() then
        Diag.outro_title = ln:GetText():ToString()
        Panel.outro_key, Panel.kept = Diag.overlay_key, nil
        Panel.outro_t = Diag.now_ms()
        Panel.outro_gen = (Panel.outro_gen or 0) + 1
        local g = Panel.outro_gen
        for _, ms in ipairs({ 0, 8, 16, 33, 50, 75, 100, 150, 250, 400, 600 }) do
          ExecuteWithDelay(ms, function() ExecuteInGameThread(function()
            if Panel.outro_gen == g then pcall(Panel.keep_outro_title, AP) end
          end) end)
        end
      end
    end)
  end)
  -- Right after the game writes its own world/level names, or starts its intro, put our top line back on top.
  local function reassert(self)
    if Panel.outro_active() then pcall(Panel.keep_outro_title, AP); return end
    Diag.top_last = nil; Diag.title_last = nil
    pcall(Diag.apply_top_text, AP)
  end
  -- (ScrambleToNewTextIfDifferent is NOT hooked: it takes FText params, which spams errors and is slow)
  local res = {}
  for _, fnname in ipairs({ "SetRichTextNames", "PlayIntro", "PlayIntroSubtitle" }) do
    res[#res + 1] = fnname .. "=" .. tostring(pcall(RegisterHook, base .. fnname, reassert))
  end
  if ok1 and ok2 then
    Diag.panel_hooked = true
    -- The panel of the first node may already be on screen (no "arrived" event when the map loads): fill it now.
    local live = Diag.live_panel()
    if live then pcall(Panel.on_panel_update, AP, live) end
  end
  AP.log("[hooks] panel hooks DataUpdate=" .. tostring(ok1) .. " PlayOutro=" .. tostring(ok2) .. " " .. table.concat(res, " "))
end

return Panel
