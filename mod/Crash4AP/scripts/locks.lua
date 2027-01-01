-- LOCKS AND CHECK STATE: what a level needs (masks, characters, Dimension Passes, gem / relic / tape counts, the
-- final boss requirement), the text of a locked node, which checks of a level are still to do, the seed's settings
-- (apply_slot) and the N. Verted switch. Part of the game-side mod; core.lua loads it.
local D = require("generated_data")
local Diag = require("diag")
-- (This file's own names live in its own table, Locks; only the names other files use stay on the
-- shared Diag table: Diag.apply_nverted_block, Diag.apply_slot, Diag.apply_triple_spin, Diag.check_kind,
-- Diag.check_kinds, Diag.check_state, Diag.clear_icon, Diag.count_kinds, Diag.cur_lock_name, Diag.cur_lock_top,
-- Diag.dim_locked, Diag.dim_names, Diag.is_node_locked, Diag.key_to_name, Diag.level_has_relic, Diag.level_has_tape,
-- Diag.level_index_by_norm, Diag.lock_levels, Diag.lock_message, Diag.log_progress, Diag.nv_clear_icon,
-- Diag.nverted_needs_unlock, Diag.poll_bz, Diag.relic_enabled, Diag.relic_tiers, Diag.seed_mode, Diag.show_lock,
-- Diag.triple_spin_needed, Diag.use_text_icons, Diag.write_lock_text. Tests reach the rest through require("locks").)
local Locks = {}
local U = require("util")
local try, text_of, norm_name, val, valid, node_name = U.try, U.text_of, U.norm_name, U.val, U.valid, U.node_name

local Req = require("requirements")
-- TEST values, used only in developer mode without a seed (the debug panel can change them). Without developer mode
-- and without a seed nothing is locked (a player who has not connected yet sees the plain game).
Diag.held_masks = { ["Akano"] = true }
Diag.held_chars = { ["Tawna"] = true }
Diag.lock_levels = {} -- individual levels to lock (level name -> true); empty for the dimension test
Diag.lock_dims = {} -- TEST: locked dimensions, by NODE position (key number: nodes 6-1, 6-2, 6-3, 6-BOSS, 6-xB)
-- SEED vs TEST MODE. Once the client has written slot_data.lua (AP.slot), owned masks, characters and
-- dimension passes come from the items received from Archipelago. Before that (no seed), the test values
-- above and the debug panel are used.
function Diag.seed_mode() return Diag.AP ~= nil and Diag.AP.slot ~= nil end
function Locks.has_mask(m)
  if Diag.seed_mode() then
    if Diag.AP.slot.shuffle_masks == false then return true end -- masks not shuffled: never a lock
    return Diag.AP.received.mask[m] == true
  end
  if not Diag.dev_mode then return true end
  return Diag.held_masks[m] == true
end
function Locks.has_char(c)
  if Diag.seed_mode() then
    if Diag.AP.slot.shuffle_characters == false then return true end
    return Diag.AP.received.character[c] == true
  end
  if not Diag.dev_mode then return true end
  return Diag.held_chars[c] == true
end
-- d = dimension number of the NODE (1 = N. Sanity Island, always open)
-- The n-th Progressive Dimension Pass opens the n-th dimension of the seed's order (slot data dimension_order);
-- dimension_passes = 0 means every dimension is open.
function Locks.dim_rank(d)
  local order = Diag.AP and Diag.AP.slot and Diag.AP.slot.dimension_order
  if type(order) ~= "table" then return nil end
  local name = Diag.dim_names[d]
  for i, n in ipairs(order) do if n == name then return i end end
  return nil
end
function Diag.dim_locked(d)
  if d == nil then return false end
  if Diag.seed_mode() then
    local slot = Diag.AP.slot
    if d <= 1 or slot.dimension_passes == 0 then return false end
    local rank = Locks.dim_rank(d)
    if not rank then return false end
    return (Diag.AP.received.progpass or 0) < rank
  end
  return Diag.dev_mode and Diag.lock_dims ~= nil and Diag.lock_dims[d] == true
