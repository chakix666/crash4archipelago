-- LEVEL RESULTS (checks from playing): level end (finish line, end-of-level hook), gems of this run, tapes,
-- time-trial relics, N. Sane Relics, the level watch (clears seen during a visit, e.g. bosses). Part of the
-- game-side mod; core.lua loads it.
local D = require("generated_data")
local Diag = require("diag")
-- (This file's own names live in its own table, Results; tests reach them through require("level_results"). On the
-- shared table, for other files: Diag.eol_called, Diag.eol_fresh, Diag.eol_hooks, Diag.eol_rules,
-- Diag.feed_level_over, Diag.level_end_reported, Diag.level_watch, Diag.poll_level_end, Diag.prepare_level_nsane,
-- Diag.prepare_level_tape, Diag.relic_hooks, Diag.tape_hidden_for, Diag.tapes, Diag.tt_active, Diag.tt_completed,
-- Diag.tt_reported, Diag.tt_rules, Diag.watch_level_poll, Diag.watch_level_start.)
local Results = {}
local U = require("util")
local Effects = require("effects")
local valid = U.valid


-- LEVEL GENERATION: Diag.level_gen goes up by one each time a level is entered
-- (core.lua, when the level's game flow appears). Work that runs a few seconds after a level ends (reading
-- the results, the N. Sane Relic) remembers the number it started with; if a NEW level has started by the time it
-- runs, it stops instead of reading the new level's data under the old level's name. Going back to the map does
-- not count as a new level, so results read on the map still work.
Diag.level_gen = Diag.level_gen or 0
function Results.level_later(AP, ms, what, fn)
  local gen = Diag.level_gen
  U.later(ms, function()
    if Diag.level_gen ~= gen then
      AP.log("[results] skipped " .. what .. ": a new level started before it ran")
      return
    end
    U.guard(fn)
  end)
end

-- The level being finished: the level-end actor's own level key, else the level entered from the map.
function Results.tt_level_key(AP)
  local key
  pcall(function()
    local a = Diag.by_path(Diag.level_end_path)
    if a and a:IsValid() then key = a.CurrentLevel:ToString() end
  end)
  if not key or key == "" or key == "None" then key = Diag.entered_level end
  return key
end

