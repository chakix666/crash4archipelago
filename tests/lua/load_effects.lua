-- The mod on stand-ins for UE4SS (see standins.lua): extras and traps.
dofile(arg[2] .. "/standins.lua")
local Diag = require("diag")
local Effects, Items, Nitro = require("effects"), require("item_effects"), require("nitro")

-- an effect whose game objects are not loaded yet waits on the list
do
  local o_in, o_delay, o_run, o_save = Effects.in_level, ExecuteWithDelay, Effects.run_effect, nil
  local later, ran_fx = {}, {}
  Effects.in_level = function() return true end
  ExecuteWithDelay = function(ms, fn) later[#later + 1] = fn end
  Effects.run_effect = function(_, name) ran_fx[#ran_fx + 1] = name end
  local eap = { pending_effects = { "Extra Life" }, log = function() end }
  Effects.flushing, Effects.effect_waits = false, 0
  check(not Effects.effect_ready("Extra Life"), "effects: no lives rules loaded = not ready")
  Diag.flush_effects(eap)
  check(#eap.pending_effects == 1 and #ran_fx == 0, "effects: not ready = kept on the list, not run (not lost)")
  for _ = 1, Effects.effect_max_waits + 1 do
    local fn = table.remove(later, 1)
    if fn then fn() end
  end
  check(#eap.pending_effects == 0 and ran_fx[1] == "Extra Life", "effects: after " .. Effects.effect_max_waits ..
    " tries it runs anyway (never stuck on the list)")
  Effects.in_level, ExecuteWithDelay, Effects.run_effect = o_in, o_delay, o_run
  Effects.flushing, Effects.effect_waits = false, 0
end

-- every extra and trap an item can be has an entry that says what it needs and what it does
do
  local without, n = {}, 0
  for _, item in pairs(require("generated_data").items) do
    if item.kind == "filler" or item.kind == "trap" then
      n = n + 1
      local effect = Effects.LIST[item.name]
      if not (effect and effect.run and effect.ready) then without[#without + 1] = item.name end
    end
  end
  check(n > 5 and #without == 0, n .. " extras and traps, each with an entry in item_effects.lua (" .. table.concat(without, ", ") .. ")")
  for name in pairs(Effects.LIST) do
    local found = false
    for _, item in pairs(require("generated_data").items) do if item.name == name then found = true end end
    check(found, "...and the entry " .. name .. " is an item")
  end
end

-- a delayed step that fails is in the log
do
  delayed = {}
  require("util").later(100, function(a, b, c) error("later " .. tostring(a) .. tostring(b) .. tostring(c)) end, 1, nil, 3)
  run_delayed(1)
  check(#caught == 1 and caught[1]:find("later 1nil3", 1, true), "an error in a delayed step is logged, its values passed on")
  caught, delayed = {}, {}
end
-- an error inside the effect queue never leaves "flushing" on until the game restarts
do
  local o_in, o_delay, o_run, o_ready = Effects.in_level, ExecuteWithDelay, Effects.run_effect, Effects.effect_ready
  local later, ran_fx, logs = {}, {}, {}
  Effects.in_level = function() return true end
  ExecuteWithDelay = function(ms, fn) later[#later + 1] = fn end
  Effects.run_effect = function(_, name) ran_fx[#ran_fx + 1] = name end
  Effects.effect_ready = function() error("boom") end
  local eap = { pending_effects = { "Extra Life" }, log = function(m) logs[#logs + 1] = m end }
  Diag.reset_effect_queue()
  Diag.flush_effects(eap)
  check(Effects.flushing == false and #eap.pending_effects == 1 and logs[#logs]:find("stopped at an error: reset", 1, true),
    "effects: an error resets the queue (logged) and the effect stays on the list")
  check(#caught == 1 and caught[1]:find("boom", 1, true), "...and the log says which error")
  caught = {}
  Effects.effect_ready = function() return true end
  Diag.flush_effects(eap)
  check(ran_fx[1] == "Extra Life" and #eap.pending_effects == 0, "...so the next try runs it")
  table.remove(later, 1)() -- the run's next step: the list is empty, so it stops
  check(Effects.flushing == false, "...and the run ends once the list is empty")
  -- a run left over from the last level stops when a new level starts (no two runs at once)
  eap.pending_effects = { "A", "B" }
  ran_fx, later = {}, {}
  Diag.flush_effects(eap)
  check(#ran_fx == 1 and #later == 1, "...a run: the first effect now, the next one 4 s later")
  Diag.reset_effect_queue()
  check(Effects.flushing == false, "...a new level resets the queue")
  Diag.flush_effects(eap)
  check(#ran_fx == 2 and ran_fx[2] == "B", "...the new level's run applies the effect left")
  eap.pending_effects = { "C" }
  table.remove(later, 1)() -- the OLD level's delayed step
  check(#ran_fx == 2, "...the old level's delayed step does nothing (no second run at once)")
  table.remove(later, 1)() -- the new run's step
  check(#ran_fx == 3 and ran_fx[3] == "C", "...the new run carries on")
  Effects.in_level, ExecuteWithDelay, Effects.run_effect, Effects.effect_ready = o_in, o_delay, o_run, o_ready
  Diag.reset_effect_queue()
end

-- issue #1: the lives / Wumpa counters belong to the LEVEL's own rules, not a leftover copy
do
  local function obj(full) return { GetFullName = function() return full end } end
  local pawn = obj("BP_Crash_C /L077/Maps/L077_MASTER.L077_MASTER:PersistentLevel.BP_Crash_C_1")
  check(Effects.level_path(pawn) == "/L077/Maps/L077_MASTER.L077_MASTER:PersistentLevel", "the level path from Crash's name")
  local leftover = obj("ObjectRules_SPPlayerLives_C /Engine/Transient.ObjectRules_SPPlayerLives_C_1")
  local template = obj("ObjectRules_PlayerLives /Script/Lava.Default__ObjectRules_PlayerLives")
  local twin = obj("ObjectRules_BonusPathLives /L077/Maps/L077_MASTER.L077_MASTER:PersistentLevel.BP_GameState_Crash_C_1.ObjectRules_BonusPathLives_2")
  local real = obj("ObjectRules_SPPlayerLives_C /L077/Maps/L077_MASTER.L077_MASTER:PersistentLevel.BP_GameState_Crash_C_1.ObjectRules_SPPlayerLives_C_3")
  local old_level = obj("ObjectRules_SPPlayerLives_C /L062/Maps/L062_MASTER.L062_MASTER:PersistentLevel.BP_GameState_Crash_C_9.ObjectRules_SPPlayerLives_C_4")
  local all = function() return { template, leftover, old_level, twin, real } end
  check(Effects.level_rules(pawn, "ObjectRules_PlayerLives", "SPPlayerLives", all) == real,
    "lives: the level's own SPPlayerLives rules, not a leftover, the template or another level's")
  check(Effects.level_rules(pawn, "ObjectRules_PlayerLives", nil, function() return { leftover, twin } end) == twin,
    "...and with no preference, the first one in this level")
  check(Effects.level_rules(obj("nothing"), "ObjectRules_PlayerLives", nil, all) == nil, "no level: nothing")
end

-- the rules come from the level's own rules list (no search over every object)
do
  local function obj(full, isa)
    return { IsValid = function() return true end, GetFullName = function() return full end,
      IsA = function(_, cls) return cls == isa end }
  end
  local lives_cls = test_object("/Script/Lava.ObjectRules_PlayerLives", { IsValid = function() return true end })
  local wumpa_cls = test_object("/Script/Lava.ObjectRules_Wumpa", { IsValid = function() return true end })
  local twin = obj("ObjectRules_BonusPathLives /L077/x.ObjectRules_BonusPathLives_2", lives_cls)
  local real = obj("ObjectRules_SPPlayerLives_C /L077/x.ObjectRules_SPPlayerLives_C_3", lives_cls)
  local input = obj("TfbCoreObjectRules_Input /L077/x.TfbCoreObjectRules_Input_1", nil)
  local list = { input, twin, real }
  local gs = { IsValid = function() return true end, ActiveObjectRules = {
    ForEach = function(_, fn) for i, r in ipairs(list) do fn(i, { get = function() return r end }) end end } }
  test_object("/Script/Engine.Default__GameplayStatics", { IsValid = function() return true end,
    GetGameState = function() return gs end })
  local searched = 0
  local o_all = FindAllOf
  FindAllOf = function() searched = searched + 1; return {} end
  local pawn = obj("BP_Crash_C /L077/Maps/L077_MASTER.L077_MASTER:PersistentLevel.BP_Crash_C_1")
  check(Effects.level_rules(pawn, "ObjectRules_PlayerLives", "SPPlayerLives") == real and searched == 0,
    "rules: the lives rules come from the level's rules list, nothing searched")
  check(Effects.rules_from_state(pawn, "ObjectRules_PlayerLives") == twin, "...with no preference, the first match")
  check(Effects.level_rules(pawn, "ObjectRules_Wumpa") == nil and searched == 1,
    "...not in the list: the old search is still the fallback")
  -- the player's state comes from the controller, not a search (the Wumpa Bundle's ~60 ms)
  local ps = { IsValid = function() return true end }
  local pc = { IsValid = function() return true end, PlayerState = ps, K2_GetPawn = function() return pawn end }
  local o_first, o_cache, o_gen = FindFirstOf, Effects.level_cache, Diag.ui_level_gen
  local first_calls = 0
  FindFirstOf = function(cls) first_calls = first_calls + 1; if cls == "LavaPlayerController" then return pc end end
  Diag.ui_level_gen = 4242
  Effects.level_cache = { gen = 4242, pc = nil }
  local o_cached = Effects.cached
  Effects.cached = function(_, find, ask) return ask and ask() or find() end -- (no object paths in the test)
  check(Effects.player_state() == ps and first_calls == 1, "player state: from the controller (only the controller found)")
  Effects.cached, FindFirstOf, Effects.level_cache, Diag.ui_level_gen = o_cached, o_first, o_cache, o_gen
  -- the player's controller comes from the game (GetPlayerController with the level's game flow), not a search
  local flow = test_object("/Test/L077.LavaSPGameFlow_1", { IsValid = function() return true end })
  local asked_with
  test_objects["/Script/Engine.Default__GameplayStatics"].GetPlayerController = function(_, ctx, i)
    asked_with = ctx; return i == 0 and pc or nil end
  local o_path = Diag.ui_flow_path
  Diag.ui_flow_path = "/Test/L077.LavaSPGameFlow_1"
  first_calls = 0
  FindFirstOf = function() first_calls = first_calls + 1 end
  check(Diag.find_player_controller() == pc and asked_with == flow and first_calls == 0,
    "player controller: asked from the game with the level's game flow, nothing searched")
  Diag.ui_flow_path = nil
  Diag.find_player_controller()
  check(first_calls == 1, "...no game flow known: the old search is the fallback")
  Diag.ui_flow_path, FindFirstOf = o_path, o_first
  -- level start warm-up: every lookup the effects need is done once, then the effects find them ready
  local o_in, o_pp, o_ps, o_lr, o_c = Effects.in_level, Effects.player_pawn, Effects.player_state, Effects.lives_rules, Effects.cached
  local done = {}
  Effects.in_level = function() return true end
  Effects.player_pawn = function() done.pawn = true; return pawn, pc end
  Effects.player_state = function() done.ps = true end
  Effects.lives_rules = function() done.lives = true end
  Effects.cached = function(key) done[key] = true end
  local wlog
  Diag.warm_level_lookups({ log = function(m) wlog = m end })
  check(done.pawn and done.ps and done.lives and done.wumpa and wlog and wlog:find("level start: lookups", 1, true),
    "level start: the controller, player state, lives and Wumpa rules are looked up once (logged)")
  Effects.in_level, Effects.player_pawn, Effects.player_state, Effects.lives_rules, Effects.cached = o_in, o_pp, o_ps, o_lr, o_c
  FindAllOf = o_all
  test_objects["/Script/Engine.Default__GameplayStatics"] = nil
  test_objects["/Script/Lava.ObjectRules_PlayerLives"], test_objects["/Script/Lava.ObjectRules_Wumpa"] = nil, nil
end

-- what the game hands out itself is asked for on every use: no name is looked up, no object kept
do
  local o_cache, o_gen = Effects.level_cache, Diag.ui_level_gen
  Diag.ui_level_gen, Effects.level_cache = 43, { gen = 43 }
  local thing, searched = { IsValid = function() return true end }, 0
  local function search() searched = searched + 1 end
  check(Effects.cached("y", search, function() return thing end) == thing and searched == 0
    and Effects.level_cache.y == nil, "handed out by the game: nothing searched, no name kept")
  Effects.cached("y", search, function() return nil end)
  check(searched == 1, "...the game has none: searched as before")
  Effects.level_cache, Diag.ui_level_gen = o_cache, o_gen
end

-- objects are found once per level and remembered until the next game flow
do
  local found = 0
  local thing = test_object("/Test/Thing.Thing_1", { IsValid = function() return true end })
  local o_gen = Diag.ui_level_gen
  Diag.ui_level_gen = 41
  Effects.level_cache = { gen = -1 }
  local function find() found = found + 1; return thing end
  Effects.cached("x", find); Effects.cached("x", find); Effects.cached("x", find)
  check(found == 1, "level cache: three uses, one search")
  Diag.ui_level_gen = 42
  Effects.cached("x", find)
  check(found == 2, "...a new level (game flow): searched again")
  thing.IsValid = function() return false end
  local fresh = test_object("/Test/Thing.Thing_2", { IsValid = function() return true end })
  check(Effects.cached("x", function() found = found + 1; return fresh end) == fresh and found == 3,
    "...an object that is no longer valid is searched again")
  check(type(Effects.level_cache.x) == "string", "...only its name is kept, never the object (the crash rule)")
  test_objects["/Test/Thing.Thing_2"] = nil -- the game deleted it: the name finds nothing
  check(Effects.cached("x", function() found = found + 1; return nil end) == nil and found == 4,
    "...a deleted object is simply not found (nothing of it is read)")
  Diag.ui_level_gen = o_gen
  Effects.level_cache = { gen = -1 }
end

-- the new extras and traps (on stand-ins for Crash, his movement, the masks and the lives)
do
  local logs = {}
  local ap = { log = function(t) logs[#logs + 1] = t end }
  local function fake_pawn(addr)
    local p = { scale = { X = 1, Y = 1, Z = 1 } }
    p.CharacterMovement = { MaxWalkSpeed = 250, GravityScale = 1, IsValid = function() return true end }
    p.IsValid = function() return true end
    p.GetAddress = function() return addr end
    p.GetActorScale3D = function(self) return { X = self.scale.X, Y = self.scale.Y, Z = self.scale.Z } end
    p.SetActorScale3D = function(self, v) self.scale = { X = v.X, Y = v.Y, Z = v.Z } end
    return p
  end
  local pawn = fake_pawn(1)
  local pc = { IsValid = function() return true end }
  local later = {}
  local o_pp, o_delay, o_game, o_lib, o_lives = Effects.player_pawn, ExecuteWithDelay, ExecuteInGameThread, Items.mask_lib, Effects.lives_rules
  Effects.player_pawn = function() return pawn, pc end
  ExecuteWithDelay = function(ms, fn) later[#later + 1] = fn end
  ExecuteInGameThread = function(fn) fn() end
  Items.timed = {}
  Effects.run_effect(ap, "Shrink")
  check(math.abs(pawn.scale.X - 0.6) < 1e-6 and math.abs(pawn.CharacterMovement.MaxWalkSpeed - 287.5) < 1e-6,
    "Shrink: smaller (0.6) and a little faster (287.5)")
  Effects.run_effect(ap, "Grow Trap")
  check(math.abs(pawn.scale.X - 1.5) < 1e-6 and math.abs(pawn.CharacterMovement.MaxWalkSpeed - 212.5) < 1e-6,
    "Grow during Shrink: from Crash's normal size (1.5, 212.5), not from the small one")
  do
    local kept = false
    for _, v in pairs(Items.timed.size) do if v == pawn or v == pawn.CharacterMovement then kept = true end end
    check(not kept and type(Items.timed.size.who) == "string", "...who was changed is kept as a text, not as an object")
  end
  later[1]()
  check(math.abs(pawn.scale.X - 1.5) < 1e-6, "...the first timer ends: nothing changes (the newer one is running)")
  later[2]()
  check(pawn.scale.X == 1 and pawn.CharacterMovement.MaxWalkSpeed == 250, "...the last timer ends: Crash is normal again")
  later = {}
  Effects.run_effect(ap, "Low Gravity Trap")
  check(math.abs(pawn.CharacterMovement.GravityScale - Items.LOW_GRAVITY) < 1e-6, "Low Gravity: gravity x" .. Items.LOW_GRAVITY)
  pawn = fake_pawn(2) -- a new level: a new Crash before the 10 s are over
  later[1]()
  check(pawn.CharacterMovement.GravityScale == 1, "...a new level: the new Crash is not touched, nothing undone")
  do -- the old Crash was deleted and the new one lives at the same place in memory: the name tells them apart
    local old, new = fake_pawn(9), fake_pawn(9)
    old.GetFullName = function() return "BP_Crash_C /L1/A.A:PersistentLevel.BP_Crash_C_1" end
    new.GetFullName = function() return "BP_Crash_C /L2/B.B:PersistentLevel.BP_Crash_C_2" end
    check(Effects.is_who(old, Effects.who(old)) and not Effects.is_who(new, Effects.who(old))
      and not Effects.is_who(nil, Effects.who(old)) and not Effects.is_who(old, nil), "...who the player is: place and name")
  end
  -- masks
  local level = 0
  Items.mask_lib = function() return {
    GetAkuMaskPowerLevel = function() return level end,
    GrantAkuAkuMask = function(_, _, l) level = l end,
    RemoveAllAkuMasks = function() level = 0 end } end
  Effects.run_effect(ap, "Aku Aku"); Effects.run_effect(ap, "Aku Aku")
  check(level == 2, "Aku Aku twice: two masks (one level each, like a mask crate)")
  Effects.run_effect(ap, "Aku Aku"); Effects.run_effect(ap, "Aku Aku")
  check(level == 3, "...never above 3 (invincible)")
  Effects.run_effect(ap, "Lose Aku Aku Trap")
  check(level == 0, "Lose Aku Aku: all masks gone")
  Effects.run_effect(ap, "Invincibility")
  check(level == 3, "Invincibility: straight to the third mask")
  -- issue #18: the game says yes but gives no mask (in a vehicle): kept on the list and tried again
  local o_now, o_gen, o_flush, o_save = Diag.now_ms, Diag.ui_level_gen, Diag.flush_effects, ap.save_state
  local clock = 1000
  Diag.now_ms = function() return clock end
  Diag.ui_level_gen = 501
  local flushes = 0
  Diag.flush_effects = function() flushes = flushes + 1 end
  local refuse = true
  level = 0
  Items.mask_lib = function() return {
    GetAkuMaskPowerLevel = function() return level end,
    GrantAkuAkuMask = function(_, _, l) if not refuse then level = l end end,
    RemoveAllAkuMasks = function() level = 0 end } end
  ap.pending_effects, later = {}, {}
  local mlogs = {}
  local o_log = ap.log
  ap.log = function(m) mlogs[#mlogs + 1] = m end
  Effects.crash_wait = nil
  Effects.run_effect(ap, "Aku Aku")
  check(ap.pending_effects[1] == "Aku Aku" and level == 0, "Aku Aku refused by the game: back on the waiting list")
  check(Effects.effect_deferred("Aku Aku") and not Effects.effect_deferred("Wumpa Bundle"),
    "...skipped until its retry time (the other waiting effects are not held up)")
  check(mlogs[#mlogs]:find("did not give the mask", 1, true) ~= nil, "...with a log line")
  later[#later]()
  check(flushes == 1, "...the waiting list is run again after " .. Effects.CRASH_RETRY_MS / 1000 .. " s")
  clock = clock + Effects.CRASH_RETRY_MS + 1
  check(not Effects.effect_deferred("Aku Aku"), "...its time has come: tried again")
  refuse = false
  table.remove(ap.pending_effects, 1)
  Effects.run_effect(ap, "Aku Aku")
  check(level == 1 and #ap.pending_effects == 0 and Effects.crash_wait == nil, "...the next try gives the mask")
  check(mlogs[#mlogs]:find("done after 2 tries", 1, true) ~= nil, "...logged with the number of tries")
  -- refused every time: after CRASH_TRIES_PER_LEVEL tries it waits for the next level
  refuse, level, later = true, 0, {}
  for _ = 1, Effects.CRASH_TRIES_PER_LEVEL do
    ap.pending_effects = {}
    Effects.run_effect(ap, "Aku Aku")
  end
  check(Effects.effect_deferred("Aku Aku") and mlogs[#mlogs]:find("waits for the next level", 1, true) ~= nil,
    "...refused " .. Effects.CRASH_TRIES_PER_LEVEL .. " times: waits for the next level")
  Diag.ui_level_gen = 502
  check(not Effects.effect_deferred("Aku Aku"), "...and is tried at the next level")
  -- already at full power: nothing to wait for
  refuse, level, ap.pending_effects = true, 3, {}
  Effects.crash_wait = nil
  Effects.run_effect(ap, "Aku Aku")
  check(#ap.pending_effects == 0, "...Aku Aku at full power: not kept waiting")
  -- Invincibility refused: kept too
  level = 0
  Effects.run_effect(ap, "Invincibility")
  check(ap.pending_effects[1] == "Invincibility", "...Invincibility refused: kept on the list too")
  -- riding a vehicle: the effects on Crash wait until he is the player again; the others run
  pawn = fake_pawn(3)
  pawn.GetClass = function() return { GetFName = function() return { ToString = function() return "BP_Crash_C" end } end } end
  local crash = pawn
  local mount = fake_pawn(4)
  mount.GetClass = function() return { GetFName = function() return { ToString = function() return "BP_BallMount_C" end } end } end
  pawn = mount
  Effects.crash_wait, ap.pending_effects, later = nil, {}, {}
  Effects.run_effect(ap, "Shrink")
  check(mount.scale.X == 1 and ap.pending_effects[1] == "Shrink" and Effects.effect_deferred("Shrink"),
    "riding a vehicle: Shrink does not touch the vehicle, it waits on the list")
  check(mlogs[#mlogs]:find("Crash is not the player right now", 1, true) ~= nil and
    mlogs[#mlogs]:find("BP_BallMount_C", 1, true) ~= nil, "...with a log line naming what the player is")
  check(Effects.effect_deferred("Low Gravity Trap") and not Effects.effect_deferred("Extra Life") and
    not Effects.effect_deferred("Wumpa Bundle"), "...the other effects on Crash wait too; lives and Wumpa do not")
  ap.pending_effects = {}
  level = 2
  Effects.run_effect(ap, "Lose Aku Aku Trap")
  check(level == 2 and ap.pending_effects[1] == "Lose Aku Aku Trap", "...Lose Aku Aku waits too (masks kept)")
  pawn, clock, ap.pending_effects = crash, clock + Effects.CRASH_RETRY_MS + 1, {}
  check(not Effects.effect_deferred("Shrink"), "...its time comes again")
  Effects.run_effect(ap, "Shrink")
  check(crash.scale.X < 1, "...back on Crash: Shrink shrinks Crash")
  local done = false
  for _, m in ipairs(mlogs) do if m:find("Shrink: done after 3 tries", 1, true) then done = true end end
  check(done and Effects.crash_wait == nil, "...logged with the number of tries")
  check(Effects.on_crash(crash) and Effects.on_crash(fake_pawn(5)), "...Crash, or a pawn whose class is unknown: not blocked")
  -- the 10 s are over while he rides: undone once he is off, not forgotten (he stayed small for good)
  later = { later[#later] }
  pawn = mount
  table.remove(later, 1)()
  check(crash.scale.X < 1 and mount.scale.X == 1 and #later == 1 and Items.timed.size ~= nil,
    "...Shrink ends while he rides: not undone yet, looked at again")
  table.remove(later, 1)()
  pawn = crash
  table.remove(later, 1)()
  check(crash.scale.X == 1 and #later == 0 and Items.timed.size == nil, "...undone once he is off")
  Effects.run_effect(ap, "Shrink")
  pawn, later = mount, { later[#later] }
  table.remove(later, 1)()
  Diag.ui_level_gen = Diag.ui_level_gen + 1
  table.remove(later, 1)()
  check(#later == 0 and Items.timed.size == nil and mount.scale.X == 1, "...another level meanwhile: nothing to undo")
  Items.timed = {}
  Effects.crash_wait, ap.pending_effects, ap.log = nil, {}, o_log
  Diag.now_ms, Diag.ui_level_gen, Diag.flush_effects, ap.save_state = o_now, o_gen, o_flush, o_save
  -- lives
  local lives = 1
  local rules = { IsValid = function() return true end, GetPlayerLives = function() return lives end,
    UpdatePlayerLives = function(_, _, n) lives = lives + n end, UpdateUI = function() end }
  Effects.lives_rules = function() return rules end
  Effects.run_effect(ap, "Lose a Life Trap")
  check(lives == 1, "Lose a Life with 1 life left: skipped (never a game over)")
  lives = 3
  Effects.run_effect(ap, "Lose a Life Trap")
  check(lives == 2, "Lose a Life with 3: 2")
  check(Effects.effect_ready("Shrink") and Effects.effect_ready("Aku Aku") and Effects.effect_ready("Lose a Life Trap"),
    "the new effects are ready when Crash, the masks and the lives are there")
  Effects.player_pawn, ExecuteWithDelay, ExecuteInGameThread, Items.mask_lib, Effects.lives_rules = o_pp, o_delay, o_game, o_lib, o_lives
  Items.timed = {}
end

-- the Nitro Countdown (stand-ins for Crash, the crate count and the timers)
do
  local ap = { log = function() end }
  local pawn = { IsValid = function() return true end, GetAddress = function() return 7 end }
  local pc = { IsValid = function() return true end }
  local scored, total = 5, 100
  local gs = { IsValid = function() return true end, GetScoredCrateCount = function() return scored end,
    GetTotalCrateCount = function() return total end }
  local later, kills = {}, 0
  local o = { Effects.player_pawn, ExecuteWithDelay, ExecuteInGameThread, Effects.kill_player, Diag.ap_say, Diag.ui_level_gen }
  Effects.player_pawn = function() return pawn, pc end
  ExecuteWithDelay = function(ms, fn) later[#later + 1] = fn end
  ExecuteInGameThread = function(fn) fn() end
  Effects.kill_player = function() kills = kills + 1; return true end
  Diag.ap_say = function() end
  Diag.ui_level_gen, Diag.feed_level_over, Nitro.now = 300, false, nil
  test_object("/Test/Level.GameState_1", gs)
  local function fresh() Effects.level_cache = { gen = 300, gamestate = "/Test/Level.GameState_1" } end
  local function tick() local fn = table.remove(later, 1); if fn then fn() end end
  fresh()
  Effects.run_effect(ap, "Nitro Countdown Trap")
  check(Nitro.now and Nitro.now.need == 10 and Nitro.now.left == 30, "Nitro Countdown: break 10 crates in 30 s")
  check(type(Nitro.now.who) == "string" and Nitro.now.pawn == nil, "...Crash is not kept as an object")
  scored = 9; tick()
  check(Nitro.now and Nitro.now.broken == 4 and Nitro.now.left == 29, "...4 crates broken, 29 s left")
  Effects.run_effect(ap, "Nitro Countdown Trap")
  check(Nitro.now.need == 20 and Nitro.now.left == 30, "...a second one: back to 30 s, 20 crates in all")
  scored = 25; tick()
  check(Nitro.now == nil and kills == 0, "...20 crates broken in time: defused, no boom")
  -- Crash on a vehicle: the countdown waits, and goes on when he is off it
  do
    local function named(class, address)
      return { IsValid = function() return true end, GetAddress = function() return address end,
        GetClass = function() return { GetFName = function() return { ToString = function() return class end } end } end }
    end
    local shown, o_pawn = {}, pawn
    test_object("/Script/Lava.Default__LavaUIFunctionLibrary", { IsValid = function() return true end,
      HudTimerShow = function(_, _, t) shown[#shown + 1] = "show " .. t end,
      HudTimerHide = function() shown[#shown + 1] = "hide" end, HudTimerUpdateTime = function() end })
    scored, later = 5, {}
    Effects.run_effect(ap, "Nitro Countdown Trap")
    tick()
    pawn = named("BP_CL13389_BallMount_C", 8)
    tick(); tick(); tick()
    check(Nitro.now and Nitro.now.left == 29 and kills == 0 and table.concat(shown, ", ") == "show 30.0, hide",
      "Nitro while riding: the time stands still, the timer is hidden once (" .. table.concat(shown, ", ") .. ")")
    scored = 9; tick()
    check(Nitro.now.broken == 4, "...crates broken meanwhile count")
    pawn = named("BP_Crash_C", 9)
    tick()
    check(Nitro.now and Nitro.now.left == 28 and shown[#shown] == "show 29.0", "...off it: it goes on, shown again")
    pawn = named("BP_Crash_C", 10)
    tick()
    check(Nitro.now == nil and kills == 0, "...another Crash without a ride (a new screen): stopped, as before")
    pawn, later = o_pawn, {}
    test_objects["/Script/Lava.Default__LavaUIFunctionLibrary"] = nil
  end
  -- a second one never asks for more crates than the level still has
  scored, total = 85, 100; later = {}
  Effects.run_effect(ap, "Nitro Countdown Trap")
  Effects.run_effect(ap, "Nitro Countdown Trap")
  check(Nitro.now.need == 15, "a second one with 15 crates left: 15 in all, not 20")
  later = {}; ap.pending_effects = nil; Nitro.now = nil
  scored, total = 90, 100
  Effects.run_effect(ap, "Nitro Countdown Trap")
  Nitro.now.left = 12
  Effects.run_effect(ap, "Nitro Countdown Trap")
  check(Nitro.now.need == 10 and Nitro.now.left == 12 and ap.pending_effects and ap.pending_effects[1] == "Nitro Countdown Trap",
    "...none to spare: the running one carries on as it was, the new one waits for the next level")
  ap.pending_effects, Nitro.defer_gen, Nitro.now = nil, nil, nil
  scored, total = 25, 100; later = {}
  -- readiness: Nitro waits for the crate count, Low Gravity for the movement part
  do
    local o_cache = Effects.level_cache
    Effects.level_cache = { gen = 300 }
    local o_ffo = FindFirstOf
    FindFirstOf = function(c) if c == "LavaGameState" then return nil end return o_ffo(c) end
    check(not Effects.effect_ready("Nitro Countdown Trap"), "Nitro Countdown waits while there is no crate count (not skipped)")
    FindFirstOf = o_ffo
    Effects.level_cache = o_cache
    local mv = pawn.CharacterMovement
    pawn.CharacterMovement = nil
    check(not Effects.effect_ready("Low Gravity Trap"), "Low Gravity waits while Crash has no movement part")
    pawn.CharacterMovement = mv
  end
  -- time runs out
  later = {}
  Effects.run_effect(ap, "Nitro Countdown Trap")
  for _ = 1, 30 do tick() end
  check(Nitro.now == nil and kills == 1, "time is up: boom (Nitro)")
  -- the level changes while it runs
  later = {}
  Effects.run_effect(ap, "Nitro Countdown Trap")
  Diag.ui_level_gen = 301; fresh(); Effects.level_cache.gen = 301
  tick()
  check(Nitro.now == nil and kills == 1, "a new level while it runs: stopped, no boom")
  -- Crash dies anyway (the game's death hook): stopped at once, and the feed says so
  Diag.ui_level_gen = 300; fresh(); later = {}
  local said = {}
  Diag.ap_say = function(text) said[#said + 1] = text end
  Effects.run_effect(ap, "Nitro Countdown Trap")
  Diag.tt_active = true
  local death = hooks["/Script/Lava.ObjectRules_PlayerDeaths:OnPlayerDied"]
  if death then death({}) end
  check(death ~= nil and Nitro.now == nil and kills == 1, "Crash dies anyway: stopped at once")
  check(said[#said] == "Nitro stopped: Crash died", "...the feed says it was stopped")
  check(Diag.tt_active == false, "dying cancels a time trial: the next Nitro Countdown uses the timer again")
  Diag.ap_say = function() end
  -- (the backup: a death the hook missed is still seen on the next second)
  later = {}
  Effects.run_effect(ap, "Nitro Countdown Trap")
  Diag.death_count = (Diag.death_count or 0) + 1
  tick()
  check(Nitro.now == nil and kills == 1, "a death seen on the next second: stopped too")
  -- a time trial: the countdown is text in the feed, the game's clock is never touched
  do
    local says, timer_calls = {}, 0
    local o_tt, o_sfo, o_rules = Nitro.in_time_trial, StaticFindObject, Effects.level_rules
    Nitro.in_time_trial = function() return true end
    -- the time trial rules: their frozen time grows as crates are broken
    local frozen, rule_lookups = 0, 0
    local ta = test_object("/Test/Level.TimeAttack_1",
      { IsValid = function() return true end, GetTotalTimeTrialPauseTime = function() return frozen end })
    Effects.level_rules = function(_, class)
      if class == "ObjectRules_TimeAttack" then rule_lookups = rule_lookups + 1; return ta end
      return o_rules(_, class)
    end
    StaticFindObject = function(path)
      if path:find("LavaUIFunctionLibrary", 1, true) then
        timer_calls = timer_calls + 1
        local function nothing() end
        return { IsValid = function() return true end, HudTimerShow = nothing, HudTimerHide = nothing,
          HudTimerUpdateTime = nothing }
      end
      return o_sfo(path)
    end
    Diag.ap_say = function(text) says[#says + 1] = text end
    later = {}; Nitro.now = nil
    Effects.run_effect(ap, "Nitro Countdown Trap")
    check(Nitro.now and Nitro.now.time_trial == true, "time trial: the countdown knows it is in a time trial")
    for _ = 1, 5 do tick() end
    check(timer_calls == 0, "...the game's timer (the time trial clock) is never touched")
    check(says[#says] == "Nitro! 25 s, 10 s of freeze to go", "...every 5 s a feed line says the time and freeze left")
    for _ = 1, 25 do tick() end
    check(Nitro.now == nil and kills == 2 and timer_calls == 0, "...time up: boom, still without touching the clock")
    check(rule_lookups == 1, "...the time trial rules are found once, not every second (no lag)")
    -- the time trial rules not found when it starts, 7 s already frozen: the
    -- first read is the start, so those 7 s do not count
    do
      local o_lr = Effects.level_rules
      Effects.level_rules = function() return nil end
      later = {}; frozen = 7
      Effects.run_effect(ap, "Nitro Countdown Trap")
      check(Nitro.now.freeze_start == nil, "time trial rules not found yet: no start value")
      Effects.level_rules = o_lr
      for _ = 1, 5 do tick() end
      check(Nitro.now and Nitro.now.freeze_start == 7 and Nitro.now.frozen == 0,
        "...the first read (7 s) is the start, the time frozen before the trap does not count")
      Nitro.now = nil; later = {}; frozen = 0
    end
    -- crates freeze the clock: 10 s of freeze defuses it
    later = {}; says = {}
    Effects.run_effect(ap, "Nitro Countdown Trap")
    frozen = 3; tick()
    check(Nitro.now and Nitro.now.frozen == 3, "time trial: 3 s frozen by crates counts")
    Effects.run_effect(ap, "Nitro Countdown Trap")
    check(Nitro.now.freeze_need == 20 and says[#says] == "Another Nitro! 17 s of freeze to go, 30 seconds",
      "...a second one: 10 s more freeze needed")
    frozen = 23; tick()
    check(Nitro.now == nil and kills == 2 and says[#says] == "Nitro defused!", "...20 s frozen: defused, no boom")
    -- the clock picked up while a countdown runs on the timer: it moves to the feed at once
    Nitro.in_time_trial = o_tt
    Diag.tt_active = false; later = {}; says = {}
    Effects.run_effect(ap, "Nitro Countdown Trap")
    check(Nitro.now and not Nitro.now.time_trial and timer_calls > 0, "a normal run: the countdown uses the timer")
    tick()
    local calls_before = timer_calls
    Diag.tt_active = true
    tick()
    check(Nitro.now.time_trial == true and timer_calls == calls_before,
      "...the time trial clock picked up: it moves to the feed and stops touching the timer")
    check(says[#says] == "Nitro! 29 s, 10 s of freeze to go", "...and the feed says the time left at once")
    for _ = 1, 30 do tick() end
    check(Nitro.now == nil and kills == 3 and timer_calls == calls_before, "...time up: boom, the clock left alone")
    Diag.tt_active = false
    StaticFindObject, Effects.level_rules = o_sfo, o_rules
    Diag.ap_say = function() end
  end
  -- no crates left
  scored, total = 100, 100; later = {}
  Effects.run_effect(ap, "Nitro Countdown Trap")
  check(Nitro.now == nil and #later == 0, "no crates left in the level: no countdown here")
  check(ap.pending_effects and ap.pending_effects[1] == "Nitro Countdown Trap" and Effects.effect_deferred("Nitro Countdown Trap"),
    "...it goes back on the list and waits for another level (polish: not wasted)")
  -- the list runs the effects behind it now and keeps the Nitro for the next level
  do
    local ran = {}
    local o_in, o_ready, o_run = Effects.in_level, Effects.effect_ready, Effects.run_effect
    Effects.in_level = function() return true end
    Effects.effect_ready = function() return true end
    Effects.run_effect = function(_, name) ran[#ran + 1] = name end
    ap.pending_effects = { "Nitro Countdown Trap", "Wumpa Bundle" }
    later = {}; Effects.flushing = false
    Diag.flush_effects(ap)
    while #later > 0 do tick() end
    check(ran[1] == "Wumpa Bundle" and #ran == 1 and ap.pending_effects[1] == "Nitro Countdown Trap",
      "...the effects behind it still run in this level; the Nitro stays on the list")
    Diag.ui_level_gen = 302
    check(not Effects.effect_deferred("Nitro Countdown Trap"), "...and runs again at the next level")
    Diag.ui_level_gen = 300
    Effects.in_level, Effects.effect_ready, Effects.run_effect = o_in, o_ready, o_run
    ap.pending_effects, Nitro.defer_gen, Effects.flushing = nil, nil, false
  end
  -- feed lines when an effect does nothing, ends, or waits
  do
    local said = {}
    Diag.ap_say = function(text) said[#said + 1] = text end
    check(Effects.effect_label("Low Gravity Trap") == "Low Gravity" and Effects.effect_label("Shrink") == "Shrink",
      "feed names drop ' Trap'")
    Effects.effect_say("Low Gravity wore off")
    check(said[#said] == "Low Gravity wore off", "effect_say writes to the feed")
    Diag.ap_say = function() end
  end
  Effects.player_pawn, ExecuteWithDelay, ExecuteInGameThread, Effects.kill_player, Diag.ap_say, Diag.ui_level_gen = o[1], o[2], o[3], o[4], o[5], o[6]
  Effects.level_cache, Nitro.now = { gen = -1 }, nil
end

finish()
