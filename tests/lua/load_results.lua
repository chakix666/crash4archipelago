-- The mod on stand-ins for UE4SS (see standins.lua): the end of a level: gems, time trials.
dofile(arg[2] .. "/standins.lua")
local Diag = require("diag")
local Results = require("level_results")

local dir = temp_name() .. "_results/"
make_dir(dir)

-- level gems: when the results screen cannot be read, the end-of-level object's answers are used (seen in a
-- playthrough: Thar He Blows!, Ship Happens and Run It Bayou sent only their Clear)
do
  local o_all, o_later, o_nsane = FindAllOf, Results.level_later, Results.level_nsane
  local o_fresh, o_rules, o_tt = Diag.eol_fresh, Diag.eol_rules, Diag.tt_completed
  local later, sent, logs = {}, {}, {}
  FindAllOf = function() return {} end -- no results blackboard
  Results.level_later = function(_, _, _, fn) later[#later + 1] = fn end
  Results.level_nsane = function() end
  local answers = { GetHasWumpaLowPctGem = true, GetHasWumpaMediumPctGem = true, GetHasWumpaHighPctGem = false,
    GetHasCratesGem = false, GetHasLowDeathsGem = true, GetHasCollectiblesGem = true }
  local eol = {}
  for fn, v in pairs(answers) do eol[fn] = function() return v end end
  eol.IsValid = function() return true end
  test_object("/Test/EndOfLevel.Rules", eol)
  local gap = { slot = {}, log = function(m) logs[#logs + 1] = m end,
    check_gem = function(name, gem, bz) sent[#sent + 1] = name .. " - " .. gem .. (bz and " (NV)" or "") end }
  Diag.eol_fresh, Diag.eol_rules, Diag.tt_completed = true, "/Test/EndOfLevel.Rules", false
  Results.level_results(gap, "Thar He Blows!", false, 1)
  table.sort(sent)
  check(table.concat(sent, ", ") == "Thar He Blows! - 40% Fruit, Thar He Blows! - 60% Fruit, " ..
    "Thar He Blows! - Deaths 3 or Fewer, Thar He Blows! - Hidden Gem",
    "level gems: no results screen -> the end-of-level object's gems are sent (" .. table.concat(sent, ", ") .. ")")
  local said = false
  for _, m in ipairs(logs) do if m:find("gems read from the end-of-level object", 1, true) then said = true end end
  check(said and #later == 0, "...with a log line saying so, and no waiting")
  local cmp
  for _, m in ipairs(logs) do if m:find("compare", 1, true) then cmp = m end end
  check(cmp and cmp:find("results screen not readable", 1, true) and not cmp:find("DIFFERENT", 1, true),
    "...the compare line says the results screen was not readable, not DIFFERENT (" .. tostring(cmp) .. ")")
  -- a Time Trial run hands out no gems: the end-of-level object is not used then
  sent, logs, later = {}, {}, {}
  Diag.tt_completed = true
  Results.level_results(gap, "Thar He Blows!", false, 5)
  check(#sent == 0 and logs[#logs]:find("a Time Trial run", 1, true), "...but not after a Time Trial run")
  -- the object gone and no results screen: try again, then say so
  sent, logs, later = {}, {}, {}
  Diag.tt_completed = false
  test_objects["/Test/EndOfLevel.Rules"] = nil
  Results.level_results(gap, "Thar He Blows!", false, 1)
  check(#sent == 0 and #later == 1, "...neither readable: nothing sent, tried again later")
  -- the developer test switch: the results screen is not read even when it could be
  test_object("/Test/EndOfLevel.Rules", eol)
  local o_dev = Diag.dev_mode
  local bb = { IsValid = function() return true end, GetFullName = function() return "X FrontendBlackboard" end,
    GetData = function() return true end }
  FindAllOf = function() return { bb } end
  FindAllOf = function() return { bb, bb } end -- two blackboards: the log says so
  sent, logs = {}, {}
  Results.level_results(gap, "Thar He Blows!", false, 1)
  local two = false
  for _, m in ipairs(logs) do if m:find("2 results blackboards found", 1, true) then two = true end end
  check(two, "...more than one results blackboard: a log line says so")
  FindAllOf = function() return { bb } end
  local sw = dir .. Results.FALLBACK_TEST_FILE
  local fw = assert(io.open(sw, "w")); fw:close()
  sent, logs, later = {}, {}, {}
  Diag.dev_mode, gap.root = true, dir
  Results.level_results(gap, "Thar He Blows!", false, 1)
  local via = false
  for _, m in ipairs(logs) do if m:find("test switch", 1, true) then via = true end end
  check(#sent == 4 and via, "...the developer test switch file: gems from the end-of-level object (logged)")
  -- the results screen with one answer not worked out (-1): the log names it
  local o_dev2 = Diag.dev_mode
  Diag.dev_mode = false
  local bb2 = { IsValid = function() return true end, GetFullName = function() return "X FrontendBlackboard" end,
    GetData = function(_, key, out) out._dataInt = (key == "hasCratesGem") and -1 or 1; return true end }
  FindAllOf = function() return { bb2 } end
  sent, logs = {}, {}
  Results.level_results(gap, "Thar He Blows!", false, 1)
  local named = false
  for _, m in ipairs(logs) do
    if m:find("5 of 6 gem answers worked out; not worked out: All Crates = -1", 1, true) then named = true end
  end
  check(named, "...a gem answer the results screen did not work out is named in the log")
  -- the results screen can be read: the end-of-level object is only used when the level's rules list has it. Looking it up
  -- by its name froze the results screen for 0.3 s
  do
    local Effects, U = require("effects"), require("util")
    local bb3 = { IsValid = bb2.IsValid, GetFullName = bb2.GetFullName,
      GetData = function(_, key, out) out._dataInt = (key == "hasWumpaGem3" or key == "hasCratesGem") and 0 or 1; return true end }
    FindAllOf = function() return { bb3 } end
    local o_find, o_state, by_name, in_list = U.find, Effects.rules_from_state, 0, nil
    U.find = function(path) if path == "/Test/EndOfLevel.Rules" then by_name = by_name + 1 end; return o_find(path) end
    Effects.rules_from_state = function(_, class) return class == "ObjectRules_SPEndOfLevel" and in_list or nil end
    local function finish_level()
      sent, logs = {}, {}
      Results.level_results(gap, "Thar He Blows!", false, 1)
      for _, m in ipairs(logs) do if m:find("compare", 1, true) then return m end end
    end
    local line = finish_level()
    check(#sent == 4 and by_name == 0 and line and line:find("at hand", 1, true),
      "...the results screen readable: its gems are sent, and the end-of-level object is not looked up by name")
    in_list = eol
    line = finish_level()
    check(#sent == 4 and by_name == 0 and line and line:find("-> same", 1, true), "...in the level's rules list: compared")
    in_list = { IsValid = eol.IsValid, GetFullName = function() return "X /Test/Older.Rules" end }
    line = finish_level()
    check(#sent == 4 and by_name == 0 and line and line:find("at hand", 1, true), "...another one in the list is not used")
    Effects.rules_from_state = function() error("boom") end
    finish_level()
    check(#sent == 4 and #caught == 1, "...an error while asking for it is logged, and the gems are sent all the same")
    caught = {}
    FindAllOf = function() return {} end
    in_list, Effects.rules_from_state = eol, function() return in_list end
    finish_level()
    check(#sent == 4 and by_name == 0, "...the results screen not readable: the gems come from the list's object, no lookup by name")
    U.find, Effects.rules_from_state = o_find, o_state
  end
  FindAllOf = function() return { bb } end
  Diag.dev_mode = o_dev2
  Diag.dev_mode = false
  sent, logs = {}, {}
  Results.level_results(gap, "Thar He Blows!", false, 1)
  via = false
  for _, m in ipairs(logs) do if m:find("test switch", 1, true) then via = true end end
  check(not via, "...but only in developer mode")
  os.remove(sw)
  Diag.dev_mode = o_dev
  test_objects["/Test/EndOfLevel.Rules"] = nil
  FindAllOf, Results.level_later, Results.level_nsane = o_all, o_later, o_nsane
  Diag.eol_fresh, Diag.eol_rules, Diag.tt_completed = o_fresh, o_rules, o_tt
end

-- time trial: the time comes from the rules object the "completed" call ran on, not the biggest of all copies
-- (seen in a playthrough: Truck Stopped's Gold runs read as 268 s and 151 s, an older copy's times)
do
  local o_all, o_rules = FindAllOf, Diag.tt_rules
  local function ta(t) return { IsValid = function() return true end, GetTimeTrialSaveTime = function() return t end } end
  local own = ta(98.5)
  FindAllOf = function(cls) if cls == "ObjectRules_TimeAttack" then return { ta(268.06), own, ta(150.79) } end end
  test_object("/Test/TimeAttack.Own", own)
  Diag.tt_rules = "/Test/TimeAttack.Own"
  local searched = 0
  local o_find = FindAllOf
  FindAllOf = function(cls) searched = searched + 1; return o_find(cls) end
  local t, from = Results.tt_run_time()
  check(t == 98.5 and from:find("own rules object", 1, true) and searched == 0,
    "time trial: the finished run's own rules object gives the time, with no search of every object (" ..
    tostring(t) .. "; " .. tostring(from) .. "; searches " .. searched .. ")")
  FindAllOf = o_find
  Diag.tt_rules = nil
  t, from = Results.tt_run_time()
  check(t == 0 and from:find("not known", 1, true) and from:find("268.06", 1, true),
    "...not known and several copies have a time: no time is guessed, every time is in the note (" ..
    tostring(t) .. "; " .. tostring(from) .. ")")
  FindAllOf = function(cls) if cls == "ObjectRules_TimeAttack" then return { ta(0), ta(121.4) } end end
  t, from = Results.tt_run_time()
  check(t == 121.4 and from:find("only time", 1, true), "...not known and only one copy has a time: that time (" ..
    tostring(t) .. ")")
  -- the own object still has no time: none taken from another copy (it would be an older run's)
  local slow = ta(0)
  test_object("/Test/TimeAttack.Slow", slow)
  Diag.tt_rules = "/Test/TimeAttack.Slow"
  t, from = Results.tt_run_time()
  check(t == 0 and from:find("no time yet", 1, true), "...the own object has no time yet: 0, not another copy's time")
  -- the finish is tried again (3 tries), then a log line says no relic was sent
  local o_later, o_note = Results.level_later, Results.tt_note
  local later, logs = {}, {}
  local ap = { log = function(m) logs[#logs + 1] = m end }
  Results.level_later = function(_, _, _, f) later[#later + 1] = f end
  Diag.tt_reported, Diag.tt_attempt = false, 7
  Results.tt_finish(ap, 1, 7)
  check(#later == 1 and #logs == 0, "...a finish with no time yet is tried again")
  while #later > 0 do table.remove(later, 1)() end
  check(logs[#logs] and logs[#logs]:find("no usable time could be read after 3 tries", 1, true) ~= nil,
    "...after 3 tries a log line says no relic was sent (" .. tostring(logs[#logs]) .. ")")
  -- the time shows up on the second try: read then, once
  local reads = 0
  slow.GetTimeTrialSaveTime = function() reads = reads + 1; return reads >= 2 and 90.0 or 0 end
  local o_res = Results.time_trial_result
  local results = 0
  Results.time_trial_result = function(a, w)
    local r = o_res(a, w); if r then results = results + 1 end; return r
  end
  later, logs = {}, {}
  Diag.tt_reported = false
  Results.tt_finish(ap, 1, 7)
  while #later > 0 do table.remove(later, 1)() end
  check(results == 1 and Diag.tt_reported == true, "...a time that shows up on a later try is used, once")
  -- a new attempt started: the old finish's tries stop
  later, results = {}, 0
  Diag.tt_reported, reads = false, 0
  Results.tt_finish(ap, 1, 7)
  Diag.tt_attempt = 8
  while #later > 0 do table.remove(later, 1)() end
  check(results == 0 and Diag.tt_reported == false, "...a new attempt stops the old finish's tries")
  Results.time_trial_result, Results.level_later, Results.tt_note = o_res, o_later, o_note
  test_objects["/Test/TimeAttack.Slow"] = nil
  FindAllOf = function(cls) if cls == "ObjectRules_TimeAttack" then return { ta(268.06), own, ta(150.79) } end end
  -- the "completed" hook keeps the object's NAME
  local fn = hooks["/Script/Lava.ObjectRules_TimeAttack:CompletedTimeAttack"]
  local o_delay = ExecuteWithDelay
  ExecuteWithDelay = function() end
  if fn then fn({ get = function() return own end }) end
  ExecuteWithDelay = o_delay
  check(Diag.tt_rules == "/Test/TimeAttack.Own", "...the Time Trial completed hook keeps the rules object's name (" ..
    tostring(Diag.tt_rules) .. ")")
  test_objects["/Test/TimeAttack.Own"] = nil
  FindAllOf, Diag.tt_rules, Diag.tt_completed = o_all, o_rules, false
end

finish()