-- TIME-TRIAL RELICS (checks). When a Time Trial is finished, the Time Trial rules object holds the run's final time
-- (GetTimeTrialSaveTime: crate freezes already taken off; it matched the time the game saved). The relic earned is
-- the best tier whose goal time the run beats (D.relic_times, same table as the apworld). Relics are progressive, so
-- a Gold run sends the Sapphire and Gold checks (only tiers that are checks in this seed). Confirmed on
-- A Real Grind: 66.63 s = Gold, 98.18 s = Sapphire.
-- WHICH rules object: the one the game's "Time Trial completed" call ran on (Diag.tt_rules, its NAME). After a level
-- is restarted, older copies of the rules object can still be around with other times: taking the biggest time of
-- all of them made Truck Stopped's Gold runs (the game saved Gold) read as 268 s and 151 s, so no relic was sent.
-- That object is read first and, when it has a time, alone (no search through every object: FindAllOf is slow).
-- Only when its name is not known or it is gone are all copies searched, and then a time is used only if exactly
-- ONE copy has one: with several there is no telling which run they belong to (an attempt restarted after 20 s
-- would leave a small time and send every relic), and a check sent by mistake cannot be taken back while a missed
-- one can be sent by hand. Returns the time (0 = none usable) and a note on where it came from.
function Results.tt_run_time()
  local own = Diag.tt_rules and U.find(Diag.tt_rules)
  if own then
    local v = 0
    pcall(function() v = tonumber(own:GetTimeTrialSaveTime()) or 0 end)
    if v > 0 then return v, "the finished run's own rules object" end
    return 0, "the finished run's own rules object has no time yet"
  end
  local times = {}
  for _, o in ipairs(FindAllOf("ObjectRules_TimeAttack") or {}) do
    pcall(function()
      if o:IsValid() then
        local v = tonumber(o:GetTimeTrialSaveTime()) or 0
        if v > 0 then times[#times + 1] = v end
      end
    end)
  end
  local shown = {}
  for i, v in ipairs(times) do shown[i] = string.format("%.2f", v) end
  local note = (Diag.tt_rules and "the finished run's rules object is gone" or
    "the finished run's rules object is not known") .. "; " .. #times .. " rules object(s) with a time" ..
    (#times > 0 and (": " .. table.concat(shown, ", ")) or "")
  if #times == 1 then return times[1], "fallback, the only time there is (" .. note .. ")" end
  return 0, note
end
function Results.time_trial_result(AP, why)
  if Diag.tt_reported then return true end
  local t, from = Results.tt_run_time()
  Results.tt_note = from
  if t <= 0 then return false end
  Diag.tt_reported = true
  local key = Results.tt_level_key(AP)
  local name = key and Diag.key_to_name[key]
  local goals = name and D.relic_times and D.relic_times[name]
  if not goals then
    AP.log(string.format("[relic] time trial finished in %.2f s, but no goal times for %s (%s)", t, tostring(name), tostring(key)))
    return true
  end
  local earned = 0
  -- a time EQUAL to a goal time earns that relic here (<=). Not confirmed in game and not testable in play: a run
  -- would have to land on the goal time to the hundredth. So: <=, and a clear line when a run ties a goal time (within
  -- 0.005 s), so a report would show it at once.
  local NAMES = { "Sapphire", "Gold", "Platinum", "Developer" }
  for i = 1, 4 do
    if t <= goals[i] then earned = i end
    if math.abs(t - goals[i]) < 0.005 then
      AP.log(string.format("[relic] %s time trial: %.3f s tied the %s time (%.2f s): counted as earned", tostring(name),
        t, NAMES[i], goals[i]))
    end
  end
  local sent = {}
  for i = 1, earned do
    if Diag.relic_enabled[i] and AP.check_relic then AP.check_relic(name, i); sent[#sent + 1] = NAMES[i] end
  end
  AP.log(string.format("[relic] %s time trial: %.2f s -> %s (goals %.2f / %.2f / %.2f / %.2f, via %s); checks: %s",
    name, t, earned > 0 and NAMES[earned] or "no relic", goals[1], goals[2], goals[3], goals[4], why,
    #sent > 0 and table.concat(sent, ", ") or "none"))
  AP.log("[relic] the time came from " .. tostring(from))
  return true
end
-- The finish, read a little after the game's "completed" call. If no time can be read yet, it is tried again a few
-- times (a new attempt or a new level stops the tries), then a log line says no relic was sent.
Results.tt_tries = 3
Results.tt_retry_ms = 500
function Results.tt_finish(AP, attempt, run)
  if run ~= Diag.tt_attempt then return end -- a new attempt started: this finish is old
  if Results.time_trial_result(AP, "finish") then return end
  if attempt < Results.tt_tries then
    Results.level_later(AP, Results.tt_retry_ms, "the Time Trial time",
      function() Results.tt_finish(AP, attempt + 1, run) end)
  else
    AP.log("[relic] time trial finished, but no usable time could be read after " .. attempt .. " tries (" ..
      tostring(Results.tt_note) .. "): no relic sent; send it with /send_location if you earned it")
  end
end
-- Hooks on the game's Time Trial rules: a new attempt (start / restart) clears the "already reported" flag, the
-- finish works the result out (relics come only from here, never from the level end). No parameters declared.
function Diag.relic_hooks(AP)
  if Results.relic_hooked then return end
  Results.relic_hooked = true
  local base = "/Script/Lava.ObjectRules_TimeAttack:"
  local ok1 = pcall(RegisterHook, base .. "SetTimeTrialStartTime", function(self)
    Diag.tt_rules = nil
    Diag.tt_attempt = (Diag.tt_attempt or 0) + 1 -- (a finish still being read for the attempt before stops)
    Diag.tt_reported = false
    Diag.tt_completed = false
    Diag.tt_active = true -- a Time Trial is running in this level
    if Diag.nitro_to_text then U.guard(Diag.nitro_to_text, AP) end -- a Nitro countdown leaves the timer to the clock
  end)
  local ok2 = pcall(RegisterHook, base .. "CompletedTimeAttack", function(self)
    Diag.tt_completed = true -- this finish is a Time Trial's: not a level clear
    pcall(function() Diag.tt_rules = U.path_of(self:get()) end) -- the finished run's rules object, by NAME
    local run = Diag.tt_attempt
    U.later(200, Results.tt_finish, AP, 1, run)
  end)
  AP.log("[relic] time trial hooks: start=" .. tostring(ok1) .. " finish=" .. tostring(ok2))
end
-- LEVEL WATCH: a clear seen happening DURING this visit, from the save's completed flags. Bosses have no
-- finish-line object and their end-of-level code does not fire, so their clear was only read from the save on the
-- map, and after a reconnect the re-sync took it back out (seen with Stage Dive). At the level start the level's
-- bCompleted / bBizarroCompleted are noted; every 2 s in the level (one save read, objects cached) and once when the
-- map flow is created they are read again. A flag that switched on during the visit = beaten now: the clear is sent
-- as played (held through a pending re-sync). Also a backup for normal levels; a check is only ever sent once.
function Diag.watch_level_start(AP)
  Diag.level_watch = nil
  local key = Diag.entered_level
  local name = key and Diag.key_to_name[key]
  local sm = Diag.save_manager()
  if not (name and valid(sm)) then return end
  local done, bz = false, false
  local ok = pcall(function()
    local r = sm:GetLevelCompletionData(key)
    done, bz = r.bCompleted == true, r.bBizarroCompleted == true
  end)
  -- (the save manager itself is NOT kept here: keeping it crashed the game when leaving a level. Each poll looks it up
  -- by name: Diag.save_manager, diag.lua.)
  if ok then Diag.level_watch = { key = key, name = name, done = done, bz = bz } end
end
function Diag.watch_level_poll(AP, why)
  local w = Diag.level_watch
  if not w then return end
  local sm = Diag.save_manager()
  if not valid(sm) then return end
  if not w.logged then
    w.logged = true
    AP.log("[levelwatch] save manager looked up by name (not kept) for " .. w.name)
  end
  local done, bz
  local ok = pcall(function()
    local r = sm:GetLevelCompletionData(w.key)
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

-- CHECKS FROM THE LEVEL ITSELF: what was earned in THIS run, read from the game, never from the save (the save
-- only shows received items).
--   gems : two places that agree whenever both are readable: the results screen's blackboard (FrontendBlackboard,
--          filled ~3 s after the finish line) and the level's end-of-level object (its GetHas...Gem answers). The
--          blackboard is sometimes not readable at all (seen after Thar He Blows!, Ship Happens, Run It Bayou), so
--          the end-of-level object is the fallback.
--   tape : the level's tape object: 2 = collected this run (1 = not collectable: died before it)
Results.result_gems = { { "hasWumpaGem1", "40% Fruit" }, { "hasWumpaGem2", "60% Fruit" }, { "hasWumpaGem3",
  "80% Fruit" },
  { "hasCratesGem", "All Crates" }, { "hasDeathsGem", "Deaths 3 or Fewer" }, { "hasAllCollectibles", "Hidden Gem" } }
function Results.read_result_gems()
  local bb, boards = nil, 0
  for _, b in ipairs(FindAllOf("TfbUIBlackboard") or {}) do
    pcall(function()
      if b:IsValid() and b:GetFullName():find("FrontendBlackboard", 1, true) then bb = b; boards = boards + 1 end
    end)
  end
  Results.boards = boards -- (more than one: an older copy could be read; logged once per level)
  if not bb then Results.bb_why = "no results blackboard"; return nil end
  local out, found, blank = {}, 0, {}
  for _, g in ipairs(Results.result_gems) do
    local data = {}
    local ok, res = pcall(function() return bb:GetData(FName(g[1]), data) end)
    local v = nil
    if ok and res then
      local d = data
      pcall(function() d = data.outData or data end)
      pcall(function() v = tonumber(d._dataInt) end)
    end
    if v == 0 or v == 1 then
      out[g[2]] = (v == 1); found = found + 1
    else
      blank[#blank + 1] = g[2] .. " = " .. tostring(v) -- -1 = not worked out; nil = not readable
    end
  end
  Results.bb_why = string.format("%d results blackboard(s), %d of %d gem answers worked out", boards, found,
    #Results.result_gems) .. (#blank > 0 and ("; not worked out: " .. table.concat(blank, ", ")) or "")
  return found == #Results.result_gems and out or nil
end
-- The level's end-of-level object: the one the game's own end-of-level code ran on (Diag.eol_rules, its name). The list
-- of the level's rules hands it out at once. Looking it up by its name takes 0.2-0.4 s, a freeze on the results screen.
function Results.end_rules()
  if not Diag.eol_rules then return nil end
  local pawn, pc = Effects.player_pawn()
  local t0 = Diag.now_ms()
  local ru = Effects.rules_from_state(pc or pawn, "ObjectRules_SPEndOfLevel")
  local same = ru and U.path_of(ru) == Diag.eol_rules
  Effects.rules_note("ObjectRules_SPEndOfLevel", same and "from the level's rules list"
    or ru and "another one is in the level's rules list" or "not in the level's rules list", t0)
  return same and ru or nil
end
-- The same six answers from the level's end-of-level object (nil if it is gone or any answer cannot be read).
-- Not after a completed Time Trial: the game hands out no gems in a Time Trial run. Returns them and the object.
function Results.read_rule_gems(ru)
  if not Diag.eol_fresh or Diag.tt_completed then return nil end
  ru = ru or (Diag.eol_rules and U.find(Diag.eol_rules)) -- (slow, but these gems would not be sent without it)
  if not ru then return nil end
  local out = {}
  for _, g in ipairs(Results.rule_getters) do
    local ok, v = pcall(function() return ru[g[1]](ru) end)
    if not ok or type(v) ~= "boolean" then return nil end
    out[g[2]] = v
  end
  return out, ru
end
-- END-OF-LEVEL HOOKS: the level-start reset of the results cannot be written (UpdateData fails), so
-- instead the mod watches the game's own end-of-level code. When one of these runs in a level, that level's results
-- are being worked out (Diag.eol_fresh). The end-of-level object also answers "which gems?" itself; that answer is
-- logged next to the results screen's, to see whether it can be used directly.
Results.eol_functions = { "OnEndTriggered", "UpdateUI", "UpdateHasGemUI", "UpdateGemRequirementsUI",
  "UpdateLevelCompletion", "BP_UpdateUI", "BP_OnEndTriggered" }
Results.rule_getters = { { "GetHasWumpaLowPctGem", "40% Fruit" }, { "GetHasWumpaMediumPctGem", "60% Fruit" },
  { "GetHasWumpaHighPctGem", "80% Fruit" }, { "GetHasCratesGem", "All Crates" },
  { "GetHasLowDeathsGem", "Deaths 3 or Fewer" }, { "GetHasCollectiblesGem", "Hidden Gem" } }
function Diag.eol_hooks(AP)
  if Results.eol_hooked then return end
  Results.eol_hooked = true
  local res = {}
  for _, fn in ipairs(Results.eol_functions) do
    local ok = pcall(RegisterHook, "/Script/Lava.ObjectRules_SPEndOfLevel:" .. fn, function(self)
      local first = not Diag.eol_fresh
      Diag.eol_fresh = true
      pcall(function() Diag.eol_rules = U.path_of(self:get()) end) -- (its NAME, looked up when read)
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
-- (only when the object cost nothing to get: this line is for bug reports, no check depends on it)
function Results.compare_rule_gems(AP, gems, ru)
  if not ru then AP.log("[results] compare: no end-of-level object at hand"); return end
  local parts, same = {}, true
  for _, g in ipairs(Results.rule_getters) do
    local v = "?"
    pcall(function() v = tostring(ru[g[1]](ru)) end)
    local bbv = gems and tostring(gems[g[2]]) or "?"
    if v ~= bbv then same = false end
    parts[#parts + 1] = g[2] .. " " .. v .. "/" .. bbv
  end
  AP.log("[results] compare (end-of-level object / results screen): " .. table.concat(parts, ", ") ..
    (not gems and "  -> results screen not readable" or same and "  -> same" or "  -> DIFFERENT"))
end
-- TEST SWITCH (developer mode only): with %LOCALAPPDATA%\Crash4AP\test_gem_fallback.txt present, the results screen
-- is not read, so every level's gems come from the end-of-level object: the fallback can be tried on any level.
Results.FALLBACK_TEST_FILE = "test_gem_fallback.txt"
function Results.fallback_test_on(AP)
  if not (Diag.dev_mode and AP.root) then return false end
  local f = io.open(AP.root .. Results.FALLBACK_TEST_FILE, "r")
  if f then f:close() end
  return f ~= nil
end
function Results.level_results(AP, name, bz, attempt)
  if not (AP.slot and name) then return end
  local t0 = Diag.now_ms()
  local gems -- screen: the results screen's answers when readable (also in the test, to compare)
  local screen = Results.read_result_gems()
  local t1 = Diag.now_ms()
  local ok, ru = U.guard(Results.end_rules)
  if not ok then ru = nil end
  if Results.fallback_test_on(AP) then
    Results.bb_why = "test switch: " .. Results.FALLBACK_TEST_FILE .. " is there, results screen not used"
  else
    gems = screen
  end
  if not gems then
    gems, ru = Results.read_rule_gems(ru)
    if gems then
      AP.log("[results] " .. name .. ": results screen not readable (" .. tostring(Results.bb_why) ..
        "); gems read from the end-of-level object")
    end
  end
  if not gems then
    if attempt < 5 then
      Results.level_later(AP, 2000, "the results of " .. name,
        function() Results.level_results(AP, name, bz, attempt + 1) end)
    else
      AP.log("[results] " .. name .. ": no gem results found on the results screen (" .. tostring(Results.bb_why) ..
        ") or the end-of-level object" .. (Diag.tt_completed and " (a Time Trial run: no gems)" or ""))
    end
    return
  end
  -- The results are only trusted once they are THIS level's: the game's end-of-level code ran in this level
  -- (Diag.eol_fresh, set by the hooks below). Otherwise wait and try again.
  if not Diag.eol_fresh then
    if attempt < 5 then
      Results.level_later(AP, 2000, "the results of " .. name,
        function() Results.level_results(AP, name, bz, attempt + 1) end)
      return
    end
    AP.log("[results] warning: no sign that the results screen was worked out for this level; using them anyway")
  end
  U.guard(Results.compare_rule_gems, AP, screen, ru) -- (the results screen's answers: "?" when it was not readable)
  if (Results.boards or 0) > 1 then
    AP.log("[results] note: " .. Results.boards .. " results blackboards found; the last one was read")
  end
  AP.log(string.format("[time] reading the results took %.0f ms (finding the results screen %.0f ms)",
    Diag.now_ms() - t0, t1 - t0))
  local got = {}
  for _, g in ipairs(Results.result_gems) do
    if gems[g[2]] then got[#got + 1] = g[2]; if AP.check_gem then AP.check_gem(name, g[2], bz) end end
  end
  AP.log("[results] " .. name .. (bz and " (N. Verted)" or "") .. " gems this run: " .. (#got > 0 and table.concat(got, ", ") or "none"))
  U.guard(Results.level_nsane, AP, name, bz, gems, 1)
end
-- A tape whose ITEM was received shows as collected in the save, so in the level it starts "already collected" and
-- picking it up changes nothing we can see. On entering a level whose tape check is still to do, hide the received
-- tape for this run (save flag off). Back on the map Sync.enforce puts received items into the save again; until then
-- it leaves this one alone (Diag.tape_hidden_for = the level's save key): a level chosen in Level Stats is not loading
-- yet, and an item can arrive while the player is still on the level preview.
function Diag.prepare_level_tape(AP, key)
  if not (AP.slot and AP.server and key) then return end
  local name = Diag.key_to_name[key]
  local id = Diag.location_id(key, D.kind.tape)
  if not id then return end
  if not AP.server.missing[id] or (AP.sent and AP.sent[id]) then return end -- no tape check to do here
  local sm = Diag.save_manager()
  if not (sm and sm:IsValid()) then return end
  local has = false
  pcall(function() has = sm:GetLevelCompletionData(key).bHasVHSFlashbackCollectible == true end)
  if has then
    local ok = pcall(function() sm:SetHasVHSFlashbackCollectible(key, false) end)
    AP.log("[tape] " .. name .. ": received tape hidden for this run, so picking it up counts (" ..
      (ok and "done" or "FAILED") .. "; it comes back on the map)")
    if ok then Diag.tape_hidden_for = key end
    return ok -- (true: a tape was hidden)
  end
end
-- N. SANELY PERFECT RELIC (all gems except the hidden one in one run, without dying). The game keeps it as one flag
-- per level in the save (bHasNSaneSkull) and switches it on at the finish. Like the tape: on Enter, a relic shown only
-- because its ITEM was received is hidden for the run (when its check is still to do); the flag at the start is
-- remembered; after the finish, flag on now but not at the start = earned in this run.
function Diag.prepare_level_nsane(AP, key)
  Results.nsane_start = nil
  if not key then return end
  local name = Diag.key_to_name[key]
  if not (name and Diag.level_has_relic(key)) then return end
  local sm = Diag.save_manager()
  if not (sm and sm:IsValid()) then return end
  local has, deaths = false, nil
  pcall(function()
    local r = sm:GetLevelCompletionData(key)
    has = r.bHasNSaneSkull == true
    deaths = tonumber(r.DeathCount)
  end)
  local id = Diag.location_id(key, D.kind.nsane)
  local todo = AP.slot and AP.server and id and AP.server.missing[id] and not (AP.sent and AP.sent[id])
  if has and todo then
    local ok = pcall(function() sm:SetHasNSaneSkull(key, false) end)
    if ok then has = false end
    AP.log("[nsane] " .. name .. ": received N. Sane Relic hidden for this run (" ..
      (ok and "done" or "FAILED") .. "; it comes back on the map)")
  end
  Results.nsane_start = { key = key, name = name, had = has, deaths = deaths }
end
-- After the finish (called with this run's gem results). Reads the flag now and twice more a little later.
function Results.level_nsane(AP, name, bz, gems, attempt)
  local st = Results.nsane_start
  if bz or not (st and st.name == name) then return end
  attempt = attempt or 1
  local sm = Diag.save_manager()
  local now, deaths = false, nil
  pcall(function()
    local r = sm:GetLevelCompletionData(st.key)
    now = r.bHasNSaneSkull == true
    deaths = tonumber(r.DeathCount)
  end)
  local earned = now and not st.had
  if not earned and attempt < 3 then
    Results.level_later(AP, 3000, "the N. Sane Relic of " .. name, function() Results.level_nsane(AP, name, bz, gems,
      attempt + 1) end)
    return
  end
  -- cross-check with the rule: the four non-hidden gems this run and no deaths. (The death hook does not fire in
  -- this game, so deaths come from the save's DeathCount: it changed 0 -> 6 after a run with deaths; whether it is
  -- the last run or the best one is not known yet, so this is only a rough check.)
  local rule = gems and gems["40% Fruit"] and gems["60% Fruit"] and gems["80% Fruit"] and gems["All Crates"]
    and deaths == 0
  AP.log(string.format("[nsane] %s: N. Sane Relic %s (save flag at start %s, now %s; save deaths %s -> %s; " ..
    "rule says %s%s)", name, earned and "EARNED" or (st.had and "already had" or "not earned"), tostring(st.had),
    tostring(now), tostring(st.deaths), tostring(deaths), tostring(rule == true),
    (rule == true) == earned and "" or " -> DIFFERENT"))
  if earned and AP.check_nsane then AP.check_nsane(name) end
  Results.nsane_start = nil
end
-- The tapes of the level, by name (core.lua notes each one when the game makes it): name -> { start = its state at the
-- level start }. No search for them: that would also hand out the tapes of a level that is being taken down.
Diag.tapes = {}
function Results.level_tape(AP, name)
  if not (AP.slot and name) then return end
  for path, known in pairs(Diag.tapes) do
    pcall(function()
      local t = U.find(path)
      if not t then return end -- (deleted: a try before a restart)
      local st = tonumber(t:GetCurrentFlashbackCollectibleState())
      local start = known.start
      AP.log("[results] " .. name .. " tape: state " .. tostring(st) .. " (at level start " .. tostring(start) .. ")")
      if st == 2 and start ~= 2 and AP.check_tape then AP.check_tape(name) end
      if st == 2 and start == 2 then AP.log("[results] tape was already marked collected when the level started: cannot tell this run") end
    end)
  end
end

-- (only the finish-line object's name is kept, looked up for each read: keeping the object itself and reading it
--  every 2 s, also after Quit to Map, on the loading screen and on the map, crashed the game inside UE4SS)
function Diag.poll_level_end(AP)
  if not Diag.level_end_path or Diag.level_end_reported then return end
  local a = Diag.by_path(Diag.level_end_path)
  local ended, key = false, nil
  if not a then Diag.level_end_path = nil; return end
  pcall(function() ended = a.LevelEnded == true end)
  if not ended then return end
  Diag.level_end_reported = true
  pcall(function() key = a.CurrentLevel:ToString() end)
  -- CurrentLevel came back EMPTY in the test, so fall back to the level the player entered from the map
  -- (remembered when Enter was pressed on a node: that is the level actually loaded, also with the shuffle on).
  if (not key or key == "" or key == "None") and Diag.entered_level then key = Diag.entered_level end
  local name = key and Diag.key_to_name[key]
  local bz = false
  pcall(function()
    local gs = StaticFindObject("/Script/Lava.Default__LavaGameBPLibrary")
    bz = gs:GetIsInBZMode(a) == true
  end)
  AP.log("[levelend] finished " .. tostring(key) .. " (" .. tostring(name) .. ")" .. (bz and " in N. Verted" or ""))
  Diag.feed_level_over = true -- results screen and loading from here: new feed lines wait for the map (ui_feed.lua)
  -- LEVEL CLEAR from the finish line (before, only the two intro levels: other clears were read from the
  -- save on the map). Reading the save failed after a reconnect in the middle of a level: during the pending re-sync
  -- save-read checks are dropped (old-save protection) and the re-sync then took the new clear out of the save.
  -- From here it counts as played, so it is held if the re-sync is still waiting. The save scan still finds clears
  -- too (bosses, and anything missed here); a check is only ever sent once. Not after a completed Time Trial run.
  if name and AP.check_clear and not Diag.tt_completed then AP.check_clear(name, bz) end
  -- (Time-trial relics: only from the game's "Time Trial completed" hook, never from the level end: picking up the
  -- clock and dying cancels the Time Trial, and the normal run would then look like one.)
  if name then
    U.guard(Results.level_tape, AP, name)
    Results.level_later(AP, 3000, "the results of " .. name, function() Results.level_results(AP, name, bz, 1) end)
  end
end

return Results
