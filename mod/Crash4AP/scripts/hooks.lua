-- hooks.lua: everything that depends on Crash 4's own classes and functions.
--
-- Found in the UE4SS header dump (Lava.hpp). The game keeps all progress in
-- ULavaSaveManager and calls its Set* functions when something is earned, so we
-- hook those instead of hunting through gameplay code:
--
--   SetLevelComplete(levelName, bIsComplete)             -> "<level> - Clear"
--   SetBizarroLevelComplete(levelName, bIsComplete)      -> "<level> (N. Verted) - Clear"
--   SetHasGem(levelName, bBizarro, GemType, bCollected)  -> gem objectives
--   SetHasVHSFlashbackCollectible(levelName, bCollected) -> Flashback Tape
--   ALavaGameMode:GameEvent_PlayerDied                   -> death (DeathLink)
--
-- STATUS: written from the headers, NOT yet run in game. The one thing still
-- unknown is what the `levelName` strings look like (see "learn mode" below).

local D = require("generated_data")
local Hooks = {}

local SAVE = "/Script/Lava.LavaSaveManager:"

-- ELavaGemType values (Lava_enums.hpp) -> our objective names (data.py)
local GEM_OBJECTIVE = {
  [0] = "40% Fruit",        -- WumpaLowPct
  [1] = "60% Fruit",        -- WumpaMediumPct
  [2] = "80% Fruit",        -- WumpaHighPct
  [3] = "All Crates",       -- AllCrates
  [4] = "Deaths 3 or Fewer",-- LowDeaths
  [5] = "Hidden Gem",       -- HiddenGem
  -- 7 = ColorGem: not a check in v0.1
}

-- game's level key -> our level name. Fill in whatever learn mode shows that
-- the automatic matching below can't work out.
local KEY_OVERRIDES = {
  -- ["SomeGameKey"] = "Rude Awakening",
}

local function norm(s) return (tostring(s):lower():gsub("[^%w]", "")) end
local by_norm = {}
for _, lv in ipairs(D.levels) do by_norm[norm(lv.name)] = lv.name end

-- LEARN MODE: every distinct key the game passes in is appended to
-- observed_keys.txt next to the bridge, so we can see the real strings.
local seen = {}
local function observe(AP, fn, key)
  local id = fn .. "|" .. key
  if seen[id] then return end
  seen[id] = true
  AP.log("saw " .. fn .. " key=" .. key)
  local f = io.open(AP.root .. "observed_keys.txt", "a")
  if f then f:write(id .. "\n"); f:close() end
end

local function resolve(key)
  return KEY_OVERRIDES[key] or by_norm[norm(key)]
end

-- UE4SS hook params arrive wrapped; :get() unwraps them.
local function unwrap(p)
  local ok, v = pcall(function() return p:get() end)
  if not ok then return nil end
  if type(v) == "userdata" and v.ToString then
    local ok2, s = pcall(function() return v:ToString() end)
    if ok2 then return s end
  end
  return v
end

-- Native hooks on game functions that Blueprint menus also call (skins, flashback tapes) crash the game
-- ("no function map entry"). Our progress tracking uses the polling scan instead, so these stay OFF.
local USE_NATIVE_HOOKS = true
local function hook(path, fn)
  if not USE_NATIVE_HOOKS then return end
  local ok, err = pcall(RegisterHook, path, fn)
  if not ok then print("[Crash4AP] could not hook " .. path .. ": " .. tostring(err) .. "\n") end
end

-- Hook block-list (for bisecting crashes): any hook whose path contains one of these strings is skipped.
-- Empty = everything on. Lesson learnt: never declare more hook parameters than the game function really has.
local REAL_REGISTER_HOOK = RegisterHook
-- HOOK FILTER (for crash hunting).
--   ONLY = list  -> register just the hooks whose path contains one of these strings (isolation test)
--   ONLY = nil   -> register everything except the paths listed in NEVER
-- NEVER holds hooks proven to crash the game:
--   * LavaSaveManager:SetRewardUnLocked  (crashes the skins menu: a Blueprint menu calls it)
local ONLY = nil
local NEVER = { "LavaSaveManager:SetRewardUnLocked" }
RegisterHook = function(path, ...)
  local p = tostring(path)
  if ONLY then
    local allowed = false
    for _, o in ipairs(ONLY) do
      if p:find(o, 1, true) then allowed = true end
    end
    if not allowed then return 0, 0 end
  else
    for _, n in ipairs(NEVER) do
      if p:find(n, 1, true) then return 0, 0 end
    end
  end
  return REAL_REGISTER_HOOK(path, ...)
