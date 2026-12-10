-- LOCKS AND CHECK STATE: what a level needs (masks, characters, Dimension Passes, gem / relic / tape counts, the
-- final boss requirement), the text of a locked node, which checks of a level are still to do, the seed's settings
-- (apply_slot) and the N. Verted switch. Part of the game-side mod; diagnostics.lua loads it.
local D = require("generated_data")
local Diag = require("diag")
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
function Diag.has_mask(m)
  if Diag.seed_mode() then
    if Diag.AP.slot.shuffle_masks == false then return true end -- masks not shuffled: never a lock
    return Diag.AP.received.mask[m] == true
  end
  if not Diag.dev_mode then return true end
  return Diag.held_masks[m] == true
end
function Diag.has_char(c)
  if Diag.seed_mode() then
    if Diag.AP.slot.shuffle_characters == false then return true end
    return Diag.AP.received.character[c] == true
  end
  if not Diag.dev_mode then return true end
  return Diag.held_chars[c] == true
end
-- d = dimension number of the NODE (1 = N. Sanity Island, always open)
-- Branch 2 seeds (slot data dimension_order): the n-th Progressive Dimension Pass opens the n-th dimension of the
-- seed's order; dimension_passes = 0 means every dimension is open. Older seeds: one named pass per dimension.
function Diag.dim_rank(d)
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
    if d <= 1 then return false end
    if slot.dimension_order then
      if slot.dimension_passes == 0 then return false end
      local rank = Diag.dim_rank(d)
      if not rank then return false end
      return (Diag.AP.received.progpass or 0) < rank
    end
    if slot.shuffle_dimensions == false then return false end
    return not Diag.AP.received.pass[Diag.dim_names[d] or ""]
  end
  return Diag.dev_mode and Diag.lock_dims ~= nil and Diag.lock_dims[d] == true
end
-- Branch 2 log line (round B1 proof): when the number of passes or keys changes, say what that opens, e.g.
-- "[progress] passes 2 (open: N. Sanity Island, The Hazardous Wastes, Tranquility Falls), keys 1/4 (final boss locked)"
function Diag.progress_text()
  if not Diag.seed_mode() then return nil end
  local slot, rec = Diag.AP.slot, Diag.AP.received
  if not slot.dimension_order then return nil end
  local open = {}
  for d = 1, #Diag.dim_names do if not Diag.dim_locked(d) then open[#open + 1] = Diag.dim_names[d] end end
  local keys = slot.final_boss_keys or {}
  local missing = #Diag.final_boss_missing() > 0
  return string.format("passes %d (open: %s), keys %d/%s (final boss %s)", rec.progpass or 0,
    table.concat(open, ", "), rec.bosskeys or 0, tostring(keys.needed or "?"), missing and "locked" or "OPEN")
end
function Diag.log_progress(AP)
  local text = Diag.progress_text()
  if text and text ~= Diag.progress_logged then
    Diag.progress_logged = text
    AP.log("[progress] " .. text)
  end
end
-- Masks / characters a level needs: from the seed (slot data "requirements"), else the test data.
-- Returns two lists (masks, characters). Test data may use single values (mask = "...", character = "...").
function Diag.level_reqs(shown_level)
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
function Diag.level_counts(shown_level)
  if not shown_level then return nil end
  if Diag.seed_mode() then
    local locks = Diag.AP.slot.locks
    return locks and locks[shown_level] or nil
  end
  if not Diag.dev_mode then return nil end
  return Req.counts[shown_level] -- test data (requirements.lua / debug panel)
