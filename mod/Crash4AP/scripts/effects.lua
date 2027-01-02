-- EFFECTS AND DEATHS: death detection (DeathLink out), killing Crash (DeathLink in), the waiting list of received extras
-- and traps, finding the player and the level's rules, the lives reset at a seed's first level. What each extra and trap
-- does is in item_effects.lua. Part of the game-side mod; core.lua loads it.
local Diag = require("diag")
-- (This file's own names live in its own table, Effects; tests reach them through require("effects"). On the shared
-- table, for other files: Diag.apply_effect, Diag.by_path, Diag.death_count, Diag.death_hooks, Diag.deathlink_kill,
-- Diag.find_player_controller, Diag.flush_effects, Diag.obj_path, Diag.reset_effect_queue, Diag.reset_lives_once,
-- Diag.warm_level_lookups.)
local Effects = {}
local U = require("util")
local valid = U.valid


-- DEATHS. The game's GameEvent_PlayerDied hook never fires; the death rule's OnPlayerDied does, once per death. The other
-- hooks here only log (lines start with [death]).
function Diag.death_hooks(AP)
  if Effects.death_hooked then return end
  Effects.death_hooked = true
  local res = {}
  for _, path in ipairs({ "/Script/Lava.ObjectRules_PlayerDeaths:OnPlayerDied",
      "/Script/Lava.ObjectRules_PlayerLives:OnPlayerDied", "/Script/Lava.LavaGameMode:GameEvent_PlayerRespawn",
      "/Script/Lava.LavaGameMode:RespawnPlayer", "/Script/Lava.ObjectRules_PlayerLives:UpdatePlayerLives" }) do
    local name = path:match("%.([%w_]+:[%w_]+)$")
    local is_death = name == "ObjectRules_PlayerDeaths:OnPlayerDied"
    local ok = pcall(RegisterHook, path, function(self)
      -- DEATHS: the death rule's OnPlayerDied runs once per death. Tell the client (it
      -- sends a DeathLink only when death_link is on). A death the mod caused itself (a received DeathLink) is
      -- not reported back (AP.death_is_ours: a window of a few seconds after the kill, see main.lua).
      if is_death then
        Diag.death_count = (Diag.death_count or 0) + 1
        -- dying cancels a time trial (docs/FINDING_HOOKS.md, "Reading the game"), so a Nitro Countdown after that
        -- must not go to the feed as if the time trial still ran
        Diag.tt_active = false
        -- a running Nitro Countdown stops at once when Crash dies of something else (its own boom ends it first)
        if Diag.nitro_died then U.guard(Diag.nitro_died, AP) end
        if AP.death_is_ours and AP.death_is_ours() then
          AP.log("[death] Crash died (caused by a received DeathLink: not sent back)")
        else
          AP.log("[death] Crash died")
          if AP.died then AP.died() end
        end
      end
    end)
    res[#res + 1] = name .. "=" .. tostring(ok)
  end
  AP.log("[death] hooks: " .. table.concat(res, " "))
end
-- KILL CRASH (for a received DeathLink and the Nitro Trap). Tried and failed: the console command
-- KillMe (not in the released game), the character's ApplyMaxDamage() / SetActorHealth(0) (Crash has no health:
-- -1/-1, every hit is lethal). Now: the combat library's KillPlayer(controller, instigator, victim, damage type),
-- the same kind of call the game's hazards make. The damage type picks the death:
--   nitro: /CharacterCommon/Data/DT_NitroDamage.DT_NitroDamage_C
--   fall:  /DeathSequences/Data/DamageData_Generic/DT_FallToDeath.DT_FallToDeath_C
-- (paths from the UE4SS object dump; Ctrl+J is UE4SS's own "dump all objects" key, so it is not used)
Effects.kill_damage_types = {
  nitro = "/CharacterCommon/Data/DT_NitroDamage.DT_NitroDamage_C",
  fall = "/DeathSequences/Data/DamageData_Generic/DT_FallToDeath.DT_FallToDeath_C",
}
-- REMEMBERED PER LEVEL (effects made the game stutter). Finding an object searches every object in
-- the game (FindFirstOf / FindAllOf), which costs a frame inside a level (see the finding: "searches only
-- on the map"). Each effect did several. Now each object is found once per level and remembered until the next
-- game flow (level, restart, map, menu: Diag.ui_level_gen changes).
-- Only the object's NAME is kept, never the object (crash reports / 12-01: reading an object the game
-- had deleted crashed inside UE4SS). Each use looks the name up (StaticFindObject: a direct lookup, not a search),
-- which simply finds nothing once the object is gone.
-- But the first lookup of each name costs ~0.2 s, a freeze. What the game hands out itself needs no name at all: `ask`
-- is such a question (the controller, its state, the level's rules, the game state), put to the game on every use.
Effects.level_cache = { gen = -1 }
-- an object's path (its full name without the class in front), and the object for a path (nil when gone)
-- (one way to look a game object up by name, util.lua's, so the slow-lookup timing and the kept-widget guards apply
-- everywhere; these two names stay for the files that use them)
Diag.obj_path = U.path_of
Diag.by_path = U.find
function Effects.cached(key, find, ask)
  local given = ask and ask()
  if valid(given) then return given end
  local c = Effects.level_cache
  local gen = Diag.ui_level_gen or 0
  if c.gen ~= gen then c = { gen = gen }; Effects.level_cache = c end
  local o = Diag.by_path(c[key])
  if o then return o end
  o = find()
  if not valid(o) then c[key] = nil; return nil end
  c[key] = Diag.obj_path(o)
  return o
end
local GAMEPLAY_STATICS = "/Script/Engine.Default__GameplayStatics"
-- The player's controller: the game hands it out (GameplayStatics GetPlayerController) given any object of the level,
-- here the level's game flow (its path is kept when the game creates it, ui_common.lua). FindFirstOf would search the
-- game's objects (~60 ms the first time in each level), so it is only the fallback.
function Effects.ask_controller()
  local t0 = Diag.now_ms and Diag.now_ms()
  local flow = Diag.by_path(Diag.ui_flow_path)
  local t1 = Diag.now_ms and Diag.now_ms()
  local pc
  if flow then pcall(function() pc = StaticFindObject(GAMEPLAY_STATICS):GetPlayerController(flow, 0) end) end
  if valid(pc) then
    -- (where the time goes: the game flow by name, or the game's call)
    Effects.rules_note("PlayerController",
      string.format("from the level's game flow (flow by name %.0f ms, call %.0f ms)",
      (t1 or 0) - (t0 or 0), (Diag.now_ms and t1) and Diag.now_ms() - t1 or -1), t0)
    return pc
  end
end
function Diag.find_player_controller()
  local t0 = Diag.now_ms and Diag.now_ms()
  local pc = Effects.ask_controller()
  if pc then return pc end
  Effects.rules_note("PlayerController", "searched", t0)
  return FindFirstOf("LavaPlayerController")
end
-- The level's game state, from any object of the level.
function Effects.ask_game_state(of)
  local gs
  pcall(function() gs = StaticFindObject(GAMEPLAY_STATICS):GetGameState(of) end)
  return valid(gs) and gs or nil
end
function Effects.player_pawn()
  local pc = Effects.cached("pc", Diag.find_player_controller, Effects.ask_controller)
  if not valid(pc) then return nil, nil end
  local pawn
  pcall(function() pawn = pc:K2_GetPawn() end)
  if not valid(pawn) then pcall(function() pawn = pc.Pawn end) end
  return pawn, pc
end
-- kind = "nitro" or "fall". Returns true when the game accepted the call.
function Effects.kill_player(AP, kind)
  local pawn, pc = Effects.player_pawn()
  if not (valid(pawn) and valid(pc)) then AP.log("[death] kill: no player character (in a level?)"); return false end
  local lib = StaticFindObject("/Script/TfbCombat.Default__TfbCombatFunctionLibrary")
  local dt = StaticFindObject(Effects.kill_damage_types[kind] or Effects.kill_damage_types.nitro)
  if not valid(lib) then AP.log("[death] kill: combat library not found"); return false end
  if not valid(dt) then AP.log("[death] kill: damage type " .. tostring(kind) .. " not loaded"); return false end
  local ok, err = pcall(function() lib:KillPlayer(pc, pawn, pawn, dt) end)
  AP.log("[death] kill (" .. tostring(kind) .. "): KillPlayer " .. tostring(ok) .. (ok and "" or (" " .. tostring(err))))
  return ok
end

-- RECEIVED EFFECTS (extras and traps; what each one does: item_effects.lua).
-- Effects need Crash in a level. Received on the map (or while loading), they wait and are applied one by one,
-- a few seconds into the next level. (Kept over a game restart: EFFECT lines in lua_state.txt.)
-- (the waiting list is AP.pending_effects: main.lua keeps it in lua_state.txt, so it survives a game restart)

-- THE LEVEL'S OWN RULES (GitHub issue #1): the lives counter on screen belongs
-- to the level's own lives rules (ObjectRules_SPPlayerLives_C inside the level's game state). Leftover copies from
-- earlier levels sit in /Engine/Transient and a "Default__" template exists too; FindFirstOf finds those, and a life
-- added or taken there never reaches the counter until the next change. So: the rules object whose full name holds the
-- map path of the level Crash is in. Looked up fresh each time (never kept: a level change frees it).
function Effects.level_path(pawn)
  local full = ""
  pcall(function() full = pawn:GetFullName() end)
  return full:match("^%S+%s+(.-:PersistentLevel)") or ""
end
-- FAST WAY: the level's game state lists its active rules (ATfbCoreGameState.ActiveObjectRules, from the game's class
-- dump). Reading that short list replaces FindAllOf, which walks every object in the game and froze the game for
-- ~150 ms on the first extra of a level. nil = not found there.
-- class: the rules class without its package (all are in /Script/Lava).
function Effects.rules_from_state(pawn, class, prefer)
  local gs, cls = Effects.ask_game_state(pawn), nil
  if not gs then return nil end
  pcall(function() cls = StaticFindObject("/Script/Lava." .. class) end)
  if not valid(cls) then return nil end
  local first, found
  pcall(function()
    gs.ActiveObjectRules:ForEach(function(_, item)
      if found then return end
      local r
      pcall(function() r = item:get() end)
      local is = false
      pcall(function() is = valid(r) and r:IsA(cls) end)
      if is then
        local full = ""
        pcall(function() full = r:GetFullName() end)
        if not prefer or full:find(prefer, 1, true) then found = r else first = first or r end
      end
    end)
  end)
  return found or first
end
-- One log line per level and rules class: which way was used and how long it took.
function Effects.rules_note(class, how, t0)
  local key = tostring(Diag.ui_level_gen) .. class
  Effects.rules_noted = Effects.rules_noted or {}
  if Effects.rules_noted[key] or not (Diag.AP and Diag.AP.log) then return end
  Effects.rules_noted[key] = true
  Diag.AP.log(string.format("[rules] %s: %s (%.0f ms)", class, how, (Diag.now_ms and t0) and Diag.now_ms() - t0 or -1))
end
-- prefer: a class name containing this text first (e.g. "SPPlayerLives" over its twin "BonusPathLives")
-- find_all: only for the tests (a stand-in for FindAllOf; skips the fast way)
function Effects.level_rules(pawn, class, prefer, find_all)
  local t0 = Diag.now_ms and Diag.now_ms()
  if not find_all then
    local r = Effects.rules_from_state(pawn, class, prefer)
    if r then Effects.rules_note(class, "from the level's rules list", t0); return r end
  end
  local path = Effects.level_path(pawn)
  if path == "" then return nil end
  if not find_all then Effects.rules_note(class, "not in the level's rules list: searched every object", t0) end
  local first
  for _, r in ipairs((find_all or FindAllOf)(class) or {}) do
    local full = ""
    pcall(function() full = r:GetFullName() end)
    if full:find(path, 1, true) and not full:find("Default__", 1, true) then
      if not prefer or full:find(prefer, 1, true) then return r end
      first = first or r
    end
  end
  return first
end
function Effects.rules(pawn, key, class, prefer)
  return Effects.cached(key, function() return Effects.level_rules(pawn, class, prefer) end, function()
    local t0 = Diag.now_ms and Diag.now_ms()
    local r = Effects.rules_from_state(pawn, class, prefer)
    if r then Effects.rules_note(class, "from the level's rules list", t0) end
    return r
  end)
end
function Effects.lives_rules(pawn)
  return Effects.rules(pawn, "lives", "ObjectRules_PlayerLives", "SPPlayerLives")
end
function Effects.wumpa_rules(pawn) return Effects.rules(pawn, "wumpa", "ObjectRules_Wumpa") end
-- The player's state (Wumpa count) straight from the controller (APlayerController.PlayerState). FindFirstOf would
-- search the game's objects (~60 ms on the first Wumpa Bundle of a level), so it is only the fallback.
function Effects.player_state()
  return Effects.cached("ps", function()
    Effects.rules_note("PlayerState", "not on the controller: searched")
    return FindFirstOf("LavaPlayerState")
  end, function()
    local t0 = Diag.now_ms and Diag.now_ms()
    local _, pc = Effects.player_pawn()
    local ps
    pcall(function() ps = pc.PlayerState end)
    if valid(ps) then Effects.rules_note("PlayerState", "from the player's controller", t0) end
    return ps
  end)
end
-- Change the lives by n on the level's own rules and redraw the counter. Returns before, after (nil when the level
-- has no lives: Modern mode, or no level).
function Effects.change_lives(pawn, pc, n)
  local rules = Effects.lives_rules(pawn)
  if not valid(rules) then return nil end
  local before, after
  pcall(function() before = tonumber(rules:GetPlayerLives(pc)) end)
  pcall(function() rules:UpdatePlayerLives(pc, n, false) end)
  pcall(function() rules:UpdateUI(pc, false) end)
  pcall(function() after = tonumber(rules:GetPlayerLives(pc)) end)
  return before, after