end

function Hooks.register(AP)
  local okd, diag = pcall(require, "diagnostics")
  if okd then Hooks.diag = diag; diag.install(AP) else print("[Crash4AP] diagnostics not loaded: " .. tostring(diag) .. "\n") end

  hook(SAVE .. "SetLevelComplete", function(self, levelName, done)
    local key, complete = unwrap(levelName), unwrap(done)
    if not key then return end
    observe(AP, "SetLevelComplete", key)
    local lv = resolve(key)
    if lv and complete then
      AP.check_clear(lv, false, true)
      if lv == "The Past Unmasked" then AP.goal() end
    end
  end)

  hook(SAVE .. "SetBizarroLevelComplete", function(self, levelName, done)
    local key, complete = unwrap(levelName), unwrap(done)
    if not key then return end
    observe(AP, "SetBizarroLevelComplete", key)
    local lv = resolve(key)
    if lv and complete then AP.check_clear(lv, true, true) end
  end)

  hook(SAVE .. "SetHasGem", function(self, levelName, bizarro, gemType, collected)
    local key, nv, gem, got = unwrap(levelName), unwrap(bizarro), unwrap(gemType), unwrap(collected)
    if not key then return end
    observe(AP, "SetHasGem", key)
    local lv, objective = resolve(key), GEM_OBJECTIVE[gem]
    if lv and objective and got then AP.check_gem(lv, objective, nv and true or false, true) end
  end)

  hook(SAVE .. "SetHasVHSFlashbackCollectible", function(self, levelName, collected)
    local key, got = unwrap(levelName), unwrap(collected)
    if not key then return end
    observe(AP, "SetHasVHSFlashbackCollectible", key)
    local lv = resolve(key)
    if lv and got then AP.check_tape(lv, true) end
  end)

  -- The game may write a whole level result in one call instead of using the
  -- individual setters above. FLevelCompletionData (Lava.hpp) has a bool per gem.
  local COMPLETION_FLAGS = {
    { "bHasWumpaLowPctGem", "40% Fruit", false },    { "bHasBZWumpaLowPctGem", "40% Fruit", true },
    { "bHasWumpaMediumPctGem", "60% Fruit", false }, { "bHasBZWumpaMediumPctGem", "60% Fruit", true },
    { "bHasWumpaHighPctGem", "80% Fruit", false },   { "bHasBZWumpaHighPctGem", "80% Fruit", true },
    { "bHasCratesGem", "All Crates", false },        { "bHasBZCratesGem", "All Crates", true },
    { "bHasLowDeathsGem", "Deaths 3 or Fewer", false }, { "bHasBZLowDeathsGem", "Deaths 3 or Fewer", true },
    { "bHasHiddenGem", "Hidden Gem", false },        { "bHasBZHiddenGem", "Hidden Gem", true },
  }
  hook(SAVE .. "SetLevelCompletionData", function(self, levelName, data)
    local key, d = unwrap(levelName), nil
    pcall(function() d = data:get() end)
    if not key or not d then return end
    observe(AP, "SetLevelCompletionData", key)
    local lv = resolve(key)
    if not lv then return end
    local function flag(name)
      local ok, v = pcall(function() return d[name] end)
      return ok and v == true
    end
    if flag("bCompleted") then
      AP.check_clear(lv, false, true)
      if lv == "The Past Unmasked" then AP.goal() end
    end
    if flag("bBizarroCompleted") then AP.check_clear(lv, true, true) end
    for _, f in ipairs(COMPLETION_FLAGS) do
      if flag(f[1]) then AP.check_gem(lv, f[2], f[3], true) end
    end
    if flag("bHasVHSFlashbackCollectible") then AP.check_tape(lv, true) end
  end)

  -- PROBE: log every other save-manager setter so we can see which ones the
  -- game really calls. Remove once the real ones are confirmed.
  for _, fn in ipairs({
    "SetNumCratesCollected", "SetLevelUnocked", "SetDeathCountInLevel", "SetHasNSaneSkull",
    "SetHasFlashbackNotebook", "SetTimeTrialRelic", "SetNsaneRelic", "SetFlashbackRelic",
    "SetBestTimeTrialTime", "SetRewardUnLocked", "SetHasSeenCinematic",
  }) do
    -- NO extra parameters: declaring more than the game function really has corrupts memory and
    -- crashed the skins / flashback menus. We only log that the setter ran.
    hook(SAVE .. fn, function(self)
      AP.log("probe: " .. fn)
    end)
  end
  hook("/Script/Lava.LavaLevelTableFunctions:UpdateSlotTotals", function() AP.log("probe: UpdateSlotTotals") end)
  hook("/Script/Lava.LavaFlashbackCollectible:OnCollectionSuccess", function() AP.log("[results] tape picked up (OnCollectionSuccess hook)") end)

  -- ---------------------------------------------------------------- POLLING
  -- The setters above never fired, so the game saves through direct C++ calls
  -- that UE4SS can't see. Instead we look at the level-end actor (a Blueprint,
  -- ALD_LevelEnd_C, which holds the level key in CurrentLevel) and then ask the
  -- save manager what has been earned, using its Get* functions.
  local logged = {}
  local function once(msg)
    if not logged[msg] then logged[msg] = true; AP.log(msg) end
  end

  -- Detection: the save stores one FLevelCompletionData per level key
  -- ("1-1", "2-3B", "4-BOSS" ... see GAME_KEYS in data.py). We read all of them
  -- with ULavaSaveManager:GetLevelCompletionData(key). That is 43 cheap calls and
  -- the AP.check_* functions ignore anything already sent, so scanning often is safe.
  local FLAGS = {
    { "bHasWumpaLowPctGem",    "40% Fruit",         false },
    { "bHasWumpaMediumPctGem", "60% Fruit",         false },
    { "bHasWumpaHighPctGem",   "80% Fruit",         false },
    { "bHasCratesGem",         "All Crates",        false },
    { "bHasLowDeathsGem",      "Deaths 3 or Fewer", false },
    { "bHasHiddenGem",         "Hidden Gem",        false },
    { "bHasBZWumpaLowPctGem",    "40% Fruit",         true },
    { "bHasBZWumpaMediumPctGem", "60% Fruit",         true },
    { "bHasBZWumpaHighPctGem",   "80% Fruit",         true },
    { "bHasBZCratesGem",         "All Crates",        true },
    { "bHasBZLowDeathsGem",      "Deaths 3 or Fewer", true },
    { "bHasBZHiddenGem",         "Hidden Gem",        true },
  }
  local sm_cache, last_summary = nil, ""

  local function scan()
    if not (sm_cache and sm_cache:IsValid()) then
      sm_cache = FindFirstOf("LavaSaveManager")
      if not (sm_cache and sm_cache:IsValid()) then once("no LavaSaveManager found yet"); return end
      once("LavaSaveManager found")
    end
    local clears, gems, tapes, relics = 0, 0, 0, 0
    local tiers = { 0, 0, 0, 0 } -- time-trial relics per tier: Sapphire, Gold, Platinum, Developer
    for _, lv in ipairs(D.levels) do
      local key = D.game_keys[lv.name]
      local ok, r = pcall(function() return sm_cache:GetLevelCompletionData(key) end)
      local alt = D.game_keys_alt and D.game_keys_alt[lv.name]
      if alt and ok and r and not (r.bUnlocked or r.bCompleted) then
        local ok2, r2 = pcall(function() return sm_cache:GetLevelCompletionData(alt) end)
        if ok2 and r2 and (r2.bUnlocked or r2.bCompleted) then r = r2 end
      end
      if ok and r then
        pcall(function()
          -- Log every change per save key (used to see which key the game marks after a shuffled level).
          local sig = tostring(r.bCompleted) .. "/" .. tostring(r.bBizarroCompleted) .. "/" ..
            tostring(r.bHasHiddenGem) .. "/" .. tostring(r.bHasCratesGem) .. "/" .. tostring(r.bHasLowDeathsGem) ..
            "/tt=" .. tostring(r.TimeTrialRelic) .. "/crates=" .. tostring(r.NumCratesCollected) .. "/deaths=" .. tostring(r.DeathCount)
          AP.sigs = AP.sigs or {}
          if AP.sigs[key] ~= sig then
            if AP.sigs[key] ~= nil then AP.log("[scan] CHANGE " .. key .. ": " .. AP.sigs[key] .. " -> " .. sig) end
            AP.sigs[key] = sig
          end
          if r.bCompleted then
            clears = clears + 1
            -- intro levels: the flag is set by the mod (see AP.intro_levels in main.lua), not by playing
            if not (AP.slot and AP.intro_levels and AP.intro_levels[lv.name]) then AP.check_clear(lv.name, false, true) end
            if lv.name == "The Past Unmasked" then AP.goal() end
          end
          if r.bBizarroCompleted then clears = clears + 1; AP.check_clear(lv.name, true, true) end
          -- With a seed, gems / tapes in the save show RECEIVED items, so they never send checks: those come
          -- from the level's own results (Diag.level_results, Option A). Without a seed (testing) they still do.
          local collect_ok = not AP.slot
          if r.bHasVHSFlashbackCollectible then tapes = tapes + 1; if collect_ok then AP.check_tape(lv.name, true) end end
          -- TimeTrialRelic = best tier earned, the game's ELavaMedalType: -1 none, 0 Sapphire, 1 Gold, 2 Platinum,
          -- 3 Developer (confirmed 2026-11-27: a Gold save showed 1). Relics are progressive: Gold also counts Sapphire.
          local tt = tonumber(r.TimeTrialRelic) or -1
          if tt >= 0 then relics = relics + 1 end
          for t = 1, 4 do if tt >= t - 1 then tiers[t] = tiers[t] + 1 end end
          if (tonumber(r.FlashbackRelic) or -1) >= 0 then relics = relics + 1 end -- same numbering (-1 = none)
          for _, f in ipairs(FLAGS) do
            if r[f[1]] then gems = gems + 1; if collect_ok then AP.check_gem(lv.name, f[2], f[3], true) end end
          end
        end)
      elseif not ok then
        once("GetLevelCompletionData failed for " .. key .. ": " .. tostring(r))
      end
    end
    AP.counts = { clears = clears, gems = gems, tapes = tapes, relics = relics,
                  relics_sapphire = tiers[1], relics_gold = tiers[2], relics_platinum = tiers[3], relics_developer = tiers[4] }
    local summary = clears .. " clears, " .. gems .. " gems, " .. tapes .. " tapes, " .. relics .. " relics"
    if summary ~= last_summary then
      last_summary = summary
      AP.log("save scan: " .. summary)
    end
  end
  AP.scan = scan

  -- Called by diagnostics.lua when a level finishes. The save may be written a
  -- moment later, so scan a few times.
  function AP.on_level_end()
    for _, delay in ipairs({ 500, 3000, 8000 }) do
      ExecuteWithDelay(delay, function() ExecuteInGameThread(function() pcall(scan) end) end)
    end
  end

  -- F8 = scan right now (handy for testing).
  pcall(RegisterKeyBind, Key.F8, function() ExecuteInGameThread(function() pcall(scan) end) end)

  hook("/Script/Lava.LavaGameMode:GameEvent_PlayerDied", function(self)
    -- (never fires in this game: deaths are detected by the death rule's OnPlayerDied, see diagnostics.lua)
    AP.log("player died (GameEvent hook fired)")
  end)
end

-- Effects for received filler / traps. Runs on the game thread.
-- Effects for received filler / traps, and DeathLink deaths. Run on the game thread. The work is done in
-- diagnostics.lua (Diag.apply_effect / Diag.deathlink_kill), which knows whether you are in a level.
function Hooks.apply_effect(item, AP)
  local Diag = Hooks.diag
  if Diag and Diag.apply_effect then Diag.apply_effect(AP, item.name)
  else AP.log("[effect] " .. tostring(item.name) .. ": diagnostics not loaded") end
end

function Hooks.kill_player(AP)
  local Diag = Hooks.diag
  if Diag and Diag.deathlink_kill then Diag.deathlink_kill(AP)
  else AP.suppress_death_report = false; AP.log("[deathlink] diagnostics not loaded") end
end

return Hooks