end
-- FINAL BOSS (The Past Unmasked, node 10-BOSS): its own requirement from the seed. Returns a list of
-- what is missing (empty = open). Branch 2 seeds: Progressive Final Boss Keys (slot data final_boss_keys). Older
-- seeds: Dimension Passes, Final Boss Pass, gem and relic items.
Diag.final_boss_key = "10-BOSS"
function Diag.final_boss_missing()
  local out = {}
  if not Diag.seed_mode() then return out end
  local rec = Diag.AP.received
  local keys = Diag.AP.slot.final_boss_keys
  if type(keys) == "table" then
    local need, have = tonumber(keys.needed) or 0, rec.bosskeys or 0
    if have < need then out[#out + 1] = have .. "/" .. need .. " Final Boss Keys" end
    return out
  end
  local fb = Diag.AP.slot.final_boss
  if not fb then return out end
  if fb.passes then
    if Diag.AP.slot.shuffle_dimensions ~= false then
      local n = 0
      for d = 2, 10 do if rec.pass[Diag.dim_names[d]] then n = n + 1 end end
      if n < 9 then out[#out + 1] = n .. "/9 Passes" end
    end
    if not rec.finalpass then out[#out + 1] = "Final Boss Pass" end
  end
  local c = rec.counts or {}
  if (fb.gems or 0) > 0 and (c.gems or 0) < fb.gems then
    out[#out + 1] = (c.gems or 0) .. "/" .. fb.gems .. ' <img id="Gem"/>'
  end
  if (fb.relics or 0) > 0 and (c.relics or 0) < fb.relics then
    out[#out + 1] = (c.relics or 0) .. "/" .. fb.relics .. ' <img id="RelicT1"/>'
  end
  return out
end
-- Branch 2: the final boss opens with the keys alone, whichever dimensions are open (the generator connects it
-- straight from the start), so its node never takes Cortex Island's dimension lock.
function Diag.node_dim_locked(node_key)
  if Diag.seed_mode() and Diag.AP.slot.final_boss_keys and node_key == Diag.final_boss_key then return false end
  local d = tonumber(tostring(node_key or ""):match("^(%d+)%-"))
  return Diag.dim_locked(d)
end
-- A node is locked if its dimension is locked (whatever level the shuffle put on it), or if the
-- level shown on it is individually listed in lock_levels.
function Diag.is_node_locked(node_key, shown_level)
  if Diag.locks_off then return false end -- F7 test switch
  if Diag.node_dim_locked(node_key) then return true end
  if shown_level and Diag.lock_levels and Diag.lock_levels[shown_level] then return true end
  -- Mask / character requirements of the level that is shown on this node.
  if shown_level then
    local masks, chars = Diag.level_reqs(shown_level)
    for _, m in ipairs(masks) do if not Diag.has_mask(m) then return true end end
    for _, c in ipairs(chars) do if not Diag.has_char(c) then return true end end
  end
  local c = Diag.level_counts(shown_level)
  if c then
    local have = Diag.counts_now()
    for kind, need in pairs(c) do if (have[kind] or 0) < need then return true end end
  end
  if shown_level == Diag.final_boss_key and #Diag.final_boss_missing() > 0 then return true end
  return false
end
Diag.dim_names = D.dimensions -- from data.py through generated_data.lua (no hand-made copy to get out of step)
-- Text for the level-name line of a locked node: says what is missing.
local GD = require("generated_data")
Diag.key_to_name = {}
for name, key in pairs(GD.game_keys or {}) do Diag.key_to_name[key] = name end
for name, key in pairs(GD.game_keys_alt or {}) do if not Diag.key_to_name[key] then Diag.key_to_name[key] = name end end
-- Sets the two lines written on the info panel of a locked node:
--   top (dimension line):  "Requires: <what is missing>"
--   name (level name line): "Locked: <name of the locked level>"
-- Inline icons (<img id="Gem"/>) are NOT drawn by this panel's text boxes (tested: the tag shows as plain text), so
-- they are off. Ids that exist in the game: Gem GemNverted GemEmpty GemNvertedEmpty RelicT1-3 FlashbackT1-3 Nsane VHS WUMPA.
Diag.use_text_icons = true -- WorldName (top line) wrapper has the image decorator; the plain scramble text is hidden
Diag.text_icons = { gems = "Gem", nvgems = "GemNverted", relics = "RelicT1", sapphire = "RelicT1", gold = "RelicT2",
  tapes = "VHS", nsane = "Nsane" }
function Diag.lock_message(node_key, shown_level)
  local parts = {}
  local d = tonumber(tostring(node_key or ""):match("^(%d+)%-"))
  if Diag.node_dim_locked(node_key) then
    -- A locked dimension hides every other requirement: only the pass is shown.
    local rank = Diag.seed_mode() and Diag.AP.slot.dimension_order and Diag.dim_rank(d)
    if rank then
      -- Branch 2: e.g. "Requires: 1/3 Dimension Passes" (this dimension opens with the 3rd pass)
      Diag.cur_lock_top = "Requires: " .. (Diag.AP.received.progpass or 0) .. "/" .. rank .. " Dimension Passes"
    else
      Diag.cur_lock_top = "Requires: " .. (Diag.dim_names[d] or ("Dimension " .. d)) .. " Pass"
    end
    Diag.cur_lock_name = "Dimension Locked"
    return Diag.cur_lock_name
  end
  if shown_level then
    local masks, chars = Diag.level_reqs(shown_level)
    for _, m in ipairs(masks) do
      if not Diag.has_mask(m) then parts[#parts + 1] = m end
    end
    for _, c in ipairs(chars) do
      if not Diag.has_char(c) then
        local ic = Diag.use_text_icons and Diag.char_icons[c]
        parts[#parts + 1] = ic and ('<img id="' .. ic .. '"/>') or c
      end
    end
  end
  if shown_level == Diag.final_boss_key then
    for _, m in ipairs(Diag.final_boss_missing()) do parts[#parts + 1] = m end
  end
  local c = Diag.level_counts(shown_level)
  if c then
    local have = Diag.counts_now()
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
          -- Branch 2: any gem, normal or N. Verted:  0/5 [gem]/[N. Verted gem]
          label = Diag.use_text_icons and '<img id="Gem"/>/<img id="GemNverted"/>' or "gems"
        elseif kind:match("^relics_") then
          local t
          for i = 1, 4 do if Diag.tier_kinds[i] == kind then t = i end end
          local ic = Diag.relic_tiers[t][1]
          label = (Diag.use_text_icons and ic) and ('<img id="' .. ic .. '"/>') or Diag.relic_tiers[t][2]
        else
          local icon = Diag.use_text_icons and Diag.text_icons[kind] or nil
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
-- What a level lock can count: things you RECEIVE as items (gems, relics, tapes). (Level clears were here for early
-- tests; a clear is a check you make, not an item, so the generator never makes such a lock. Removed 2026-11-28.)
-- (N. Sane relics since 2026-11-30: the owner's new lock kind, option "Lock Weight: N. Sane Relics")
-- (Branch 2 seeds' lock kinds: gems, nvgems, anygems, sapphire, gold, relics, tapes, nsane; the relics_* names are
-- the older seeds' and the debug panel's)
Diag.count_kinds = { "gems", "nvgems", "anygems", "relics", "sapphire", "gold", "relics_sapphire", "relics_gold",
  "relics_platinum", "relics_developer", "tapes", "nsane" }
Diag.tier_kinds = { "relics_sapphire", "relics_gold", "relics_platinum", "relics_developer" }
function Diag.counts_now()
  if Diag.fake_counts then return Diag.fake_counts end
  -- With a seed: locks count the gem / relic / tape ITEMS received from Archipelago (not the save).
  if Diag.seed_mode() then
    local got = (Diag.AP.received and Diag.AP.received.counts) or {}
    if Diag.AP.slot.dimension_order then return got end
    -- seeds from before Branch 2: their "gems" locks counted N. Verted gems too
    local out = {}
    for k, v in pairs(got) do out[k] = v end
    out.gems = got.anygems or got.gems
    return out
  end
  local c = (Diag.AP and Diag.AP.counts) or {}
  -- "any relic" = the relics of every tier that is a check in this seed, added up (a level with Sapphire and Gold counts 2)
  local out = {}
  for k, v in pairs(c) do out[k] = v end
  local any, have_tiers = 0, false
  for t = 1, 4 do
    if c[Diag.tier_kinds[t]] ~= nil then have_tiers = true end
    if Diag.relic_enabled[t] then any = any + (c[Diag.tier_kinds[t]] or 0) end
  end
  if have_tiers then out.relics = any end
  return out
end
-- Prepare and show the lock text for a node (title + "Requires:" line), with quick re-writes in case the
-- game's own panel code overwrites it. Same code for dimension locks and level locks.
function Diag.show_lock(AP, orig, shown)
  Diag.cur_lock_msg = Diag.lock_message(orig, shown)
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
    pcall(Diag.apply_level_overlay, AP, "Locked", true, "off")
  end)
end

-- ARCHIPELAGO CHECK STATE per level (what is still "to do"), shown on the info panel of an unlocked level.
-- check kinds: key used by the debug panel, and the location kind number (see generated_data.lua D.kind)
Diag.check_kinds = require("kinds").check_kinds -- built from generated_data.lua (see kinds.lua)
Diag.check_kind = require("kinds").by_key   -- e.g. Diag.check_kind.tape
-- which tiers are checks in this seed (later: from slot data). Tiers not enabled show as "off" (nothing left).
-- WHICH CHECKS EXIST in this seed: the seed's slot data sets these (Diag.apply_slot). Until then the apworld's
-- defaults: relics Sapphire + Gold, N. Verted off, N. Sane relic off.
Diag.relic_enabled = { true, true, false, false } -- Sapphire, Gold, Platinum, Developer
Diag.nverted_enabled = false -- N. Verted clear + N. Verted gems
Diag.nsane_enabled = false   -- N. Sane relic
Diag.gems_enabled = true    -- the six gems (normal and N. Verted)
Diag.wumpa_enabled = true   -- of those, the three Wumpa gems (40/60/80%): g1-g3 and n1-n3
Diag.tapes_enabled = true   -- flashback tapes
-- Replace the test values above with the seed's settings (called by main.lua when slot_data.lua is loaded).
function Diag.apply_slot(slot)
  local function on(v, default) if v == nil then return default end return v == true end
  Diag.gems_enabled = on(slot.include_gems, true)
  Diag.wumpa_enabled = on(slot.include_wumpa_gems, true)
  Diag.tapes_enabled = on(slot.include_tapes, true)
  Diag.nverted_enabled = on(slot.include_nverted, false)
  Diag.nsane_enabled = on(slot.include_nsane, false)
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
      tostring(Diag.gems_enabled), tostring(Diag.wumpa_enabled), tostring(Diag.tapes_enabled),
      tostring(Diag.nverted_enabled), tostring(Diag.nsane_enabled), tiers))
  end
end
Diag.clear_icon = "Crash"     -- icon id for "Level Clear" (nil = the words)
Diag.nv_clear_icon = "BERRY" -- icon id for "N. Verted Clear" (nil = the words)
Diag.relic_tiers = { { "RelicT1", "Sapphire" }, { "RelicT2", "Gold" }, { "RelicT3", "Platinum" }, { "TFB", "Developer" } }
Diag.panel_checks = {} -- from the debug panel: { ["1-1"] = { g1 = "done", tape = "off" } }  (missing = "todo")
Diag.level_index_by_norm = {}
for _, lv in ipairs(D.levels) do Diag.level_index_by_norm[norm_name(lv.name)] = lv.index end
-- Which levels have a flashback tape (from the game data) and which have an N. Sane relic (normal levels; bosses and B levels do not).
Diag.tape_level_norm = {}
for _, nm in pairs(D.tape_levels or {}) do Diag.tape_level_norm[norm_name(nm)] = true end
function Diag.level_has_tape(key)
  local name = Diag.key_to_name[key]
  return name ~= nil and Diag.tape_level_norm[norm_name(name)] == true
end
function Diag.level_has_relic(key)
  -- all 38 normal levels, B levels included (keys like 2-1 and 2-3B); not the bosses (2-BOSS)
  return tostring(key):match("^%d+%-%d+B?$") ~= nil
end
-- N. VERTED unlock: by default N. Verted opens once N. Brio (Trouble Brewing, key 4-BOSS) is beaten.
-- Until then its checks (clear + gems) are "off": nothing "left", outlines purple.
Diag.nverted_unlock_key = "4-BOSS"
Diag.nverted_force = nil -- set to true/false to pretend (testing); nil = use the game's own answer
-- The game's own answer: ULavaLevelTableFunctions:IsAnyBZModeUnlocked() ("BZ" = Bizarro = N. Verted). Polled every 2 s.
function Diag.poll_bz(AP)
  local ok, res = pcall(function()
    local cdo = Diag.level_fns_cdo
    if not (cdo and cdo:IsValid()) then
      cdo = StaticFindObject("/Script/Lava.Default__LavaLevelTableFunctions")
      if not (cdo and cdo:IsValid()) then error("no CDO") end
      Diag.level_fns_cdo = cdo
    end
    return cdo:IsAnyBZModeUnlocked()
  end)
  local v = nil
  if ok and type(res) == "boolean" then v = res end
  if ok and v == nil then pcall(function() v = res:get() end) end -- some UE4SS versions return a wrapper
  if v ~= Diag.bz_real then
    AP.log("[bz] IsAnyBZModeUnlocked -> " .. tostring(v) .. " (call ok=" .. tostring(ok) .. ", raw=" .. tostring(res) .. ")")
    Diag.bz_real = v
  end
end
-- TURN N. VERTED OFF when the seed does not use it. The game's settings object (ULavaGameSettings) names the
-- level that unlocks N. Verted (BZUnlockLevel, normally N. Brio / 4-BOSS). Pointing it at a level that does
-- not exist should make the game treat N. Verted as never unlocked. Restored when the seed uses N. Verted.
Diag.nverted_block_row = "AP_NVerted_Off"
-- Which unlock level N. Verted should have (Branch 1 step 5, 2026-11-30). nil = the game's own (N. Brio).
--   no seed: the game's own;  N. Verted checks off: blocked (a missing row: never unlocks)
--   a seed with the N. Verted Pass ITEM (N. Brio's Potion since Branch 2; slot data nverted_item): open once the item arrived (unlock level =
--     Rude Awakening, which a seed always marks done: research 2026-11-30, the game then says N. Verted is open),
--     blocked until then;  older seeds: the game's own (N. Brio).
Diag.nverted_open_row = "1-1"
function Diag.nverted_wanted_row()
  if not Diag.seed_mode() then return nil end
  if not Diag.nverted_enabled then return Diag.nverted_block_row end
  if Diag.AP.slot.nverted_item then
    return (Diag.AP.received and Diag.AP.received.nvunlock) and Diag.nverted_open_row or Diag.nverted_block_row
  end
  return nil
end
-- Say it in the feed when Triple Spin / N. Brio's Potion arrives while playing (polish 2026-11-30). The first look
-- after the game starts only notes what is already there (no message every game start).
function Diag.item_arrival_say(key, have, text)
  Diag.items_seen = Diag.items_seen or {}
  local before = Diag.items_seen[key]
  Diag.items_seen[key] = have
  if before == false and have then
    if Diag.ap_say then pcall(Diag.ap_say, text, "green") end
    return true
  end
  return false
end
-- N. Verted is still closed because N. Brio's Potion (the item) has not arrived (the level panel says so)
function Diag.nverted_needs_unlock()
  return Diag.seed_mode() and Diag.AP.slot.nverted_item == true and Diag.nverted_enabled == true
    and not (Diag.AP.received and Diag.AP.received.nvunlock)
end
function Diag.apply_nverted_block(AP)
  if Diag.seed_mode() and Diag.AP.slot.nverted_item and Diag.nverted_enabled then
    Diag.item_arrival_say("nvunlock", (Diag.AP.received and Diag.AP.received.nvunlock) == true, "N. Verted is now open!")
  end
  local wanted = Diag.nverted_wanted_row()
  local ok, err = pcall(function()
    local gs = Diag.game_settings
    if not (gs and gs:IsValid()) then
      gs = StaticFindObject("/Script/Lava.Default__LavaGameSettings")
      if not (gs and gs:IsValid()) then error("no LavaGameSettings") end
      Diag.game_settings = gs
    end
    local cur = gs.BZUnlockLevel.RowName:ToString()
    if Diag.nverted_orig_row == nil and cur ~= Diag.nverted_block_row then Diag.nverted_orig_row = cur end
    local target = wanted or Diag.nverted_orig_row
    if target and cur ~= target then
      gs.BZUnlockLevel.RowName = FName(target)
      local now = gs.BZUnlockLevel.RowName:ToString()
      local why = target == Diag.nverted_block_row
        and ((Diag.nverted_enabled and " (N. Verted waits for N. Brio's Potion)") or " (N. Verted OFF for this seed)")
        or (target == Diag.nverted_open_row and " (N. Brio's Potion received: N. Verted is open)" or " (restored)")
      AP.log("[nverted] unlock level " .. cur .. " -> " .. now .. why)
      Diag.bz_real = nil -- ask the game again
      pcall(Diag.poll_bz, AP)
    end
  end)
  if not ok and not Diag.nverted_block_err then
    Diag.nverted_block_err = true
    AP.log("[nverted] could not change the unlock level: " .. tostring(err))
  end
end
-- TRIPLE SPIN (Branch 1 step 5): with a seed that has the Triple Spin item (slot data triple_spin_item), the save's
-- triple spin follows the item: on once it arrived, OFF before (a save from normal play, or one where the final boss
-- was beaten, has it). LavaSaveManager:Get / SetTripleSpinUnlockStatus (research 2026-11-30: works at once). Checked
-- every 2 s but only touched once per level and value (no search or save call every 2 s).
function Diag.triple_spin_wanted()
  if not (Diag.seed_mode() and Diag.AP.slot.triple_spin_item) then return nil end
  return (Diag.AP.received and Diag.AP.received.triplespin) == true
end
function Diag.apply_triple_spin(AP)
  local want = Diag.triple_spin_wanted()
  if want == nil then return end
  Diag.item_arrival_say("triplespin", want, "Triple Spin unlocked!")
  local key = tostring(Diag.ui_level_gen) .. ":" .. tostring(want)
  if Diag.triple_spin_done == key then return end
  local sm = Diag.cached and Diag.cached("savemanager", function() return FindFirstOf("LavaSaveManager") end)
  if not (sm and sm:IsValid()) then return end
  local have
  pcall(function() have = sm:GetTripleSpinUnlockStatus() end)
  if have ~= want then
    local ok, err = pcall(function() sm:SetTripleSpinUnlockStatus(want, false) end)
    AP.log("[triplespin] " .. tostring(have) .. " -> " .. tostring(want) ..
      (want and " (Triple Spin received)" or " (not received yet: taken out of the save)") ..
      (ok and "" or (" FAILED (" .. tostring(err) .. "), will try again")))
    -- an error is tried again (code review 2026-11-30, CR4-003). (Reading the value back right after does NOT
    -- work: the game still reads the old value while the change has worked, owner's test 2026-12-01.)
    if not ok then return end
  end
  Diag.triple_spin_done = key
end
function Diag.nverted_unlocked()
  if Diag.nverted_force ~= nil then return Diag.nverted_force end
  if Diag.bz_real ~= nil then return Diag.bz_real end
  return Diag.check_state(Diag.nverted_unlock_key, Diag.check_kind.clear) == "done"
end
-- returns "todo", "done" or "off" (check not in this seed: shown as nothing left)
-- past_nv_lock: answer for N. Verted checks as if N. Verted were open (the level panel's "Requires: N. Verted
-- Unlock" asks whether there is one still to do behind the lock; normally a closed N. Verted shows them "off")
function Diag.check_state(key, ck, past_nv_lock)
  local p = Diag.panel_checks[key]
  if p and p[ck[1]] then return p[ck[1]] end
  local name = Diag.key_to_name[key]
  local idx = name and Diag.level_index_by_norm[norm_name(name)]
  if (ck[1] == "nvclear" or ck[1]:match("^n%d$")) and not (p and p[ck[1]]) and not past_nv_lock
    and not Diag.nverted_unlocked() then return "off" end
  if ck[1] == "nvclear" and not Diag.nverted_enabled and not (p and p.nvclear) then return "off" end
  if ck[1] == "nsane" and not Diag.nsane_enabled and not (p and p.nsane) then return "off" end
  local gn = tonumber(ck[1]:match("^[gn](%d)$"))
  if gn and not (p and p[ck[1]]) then
    if not Diag.gems_enabled then return "off" end
    if gn <= 3 and not Diag.wumpa_enabled then return "off" end
  end
  if ck[1] == "tape" and not Diag.tapes_enabled and not (p and p.tape) then return "off" end
  if ck[1]:match("^n%d$") and not Diag.nverted_enabled and not (p and p[ck[1]]) then return "off" end
  local rt = ck[1]:match("^r(%d)$")
  if rt and not Diag.relic_enabled[tonumber(rt)] then return "off" end
  if idx and ck[2] >= 0 and Diag.AP then
    local id = D.location_base + idx * 100 + ck[2]
    if Diag.AP.sent and Diag.AP.sent[id] then return "done" end
    local srv = Diag.AP.server
    if srv and srv.checked[id] then return "done" end -- checked on the server
    -- the server lists this seed's locations: one it doesn't list is not in this seed (e.g. relics on the B levels
    -- in seeds made before 2026-11-27)
    if srv and (next(srv.missing) or next(srv.checked)) and not srv.missing[id] then return "off" end
  end
  return "todo"
end

return Diag
