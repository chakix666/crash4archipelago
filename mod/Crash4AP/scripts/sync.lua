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
--      Time-trial relic TIERS are not written yet: how the save stores a tier is not confirmed (logged only).
local D = require("generated_data")

local Sync = {}
Sync.write = true -- false = dry run (only log what would change)

-- location kind -> how it is stored in the save (FLevelCompletionData field)
local GEM_FIELDS = { "bHasWumpaLowPctGem", "bHasWumpaMediumPctGem", "bHasWumpaHighPctGem",
                     "bHasCratesGem", "bHasLowDeathsGem", "bHasHiddenGem" }
local BZ_GEM_FIELDS = { "bHasBZWumpaLowPctGem", "bHasBZWumpaMediumPctGem", "bHasBZWumpaHighPctGem",
                        "bHasBZCratesGem", "bHasBZLowDeathsGem", "bHasBZHiddenGem" }
local RELIC_NAMES = { "Sapphire", "Gold", "Platinum", "Developer" }

-- id -> { level = level table, key = save key, kind = number }
local by_id = {}
for _, lv in ipairs(D.levels) do
  for kind = 0, 99 do
    by_id[D.location_base + lv.index * 100 + kind] = { level = lv, key = D.game_keys[lv.name], kind = kind }
  end
end

-- Describe a location and read its current state from a FLevelCompletionData.
-- Returns label, have (bool), or nil for kinds the sync does not handle.
local function read(r, kind)
  if kind == 0 then return "clear", r.bCompleted == true end
  if kind == 11 then return "N. Verted clear", r.bBizarroCompleted == true end
  if kind >= 1 and kind <= 6 then return "gem " .. GEM_FIELDS[kind], r[GEM_FIELDS[kind]] == true end
  if kind >= 12 and kind <= 17 then return "N. Verted gem " .. BZ_GEM_FIELDS[kind - 11], r[BZ_GEM_FIELDS[kind - 11]] == true end
  if kind == 30 then return "flashback tape", r.bHasVHSFlashbackCollectible == true end
  if kind == 31 then return "N. Sane relic", r.bHasNSaneSkull == true end
  if kind >= 40 and kind <= 43 then
    local t = kind - 39
    -- ASSUMPTION (unverified): TimeTrialRelic holds the best tier earned, 1 = Sapphire .. 4 = Developer.
    return RELIC_NAMES[t] .. " relic", (tonumber(r.TimeTrialRelic) or 0) >= t
  end
  return nil
end

-- Write one location's state into the save. Returns true if written.
local function write(sm, e, value)
  local k = e.kind
  if k == 0 then sm:SetLevelComplete(e.key, value); return true end
  if k == 11 then sm:SetBizarroLevelComplete(e.key, value); return true end
  if k >= 1 and k <= 6 then sm:SetHasGem(e.key, false, k - 1, value); return true end      -- ELavaGemType 0..5
  if k >= 12 and k <= 17 then sm:SetHasGem(e.key, true, k - 12, value); return true end    -- N. Verted gems
  if k == 30 then sm:SetHasVHSFlashbackCollectible(e.key, value); return true end
  if k == 31 then sm:SetHasNSaneSkull(e.key, value); return true end
  return false -- relic tiers (40-43): not written yet
end

-- Gems, relics, N. Sane relics and tapes are ITEMS: the save shows one only once its item was received.
-- Level clears are not items: the save shows a clear once its location is checked.
local function item_backed(kind) return kind ~= 0 and kind ~= 11 end

local function map_loaded()
  local gf = FindFirstOf("LavaOverlandMapGameFlow")
  local ok = false
  pcall(function() ok = gf ~= nil and gf:IsValid() end)
  return ok
end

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
      want[id] = AP.server.checked[id] == true or (AP.sent or {})[id] == true
    end
  end
  for id in pairs(AP.server.checked) do decide(id) end
  for id in pairs(AP.server.missing) do decide(id) end
  return want
end

