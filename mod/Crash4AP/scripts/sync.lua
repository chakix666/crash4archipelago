-- SAVE RE-SYNC: make the game's save match Archipelago every time the client (re)connects.
--
-- Why: the save can hold progress that does not belong to this seed (another seed, normal play), or miss
-- progress the server knows about (you played on another PC, or the save was reset). After a re-sync the save
-- shows exactly what Archipelago says is checked, so you can load ANY save file and carry on.
--
-- How:
--   1. The client writes SESSION / CHECKED / MISSING lines into inbox.txt (main.lua reads them into AP.server).
--   2. While a session is not synced yet, main.lua sends no checks (AP.sync_pending).
--   3. Once the map is loaded (so the save is loaded too), every location of this seed is compared with the save:
--        should be done = checked on the server, or sent by this game and not yet seen by the server.
--   4. The differences are written into the save with the game's own save functions (in memory; the game
--      writes it to disk when it next saves). Then the save is read again and check sending is switched back on.
--      Time-trial relics: the save holds ONE number per level (the best tier: -1 none, 0 Sapphire .. 3 Developer), so
--      the mod writes the highest tier whose relic ITEM was received (relics are progressive in game anyway).
local D = require("generated_data")
local Diag = require("diag") -- (Diag.save_manager: the save manager, found once)

local Sync = {}
Sync.write = true -- false = dry run (only log what would change)
Sync.max_tries = 5 -- re-sync passes with an unread level or a failed change before carrying on anyway

-- location kind -> how it is stored in the save (FLevelCompletionData field)
local Kinds = require("kinds")
local U = require("util")
local GEM_FIELDS = Kinds.save_gem_field       -- gem kind 1-6 -> "bHasWumpaLowPctGem" ...
local BZ_GEM_FIELDS = Kinds.save_nv_gem_field -- gem kind 1-6 -> "bHasBZWumpaLowPctGem" ...
local RELIC_NAMES = Kinds.RELIC_NAMES
local K = D.kind                -- location kinds (clear, nv_clear, tape, nsane, relic_base), from data.py
local NG = Kinds.gem_count      -- 6 gems; gem kinds are 1..NG
local NV = D.nv_gem_offset      -- N. Verted gem kind = NV + gem kind
local function is_relic(kind) return kind >= K.relic_base and kind < K.relic_base + Kinds.RELIC_TIERS end

-- id -> { level = level table, key = save key, kind = number }: only the 20 check kinds a level can have (not all
-- 100 numbers per level: 4,300 entries for about 860 real ones)
local by_id = {}
for _, lv in ipairs(D.levels) do
  for _, ck in ipairs(Kinds.check_kinds) do
    by_id[D.location_base + lv.index * 100 + ck[2]] = { level = lv, key = D.game_keys[lv.name], kind = ck[2] }
  end
end
Sync.by_id = by_id -- (for the tests)

-- A level's save row, read once per pass (shared by the re-sync and enforce).
-- nil = could not be read (the save manager answered with an error or nothing).
local function level_data(sm, cache, key)
  if cache[key] == nil then
    local ok, r = pcall(function() return sm:GetLevelCompletionData(key) end)
    cache[key] = (ok and r) or false
  end
  return cache[key] or nil
end

-- Describe a location and read its current state from a FLevelCompletionData.
-- Returns label, have (bool), or nil for kinds the sync does not handle.
local function read(r, kind)
  if kind == K.clear then return "clear", r.bCompleted == true end
  if kind == K.nv_clear then return "N. Verted clear", r.bBizarroCompleted == true end
  if kind >= 1 and kind <= NG then return "gem " .. GEM_FIELDS[kind], r[GEM_FIELDS[kind]] == true end
  if kind > NV and kind <= NV + NG then return "N. Verted gem " .. BZ_GEM_FIELDS[kind - NV], r[BZ_GEM_FIELDS[kind - NV]] == true end
  if kind == K.tape then return "flashback tape", r.bHasVHSFlashbackCollectible == true end
  if kind == K.nsane then return "N. Sane Relic", r.bHasNSaneSkull == true end
  if is_relic(kind) then
    local t = kind - K.relic_base + 1
    -- TimeTrialRelic = best tier earned, the game's ELavaMedalType: -1 none, 0 Sapphire, 1 Gold, 2 Platinum,
    -- 3 Developer. Progressive: a Gold relic also shows the Sapphire one.
    return RELIC_NAMES[t] .. " relic", (tonumber(r.TimeTrialRelic) or -1) >= t - 1
  end
  return nil