end
-- LEVEL START WARM-UP: the first game calls of a level cost ~50 ms however the objects are found. Doing every lookup
-- the effects need once at level start (with the mod's other level start work) means the first extra or trap of a level
-- finds them ready instead of stalling play. Cached per level.
-- Then each kept NAME (only what the game did not hand out itself: normally none) is looked up once more, one every Effects.warm_name_ms: the FIRST lookup of a name costs
-- ~170 ms (the second costs nothing), and an extra or trap paid it in play (Wumpa Drain Trap: 352 ms, Extra Life:
-- 182 ms; the third item onwards under 25 ms). Paid here, it falls in the level's intro.
Effects.warm_name_ms = 400
Effects.warm_names = { "pc", "ps", "lives", "wumpa" }
Effects.warm_start_ms = 4500 -- (after the level start, see core.lua)
-- The extras and traps that arrived during loading are applied by the warm-up's LAST step, so even the first of
-- them finds every name looked up already (a timer set for the same moment ran before the last lookups: the
-- steps' delays add up). If the warm-up cannot run (no player yet), a later safety timer applies them.
Effects.warm_safety_ms = 9000
function Diag.warm_level_lookups(AP)
  if not Effects.in_level() then return end
  local t0 = Diag.now_ms and Diag.now_ms()
  local pawn, pc = Effects.player_pawn()
  if not (valid(pawn) and valid(pc)) then return end
  if AP and AP.log then AP.log("[rules] level start: the player is " .. Effects.pawn_class(pawn)) end
  Effects.player_state()
  Effects.lives_rules(pawn)
  Effects.wumpa_rules(pawn)
  if AP and AP.log and t0 then
    AP.log(string.format("[rules] level start: lookups for the effects done in %.0f ms", Diag.now_ms() - t0))
  end
  local gen, times, i = Effects.level_cache.gen, {}, 0
  local function step()
    if Effects.level_cache.gen ~= gen then return end -- a new level: its own warm-up does it
    i = i + 1
    local key = Effects.warm_names[i]
    if not key then
      if AP and AP.log then
        AP.log("[rules] level start: names looked up once (" .. (#times > 0 and table.concat(times, ", ") or "none needed") .. ")")
        if #(AP.pending_effects or {}) > 0 then
          AP.log("[rules] level start: warm-up over, applying the items that came while loading")
        end
      end
      if AP then U.guard(Diag.flush_effects, AP) end
      return
    end
    local path = Effects.level_cache[key]
    if path then
      local t = Diag.now_ms and Diag.now_ms()
      Diag.by_path(path)
      times[#times + 1] = string.format("%s %.0f ms", key, (t and Diag.now_ms() - t) or -1)
    end
    U.later(Effects.warm_name_ms, step)
  end
  U.later(Effects.warm_name_ms, step)
end
-- Redraw the Wumpa counter (shows the new count at once).
function Effects.wumpa_redraw(pawn, pc)
  -- only the level's own rules are kept for the level; the plain search is a fallback for this one call (it can
  -- find a leftover copy, as with the lives rules)
  local rules = Effects.wumpa_rules(pawn)
  if not valid(rules) then
    rules = FindFirstOf("ObjectRules_Wumpa")
    if Diag.AP and Diag.AP.log then Diag.AP.log("[effect] Wumpa counter: the level's own rules not found, used a plain search") end
  end
  return valid(rules) and pcall(function() rules:UpdateUI(pc, pawn, pawn, 0) end)
end
-- A short line in the message feed about an effect (polish: say when an effect ends, does nothing or
-- waits, so it never looks broken). Plain white: the coloured lines are the received items themselves.
function Effects.effect_say(text, colour)
  if Diag.ap_say then U.guard(Diag.ap_say, text, colour or "white") end
end
-- WHO the player is, as a text that can be kept (the crash rule: not the object): where it lives in memory and its name.
-- Effects.is_who tells later whether the player now is still the same one.
function Effects.who(pawn)
  local address
  pcall(function() address = pawn:GetAddress() end)
  local path = U.path_of(pawn)
  return (address or path) and (tostring(address) .. " " .. tostring(path)) or nil
end
function Effects.is_who(pawn, who) return who ~= nil and valid(pawn) and Effects.who(pawn) == who end
-- the name shown in the feed: the item name without " Trap"
function Effects.effect_label(name) return (tostring(name):gsub(" Trap$", "")) end
-- WHEN CRASH IS NOT THE PLAYER (issue #18). While riding a vehicle the player controller's pawn is the vehicle
-- (`BP_CL13389_BallMount_C`), not Crash: a mask given to it is lost, a Shrink would shrink the vehicle. So the
-- effects that act on Crash himself (needs_crash in item_effects.lua) do not run while the pawn's class names a vehicle
-- (Effects.VEHICLE_CLASSES). If one does, or if the game gave no mask (a vehicle not on the list yet: the log names
-- it, see the level start line too), the item goes back on the waiting list and is tried again
-- every CRASH_RETRY_MS in this level; after CRASH_TRIES_PER_LEVEL tries it waits for the next level. The other
-- waiting effects are not held up (Effects.effect_deferred skips it until its time).
Effects.CRASH_RETRY_MS = 5000
Effects.CRASH_TRIES_PER_LEVEL = 24 -- (2 minutes)
Effects.crash_wait = nil -- { gen = the level visit, tries = n, until_ms = not before }
function Effects.pawn_class(pawn)
  local c = "?"
  pcall(function() c = pawn:GetClass():GetFName():ToString() end)
  return c
end
-- Parts of the class names of the vehicles seen so far (a plain find, not a pattern).
Effects.VEHICLE_CLASSES = { "Mount" }
-- Is the player Crash (or the level's own character) now, not a vehicle?
function Effects.on_crash(pawn)
  local c = Effects.pawn_class(pawn)
  for _, part in ipairs(Effects.VEHICLE_CLASSES) do
    if c:find(part, 1, true) then return false end
  end
  return true
end
function Effects.crash_defer(AP, name, pawn, why)
  local gen = Diag.ui_level_gen
  local w = Effects.crash_wait
  if not (w and w.gen == gen) then w = { gen = gen, tries = 0 }; Effects.crash_wait = w end
  w.tries = w.tries + 1
  AP.pending_effects = AP.pending_effects or {}
  table.insert(AP.pending_effects, name)
  if AP.save_state then U.guard(AP.save_state) end
  if w.tries >= Effects.CRASH_TRIES_PER_LEVEL then
    w.until_ms = math.huge
    AP.log("[effect] " .. name .. ": " .. why .. " after " .. w.tries .. " tries in this level (player: " ..
      Effects.pawn_class(pawn) .. "): waits for the next level")
    Effects.effect_say(Effects.effect_label(name) .. " waits for the next level")
    return
  end
  w.until_ms = Diag.now_ms() + Effects.CRASH_RETRY_MS
  if w.tries == 1 then
    AP.log("[effect] " .. name .. ": " .. why .. " (player: " .. Effects.pawn_class(pawn) ..
      "): kept on the list, tried again every " .. Effects.CRASH_RETRY_MS / 1000 .. " s")
    Effects.effect_say(Effects.effect_label(name) .. ": not possible right now, trying again")
  end
  U.later(Effects.CRASH_RETRY_MS + 100, function()
    if Diag.ui_level_gen == gen then U.guard(Diag.flush_effects, AP) end
  end)
end
function Effects.crash_done(AP, name)
  local w = Effects.crash_wait
  if w and w.gen == Diag.ui_level_gen and w.tries > 0 then
    AP.log("[effect] " .. name .. ": done after " .. (w.tries + 1) .. " tries")
  end
  Effects.crash_wait = nil
end
function Effects.in_level()
  if Diag.on_map() then return false end
  local pawn = Effects.player_pawn()
  return valid(pawn)
end
-- THE EFFECTS BY ITEM NAME, filled by item_effects.lua:
--   run(AP, name, pawn, pc)   do it
--   ready(pawn, pc)           is what it needs there? nil when it is, else what is missing ("lives not loaded yet")
--   needs_crash               it acts on Crash himself: not while he rides something
--   done_itself               run says when it is done (Effects.crash_done): it may still have to wait
--   deferred()                true: not in this level, the ones behind it go first
Effects.LIST = {}
function Effects.effect_deferred(name)
  local effect = Effects.LIST[name]
  if not effect then return false end
  local w = effect.needs_crash and Effects.crash_wait
  if w and w.gen == Diag.ui_level_gen and w.until_ms ~= nil and Diag.now_ms() < w.until_ms then return true end
  return effect.deferred ~= nil and effect.deferred()
end
function Effects.run_effect(AP, name)
  local pawn, pc = Effects.player_pawn()
  local effect = Effects.LIST[name]
  if not effect then return AP.log("[effect] " .. tostring(name) .. ": no effect for this item") end
  if effect.needs_crash then
    if not Effects.on_crash(pawn) then
      return Effects.crash_defer(AP, name, pawn, "Crash is not the player right now (riding something?)")
    end
    if not effect.done_itself then Effects.crash_done(AP, name) end
  end
  effect.run(AP, name, pawn, pc)
end
-- Is the game ready for this effect (the objects it needs exist)? An effect taken off the list that then fails
-- (say, the lives rules are not loaded yet) would be lost, so it waits for them a little. Only "not there yet" waits:
-- once an effect has RUN it is never run again, even if it reported an error (it may have worked half-way, and a second
-- Extra Life or Lose a Life would be wrong).
Effects.effect_max_waits = 5  -- tries 2 s apart while in a level; then it runs anyway (and may fail, as before)
function Effects.effect_ready(name)
  local effect = Effects.LIST[name]
  local missing = effect and effect.ready(Effects.player_pawn())
  return missing == nil, missing
end

function Diag.apply_effect(AP, name)
  AP.pending_effects = AP.pending_effects or {}
  AP.pending_effects[#AP.pending_effects + 1] = name
  if AP.save_state then U.guard(AP.save_state) end
  if Effects.in_level() then return Diag.flush_effects(AP) end -- in a level: now (after any still waiting)
  AP.log("[effect] " .. tostring(name) .. ": waiting for the next level (" .. #AP.pending_effects .. " waiting)")
  Effects.effect_say(Effects.effect_label(name) .. " waits for the next level")
end
-- LIVES at the start of a seed: a save from normal play brought its lives (e.g. 15) into the
-- seed. The first time a level is played with a seed, lives are set back to the game's default (4), by adding the
-- difference with the lives rules' UpdatePlayerLives (which also redraws the counter). Done once per seed (LIVES_RESET in lua_state.txt), so reconnecting never
-- refills lives. Extra Life items received are added on top as usual (effects come 2 s later).
function Diag.reset_lives_once(AP)
  if not AP.slot or AP.lives_reset then return end
  local pawn, pc = Effects.player_pawn()
  -- the level's own lives rules (see Effects.level_rules: a search found leftovers)
  local rules = Effects.lives_rules(pawn)
  if not (valid(rules) and valid(pc)) then return end
  -- (SetPlayerLivesToDefault changed the value but not the counter on screen; UpdatePlayerLives redraws
  --  it, so the difference to the default is added with that instead)
  local before, after, default
  pcall(function() before = tonumber(rules:GetPlayerLives(pc)) end)
  pcall(function() default = tonumber(rules:GetDefaultLives()) end)
  default = default or 4
  local ok, err = true, nil
  if before and before ~= default then
    ok, err = pcall(function() rules:UpdatePlayerLives(pc, default - before, false) end)
  end
  pcall(function() rules:UpdateUI(pc, false) end)
  pcall(function() after = rules:GetPlayerLives(pc) end)
  AP.log("[lives] first level of this seed: lives " .. tostring(before) .. " -> " .. tostring(after) ..
    (ok and "" or (" (failed: " .. tostring(err) .. ")")))
  if ok then
    AP.lives_reset = true
    if AP.save_state then U.guard(AP.save_state) end
  end
end

-- A new level: forget any queue run left over from the last one (its delayed steps see a new generation and stop),
-- so an error or a lost delayed step can never keep "flushing" on until the game is restarted.
Effects.effect_gen = 0
function Diag.reset_effect_queue()
  Effects.effect_gen = (Effects.effect_gen or 0) + 1
  Effects.flushing = false
  Effects.effect_waits = 0
end
-- level start: apply what waited, one every 4 s (so two Nitro Traps are two deaths, not one)
function Diag.flush_effects(AP)
  local q = AP.pending_effects or {}
  if #q == 0 or Effects.flushing then return end
  Effects.flushing = true
  local gen = Effects.effect_gen
  local step
  -- every step runs protected: an error resets the queue (the effects stay on the list and run at the next start)
  local function safe_step()
    if gen ~= Effects.effect_gen then return end -- a newer run took over (new level)
    if not U.guard(step) then
      AP.log("[effect] the queue stopped at an error: reset")
      Effects.flushing = false
      Effects.effect_waits = 0
    end
  end
  step = function()
    local q2 = AP.pending_effects or {}
    if #q2 == 0 or not Effects.in_level() then Effects.flushing = false; Effects.effect_waits = 0; return end
    -- an effect waiting for another level (a Nitro Countdown with no crates here) stays on the list; the ones
    -- behind it still run now
    local at = 1
    while q2[at] and Effects.effect_deferred(q2[at]) do at = at + 1 end
    if not q2[at] then Effects.flushing = false; Effects.effect_waits = 0; return end
    if at > 1 then table.insert(q2, 1, table.remove(q2, at)) end
    local ready, why = Effects.effect_ready(q2[1])
    if not ready then
      Effects.effect_waits = (Effects.effect_waits or 0) + 1
      if Effects.effect_waits <= Effects.effect_max_waits then
        if Effects.effect_waits == 1 then AP.log("[effect] " .. tostring(q2[1]) .. ": " .. why ..
          ", waiting (kept on the list)") end
        U.later(2000, safe_step)
        return
      end
      AP.log("[effect] " .. tostring(q2[1]) .. ": still " .. why .. " after " .. Effects.effect_max_waits ..
        " tries: trying anyway")
    end
    Effects.effect_waits = 0
    local t0 = Diag.now_ms and Diag.now_ms()
    local name = table.remove(q2, 1)
    if AP.save_state then U.guard(AP.save_state) end -- removed before running: an effect never runs twice
    local t1 = Diag.now_ms and Diag.now_ms()
    AP.timing_tag = "effect " .. tostring(name) -- (slow lookups during the effect are all logged, see main.lua)
    U.guard(Effects.run_effect, AP, name)
    AP.timing_tag = nil
    if t0 and t1 then
      local ms = Diag.now_ms() - t0
      if ms >= (Diag.ui_slow_ms or 15) then
        AP.log(string.format("[time] effect %s took %.0f ms (saving the state %.0f ms, the effect itself %.0f ms)",
          tostring(name), ms, t1 - t0, Diag.now_ms() - t1))
      end
    end
    U.later(4000, safe_step)
  end
  safe_step()
end
-- A received DeathLink: kill Crash with Nitro. Only in a level (on the map there is nothing to kill: the death is
-- skipped, as most Archipelago games do). The death it causes is not sent back (AP.death_is_ours).
function Diag.deathlink_kill(AP)
  if not Effects.in_level() then
    AP.suppress_death_until = nil
    AP.log("[deathlink] received a death while not in a level: skipped")
    return
  end
  AP.log("[deathlink] received a death: Crash goes boom")
  if not Effects.kill_player(AP, "nitro") then AP.suppress_death_until = nil end
end

return Effects