end
-- Log line: when the number of passes or keys changes, say what that opens, e.g.
-- "[progress] passes 2 (open: N. Sanity Island, The Hazardous Wastes, Tranquility Falls), keys 1/4 (final boss locked)"
function Locks.progress_text()
  if not Diag.seed_mode() then return nil end
  local slot, rec = Diag.AP.slot, Diag.AP.received
  local open = {}
  for d = 1, #Diag.dim_names do if not Diag.dim_locked(d) then open[#open + 1] = Diag.dim_names[d] end end
  local keys = slot.final_boss_keys or {}
  local missing = #Locks.final_boss_missing() > 0
  return string.format("passes %d (open: %s), keys %d/%s (final boss %s)", rec.progpass or 0,
    table.concat(open, ", "), rec.bosskeys or 0, tostring(keys.needed or "?"), missing and "locked" or "OPEN")
end
function Diag.log_progress(AP)
  local text = Locks.progress_text()
  if text and text ~= Locks.progress_logged then
    Locks.progress_logged = text
    AP.log("[progress] " .. text)
  end
end
-- Masks / characters a level needs: from the seed (slot data "requirements"), else the test data.
-- Returns two lists (masks, characters). Test data may use single values (mask = "...", character = "...").
function Locks.level_reqs(shown_level)
  local r
  if Diag.seed_mode() then
    local all = Diag.AP.slot.requirements
    r = all and all[shown_level]
  elseif Diag.dev_mode then
    r = Req.by_level[shown_level] -- test data (requirements.lua / debug panel)
  end
  if not r then return {}, {} end
  local masks = r.masks or (r.mask and { r.mask }) or {}
  local chars = r.characters or (r.character and { r.character }) or {}
  return masks, chars
end
-- Count requirements of a level: from the seed (slot data "locks"), else the test data.
function Locks.level_counts(shown_level)
  if not shown_level then return nil end
  if Diag.seed_mode() then
    local locks = Diag.AP.slot.locks
    return locks and locks[shown_level] or nil
  end
  if not Diag.dev_mode then return nil end
  return Req.counts[shown_level] -- test data (requirements.lua / debug panel)