end

-- Write one location's state into the save. Returns true if written.
local function write(sm, e, value)
  local k = e.kind
  if k == K.clear then sm:SetLevelComplete(e.key, value); return true end
  if k == K.nv_clear then sm:SetBizarroLevelComplete(e.key, value); return true end
  if k >= 1 and k <= NG then sm:SetHasGem(e.key, false, k - 1, value); return true end      -- ELavaGemType 0..5
  if k > NV and k <= NV + NG then sm:SetHasGem(e.key, true, k - NV - 1, value); return true end    -- N. Verted gems
  if k == K.tape then sm:SetHasVHSFlashbackCollectible(e.key, value); return true end
  if k == K.nsane then sm:SetHasNSaneSkull(e.key, value); return true end
  return false -- relic tiers (40-43): written per level by write_relic
end

-- Time-trial relics, per level: the save number that matches what Archipelago says (the highest RECEIVED tier,
-- -1 = none). Only levels with relic locations in this seed. Returns { [save key] = { level = ..., value = n } }.
local function relic_targets(want)
  local out = {}
  for id, should in pairs(want) do
    local e = by_id[id]
    if e and e.key and is_relic(e.kind) then
      local t = out[e.key] or { level = e.level, value = -1 }
      if should and e.kind - K.relic_base > t.value then t.value = e.kind - K.relic_base end
      out[e.key] = t
    end
  end
  return out
end
local function relic_label(n) return n >= 0 and (RELIC_NAMES[n + 1] .. " relic") or "no relic" end
local function write_relic(sm, key, value) sm:SetTimeTrialRelic(key, value); return true end

-- Gems, relics, N. Sane Relics and tapes are ITEMS: the save shows one only once its item was received.
-- Level clears are not items: the save shows a clear once its location is checked.
local function item_backed(kind) return kind ~= K.clear and kind ~= K.nv_clear end

local function map_loaded()
  -- the mod already knows (the game tells it when the map is created): no search
  if Diag.on_map then return Diag.on_map() == true end
  local gf = FindFirstOf("LavaOverlandMapGameFlow")
  local ok = false
  pcall(function() ok = gf ~= nil and gf:IsValid() end)
  return ok
end

-- A tape hidden for the run about to start (level_results.lua, prepare_level_tape) is not put back yet.
local function held_back(e) return e.kind == K.tape and e.key ~= nil and e.key == Diag.tape_hidden_for end

-- What the save SHOULD show, per location id of this seed.
function Sync.wanted(AP)
  local want = {}
  local collect = (AP.received and AP.received.collect) or {}
  local function decide(id)
    local e = by_id[id]
    if not e then return end
    if item_backed(e.kind) then
      want[id] = collect[id] == true
    else
      -- done on the server, written to the outbox, or held to be written after the re-sync (made before it finished)
      want[id] = AP.server.checked[id] == true or (AP.sent or {})[id] == true or (AP.held or {})[id] == true
      -- The FINAL BOSS only when this game sent its clear itself: a "beaten" in the save sends the goal (hooks.lua), and
      -- the server's word alone can come from /send_location or from another player's !collect.
      if e.kind == K.clear and e.level.name == D.final_level then
        want[id] = (AP.sent or {})[id] == true or (AP.held or {})[id] == true
      end
    end
  end
  for id in pairs(AP.server.checked) do decide(id) end
  for id in pairs(AP.server.missing) do decide(id) end
  return want
end

-- What enforce depends on, as one text: it only has to run again when this changes (or after a level).
function Sync.state_sig(AP)
  local items, clears = 0, 0
  for _ in pairs((AP.received and AP.received.collect) or {}) do items = items + 1 end
  for id in pairs((AP.server and AP.server.checked) or {}) do
    if by_id[id] and not item_backed(by_id[id].kind) then clears = clears + 1 end
  end
  return items .. "/" .. clears
end

