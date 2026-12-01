-- LEVEL RESULTS (checks from playing): level end (finish line, end-of-level hook), gems of this run, tapes,
-- time-trial relics, N. Sanely Perfect relics, the level watch (clears seen during a visit, e.g. bosses). Part of the
-- game-side mod; diagnostics.lua loads it.
local D = require("generated_data")
local Diag = require("diag")
local U = require("util")
local try, text_of, norm_name, val, valid, node_name = U.try, U.text_of, U.norm_name, U.val, U.valid, U.node_name


-- LEVEL GENERATION (code review D4, 2026-11-28): Diag.level_gen goes up by one each time a level is entered
-- (diagnostics.lua, when the level's game flow appears). Work that runs a few seconds after a level ends (reading
-- the results, the N. Sane relic) remembers the number it started with; if a NEW level has started by the time it
-- runs, it stops instead of reading the new level's data under the old level's name. Going back to the map does
-- not count as a new level, so results read on the map still work.
Diag.level_gen = Diag.level_gen or 0
function Diag.level_later(AP, ms, what, fn)
  local gen = Diag.level_gen
  ExecuteWithDelay(ms, function() ExecuteInGameThread(function()
    if Diag.level_gen ~= gen then
      AP.log("[results] skipped " .. what .. ": a new level started before it ran")
      return
    end
    pcall(fn)
  end) end)
end

-- Count calls of the level-end Blueprint's functions (cheap, no dumping).
local counts = {}
Diag.level_end_hooked = false
local LEVEL_END_FUNCS = { "Calculate Values", "Force Level End", "Update_OLMap_Data",
                          "OnLevelRestart", "UpdateCrateCounts", "Show All Crate Gem?" }

local LEVEL_END_PATH = "/GP_LevelMechanics/Blueprints/LD_LevelEnd.LD_LevelEnd_C"
local seen_keys = {}
function Diag.hook_level_end(AP)
  if Diag.level_end_hooked then return end
  if Diag.level_end_hooks == false then return end -- OFF: suspect in the flashback-menu crash
  local okc = 0
  for _, fn in ipairs(LEVEL_END_FUNCS) do
    local quiet = (fn == "UpdateCrateCounts" or fn == "Show All Crate Gem?")
    local ok = pcall(RegisterHook, LEVEL_END_PATH .. ":" .. fn, function(self)
      counts[fn] = (counts[fn] or 0) + 1
      if counts[fn] == 1 or counts[fn] % 200 == 0 then
        AP.log("[diag] level-end function " .. fn .. " calls so far: " .. counts[fn])
      end
      if quiet or fn == "Calculate Values" or fn == "OnLevelRestart" then return end
      -- The fields are only filled in after the function has run, so read them later.
      local obj
      pcall(function() obj = self:get() end)
      for _, delay in ipairs({ 300, 1500, 4000 }) do
        ExecuteWithDelay(delay, function()
          ExecuteInGameThread(function()
            pcall(function()
              if not (obj and obj:IsValid()) then return end
              local key = text_of(obj.CurrentLevel)
              local disp = try(function() return text_of(obj.DataTableRow.DisplayName) end)
              AP.log("[diag] " .. fn .. " +" .. delay .. "ms: key=[" .. key .. "] display=[" .. disp ..
                "] idx=" .. tostring(obj.LevelDataIndex) .. " clearGem=" .. tostring(obj.Int_ClearGem) ..
                " vhs=" .. tostring(obj.Int_VHS) .. " world=" ..
                try(function() return FindFirstOf("World"):GetFullName() end))
              if delay == 300 and AP.on_level_end then AP.on_level_end() end
            end)
          end)
        end)
      end
    end)
    if ok then okc = okc + 1 end
  end
  -- Test_Current_OLMapData(inString) is called with candidate level keys: log each once.
  local okt = pcall(RegisterHook, LEVEL_END_PATH .. ":Test_Current_OLMapData", function(self, inString)
    local s = "?"
    pcall(function() s = text_of(inString:get()) end)
    if not seen_keys[s] then
      seen_keys[s] = true
      AP.log("[diag] OLMap candidate key: [" .. s .. "]")
    end
  end)
  AP.log("[diag] Test_Current_OLMapData hook: " .. tostring(okt))
  if okc == #LEVEL_END_FUNCS then
    Diag.level_end_hooked = true
    AP.log("[diag] level-end class hooked (" .. okc .. " functions)")
  end