end
-- FINAL BOSS (The Past Unmasked, node 10-BOSS): opens with enough Progressive Final Boss Keys (slot data
-- final_boss_keys). Returns a list of what is missing (empty = open).
Locks.final_boss_key = D.game_keys[D.final_level] -- "10-BOSS"
function Locks.final_boss_missing()
  local out = {}
  if not Diag.seed_mode() then return out end
  local keys = Diag.AP.slot.final_boss_keys
  if type(keys) ~= "table" then return out end
  local need, have = tonumber(keys.needed) or 0, Diag.AP.received.bosskeys or 0
  if have < need then out[#out + 1] = have .. "/" .. need .. " Final Boss Keys" end
  return out
end
-- The final boss opens with the keys alone, whichever dimensions are open (the generator connects it
-- straight from the start), so its node never takes Cortex Island's dimension lock.
function Locks.node_dim_locked(node_key)
  if Diag.seed_mode() and node_key == Locks.final_boss_key then return false end
  local d = tonumber(tostring(node_key or ""):match("^(%d+)%-"))
  return Diag.dim_locked(d)
end
-- A node is locked if its dimension is locked (whatever level the shuffle put on it), or if the
-- level shown on it is individually listed in lock_levels.
function Diag.is_node_locked(node_key, shown_level)
  if Diag.locks_off then return false end -- F7 test switch
  if Locks.node_dim_locked(node_key) then return true end
  if shown_level and Diag.lock_levels and Diag.lock_levels[shown_level] then return true end
  -- Mask / character requirements of the level that is shown on this node.
  if shown_level then
    local masks, chars = Locks.level_reqs(shown_level)
    for _, m in ipairs(masks) do if not Locks.has_mask(m) then return true end end
    for _, c in ipairs(chars) do if not Locks.has_char(c) then return true end end
  end
  local c = Locks.level_counts(shown_level)
  if c then
    local have = Locks.counts_now()
    for kind, need in pairs(c) do if (have[kind] or 0) < need then return true end end
  end
  if shown_level == Locks.final_boss_key and #Locks.final_boss_missing() > 0 then return true end
  return false
end
-- The map spot that holds a level in this seed (the shuffle: spot -> level); bosses and levels not shuffled sit on
-- their own spot.
function Locks.node_of(key)
  local sh = Diag.seed_mode() and Diag.AP.slot.shuffle
  if type(sh) == "table" then
    for node, lv in pairs(sh) do
      if lv == key then return node end
    end
  end
  return key
end
-- The other way round: the level that sits on a map spot in this seed.
function Locks.level_at(node)
  local sh = Diag.seed_mode() and Diag.AP.slot.shuffle
  return type(sh) == "table" and sh[node] or node
end
-- Is this level (its save key, e.g. "3-2") still locked in the seed, by the map's own rules? Without a seed: never.
function Diag.level_locked(key)
  return key ~= nil and Diag.seed_mode() and Diag.is_node_locked(Locks.node_of(key), key) == true
end
Diag.dim_names = D.dimensions -- from data.py through generated_data.lua (no hand-made copy to get out of step)
-- Text for the level-name line of a locked node: says what is missing.
local GD = require("generated_data")
Diag.key_to_name = {}
for name, key in pairs(GD.game_keys or {}) do Diag.key_to_name[key] = name end
-- Sets the two lines written on the info panel of a locked node:
--   top (dimension line):  "Requires: <what is missing>"
--   name (level name line): "Locked: <name of the locked level>"
-- Inline icons (<img id="Gem"/>) are NOT drawn by this panel's text boxes (tested: the tag shows as plain text), so
-- they are off. Ids that exist in the game: Gem GemNverted GemEmpty GemNvertedEmpty RelicT1-3 FlashbackT1-3 Nsane VHS WUMPA.
Diag.use_text_icons = true -- WorldName (top line) wrapper has the image decorator; the plain scramble text is hidden
Locks.text_icons = { gems = "Gem", nvgems = "GemNverted", relics = "RelicT1", sapphire = "RelicT1", gold = "RelicT2",
  tapes = "VHS", nsane = "Nsane" }
function Diag.lock_message(node_key, shown_level)
  local parts = {}
  local d = tonumber(tostring(node_key or ""):match("^(%d+)%-"))
  if Locks.node_dim_locked(node_key) then
    -- A locked dimension hides every other requirement: only the pass is shown.
    local rank = Diag.seed_mode() and Locks.dim_rank(d)
    if rank then
      -- e.g. "Requires: 1/3 Dimension Passes" (this dimension opens with the 3rd pass)
      Diag.cur_lock_top = "Requires: " .. (Diag.AP.received.progpass or 0) .. "/" .. rank .. " Dimension Passes"
    else -- (developer mode's test locks, F-keys)
      Diag.cur_lock_top = "Requires: " .. (Diag.dim_names[d] or ("Dimension " .. d)) .. " Pass"
    end
    Diag.cur_lock_name = "Dimension Locked"
    return Diag.cur_lock_name
  end
  if shown_level then
    local masks, chars = Locks.level_reqs(shown_level)
    for _, m in ipairs(masks) do
      if not Locks.has_mask(m) then parts[#parts + 1] = m end
    end
    for _, c in ipairs(chars) do
      if not Locks.has_char(c) then
        local ic = Diag.use_text_icons and Diag.char_icons[c]
        parts[#parts + 1] = ic and ('<img id="' .. ic .. '"/>') or c
      end
    end
  end
  if shown_level == Locks.final_boss_key then
    for _, m in ipairs(Locks.final_boss_missing()) do parts[#parts + 1] = m end
  end
  local c = Locks.level_counts(shown_level)
  if c then
    local have = Locks.counts_now()
    for _, kind in ipairs(Diag.count_kinds) do
      local need = c[kind]
      if need and (have[kind] or 0) < need then
        -- The game's rich text has these icons (RichTextBlockControlImageTable): <img id="Gem"/> etc.
        local label
        if kind == "relics" then
          -- any relic: the tiers that are checks in this seed, e.g.  0/5 [Sapphire]/[Gold]
          local ics, names = {}, {}
          for t = 1, 4 do
            if Diag.relic_enabled[t] then
              local ic = Diag.relic_tiers[t][1]
              ics[#ics + 1] = (Diag.use_text_icons and ic) and ('<img id="' .. ic .. '"/>') or Diag.relic_tiers[t][2]
              names[#names + 1] = Diag.relic_tiers[t][2]
            end
          end
          label = #ics > 0 and table.concat(ics, "/") or "relics"
        elseif kind == "anygems" then
          -- any gem, normal or N. Verted:  0/5 [gem]/[N. Verted gem]
          label = Diag.use_text_icons and '<img id="Gem"/>/<img id="GemNverted"/>' or "gems"
        elseif kind:match("^relics_") then
          local t
          for i = 1, 4 do if Locks.tier_kinds[i] == kind then t = i end end
          local ic = Diag.relic_tiers[t][1]
          label = (Diag.use_text_icons and ic) and ('<img id="' .. ic .. '"/>') or Diag.relic_tiers[t][2]
        else
          local icon = Diag.use_text_icons and Locks.text_icons[kind] or nil
          label = icon and ('<img id="' .. icon .. '"/>') or kind
        end
        parts[#parts + 1] = (have[kind] or 0) .. "/" .. need .. " " .. label
      end
    end
  end
  if #parts == 0 then parts[1] = "an item" end
  Diag.cur_lock_top = "Requires: " .. table.concat(parts, ", ")
  Diag.cur_lock_name = "Locked: " .. tostring(Diag.key_to_name[shown_level or ""] or shown_level or "this level")
  return Diag.cur_lock_name
end
-- The counts used for gem/relic/tape/clear requirements: fake ones from the debug panel, else the real save scan.
-- What a level lock can count: things you RECEIVE as items (gems, relics, tapes, N. Sane Relics; not level clears,
-- which are checks you make).
-- (the seed's lock kinds: gems, nvgems, anygems, sapphire, gold, relics, tapes, nsane; the relics_* names are the
-- debug panel's and developer mode's)
Diag.count_kinds = { "gems", "nvgems", "anygems", "relics", "sapphire", "gold", "relics_sapphire", "relics_gold",
  "relics_platinum", "relics_developer", "tapes", "nsane" }
Locks.tier_kinds = { "relics_sapphire", "relics_gold", "relics_platinum", "relics_developer" }
function Locks.counts_now()
  if Diag.fake_counts then return Diag.fake_counts end
  -- With a seed: locks count the gem / relic / tape ITEMS received from Archipelago (not the save).
  if Diag.seed_mode() then return (Diag.AP.received and Diag.AP.received.counts) or {} end
  local c = (Diag.AP and Diag.AP.counts) or {}
  -- "any relic" = the relics of every tier that is a check in this seed, added up (a level with Sapphire and Gold counts 2)
  local out = {}
  for k, v in pairs(c) do out[k] = v end
  local any, have_tiers = 0, false
  for t = 1, 4 do
    if c[Locks.tier_kinds[t]] ~= nil then have_tiers = true end
    if Diag.relic_enabled[t] then any = any + (c[Locks.tier_kinds[t]] or 0) end
  end
  if have_tiers then out.relics = any end
  return out
end
-- Prepare and show the lock text for a node (title + "Requires:" line), with quick re-writes in case the
-- game's own panel code overwrites it. Same code for dimension locks and level locks.
function Diag.show_lock(AP, orig, shown)
  Diag.cur_lock_msg = Diag.lock_message(orig, shown)
  Locks.boss_spot = tostring(shown or orig):find("BOSS", 1, true) ~= nil
  Locks.locked_row = not Locks.node_dim_locked(orig) and shown or nil -- (a locked dimension does not tell its levels)
  Locks.locked_filled = Locks.locked_row and require("details").filled(Locks.locked_row)
  Diag.overlay_key = nil
  Diag.lock_pending = true
  pcall(Diag.write_lock_text, AP)
  local gen = Diag.node_gen
  -- The game writes its own level name a frame or two AFTER us (~5-10 ms), so re-check quickly at first.
  -- Each re-check only writes if the text on screen is wrong, so it costs almost nothing.
  for _, ms in ipairs({ 8, 16, 33, 50, 75, 100, 250, 500 }) do
    ExecuteWithDelay(ms, function() ExecuteInGameThread(function()
      if Diag.lock_pending and Diag.node_gen == gen then pcall(Diag.write_lock_text, AP) end
    end) end)
  end
end
-- Writes the lock message into the live level-info panel (top line + level name).
function Diag.write_lock_text(AP)
  pcall(function()
    if not Diag.live_panel() then return end
    -- top line: "Requires: ..." (rich WorldName, can draw icons); big title: "Locked: <name>" (levelName wrapper)
    Diag.top_text = Diag.cur_lock_top or "LOCKED"
    Diag.lock_title = Diag.cur_lock_name or "Locked"
    pcall(Diag.apply_top_text, AP)
    -- gem outlines: purple (not in logic) instead of the colours of the level shown before
    -- (none on a boss's spot: bosses have no gems, and they are never shuffled, so this gives nothing away)
    pcall(Diag.apply_level_overlay, AP, "Locked", true, "off", Locks.boss_spot, Locks.locked_row)
  end)
end

-- ARCHIPELAGO CHECK STATE per level (what is still "to do"), shown on the info panel of an unlocked level.
-- check kinds: key used by the debug panel, and the location kind number (see generated_data.lua D.kind)
Diag.check_kinds = require("kinds").check_kinds -- built from generated_data.lua (see kinds.lua)
Diag.check_kind = require("kinds").by_key   -- e.g. Diag.check_kind.tape
-- which tiers are checks in this seed (later: from slot data). Tiers not enabled show as "off" (nothing left).
-- WHICH CHECKS EXIST in this seed: the seed's slot data sets these (Diag.apply_slot). Until then the apworld's
-- defaults: relics Sapphire + Gold, N. Verted off, N. Sane Relic off.
Diag.relic_enabled = { true, true, false, false } -- Sapphire, Gold, Platinum, Developer
Locks.nverted_enabled = false -- N. Verted clear + N. Verted gems
Locks.nsane_enabled = false   -- N. Sane Relic
Locks.gems_enabled = true    -- the six gems (normal and N. Verted)
Locks.wumpa_enabled = true   -- of those, the three Wumpa gems (40/60/80%): g1-g3 and n1-n3
Locks.tapes_enabled = true   -- flashback tapes
-- Replace the test values above with the seed's settings (called by main.lua when slot_data.lua is loaded).
function Diag.apply_slot(slot)
  local function on(v, default) if v == nil then return default end return v == true end
  Locks.gems_enabled = on(slot.include_gems, true)
  Locks.wumpa_enabled = on(slot.include_wumpa_gems, true)
  Locks.tapes_enabled = on(slot.include_tapes, true)
  Locks.nverted_enabled = on(slot.include_nverted, false)
  Locks.nsane_enabled = on(slot.include_nsane, false)
  Diag.show_items = on(slot.show_level_items, true)
  local tiers = tonumber(slot.relic_checks) or 2
  for t = 1, 4 do Diag.relic_enabled[t] = t <= tiers end
  -- The seed's level shuffle is always on: switch the shuffle machinery on (as F4 did) with the seed's list.
  if slot.shuffle then
    Diag.auto_shuffle = true
    ExecuteInGameThread(function()
      pcall(Diag.hook_auto_shuffle, Diag.AP)
      if Diag.on_map() then
        pcall(Diag.shuffle_undo, Diag.AP) -- drop a test rotation, if any
        pcall(Diag.shuffle_apply, Diag.AP)
      end
    end)
  end
  if Diag.AP then
    Diag.AP.log(string.format("[slot] checks: gems=%s wumpa=%s tapes=%s nverted=%s nsane=%s relic tiers=%d",
      tostring(Locks.gems_enabled), tostring(Locks.wumpa_enabled), tostring(Locks.tapes_enabled),
      tostring(Locks.nverted_enabled), tostring(Locks.nsane_enabled), tiers))
  end
end
Diag.clear_icon = "Crash"     -- icon id for "Level Clear" (nil = the words)
Diag.nv_clear_icon = "BERRY" -- icon id for "N. Verted Clear" (nil = the words)
Diag.relic_tiers = { { "RelicT1", "Sapphire" }, { "RelicT2", "Gold" }, { "RelicT3", "Platinum" }, { "TFB", "Developer" } }
Diag.panel_checks = {} -- from the debug panel: { ["1-1"] = { g1 = "done", tape = "off" } }  (missing = "todo")
Diag.level_index_by_norm = {}
for _, lv in ipairs(D.levels) do Diag.level_index_by_norm[norm_name(lv.name)] = lv.index end
-- Which levels have a flashback tape (from the game data) and which have an N. Sane Relic (all 38 normal levels,
-- B levels included; the bosses do not).
Locks.tape_level_norm = {}
for _, nm in pairs(D.tape_levels or {}) do Locks.tape_level_norm[norm_name(nm)] = true end
function Diag.level_has_tape(key)
  local name = Diag.key_to_name[key]
  return name ~= nil and Locks.tape_level_norm[norm_name(name)] == true
end
function Diag.level_has_relic(key)
  -- all 38 normal levels, B levels included (keys like 2-1 and 2-3B); not the bosses (2-BOSS)
  return tostring(key):match("^%d+%-%d+B?$") ~= nil
end
-- N. VERTED unlock: by default N. Verted opens once N. Brio (Trouble Brewing, key 4-BOSS) is beaten.
-- Until then its checks (clear + gems) are "off": nothing "left", outlines purple.
Locks.nverted_unlock_key = "4-BOSS"
Locks.nverted_force = nil -- set to true/false to pretend (testing); nil = use the game's own answer
-- The game's own answer: ULavaLevelTableFunctions:IsAnyBZModeUnlocked() ("BZ" = Bizarro = N. Verted). Polled every 2 s.
function Diag.poll_bz(AP)
  local ok, res = pcall(function()
    local cdo = Locks.level_fns_cdo
    if not (cdo and cdo:IsValid()) then
      cdo = StaticFindObject("/Script/Lava.Default__LavaLevelTableFunctions")
      if not (cdo and cdo:IsValid()) then error("no CDO") end
      Locks.level_fns_cdo = cdo
    end
    return cdo:IsAnyBZModeUnlocked()
  end)
  local v = nil
  if ok and type(res) == "boolean" then v = res end
  if ok and v == nil then pcall(function() v = res:get() end) end -- some UE4SS versions return a wrapper
  if v ~= Locks.bz_real then
    AP.log("[bz] IsAnyBZModeUnlocked -> " .. tostring(v) .. " (call ok=" .. tostring(ok) .. ", raw=" .. tostring(res) .. ")")
    Locks.bz_real = v
  end
end
-- TURN N. VERTED OFF when the seed does not use it. The game's settings object (ULavaGameSettings) names the
-- level that unlocks N. Verted (BZUnlockLevel, normally N. Brio / 4-BOSS). Pointing it at a level that does
-- not exist should make the game treat N. Verted as never unlocked. Restored when the seed uses N. Verted.
Locks.nverted_block_row = "AP_NVerted_Off"
-- Which unlock level N. Verted should have. nil = the game's own (N. Brio).
--   no seed: the game's own;  N. Verted checks off: blocked (a missing row: never unlocks)
--   N. Verted checks on: open once N. Brio's Potion (the item) arrived (unlock level = Rude Awakening, which a seed
--     always marks done: research, the game then says N. Verted is open), blocked until then.
Locks.nverted_open_row = "1-1"
function Locks.nverted_wanted_row()
  if not Diag.seed_mode() then return nil end
  if not Locks.nverted_enabled then return Locks.nverted_block_row end
  return (Diag.AP.received and Diag.AP.received.nvunlock) and Locks.nverted_open_row or Locks.nverted_block_row
end
-- Say it in the feed when Triple Spin / N. Brio's Potion arrives while playing. The first look
-- after the game starts only notes what is already there (no message every game start).
function Locks.item_arrival_say(key, have, text)
  Locks.items_seen = Locks.items_seen or {}
  local before = Locks.items_seen[key]
  Locks.items_seen[key] = have
  if before == false and have then
    if Diag.ap_say then pcall(Diag.ap_say, text, "green") end
    return true
  end
  return false
end
-- N. Verted is still closed because N. Brio's Potion (the item) has not arrived (the level panel says so)
function Diag.nverted_needs_unlock()
  return Diag.seed_mode() and Locks.nverted_enabled == true and not (Diag.AP.received and Diag.AP.received.nvunlock)
end
function Diag.apply_nverted_block(AP)
  if Diag.seed_mode() and Locks.nverted_enabled then
    Locks.item_arrival_say("nvunlock", (Diag.AP.received and Diag.AP.received.nvunlock) == true,
      "N. Verted is now open!")
  end
  local wanted = Locks.nverted_wanted_row()
  local ok, err = pcall(function()
    local gs = Locks.game_settings
    if not (gs and gs:IsValid()) then
      gs = StaticFindObject("/Script/Lava.Default__LavaGameSettings")
      if not (gs and gs:IsValid()) then error("no LavaGameSettings") end
      Locks.game_settings = gs
    end
    local cur = gs.BZUnlockLevel.RowName:ToString()
    if Diag.nverted_orig_row == nil and cur ~= Locks.nverted_block_row then Diag.nverted_orig_row = cur end
    local target = wanted or Diag.nverted_orig_row
    if target and cur ~= target then
      gs.BZUnlockLevel.RowName = FName(target)
      local now = gs.BZUnlockLevel.RowName:ToString()
      local why = target == Locks.nverted_block_row
        and ((Locks.nverted_enabled and " (N. Verted waits for N. Brio's Potion)") or " (N. Verted OFF for this seed)")
        or (target == Locks.nverted_open_row and " (N. Brio's Potion received: N. Verted is open)" or " (restored)")
      AP.log("[nverted] unlock level " .. cur .. " -> " .. now .. why)
      Locks.bz_real = nil -- ask the game again
      pcall(Diag.poll_bz, AP)
    end
  end)
  if not ok and not Locks.nverted_block_err then
    Locks.nverted_block_err = true
    AP.log("[nverted] could not change the unlock level: " .. tostring(err))
  end
end
-- TRIPLE SPIN: with a seed, the save's triple spin follows the Triple Spin item: on once it arrived, OFF before (a
-- save from normal play, or one where the final boss was beaten, has it). LavaSaveManager:Get /
-- SetTripleSpinUnlockStatus (works at once). Checked every 2 s but only touched once per level and value (no search
-- or save call every 2 s).
-- With a seed and no Triple Spin yet: Platinum / Developer time trials are not in logic (the level panel hides them
-- and says "Requires: Triple Spin").
function Diag.triple_spin_needed()
  return Diag.seed_mode() and not (Diag.AP.received and Diag.AP.received.triplespin)
end
function Locks.triple_spin_wanted()
  if not Diag.seed_mode() then return nil end
  return (Diag.AP.received and Diag.AP.received.triplespin) == true
end
function Diag.apply_triple_spin(AP)
  local want = Locks.triple_spin_wanted()
  if want == nil then return end
  Locks.item_arrival_say("triplespin", want, "Triple Spin unlocked!")
  local key = tostring(Diag.ui_level_gen) .. ":" .. tostring(want)
  if Locks.triple_spin_done == key then return end
  local sm = Diag.save_manager()
  if not (sm and sm:IsValid()) then return end
  local have
  pcall(function() have = sm:GetTripleSpinUnlockStatus() end)
  if have ~= want then
    local ok, err = pcall(function() sm:SetTripleSpinUnlockStatus(want, false) end)
    AP.log("[triplespin] " .. tostring(have) .. " -> " .. tostring(want) ..
      (want and " (Triple Spin received)" or " (not received yet: taken out of the save)") ..
      (ok and "" or (" FAILED (" .. tostring(err) .. "), will try again")))
    -- an error is tried again. (Reading the value back right after does NOT
    -- work: the game still reads the old value while the change has worked.)
    if not ok then return end
  end
  Locks.triple_spin_done = key
end
function Locks.nverted_unlocked()
  if Locks.nverted_force ~= nil then return Locks.nverted_force end
  if Locks.bz_real ~= nil then return Locks.bz_real end
  return Diag.check_state(Locks.nverted_unlock_key, Diag.check_kind.clear) == "done"
end
-- returns "todo", "done" or "off" (check not in this seed: shown as nothing left)
-- past_lock: answer as if N. Verted were open and the Triple Spin were here (the level panel's "Requires: ..."
-- asks whether there is a check still to do behind those; normally they show "off")
function Diag.check_state(key, ck, past_lock)
  local p = Diag.panel_checks[key]
  if p and p[ck[1]] then return p[ck[1]] end
  local name = Diag.key_to_name[key]
  local idx = name and Diag.level_index_by_norm[norm_name(name)]
  if (ck[1] == "nvclear" or ck[1]:match("^n%d$")) and not (p and p[ck[1]]) and not past_lock
    and not Locks.nverted_unlocked() then return "off" end
  if ck[1] == "nvclear" and not Locks.nverted_enabled and not (p and p.nvclear) then return "off" end
  if ck[1] == "nsane" and not Locks.nsane_enabled and not (p and p.nsane) then return "off" end
  local gn = tonumber(ck[1]:match("^[gn](%d)$"))
  if gn and not (p and p[ck[1]]) then
    if not Locks.gems_enabled then return "off" end
    if gn <= 3 and not Locks.wumpa_enabled then return "off" end
  end
  if ck[1] == "tape" and not Locks.tapes_enabled and not (p and p.tape) then return "off" end
  if ck[1]:match("^n%d$") and not Locks.nverted_enabled and not (p and p[ck[1]]) then return "off" end
  local rt = ck[1]:match("^r(%d)$")
  if rt and not Diag.relic_enabled[tonumber(rt)] then return "off" end
  if idx and ck[2] >= 0 and Diag.AP then
    local id = D.location_base + idx * 100 + ck[2]
    if Diag.AP.sent and Diag.AP.sent[id] then return "done" end
    local srv = Diag.AP.server
    if srv and srv.checked[id] then return "done" end -- checked on the server
    -- the server lists this seed's locations: one it doesn't list is not in this seed (e.g. relics on the B levels
    -- in seeds made before)
    if srv and (next(srv.missing) or next(srv.checked)) and not srv.missing[id] then return "off" end
  end
  -- Platinum / Developer: the generator counts on them only after the Triple Spin, so before it they are not shown
  -- as checks. Earning one anyway still sends it.
  if rt and tonumber(rt) >= 3 and not past_lock and Diag.triple_spin_needed() then return "off" end
  return "todo"
end

return Locks