-- AFTER the re-sync, every save scan: a gem / relic / tape that is in the save but whose ITEM was not
-- received was just collected by the player. Its check has been sent by the scan; now take it out of the
-- save again. And an item received since the last scan is put into the save.
function Sync.enforce(AP)
  if not AP.server or (AP.sync_pending and AP.sync_pending()) then return end
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then return end
  local want = Sync.wanted(AP)
  local cache, removed, added = {}, {}, {}
  for id, should in pairs(want) do
    local e = by_id[id]
    if e and e.key and item_backed(e.kind) and e.kind < 40 then -- relic tiers: not written yet
      if cache[e.key] == nil then
        local ok, r = pcall(function() return sm:GetLevelCompletionData(e.key) end)
        cache[e.key] = ok and r or false
      end
      local r = cache[e.key]
      if r then
        local label, have = read(r, e.kind)
        if label and have ~= should and pcall(write, sm, e, should) then
          local t = should and added or removed
          t[#t + 1] = e.level.name .. " (" .. label .. ")"
        end
      end
    end
  end
  if #removed > 0 then AP.log("[sync] collected (check sent), removed until its item arrives: " .. table.concat(removed, ", ")) end
  if #added > 0 then AP.log("[sync] received items put into the save: " .. table.concat(added, ", ")) end
end

-- ENTERING a level (Enter on a map node): clear that level's gem / tape / N. Sane flags in the save, so that
-- whatever is in the save when you come back was collected by YOU in this run (check sent). Sync.enforce then
-- puts back the ones whose items you have received. (Relic tiers are not handled yet.)
function Sync.prepare_level(AP, key)
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then return end
  local n = 0
  for _, k in ipairs({ 1, 2, 3, 4, 5, 6, 12, 13, 14, 15, 16, 17, 30, 31 }) do
    for id, e in pairs(by_id) do
      if e.key == key and e.kind == k then
        if pcall(write, sm, e, false) then n = n + 1 end
        break
      end
    end
  end
  AP.played_key = key
  AP.log("[sync] entering " .. key .. ": its collectible flags cleared (" .. n .. ") so new pickups can be seen")
end

-- Called every 2 s on the game thread (diagnostics watcher).
function Sync.tick(AP)
  if not AP.sync_pending or not AP.sync_pending() then return end
  local session = AP.server.session
  if Sync.dry_done == session then return end -- dry run already logged for this session
  if not map_loaded() then return end
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then return end

  local want, n_seed = Sync.wanted(AP), 0
  for id in pairs(AP.server.missing) do n_seed = n_seed + 1 end
  for id in pairs(AP.server.checked) do n_seed = n_seed + 1 end

  local cache = {}
  local to_set, to_clear, skipped = 0, 0, 0
  local lines, changes = {}, {}
  local function consider(id)
    local e = by_id[id]
    if not (e and e.key) then skipped = skipped + 1; return end
    -- the two intro levels always stay "completed" in the save (the game needs that); never change that flag
    if e.kind == 0 and AP.intro_levels and AP.intro_levels[e.level.name] then skipped = skipped + 1; return end
    if not cache[e.key] then
      local ok, r = pcall(function() return sm:GetLevelCompletionData(e.key) end)
      cache[e.key] = ok and r or false
    end
    local r = cache[e.key]
    if not r then skipped = skipped + 1; return end
    local label, have = read(r, e.kind)
    if not label then skipped = skipped + 1; return end
    local should = want[id] == true
    if e.kind >= 40 and e.kind <= 43 then skipped = skipped + 1; return end -- relic tiers: not written yet
    if have ~= should then
      if should then to_set = to_set + 1 else to_clear = to_clear + 1 end
      changes[#changes + 1] = { e = e, value = should, label = label }
      lines[#lines + 1] = string.format("[sync]   %s %s (%s): save=%s, Archipelago=%s",
        should and "SET  " or "CLEAR", e.level.name, label, tostring(have), tostring(should))
    end
  end
  for id in pairs(AP.server.checked) do consider(id) end
  for id in pairs(AP.server.missing) do consider(id) end

  table.sort(lines)
  AP.log(string.format("[sync] %s for session %s: %d locations in this seed, %d to set, %d to clear, %d skipped",
    Sync.write and "RE-SYNC" or "DRY RUN", tostring(session), n_seed, to_set, to_clear, skipped))
  for _, l in ipairs(lines) do AP.log(l) end
  if Sync.write then
    local ok_n, fail_n, notyet = 0, 0, 0
    for _, c in ipairs(changes) do
      local ok, res = pcall(write, sm, c.e, c.value)
      if ok and res then ok_n = ok_n + 1
      elseif ok then notyet = notyet + 1
      else fail_n = fail_n + 1; AP.log("[sync]   FAILED " .. c.e.level.name .. " (" .. c.label .. "): " .. tostring(res)) end
    end
    AP.log(string.format("[sync] wrote %d changes into the save (%d failed, %d not written: relic tiers)", ok_n, fail_n, notyet))
    -- Read the save again with sending still paused, then switch sending back on. From now on only NEW
    -- progress differs from Archipelago, so only new progress is sent.
    if AP.scan then pcall(AP.scan) end
    AP.synced_session = session
    AP.log("[sync] save is in sync with Archipelago; sending checks again")
  else
    AP.log("[sync] dry run only: the save was NOT changed; check sending stays paused for this session")
  end
  Sync.dry_done = session
end

return Sync
