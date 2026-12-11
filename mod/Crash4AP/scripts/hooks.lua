-- hooks.lua: reads the game's save to find what has been earned, and hands the rest to diagnostics.lua.
--
-- How progress is detected (all confirmed in game):
--   * Level results (clears, gems, tapes, relics) come from the end-of-level screen and the level's own rules:
--     see level_results.lua. That is where checks are SENT from while playing with a seed.
--   * This file reads ULavaSaveManager:GetLevelCompletionData(key) for every level ("scan"). It counts what
--     the save holds (for the panel and requirements), sends clears from the save, and, only without a seed
--     (testing), also sends gems and tapes from it.
--   * Deaths: the death rule's OnPlayerDied (effects.lua). Item effects and DeathLink kills: effects.lua.
--
-- Removed (code review D2): hooks on the save manager's Set* functions (SetLevelComplete,
-- SetHasGem, SetLevelCompletionData, ...), "learn mode" (observed_keys.txt), the setter probes and the
-- GameEvent_PlayerDied hook. None of them ever fired: the game writes its save through C++ calls that
-- UE4SS cannot see. See docs/FINDING_HOOKS.md for what does work.

local D = require("generated_data")
local Diag = require("diag") -- (Diag.test_key: test keys pause while typing)
local Kinds = require("kinds")
local Hooks = {}

-- Hooks proven to crash the game are never registered, whoever asks for them:
--   * LavaSaveManager:SetRewardUnLocked  (crashes the skins menu: a Blueprint menu calls it)
-- Lesson learnt: never declare more hook parameters than the game function really has.
local REAL_REGISTER_HOOK = RegisterHook
local NEVER = { "LavaSaveManager:SetRewardUnLocked" }
RegisterHook = function(path, ...)
  local p = tostring(path)
  for _, n in ipairs(NEVER) do
    if p:find(n, 1, true) then return 0, 0 end
  end
  return REAL_REGISTER_HOOK(path, ...)
end

function Hooks.register(AP)
  -- developer mode first: it decides whether the test keys below and in diagnostics.lua are registered at all
  Diag.dev_mode_load(AP.root)
  AP.log("[dev] developer mode " .. (Diag.dev_mode
    and ("ON (" .. Diag.DEV_MODE_FILE .. " found): test keys F3-F9 and F11, debug panel, test locks")
    or "off: test keys F3-F9 and F11 are not bound (F1 connect and F2 chat always work)"))
  local okd, diag = pcall(require, "diagnostics")
  if okd then Hooks.diag = diag; diag.install(AP) else print("[Crash4AP] diagnostics not loaded: " .. tostring(diag) .. "\n") end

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
  local FLAGS = Kinds.save_gem_flags -- { save field, objective name, is N. Verted }, from kinds.lua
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
        if ok2 and r2 and (r2.bUnlocked or r2.bCompleted) then
          r = r2
          -- CHECK ONLY (code review CR4-004): is the spare key ever the one the game fills in? Logged once.
          AP.alt_key_logged = AP.alt_key_logged or {}
          if not AP.alt_key_logged[lv.name] then
            AP.alt_key_logged[lv.name] = true
            AP.log("[altkey] " .. lv.name .. ": read from the spare key " .. alt .. " (" .. key .. " was empty)")
          end
        end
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
            if lv.name == D.final_level then AP.goal(true) end -- from the save: waits for the re-sync
          end
          if r.bBizarroCompleted then clears = clears + 1; AP.check_clear(lv.name, true, true) end
          -- With a seed, gems / tapes in the save show RECEIVED items, so they never send checks: those come
          -- from the level's own results (Diag.level_results, Option A). Without a seed (testing) they still do.
          local collect_ok = not AP.slot
          if r.bHasVHSFlashbackCollectible then tapes = tapes + 1; if collect_ok then AP.check_tape(lv.name, true) end end
          -- TimeTrialRelic = best tier earned, the game's ELavaMedalType: -1 none, 0 Sapphire, 1 Gold, 2 Platinum,
          -- 3 Developer (a Gold save showed 1). Relics are progressive: Gold also counts Sapphire.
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
  -- moment later, so scan a few times. The level-end Blueprint calls this once for EACH of its functions that runs
  -- (several per finish), so only the first call per level visit starts the scans (code review D4). A second
  -- finish in the same visit (more than 15 s later) scans again.
  local last_gen, last_time = nil, -1000
  function AP.on_level_end()
    local gen = Hooks.diag and Hooks.diag.level_gen
    local now = os.time()
    if gen ~= nil and gen == last_gen and now - last_time < 15 then return end
    last_gen, last_time = gen, now
    AP.log("[scan] level end: save scans in 0.5 / 3 / 8 s (once per level end)")
    for _, delay in ipairs({ 500, 3000, 8000 }) do
      ExecuteWithDelay(delay, function() ExecuteInGameThread(function() pcall(scan) end) end)
    end
  end

  -- F8 = scan right now (handy for testing).
  pcall(Diag.test_key, Key.F8, function() ExecuteInGameThread(function() pcall(scan) end) end)

end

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
  else AP.suppress_death_until = nil; AP.log("[deathlink] diagnostics not loaded") end
end

return Hooks