-- AFTER the re-sync: the save's gems / tapes / N. Sane Relics always show exactly the RECEIVED items. Run when
-- items arrive and after every level (the game writes what you collected; that is taken out again unless its
-- item was received). Checks never come from here: they come from the level's own results (core.lua).
-- Level clears the server has (e.g. sent by hand with /send_location) are put in too: the game opens a level's time
-- trials and N. Verted version only once the save says it was beaten. A clear is never taken out here: one just made
-- in the game may not be sent yet.
-- Returns nil = not possible now (the re-sync comes first, or no save), else a list of what could not be read or written
-- (empty = the save is right).
function Sync.enforce(AP)
  if not AP.server or (AP.sync_pending and AP.sync_pending()) then return nil end
  local sm = Diag.save_manager()
  if not (sm and sm:IsValid()) then return nil end
  local want = Sync.wanted(AP)
  local cache, removed, added, clears = {}, {}, {}, {}
  local failed, unread = {}, {}
  local function not_read(level)
    if not unread[level.name] then unread[level.name] = true; failed[#failed + 1] = level.name .. " (not read)" end
  end
  local function put(level, label, f, ...)
    local ok, err = pcall(f, sm, ...)
    if not ok then failed[#failed + 1] = level.name .. " (" .. label .. ": " .. tostring(err) .. ")" end
    return ok
  end
  for id, should in pairs(want) do
    local e = by_id[id]
    if e and e.key and item_backed(e.kind) and e.kind < K.relic_base then -- relic tiers: not written yet
      local r = level_data(sm, cache, e.key)
      if r then
        local label, have = read(r, e.kind)
        if label and have ~= should and not (should and held_back(e)) and put(e.level, label, write, e, should) then
          local t = should and added or removed
          t[#t + 1] = e.level.name .. " (" .. label .. ")"
        end
      else not_read(e.level) end
    elseif e and e.key and should and not item_backed(e.kind) then
      local r = level_data(sm, cache, e.key)
      if r then
        local label, have = read(r, e.kind)
        if label and not have and put(e.level, label, write, e, true) then
          clears[#clears + 1] = e.level.name .. " (" .. label .. ")"
        end
      else not_read(e.level) end
    end
  end
  for key, t in pairs(relic_targets(want)) do
    local r = level_data(sm, cache, key)
    local have = r and tonumber(r.TimeTrialRelic) or nil
    if not have then not_read(t.level) end
    if have and have ~= t.value and put(t.level, "time trial", write_relic, key, t.value) then
      local list = t.value > have and added or removed
      list[#list + 1] = t.level.name .. " (time trial: " .. relic_label(have) .. " -> " .. relic_label(t.value) .. ")"
    end
  end
  if #removed > 0 then AP.log("[sync] collected in a level, removed until its item arrives: " .. table.concat(removed, ", ")) end
  if #added > 0 then AP.log("[sync] received items put into the save: " .. table.concat(added, ", ")) end
  if #clears > 0 then
    table.sort(clears)
    AP.log("[sync] beaten on the server, put into the save: " .. table.concat(clears, ", "))
  end
  table.sort(failed)
  return failed
end

-- Called every 2 s on the game thread (core.lua's watcher).
function Sync.tick(AP)
  if not AP.sync_pending or not AP.sync_pending() then return end
  if not (AP.slot and AP.server) then return end -- pending because the settings / inbox are not read yet: wait
  local session = AP.server.session
  if Sync.dry_done == session then return end -- dry run already logged for this session
  if not map_loaded() then return end
  local sm = Diag.save_manager()
  if not (sm and sm:IsValid()) then return end

  -- a clear made during the level just left (e.g. a boss, which has no finish-line signal) is noticed first, so it
  -- is held as played instead of being taken out of the save as unknown progress
  if AP.before_resync then U.guard(AP.before_resync) end
  local want, n_seed = Sync.wanted(AP), 0
  for id in pairs(AP.server.missing) do n_seed = n_seed + 1 end
  for id in pairs(AP.server.checked) do n_seed = n_seed + 1 end

  local cache = {}
  local to_set, to_clear, skipped = 0, 0, 0
  local lines, changes = {}, {}
  local unread = {} -- levels whose save row could not be read (level name -> true)
  local function consider(id)
    local e = by_id[id]
    if not (e and e.key) then skipped = skipped + 1; return end
    -- the two intro levels always stay "completed" in the save (the game needs that); never change that flag
    if e.kind == K.clear and AP.intro_levels and AP.intro_levels[e.level.name] then skipped = skipped + 1; return end
    local r = level_data(sm, cache, e.key)
    if not r then unread[e.level.name] = true; return end
    local label, have = read(r, e.kind)
    if not label then skipped = skipped + 1; return end
    local should = want[id] == true
    if is_relic(e.kind) then return end -- relic tiers: handled per level below
    if have ~= should and not (should and held_back(e)) then
      if should then to_set = to_set + 1 else to_clear = to_clear + 1 end
      changes[#changes + 1] = { e = e, value = should, label = label }
      lines[#lines + 1] = string.format("[sync]   %s %s (%s): save=%s, Archipelago=%s",
        should and "SET  " or "CLEAR", e.level.name, label, tostring(have), tostring(should))
    end
  end
  for id in pairs(AP.server.checked) do consider(id) end
  for id in pairs(AP.server.missing) do consider(id) end
  -- time-trial relics: one save number per level
  for key, t in pairs(relic_targets(want)) do
    local r = level_data(sm, cache, key)
    local have = r and tonumber(r.TimeTrialRelic) or nil
    if not have then unread[t.level.name] = true end
    if have and have ~= t.value then
      if t.value > have then to_set = to_set + 1 else to_clear = to_clear + 1 end
      changes[#changes + 1] = { relic_key = key, value = t.value, e = { level = t.level }, label = "time trial relic" }
      lines[#lines + 1] = string.format("[sync]   %s %s (time trial): save=%s, Archipelago=%s",
        t.value > have and "SET  " or "CLEAR", t.level.name, relic_label(have), relic_label(t.value))
    end
  end

  table.sort(lines)
  AP.log(string.format("[sync] %s for session %s: %d locations in this seed, %d to set, %d to clear, %d skipped",
    Sync.write and "RE-SYNC" or "DRY RUN", tostring(session), n_seed, to_set, to_clear, skipped))
  for _, l in ipairs(lines) do AP.log(l) end
  if Sync.write then
    local ok_n, fail_n, notyet = 0, 0, 0
    for _, c in ipairs(changes) do
      local ok, res
      if c.relic_key then ok, res = pcall(write_relic, sm, c.relic_key, c.value)
      else ok, res = pcall(write, sm, c.e, c.value) end
      if ok and res then ok_n = ok_n + 1
      elseif ok then notyet = notyet + 1
      else fail_n = fail_n + 1; AP.log("[sync]   FAILED " .. c.e.level.name .. " (" .. c.label .. "): " .. tostring(res)) end
    end
    AP.log(string.format("[sync] wrote %d changes into the save (%d failed, %d not written)", ok_n, fail_n, notyet))
    -- A level that could not be read, or a change that failed, may leave progress in the save that is not
    -- this seed's (and the scan below would then send it as a check). So: keep sending paused and try the whole
    -- compare again on the next tick (2 s), up to Sync.max_tries times. After that carry on anyway, so a level the
    -- game never answers for cannot stop every check for good. (The known cost, accepted: old progress left in such a
    -- level could later be sent as a check. It needs a level that fails five times in a row, never seen in testing;
    -- blocking only those levels is on the roadmap. tests/lua/test_main.lua keeps the carry-on behaviour.)
    local names = {}
    for n in pairs(unread) do names[#names + 1] = n end
    table.sort(names)
    if #names > 0 or fail_n > 0 then
      if Sync.tries_session ~= session then Sync.tries_session, Sync.tries = session, 0 end
      Sync.tries = Sync.tries + 1
      local what = string.format("%d level(s) not read%s, %d change(s) failed", #names,
        #names > 0 and (" (" .. table.concat(names, ", ") .. ")") or "", fail_n)
      if Sync.tries < Sync.max_tries then
        AP.log(string.format("[sync] %s: trying again in 2 s (try %d of %d)", what, Sync.tries, Sync.max_tries))
        return
      end
      AP.log(string.format("[sync] %s after %d tries: carrying on so checks are not stopped", what, Sync.tries))
    end
    -- Read the save again with sending still paused, then switch sending back on. From now on only NEW
    -- progress differs from Archipelago, so only new progress is sent.
    if AP.scan then U.guard(AP.scan) end
    AP.synced_session = session
    AP.log("[sync] save is in sync with Archipelago; sending checks again")
    if AP.flush_held then U.guard(AP.flush_held) end -- checks made while the re-sync was waiting
  else
    AP.log("[sync] dry run only: the save was NOT changed; check sending stays paused for this session")
  end
  Sync.dry_done = session
end

return Sync