end

-- TIME TRIAL PROBE (read-only, relic detection research, 2026-11-27). Logs lines starting with [tt]. It changes
-- nothing. What we want to learn:
--   1. how the save stores a relic: FLevelCompletionData.TimeTrialRelic / TimeTrialTime, before and after a run
--      (the game's tier enum ELavaMedalType is Sapphire 0, Gold 1, Platinum 2, Developer 3; is the save 0-based
--      with "none" = -1, or 1-based with "none" = 0?)
--   2. where the results screen keeps THIS run's time and relic (every entry of the UI blackboards is listed)
--   3. what the Time Trial rules object reports (GetTimeTrialSaveTime = the run's final time?)
--   4. which of the game's Time Trial functions run (hooks that only log)
function Diag.tt_level_key(AP)
  local key
  pcall(function()
    local a = Diag.level_end_actor
    if a and a:IsValid() then key = a.CurrentLevel:ToString() end
  end)
  if not key or key == "" or key == "None" then key = Diag.entered_level end
  return key
end

-- TIME-TRIAL RELICS (checks). When a Time Trial is finished, the Time Trial rules object holds the run's final time
-- (GetTimeTrialSaveTime: crate freezes already taken off; it matched the time the game saved). The relic earned is
-- the best tier whose goal time the run beats (D.relic_times, same table as the apworld). Relics are progressive, so
-- a Gold run sends the Sapphire and Gold checks (only tiers that are checks in this seed). Confirmed 2026-11-27 on
-- A Real Grind: 66.63 s = Gold, 98.18 s = Sapphire.
function Diag.tt_run_time()
  local best = 0
  for _, o in ipairs(FindAllOf("ObjectRules_TimeAttack") or {}) do
    pcall(function()
      if o:IsValid() then
        local v = tonumber(o:GetTimeTrialSaveTime()) or 0
        if v > best then best = v end
      end
    end)
  end
  return best
end
function Diag.time_trial_result(AP, why)
  if Diag.tt_reported then return true end
  local t = Diag.tt_run_time()
  if t <= 0 then return false end
  Diag.tt_reported = true
  local key = Diag.tt_level_key(AP)
  local name = key and Diag.key_to_name[key]
  local goals = name and D.relic_times and D.relic_times[name]
  if not goals then
    AP.log(string.format("[relic] time trial finished in %.2f s, but no goal times for %s (%s)", t, tostring(name), tostring(key)))
    return true
  end
  local earned = 0
  -- a time EQUAL to a goal time earns that relic here (<=). Not confirmed in game (code review L14): the game shows
  -- hundredths of a second, so an exact tie is rare; if the game turns out to need a faster time, make it <.
  for i = 1, 4 do if t <= goals[i] then earned = i end end
  local NAMES = { "Sapphire", "Gold", "Platinum", "Developer" }
  local sent = {}
  for i = 1, earned do
    if Diag.relic_enabled[i] and AP.check_relic then AP.check_relic(name, i); sent[#sent + 1] = NAMES[i] end
  end
  AP.log(string.format("[relic] %s time trial: %.2f s -> %s (goals %.2f / %.2f / %.2f / %.2f, via %s); checks: %s",
    name, t, earned > 0 and NAMES[earned] or "no relic", goals[1], goals[2], goals[3], goals[4], why,
    #sent > 0 and table.concat(sent, ", ") or "none"))
  return true
end
-- Hooks on the game's Time Trial rules: a new attempt (start / restart) clears the "already reported" flag, the
-- finish works the result out. (The level-end watcher does it too, as a fallback.) No parameters declared.
function Diag.relic_hooks(AP)
  if Diag.relic_hooked then return end
  Diag.relic_hooked = true
  local base = "/Script/Lava.ObjectRules_TimeAttack:"
  local ok1 = pcall(RegisterHook, base .. "SetTimeTrialStartTime", function(self)
    Diag.tt_reported = false
    Diag.tt_completed = false
    Diag.tt_active = true -- a Time Trial is running in this level
    if Diag.nitro_to_text then pcall(Diag.nitro_to_text, AP) end -- a Nitro countdown leaves the timer to the clock
  end)
  local ok2 = pcall(RegisterHook, base .. "CompletedTimeAttack", function(self)
    Diag.tt_completed = true -- this finish is a Time Trial's: not a level clear
    ExecuteWithDelay(200, function() ExecuteInGameThread(function() pcall(Diag.time_trial_result, AP, "finish") end) end)
  end)
  AP.log("[relic] time trial hooks: start=" .. tostring(ok1) .. " finish=" .. tostring(ok2))
end
-- LEVEL WATCH (2026-11-28): a clear seen happening DURING this visit, from the save's completed flags. Bosses have no
-- finish-line object and their end-of-level code does not fire, so their clear was only read from the save on the
-- map, and after a reconnect the re-sync took it back out (seen with Stage Dive). At the level start the level's
-- bCompleted / bBizarroCompleted are noted; every 2 s in the level (one save read, objects cached) and once when the
-- map flow is created they are read again. A flag that switched on during the visit = beaten now: the clear is sent
-- as played (held through a pending re-sync). Also a backup for normal levels; a check is only ever sent once.
function Diag.watch_level_start(AP)
  Diag.level_watch = nil
  local key = Diag.entered_level
  local name = key and Diag.key_to_name[key]
  local sm = FindFirstOf("LavaSaveManager")
  if not (name and valid(sm)) then return end
  local done, bz = false, false
  local ok = pcall(function()
    local r = sm:GetLevelCompletionData(key)
    done, bz = r.bCompleted == true, r.bBizarroCompleted == true
  end)
  if ok then Diag.level_watch = { key = key, name = name, sm = sm, done = done, bz = bz } end
end
function Diag.watch_level_poll(AP, why)
  local w = Diag.level_watch
  if not (w and valid(w.sm)) then return end
  local done, bz
  local ok = pcall(function()
    local r = w.sm:GetLevelCompletionData(w.key)
    done, bz = r.bCompleted == true, r.bBizarroCompleted == true
  end)
  if not ok then return end
  if done and not w.done then
    w.done = true
    AP.log("[levelwatch] " .. w.name .. " was beaten during this visit (" .. why .. ")")
    if AP.check_clear and not Diag.tt_completed then AP.check_clear(w.name, false) end
  end
  if bz and not w.bz then
    w.bz = true
    AP.log("[levelwatch] " .. w.name .. " was beaten in N. Verted during this visit (" .. why .. ")")
    if AP.check_clear then AP.check_clear(w.name, true) end
  end
end

-- CHECKS FROM THE LEVEL ITSELF (Option A): what was earned in THIS run, read from the game's results, never
-- from the save (the save only shows received items).
--   gems : the results screen's blackboard (FrontendBlackboard), filled ~3 s after the finish line
--   tape : the level's tape object: 2 = collected this run (1 = not collectable: died before it)
Diag.result_gems = { { "hasWumpaGem1", "40% Fruit" }, { "hasWumpaGem2", "60% Fruit" }, { "hasWumpaGem3", "80% Fruit" },
  { "hasCratesGem", "All Crates" }, { "hasDeathsGem", "Deaths 3 or Fewer" }, { "hasAllCollectibles", "Hidden Gem" } }
function Diag.read_result_gems()
  local bb
  for _, b in ipairs(FindAllOf("TfbUIBlackboard") or {}) do
    pcall(function() if b:IsValid() and b:GetFullName():find("FrontendBlackboard", 1, true) then bb = b end end)
  end
  if not bb then return nil end
  local out, found = {}, 0
  for _, g in ipairs(Diag.result_gems) do
    local data = {}
    local ok, res = pcall(function() return bb:GetData(FName(g[1]), data) end)
    if ok and res then
      local d = data
      pcall(function() d = data.outData or data end)
      local v = nil
      pcall(function() v = tonumber(d._dataInt) end)
      if v == 0 or v == 1 then out[g[2]] = (v == 1); found = found + 1 end -- -1 = not worked out yet
    end
  end
  return found == #Diag.result_gems and out or nil
end
-- END-OF-LEVEL HOOKS (2026-11-27): the level-start reset of the results cannot be written (UpdateData fails), so
-- instead the mod watches the game's own end-of-level code. When one of these runs in a level, that level's results
-- are being worked out (Diag.eol_fresh). The end-of-level object also answers "which gems?" itself; that answer is
-- logged next to the results screen's, to see whether it can be used directly.
Diag.eol_functions = { "OnEndTriggered", "UpdateUI", "UpdateHasGemUI", "UpdateGemRequirementsUI",
  "UpdateLevelCompletion", "BP_UpdateUI", "BP_OnEndTriggered" }
Diag.rule_getters = { { "GetHasWumpaLowPctGem", "40% Fruit" }, { "GetHasWumpaMediumPctGem", "60% Fruit" },
  { "GetHasWumpaHighPctGem", "80% Fruit" }, { "GetHasCratesGem", "All Crates" },
  { "GetHasLowDeathsGem", "Deaths 3 or Fewer" }, { "GetHasCollectiblesGem", "Hidden Gem" } }
function Diag.eol_hooks(AP)
  if Diag.eol_hooked then return end
  Diag.eol_hooked = true
  local res = {}
  for _, fn in ipairs(Diag.eol_functions) do
    local ok = pcall(RegisterHook, "/Script/Lava.ObjectRules_SPEndOfLevel:" .. fn, function(self)
      local first = not Diag.eol_fresh
      Diag.eol_fresh = true
      pcall(function() Diag.eol_rules = self:get() end)
      Diag.eol_called = Diag.eol_called or {}
      if not Diag.eol_called[fn] then
        Diag.eol_called[fn] = true
        AP.log("[results] game ran end-of-level " .. fn .. (first and " (results of this level from now on)" or ""))
      end
    end)
    res[#res + 1] = fn .. "=" .. tostring(ok)
  end
  AP.log("[results] end-of-level hooks: " .. table.concat(res, " "))
end
function Diag.compare_rule_gems(AP, gems)
  local ru = Diag.eol_rules
  local ok = false
  pcall(function() ok = ru ~= nil and ru:IsValid() end)
  if not ok then AP.log("[results] compare: no end-of-level object seen in this level"); return end
  local parts, same = {}, true
  for _, g in ipairs(Diag.rule_getters) do
    local v = "?"
    pcall(function() v = tostring(ru[g[1]](ru)) end)
    local bbv = gems and tostring(gems[g[2]]) or "?"
    if v ~= bbv then same = false end
    parts[#parts + 1] = g[2] .. " " .. v .. "/" .. bbv
  end
  AP.log("[results] compare (end-of-level object / results screen): " .. table.concat(parts, ", ") ..
    (same and "  -> same" or "  -> DIFFERENT"))
end
function Diag.level_results(AP, name, bz, try)
  if not (AP.slot and name) then return end
  local gems = Diag.read_result_gems()
  if not gems then
    if try < 5 then
      Diag.level_later(AP, 2000, "the results of " .. name, function() Diag.level_results(AP, name, bz, try + 1) end)
    else
      AP.log("[results] " .. name .. ": no gem results found on the results screen")
    end
    return
  end
  -- The results are only trusted once they are THIS level's: either the level-start reset worked, or the game's
  -- end-of-level code ran in this level (Diag.eol_fresh, set by the hooks below). Otherwise wait and try again.
  if not Diag.results_reset_ok and not Diag.eol_fresh then
    if try < 5 then
      Diag.level_later(AP, 2000, "the results of " .. name, function() Diag.level_results(AP, name, bz, try + 1) end)
      return
    end
    AP.log("[results] warning: no sign that the results screen was worked out for this level; using them anyway")
  end
  pcall(Diag.compare_rule_gems, AP, gems)
  local got = {}
  for _, g in ipairs(Diag.result_gems) do
    if gems[g[2]] then got[#got + 1] = g[2]; if AP.check_gem then AP.check_gem(name, g[2], bz) end end
  end
  AP.log("[results] " .. name .. (bz and " (N. Verted)" or "") .. " gems this run: " .. (#got > 0 and table.concat(got, ", ") or "none"))
  pcall(Diag.level_nsane, AP, name, bz, gems, 1)
end
-- A tape whose ITEM was received shows as collected in the save, so in the level it starts "already collected" and
-- picking it up changes nothing we can see. On entering a level whose tape check is still to do, hide the received
-- tape for this run (save flag off). Back on the map Sync.enforce puts received items into the save again.
function Diag.prepare_level_tape(AP, key)
  if not (AP.slot and AP.server and key) then return end
  local name = Diag.key_to_name[key]
  local idx = name and Diag.level_index_by_norm[norm_name(name)]
  if not idx then return end
  local id = D.location_base + idx * 100 + D.kind.tape
  if not AP.server.missing[id] or (AP.sent and AP.sent[id]) then return end -- no tape check to do here
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then return end
  local has = false
  pcall(function() has = sm:GetLevelCompletionData(key).bHasVHSFlashbackCollectible == true end)
  if has then
    local ok = pcall(function() sm:SetHasVHSFlashbackCollectible(key, false) end)
    AP.log("[tape] " .. name .. ": received tape hidden for this run, so picking it up counts (" ..
      (ok and "done" or "FAILED") .. "; it comes back on the map)")
  end
end
-- N. SANELY PERFECT RELIC (all gems except the hidden one in one run, without dying). The game keeps it as one flag
-- per level in the save (bHasNSaneSkull) and switches it on at the finish. Like the tape: on Enter, a relic shown only
-- because its ITEM was received is hidden for the run (when its check is still to do); the flag at the start is
-- remembered; after the finish, flag on now but not at the start = earned in this run.
function Diag.nsane_location(name)
  local idx = name and Diag.level_index_by_norm[norm_name(name)]
  return idx and (D.location_base + idx * 100 + D.kind.nsane)
end
function Diag.prepare_level_nsane(AP, key)
  Diag.nsane_start = nil
  if not key then return end
  local name = Diag.key_to_name[key]
  if not (name and Diag.level_has_relic(key)) then return end
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then return end
  local has, deaths = false, nil
  pcall(function()
    local r = sm:GetLevelCompletionData(key)
    has = r.bHasNSaneSkull == true
    deaths = tonumber(r.DeathCount)
  end)
  local id = Diag.nsane_location(name)
  local todo = AP.slot and AP.server and id and AP.server.missing[id] and not (AP.sent and AP.sent[id])
  if has and todo then
    local ok = pcall(function() sm:SetHasNSaneSkull(key, false) end)
    if ok then has = false end
    AP.log("[nsane] " .. name .. ": received N. Sanely Perfect relic hidden for this run (" ..
      (ok and "done" or "FAILED") .. "; it comes back on the map)")
  end
  Diag.nsane_start = { key = key, name = name, had = has, deaths = deaths }
end
-- After the finish (called with this run's gem results). Reads the flag now and twice more a little later.
function Diag.level_nsane(AP, name, bz, gems, try)
  local st = Diag.nsane_start
  if bz or not (st and st.name == name) then return end
  try = try or 1
  local sm = FindFirstOf("LavaSaveManager")
  local now, deaths = false, nil
  pcall(function()
    local r = sm:GetLevelCompletionData(st.key)
    now = r.bHasNSaneSkull == true
    deaths = tonumber(r.DeathCount)
  end)
  local earned = now and not st.had
  if not earned and try < 3 then
    Diag.level_later(AP, 3000, "the N. Sane relic of " .. name, function() Diag.level_nsane(AP, name, bz, gems, try + 1) end)
    return
  end
  -- cross-check with the rule: the four non-hidden gems this run and no deaths. (The death hook does not fire in
  -- this game, so deaths come from the save's DeathCount: it changed 0 -> 6 after a run with deaths; whether it is
  -- the last run or the best one is not known yet, so this is only a rough check.)
  local rule = gems and gems["40% Fruit"] and gems["60% Fruit"] and gems["80% Fruit"] and gems["All Crates"]
    and deaths == 0
  AP.log(string.format("[nsane] %s: N. Sanely Perfect %s (save flag at start %s, now %s; save deaths %s -> %s; " ..
    "rule says %s%s)", name, earned and "EARNED" or (st.had and "already had" or "not earned"), tostring(st.had),
    tostring(now), tostring(st.deaths), tostring(deaths), tostring(rule == true),
    (rule == true) == earned and "" or " -> DIFFERENT"))
  if earned and AP.check_nsane then AP.check_nsane(name) end
  Diag.nsane_start = nil
end
function Diag.level_tape(AP, name)
  if not (AP.slot and name) then return end
  for _, t in ipairs(FindAllOf("LavaFlashbackCollectible") or {}) do
    pcall(function()
      if not t:IsValid() then return end
      local st = tonumber(t:GetCurrentFlashbackCollectibleState())
      local start = Diag.tape_start_state
      AP.log("[results] " .. name .. " tape: state " .. tostring(st) .. " (at level start " .. tostring(start) .. ")")
      if st == 2 and start ~= 2 and AP.check_tape then AP.check_tape(name) end
      if st == 2 and start == 2 then AP.log("[results] tape was already marked collected when the level started: cannot tell this run") end
    end)
  end
end

-- LEAVING A LEVEL from the pause menu (Quit to Map, Restart, Skip Level; also the game-over menu, which uses the same
-- menu functions). Crash reports 2026-11-30 11:57 / 17:35 and 2026-12-01 16:28 all crashed inside UE4SS on a
-- deleted game object during a level change. From the moment a choice is picked, the mod lets go of the level: no
-- more reads of the finish-line object or the cached level objects, and the feed / status line / boxes let go of
-- the level screen (as at the finish line, Diag.feed_level_over). Cleared when the next game flow is created.
Diag.LEAVE_LEVEL_FNS = { "OnQuitToMapSelected", "OnRestartSelected", "OnSkipLevelSelected" }
function Diag.leaving_level_start(AP, why)
  Diag.leaving_level = true
  Diag.feed_level_over = true
  Diag.level_end_actor = nil
  Diag.level_cache = { gen = -1 }
  if Diag.ui_level_forget then pcall(Diag.ui_level_forget) end
  AP.log("[level] leaving the level (" .. tostring(why) .. "): the mod lets go of it")
end
function Diag.leave_hooks(AP)
  if Diag.leave_hooked then return end
  Diag.leave_hooked = true
  local res = {}
  for _, fn in ipairs(Diag.LEAVE_LEVEL_FNS) do
    local ok = pcall(RegisterHook, "/Script/Lava.LavaGameFlowState_Menu:" .. fn, function(self)
      if Diag.ui_in_level then pcall(Diag.leaving_level_start, AP, fn) end
    end)
    res[#res + 1] = fn .. "=" .. tostring(ok)
  end
  AP.log("[level] pause menu hooks: " .. table.concat(res, " "))
end
function Diag.poll_level_end(AP)
  local a = Diag.level_end_actor
  if not a or Diag.level_end_reported or Diag.leaving_level then return end
  local ok, ended, key = false, false, nil
  pcall(function() ok = a:IsValid() end)
  if not ok then Diag.level_end_actor = nil; return end
  pcall(function() ended = a.LevelEnded == true end)
  if not ended then return end
  Diag.level_end_reported = true
  if Diag.probe_timetrial then
    pcall(Diag.tt_probe, AP, "finish")
    for _, ms in ipairs({ 3000, 8000 }) do
      ExecuteWithDelay(ms, function() ExecuteInGameThread(function() pcall(Diag.tt_probe, AP, "finish+" .. ms .. "ms") end) end)
    end
  end
  if Diag.probe_results then
    pcall(Diag.results_probe, AP, "at finish")
    for _, ms in ipairs({ 3000, 8000 }) do
      ExecuteWithDelay(ms, function() ExecuteInGameThread(function() pcall(Diag.results_probe, AP, "+" .. ms .. "ms") end) end)
    end
  end
  pcall(function() key = a.CurrentLevel:ToString() end)
  -- CurrentLevel came back EMPTY in the test, so fall back to the level the player entered from the map
  -- (remembered when Enter was pressed on a node: that is the level actually loaded, also with the shuffle on).
  if (not key or key == "") and Diag.entered_level then key = Diag.entered_level end
  local name = key and Diag.key_to_name[key]
  local bz = false
  pcall(function()
    local gs = StaticFindObject("/Script/Lava.Default__LavaGameBPLibrary")
    bz = gs:GetIsInBZMode(a) == true
  end)
  AP.log("[levelend] finished " .. tostring(key) .. " (" .. tostring(name) .. ")" .. (bz and " in N. Verted" or ""))
  Diag.feed_level_over = true -- results screen and loading from here: new feed lines wait for the map (ui_feed.lua)
  -- LEVEL CLEAR from the finish line (2026-11-28; before, only the two intro levels: other clears were read from the
  -- save on the map). Reading the save failed after a reconnect in the middle of a level: during the pending re-sync
  -- save-read checks are dropped (old-save protection) and the re-sync then took the new clear out of the save.
  -- From here it counts as played, so it is held if the re-sync is still waiting. The save scan still finds clears
  -- too (bosses, and anything missed here); a check is only ever sent once. Not after a completed Time Trial run.
  if name and AP.check_clear and not Diag.tt_completed then AP.check_clear(name, bz) end
  -- (Time-trial relics: only from the game's "Time Trial completed" hook. A level-end fallback was removed on
--  2026-11-27: picking up the clock and dying cancels the Time Trial, and the normal run then looked like one.)
  if name then
    pcall(Diag.level_tape, AP, name)
    Diag.level_later(AP, 3000, "the results of " .. name, function() Diag.level_results(AP, name, bz, 1) end)
  end
end

return Diag
