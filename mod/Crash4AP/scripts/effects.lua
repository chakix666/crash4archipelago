-- EFFECTS AND DEATHS: death detection (DeathLink out), killing Crash (DeathLink in), received filler and
-- trap effects (waiting for a level when needed), the lives reset at a seed's first level. Part of the game-side mod;
-- core.lua loads it.
local D = require("generated_data")
local Diag = require("diag")
-- (This file's own names live in its own table, Effects; only the names other files use stay on the
-- shared Diag table: Diag.apply_effect, Diag.by_path, Diag.death_count, Diag.death_hooks, Diag.deathlink_kill,
-- Diag.find_player_controller, Diag.flush_effects, Diag.nitro_to_text, Diag.obj_path, Diag.reset_effect_queue,
-- Diag.reset_lives_once, Diag.warm_level_lookups. Tests reach the rest through require("effects").)
local Effects = {}
local U = require("util")
local try, text_of, norm_name, val, valid, node_name = U.try, U.text_of, U.norm_name, U.val, U.valid, U.node_name


-- DEATH / LIVES / WUMPA PROBE (research for DeathLink, the Nitro Trap and Extra Life). Lines start with
-- [death]. The game's GameEvent_PlayerDied hook never fires, so this tries other signals and logs which ones work:
--   hooks (log only): the death and lives rule objects' OnPlayerDied, the game mode's respawn functions
--   watched every 2 s in a level (cached objects, no searching): lives (PlayerLives:GetPlayerLives) and the
--     level's death counter on the HUD blackboard (key from PlayerDeaths.DeathsKey)
--   test keys in a level: Ctrl+K / Ctrl+H = kill Crash (Nitro / fall), Ctrl+L = +1 life,
--     Ctrl+W = +10 Wumpa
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
        -- dying cancels a time trial (docs/FINDING_HOOKS.md, "Levels and checks"), so a Nitro Countdown after that
        -- must not go to the feed as if the time trial still ran
        Diag.tt_active = false
        -- a running Nitro Countdown stops at once when Crash dies of something else (its own boom ends it first)
        if Effects.nitro_died then pcall(Effects.nitro_died, AP) end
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
--   Ctrl+K: Nitro      /CharacterCommon/Data/DT_NitroDamage.DT_NitroDamage_C
--   Ctrl+H: fall       /DeathSequences/Data/DamageData_Generic/DT_FallToDeath.DT_FallToDeath_C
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

-- RECEIVED EFFECTS (filler / traps) and DEATHLINK, built on the tests:
--   Extra Life       the LEVEL'S OWN lives rules (Effects.lives_rules) UpdatePlayerLives(controller, 1, false)
--                    + UpdateUI:
--                    the counter shows it at once (issue #1). Retro
--                    mode; Modern mode has no lives, so nothing happens there
--   Wumpa Bundle     player state AddWumpa(10) + the Wumpa rules' UpdateUI: the counter shows it at once
--   Wumpa Drain Trap AddWumpa(-n) for up to 25 fruit, same redraw
--   Aku Aku          one mask level more (GrantAkuAkuMask, max 3 = invincible); Invincibility: straight to 3
--   Lose Aku Aku     RemoveAllAkuMasks
--   Lose a Life      -1 on the level's own lives rules, never below 1
--   Shrink / Grow Trap / Low Gravity Trap: 10 s (Effects.timed_change; size x0.6 / x1.5 with speed x1.15 /
--                    x0.85, gravity x0.5)
--   Nitro Countdown  30 s on the game's timer: break 10 crates or Nitro (Effects.nitro_start / Effects.nitro_tick)
-- Effects need Crash in a level. Received on the map (or while loading), they wait and are applied one by one,
-- a few seconds into the next level. (Kept over a game restart: EFFECT lines in lua_state.txt.)
-- (the waiting list is AP.pending_effects: main.lua keeps it in lua_state.txt, so it survives a game restart)
Diag.WUMPA_BUNDLE, Diag.WUMPA_DRAIN = 10, 25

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
      if AP then pcall(Diag.flush_effects, AP) end
      return
    end
    local path = Effects.level_cache[key]
    if path then
      local t = Diag.now_ms and Diag.now_ms()
      Diag.by_path(path)
      times[#times + 1] = string.format("%s %.0f ms", key, (t and Diag.now_ms() - t) or -1)
    end
    ExecuteWithDelay(Effects.warm_name_ms, function() ExecuteInGameThread(step) end)
  end
  ExecuteWithDelay(Effects.warm_name_ms, function() ExecuteInGameThread(step) end)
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
  if Diag.ap_say then pcall(Diag.ap_say, text, colour or "white") end
end
-- EXTRAS AND TRAPS (how each one works was found by research, see docs/branches/traps-and-extras.md). Timed ones last
-- Effects.EFFECT_SECONDS.
Effects.EFFECT_SECONDS = 10
Effects.SIZE = { small = { scale = 0.6, speed = 1.15 }, big = { scale = 1.5, speed = 0.85 } }
Effects.LOW_GRAVITY = 0.35 -- (tried in game: 0.65 and 0.5 were not strong enough)
local MASK_LIB = "/Script/Lava.Default__LavaMaskManagerFunctionLibrary"
function Effects.mask_lib() local o = StaticFindObject(MASK_LIB); return valid(o) and o or nil end
-- WHO the player is, as a text that can be kept (the crash rule: not the object): where it lives in memory and its name.
-- Effects.is_who tells later whether the player now is still the same one.
function Effects.who(pawn)
  local address
  pcall(function() address = pawn:GetAddress() end)
  local path = U.path_of(pawn)
  return (address or path) and (tostring(address) .. " " .. tostring(path)) or nil
end
function Effects.is_who(pawn, who) return who ~= nil and valid(pawn) and Effects.who(pawn) == who end
-- One timed change of a kind ("size", "gravity") at a time. The first one notes Crash's normal values (base); a
-- second one of the same kind replaces the first (from the same base) and starts the 10 s again; when the last one
-- ends, the base comes back. A new level means a new Crash: nothing to undo then (the old one is gone).
-- Over while Crash rides a vehicle (the player is the vehicle then): undone as soon as he is off it.
-- read_base(pawn) returns the normal values; apply(pawn, base) and restore(pawn, base) get the player of that moment.
Effects.timed = {}
-- the name shown in the feed: the item name without " Trap"
function Effects.effect_label(name) return (tostring(name):gsub(" Trap$", "")) end
function Effects.timed_change(AP, kind, label, pawn, read_base, apply, restore)
  local st = Effects.timed[kind]
  if not (st and Effects.is_who(pawn, st.who)) then
    local ok, base = pcall(read_base, pawn)
    if not ok then AP.log("[effect] " .. label .. ": could not read Crash's values: " .. tostring(base)); return false end
    st = { who = Effects.who(pawn), base = base, gen = 0 }
    Effects.timed[kind] = st
  end
  st.gen = st.gen + 1
  local mine = st.gen
  local ok, err = pcall(apply, pawn, st.base)
  AP.log("[effect] " .. label .. ": " .. (ok and ("on for " .. Effects.EFFECT_SECONDS .. " s") or ("failed " ..
    tostring(err))))
  if not ok then return false end
  local visit, waited = Diag.ui_level_gen, false
  local function over()
    local cur = Effects.timed[kind]
    if not cur or cur.gen ~= mine then return end -- a newer one of this kind took over
    local now = Effects.player_pawn()
    if Diag.ui_level_gen == visit and valid(now) and not Effects.on_crash(now) then
      if not waited then AP.log("[effect] " .. label .. ": over, but Crash is riding: undone once he is off") end
      waited = true
      return ExecuteWithDelay(1000, function() ExecuteInGameThread(over) end)
    end
    Effects.timed[kind] = nil
    if not Effects.is_who(now, cur.who) then return end -- another level: nothing to undo
    local ok2, err2 = pcall(restore, now, cur.base)
    AP.log("[effect] " .. label .. ": over" .. (ok2 and "" or (" (restore failed: " .. tostring(err2) .. ")")))
    if ok2 then Effects.effect_say(Effects.effect_label(label) .. " wore off") end
  end
  ExecuteWithDelay(Effects.EFFECT_SECONDS * 1000, function() ExecuteInGameThread(over) end)
  return true
end
local function movement(pawn)
  local m
  pcall(function() m = pawn.CharacterMovement end)
  return valid(m) and m or nil
end
function Effects.resize_crash(AP, label, pawn, size)
  return Effects.timed_change(AP, "size", label, pawn, function(crash)
    local s, m = crash:GetActorScale3D(), movement(crash)
    return { scale = { X = s.X, Y = s.Y, Z = s.Z }, speed = m and m.MaxWalkSpeed }
  end, function(crash, base)
    local k, m = size.scale, movement(crash)
    crash:SetActorScale3D({ X = base.scale.X * k, Y = base.scale.Y * k, Z = base.scale.Z * k })
    if m and base.speed then m.MaxWalkSpeed = base.speed * size.speed end
  end, function(crash, base)
    local m = movement(crash)
    crash:SetActorScale3D(base.scale)
    if m and base.speed then m.MaxWalkSpeed = base.speed end
  end)
end
function Effects.low_gravity(AP, pawn)
  if not movement(pawn) then AP.log("[effect] Low Gravity Trap: no movement component"); return false end
  return Effects.timed_change(AP, "gravity", "Low Gravity Trap", pawn,
    function(crash) return movement(crash).GravityScale end,
    function(crash, base) movement(crash).GravityScale = base * Effects.LOW_GRAVITY end,
    function(crash, base) movement(crash).GravityScale = base end)
end
-- Aku Aku: one level more (0 none, 1, 2 gold, 3 invincible), like a mask crate; Invincibility: straight to 3.
function Effects.aku_level(pawn)
  local l
  pcall(function() l = tonumber(Effects.mask_lib():GetAkuMaskPowerLevel(pawn)) end)
  return l
end
-- Returns whether the mask level reached `level` (nil when it cannot be read: then it is not checked).
function Effects.grant_aku(AP, label, pawn, level)
  local before = Effects.aku_level(pawn)
  local ok, err = pcall(function() Effects.mask_lib():GrantAkuAkuMask(pawn, level, true) end)
  local after = Effects.aku_level(pawn)
  AP.log("[effect] " .. label .. ": masks " .. tostring(before) .. " -> " .. tostring(after) ..
    (ok and "" or (" failed " .. tostring(err))))
  if after == nil then return nil end
  return after >= level
end

-- WHEN CRASH IS NOT THE PLAYER (issue #18). While riding a vehicle the player controller's pawn is the vehicle
-- (`BP_CL13389_BallMount_C`), not Crash: a mask given to it is lost, a Shrink would shrink the vehicle. So the
-- effects that act on Crash himself (Effects.NEEDS_CRASH) do not run while the pawn's class names a vehicle
-- (Effects.VEHICLE_CLASSES). If one does, or if the game gave no mask (a vehicle not on the list yet: the log names
-- it, see the level start line too), the item goes back on the waiting list and is tried again
-- every CRASH_RETRY_MS in this level; after CRASH_TRIES_PER_LEVEL tries it waits for the next level. The other
-- waiting effects are not held up (Effects.effect_deferred skips it until its time).
Effects.CRASH_RETRY_MS = 5000
Effects.CRASH_TRIES_PER_LEVEL = 24 -- (2 minutes)
Effects.crash_wait = nil -- { gen = the level visit, tries = n, until_ms = not before }
Effects.NEEDS_CRASH = { ["Aku Aku"] = true, ["Invincibility"] = true, ["Lose Aku Aku Trap"] = true, ["Shrink"] = true,
  ["Grow Trap"] = true, ["Low Gravity Trap"] = true, ["Nitro Countdown Trap"] = true }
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
  if AP.save_state then pcall(AP.save_state) end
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
  ExecuteWithDelay(Effects.CRASH_RETRY_MS + 100, function() ExecuteInGameThread(function()
    if Diag.ui_level_gen == gen then pcall(Diag.flush_effects, AP) end
  end) end)
end
function Effects.crash_done(AP, name)
  local w = Effects.crash_wait
  if w and w.gen == Diag.ui_level_gen and w.tries > 0 then
    AP.log("[effect] " .. name .. ": done after " .. (w.tries + 1) .. " tries")
  end
  Effects.crash_wait = nil
end
function Effects.run_mask(AP, name, pawn)
  local have = Effects.aku_level(pawn) or 0
  local want = name == "Invincibility" and 3 or math.min(have + 1, 3)
  if name == "Aku Aku" and have >= 3 then Effects.effect_say("Aku Aku: already at full power") end
  local got = Effects.grant_aku(AP, name, pawn, want)
  -- (already at that level before: nothing to wait for)
  if got == false and have < want then return Effects.crash_defer(AP, name, pawn, "the game did not give the mask") end
  Effects.crash_done(AP, name)
  if name == "Invincibility" then Effects.watch_invincibility(AP, pawn) end
end

-- Invincibility is ended by the game itself (the mask level drops from 3): check once a second, for up to a minute,
-- and say when it is over. A newer Invincibility takes over the watch.
function Effects.watch_invincibility(AP, pawn)
  Effects.invinc_id = (Effects.invinc_id or 0) + 1
  local id, gen, who, tries = Effects.invinc_id, Diag.ui_level_gen, Effects.who(pawn), 0
  local function check()
    if Effects.invinc_id ~= id or Diag.ui_level_gen ~= gen or Diag.feed_level_over then return end
    tries = tries + 1
    local now = Effects.player_pawn()
    if not Effects.is_who(now, who) then return end
    local l = Effects.aku_level(now)
    if l and l < 3 then
      AP.log("[effect] Invincibility: over (masks " .. l .. ")")
      Effects.effect_say("Invincibility wore off")
      return
    end
    if tries < 60 then ExecuteWithDelay(1000, function() ExecuteInGameThread(check) end) end
  end
  ExecuteWithDelay(1000, function() ExecuteInGameThread(check) end)
end
-- NITRO COUNTDOWN TRAP: "Nitro in 30 s unless you break 10 crates". The game's own HUD timer
-- shows the time (style: Effects.NITRO.timer_format; it does not count by itself, so it is updated every second, and
-- set to 30 before it appears so it never shows an old value). Crates broken: LavaGameState:GetScoredCrateCount().
--   * defused: 10 crates broken in time (fewer if the level has fewer left; none left = nothing to defuse, skipped)
--   * boom: time is up -> Crash is killed with Nitro (a real death, sent out as a DeathLink like any other)
--   * stopped: Crash died anyway, a new level / restart / map (Diag.ui_level_gen), or the level was finished
--     (Diag.feed_level_over): never touch a screen the game is taking down, so the timer is only hidden while the
--     level is still running
--   * a second countdown while one runs: the time goes back to 30 and it needs 10 more crates
--   * the game paused: the time stands still
--   * Crash on a vehicle: it waits (the time stands still, the timer is hidden) until he is off it. Crates broken
--     meanwhile count: otherwise fewer could be left than it needs.
--   * a TIME TRIAL: the HUD timer is the time trial's own clock, so the countdown is not shown on
--     it; a feed line says the time and crates left every NITRO_TEXT_EVERY seconds instead (the clock is untouched).
--     The clock picked up while a countdown runs: it moves to the feed at once (Diag.nitro_to_text, called from the
--     time trial start hook in level_results.lua, and checked every second as well); the timer is not hidden then
--     (it is the time trial's now).
--     The game does not count crates in a time trial (GetScoredCrateCount stays 0); its crates
--     freeze the clock for 1-3 s each instead, and the time trial rules add that up (GetTotalTimeTrialPauseTime:
--     0 -> 2 -> 5 -> 7 ... while crates were broken). So in a time trial the goal is to freeze the clock for
--     NITRO.freeze seconds (about 5 crates); a second countdown adds NITRO.freeze more.
-- timer_format: the HUD timer's style (1 = M:SS.t, 2 = M:SS.tt, 4 = S.t, 0 = M:SS); 4 reads best.
Effects.NITRO_TEXT_EVERY = 5
Effects.NITRO = { seconds = 30, crates = 10, freeze = 10, timer_format = 4 }
Effects.nitro = nil
local TIMER_LIB = "/Script/Lava.Default__LavaUIFunctionLibrary"
local function hud_timer(fn) local ui = StaticFindObject(TIMER_LIB); if valid(ui) then pcall(fn, ui) end end
local function crates_now()
  local gs = Effects.cached("gamestate", function() return FindFirstOf("LavaGameState") end,
    function() return Effects.ask_game_state((Effects.player_pawn())) end)
  local scored, total
  pcall(function() scored = tonumber(gs:GetScoredCrateCount()) end)
  pcall(function() total = tonumber(gs:GetTotalCrateCount()) end)
  return scored, total
end
local function game_paused(pawn)
  local paused = false
  pcall(function() paused = StaticFindObject("/Script/Engine.Default__GameplayStatics"):IsGamePaused(pawn) == true end)
  return paused
end
-- Is a time trial running? Diag.tt_active: set by the game's own time trial start (SetTimeTrialStartTime hook,
-- level_results.lua) and cleared at every new level visit (core.lua). No object search: free every second.
function Effects.in_time_trial()
  return Diag.tt_active == true
end
-- the time trial's frozen time so far (nil when unknown). The time trial rules are found once per countdown (retried
-- at most every 5 s if missing), so no object search runs every second (the research version did and lagged).
local function frozen_now(n)
  -- (from the level's rules list, else by the name found before; see Effects.cached)
  local ta = Effects.rules_from_state((Effects.player_pawn()), "ObjectRules_TimeAttack") or Diag.by_path(n.ta_path)
  if not ta then
    if n.ta_retry and n.ta_retry > 0 then n.ta_retry = n.ta_retry - 1; return nil end
    ta = Effects.level_rules((Effects.player_pawn()), "ObjectRules_TimeAttack")
    if not ta then n.ta_retry = 4; return nil end
    n.ta_path = Diag.obj_path(ta)
  end
  local t
  pcall(function() t = tonumber(ta:GetTotalTimeTrialPauseTime()) end)
  return t
end
-- the countdown becomes a time trial one: the goal is frozen time from now on
local function nitro_freeze_goal(n)
  n.time_trial = true
  -- the frozen time when the goal starts; nil until it can be read (not 0: that would count the time frozen before
  -- the trap, and it could defuse at once)
  n.freeze_start = frozen_now(n)
  n.frozen = 0
  n.freeze_need = Effects.NITRO.freeze
end
local function freeze_left(n) return math.max(0, math.ceil((n.freeze_need or 0) - (n.frozen or 0))) end
local function nitro_text(n)
  if Diag.ap_say then
    if n.time_trial then
      Diag.ap_say("Nitro! " .. math.max(0, n.left) .. " s, " .. freeze_left(n) .. " s of freeze to go", "salmon")
    else
      Diag.ap_say("Nitro! " .. math.max(0, n.left) .. " s, " .. (n.need - n.broken) .. " crates left", "salmon")
    end
  end
end
-- a time trial started while a countdown runs on the timer: from now on the countdown is text in the feed
function Diag.nitro_to_text(AP)
  local n = Effects.nitro
  if not n or n.time_trial or n.gen ~= Diag.ui_level_gen then return end
  nitro_freeze_goal(n)
  AP.log("[effect] Nitro Countdown Trap: a time trial started: the countdown moves to the feed (" .. n.left .. " s left)")
  nitro_text(n)
end
-- No crates here (a boss level, or all broken): the countdown is not wasted, it waits for the next level with crates.
-- It goes back on the effects list (kept in lua_state.txt like any waiting effect); the list
-- skips it for the rest of this level visit (Effects.effect_deferred) and runs it at the next one.
function Effects.nitro_defer(AP, why, say)
  Effects.nitro_defer_gen = Diag.ui_level_gen
  AP.pending_effects = AP.pending_effects or {}
  table.insert(AP.pending_effects, 1, "Nitro Countdown Trap")
  if AP.save_state then pcall(AP.save_state) end
  AP.log("[effect] Nitro Countdown Trap: " .. why .. ": waits for the next level with crates")
  Effects.effect_say(say or "Nitro Countdown: no crates here, waits for the next level")
end
function Effects.effect_deferred(name)
  if Effects.NEEDS_CRASH[name] then
    local w = Effects.crash_wait
    if w ~= nil and w.gen == Diag.ui_level_gen and w.until_ms ~= nil and Diag.now_ms() < w.until_ms then
      return true
    end
  end
  return name == "Nitro Countdown Trap" and Effects.nitro_defer_gen ~= nil and
    Effects.nitro_defer_gen == Diag.ui_level_gen
end
function Effects.nitro_start(AP, pawn)
  local scored, total = crates_now()
  if not scored then return Effects.nitro_defer(AP, "no crate count in this level") end
  local n = Effects.nitro
  if n and n.gen == Diag.ui_level_gen and Effects.is_who(pawn, n.who) then
    if n.time_trial then
      n.left = Effects.NITRO.seconds
      n.freeze_need = n.freeze_need + Effects.NITRO.freeze
      AP.log("[effect] Nitro Countdown Trap: another one: back to " .. n.left .. " s, now " .. n.freeze_need .. " s of freeze")
      if Diag.ap_say then Diag.ap_say("Another Nitro! " .. freeze_left(n) .. " s of freeze to go, " .. n.left .. " seconds", "salmon") end
      return
    end
    -- never ask for more crates than the level still has (90 of 100 broken, two traps = 20 needed, 10 left would be
    -- a death you could not avoid). None to spare: this one waits for the next level, and
    -- the running countdown carries on as it was.
    local unbroken = math.max(0, (total or scored) - scored)
    local spare = unbroken - (n.need - n.broken)
    if spare <= 0 then
      return Effects.nitro_defer(AP, "another one, but no crates to spare here",
        "Another Nitro: no crates to spare here, waits for the next level")
    end
    n.left = Effects.NITRO.seconds
    n.need = n.need + math.min(Effects.NITRO.crates, spare)
    AP.log("[effect] Nitro Countdown Trap: another one: back to " .. n.left .. " s, now " .. n.need .. " crates" ..
      (spare < Effects.NITRO.crates and (" (only " .. spare .. " more in the level)") or ""))
    if Diag.ap_say then Diag.ap_say("Another Nitro! " .. (n.need - n.broken) .. " crates to go, " .. n.left .. " seconds", "salmon") end
    if not n.time_trial then hud_timer(function(ui) ui:HudTimerUpdateTime(pawn, n.left + 0.0) end) end
    return
  end
  local need = math.min(Effects.NITRO.crates, math.max(0, (total or scored) - scored))
  if need == 0 then return Effects.nitro_defer(AP, "no crates left in this level") end
  n = { who = Effects.who(pawn), gen = Diag.ui_level_gen, start = scored, broken = 0, need = need, left = Effects.NITRO.seconds,
    deaths = Diag.death_count or 0, id = (Effects.nitro_id or 0) + 1 }
  Effects.nitro_id = n.id
  Effects.nitro = n
  if Effects.in_time_trial() then nitro_freeze_goal(n) end
  if not n.time_trial then
    hud_timer(function(ui)
      ui:HudTimerUpdateTime(pawn, n.left + 0.0)
      ui:HudTimerShow(pawn, n.left + 0.0, Effects.NITRO.timer_format)
    end)
  end
  AP.log("[effect] Nitro Countdown Trap: break " .. need .. " crates in " .. n.left .. " s (" .. scored .. " of " ..
    tostring(total) .. " broken so far)" .. (n.time_trial and "; time trial: shown as text, the clock is left alone" or ""))
  if Diag.ap_say then
    if n.time_trial then
      Diag.ap_say("Nitro! Break crates to freeze the clock for " .. n.freeze_need .. " s within " .. n.left .. " seconds", "salmon")
    else
      Diag.ap_say("Nitro! Break " .. need .. " crates in " .. n.left .. " seconds", "salmon")
    end
  end
  ExecuteWithDelay(1000, function() ExecuteInGameThread(function() pcall(Effects.nitro_tick, AP, n.id) end) end)
end
-- the end of a countdown: hide the timer only while the level still runs (never on a screen being taken down)
local function nitro_end(n, hide)
  if Effects.nitro == n then Effects.nitro = nil end
  if hide and not n.time_trial and not Diag.feed_level_over and n.gen == Diag.ui_level_gen then
    local pawn = Effects.player_pawn()
    if valid(pawn) then hud_timer(function(ui) ui:HudTimerHide(pawn) end) end
  end
end
-- Crash died of something else while a countdown runs (death hook above): stop it and say so in the feed
function Effects.nitro_died(AP)
  local n = Effects.nitro
  if not n then return end
  AP.log("[effect] Nitro Countdown Trap: Crash died anyway: stopped")
  if Diag.ap_say then Diag.ap_say("Nitro stopped: Crash died", "white") end
  nitro_end(n, not n.time_trial)
end
function Effects.nitro_tick(AP, id)
  local n = Effects.nitro
  if not n or n.id ~= id then return end
  local pawn = Effects.player_pawn()
  local same_level = n.gen == Diag.ui_level_gen and not Diag.feed_level_over and valid(pawn)
  local riding = same_level and not Effects.on_crash(pawn)
  if same_level and n.riding and not riding then n.who = Effects.who(pawn) end -- (off it: whoever is Crash now)
  if not same_level or not (riding or Effects.is_who(pawn, n.who)) then
    -- still in a level and not at the finish line: a new screen in the same level? Say so
    local odd = not Diag.feed_level_over and Effects.in_level and Effects.in_level()
    AP.log("[effect] Nitro Countdown Trap: " .. (odd and "stopped (new screen in the same level?)" or "the level ended or changed: stopped"))
    if odd then Effects.effect_say("Nitro stopped") end
    return nitro_end(n, false)
  end
  if (Diag.death_count or 0) ~= n.deaths then return Effects.nitro_died(AP) end -- (in case the death hook missed it)
  if riding ~= (n.riding == true) then
    n.riding = riding
    AP.log("[effect] Nitro Countdown Trap: " .. (riding and "Crash is riding: it waits (" or "Crash is off it: it goes on (") ..
      n.left .. " s left)")
    Effects.effect_say(riding and "Nitro waits while you ride" or ("Nitro goes on: " .. n.left .. " seconds left"))
    if not n.time_trial then
      hud_timer(function(ui)
        if riding then return ui:HudTimerHide(pawn) end
        ui:HudTimerUpdateTime(pawn, n.left + 0.0)
        ui:HudTimerShow(pawn, n.left + 0.0, Effects.NITRO.timer_format)
      end)
    end
  end
  if not n.time_trial and Effects.in_time_trial() then Diag.nitro_to_text(AP) end -- (in case the hook missed it)
  if n.time_trial then
    local f = frozen_now(n)
    if f then
      if n.freeze_start == nil or f < n.freeze_start then n.freeze_start = f end -- first read, or a restart
      n.frozen = f - n.freeze_start
      if n.frozen >= n.freeze_need then
        AP.log("[effect] Nitro Countdown Trap: defused in a time trial (" .. n.frozen .. " s frozen, " .. n.left .. " s left)")
        if Diag.ap_say then Diag.ap_say("Nitro defused!", "green") end
        return nitro_end(n, false)
      end
    end
  end
  local scored = (not n.time_trial) and crates_now() or nil
  if scored then
    if scored < n.start then n.start = scored end -- crates came back (a checkpoint): count from there
    local broken = scored - n.start
    if broken > n.broken then
      n.broken = broken
      if n.broken >= n.need then
        AP.log("[effect] Nitro Countdown Trap: defused (" .. n.broken .. " crates, " .. n.left .. " s left)")
        if Diag.ap_say then Diag.ap_say("Nitro defused!", "green") end
        return nitro_end(n, true)
      end
    end
  end
  if not riding and not game_paused(pawn) then
    n.left = n.left - 1
    -- last-seconds warning
    if n.left > 0 and n.left <= 3 then Effects.effect_say("Nitro! " .. n.left .. "...", "salmon")
    elseif n.time_trial and n.left > 0 and n.left % Effects.NITRO_TEXT_EVERY == 0 then nitro_text(n) end
  end
  if not n.time_trial and not riding then
    hud_timer(function(ui) ui:HudTimerUpdateTime(pawn, math.max(0, n.left) + 0.0) end)
  end
  if n.left <= 0 then
    AP.log("[effect] Nitro Countdown Trap: time is up (" .. (n.time_trial and (tostring(n.frozen) .. " of " ..
      n.freeze_need .. " s frozen") or (n.broken .. " of " .. n.need .. " crates")) .. "): boom")
    nitro_end(n, true)
    Effects.kill_player(AP, "nitro")
    return
  end
  ExecuteWithDelay(1000, function() ExecuteInGameThread(function() pcall(Effects.nitro_tick, AP, id) end) end)
end

function Effects.in_level()
  if Diag.on_map() then return false end
  local pawn = Effects.player_pawn()
  return valid(pawn)
end
function Effects.run_effect(AP, name)
  local pawn, pc = Effects.player_pawn()
  if Effects.NEEDS_CRASH[name] then
    if not Effects.on_crash(pawn) then
      return Effects.crash_defer(AP, name, pawn, "Crash is not the player right now (riding something?)")
    end
    if name ~= "Aku Aku" and name ~= "Invincibility" then Effects.crash_done(AP, name) end
  end
  if name == "Extra Life" then
    local before, after = Effects.change_lives(pawn, pc, 1)
    AP.log("[effect] Extra Life: " .. (before and ("lives " .. tostring(before) .. " -> " .. tostring(after))
      or "no lives in this level (Modern mode?)"))
    if not before then Effects.effect_say("Extra Life: no lives to add in this mode") end
  elseif name == "Wumpa Bundle" or name == "Wumpa Drain Trap" then
    local ps = Effects.player_state()
    local have = 0
    pcall(function() have = tonumber(ps.CollectedWumpa) or 0 end)
    local n = name == "Wumpa Bundle" and Diag.WUMPA_BUNDLE or -math.min(Diag.WUMPA_DRAIN, have)
    if n == 0 then Effects.effect_say("Wumpa Drain: no Wumpa to take") end
    local ok, err = true, nil
    if n ~= 0 then ok, err = pcall(function() ps:AddWumpa(n) end) end
    local redrawn = Effects.wumpa_redraw(pawn, pc) -- the counter shows it at once (issue #1)
    local now = "?"
    pcall(function() now = val(ps.CollectedWumpa) end)
    AP.log(string.format("[effect] %s: %+d Wumpa %s (%d -> %s, counter redrawn: %s)", name, n,
      ok and "" or ("failed " .. tostring(err)), have, now, tostring(redrawn)))
  elseif name == "Aku Aku" or name == "Invincibility" then
    Effects.run_mask(AP, name, pawn)
  elseif name == "Lose Aku Aku Trap" then
    local before = Effects.aku_level(pawn)
    if before == 0 then Effects.effect_say("Lose Aku Aku: no Aku Aku to lose") end
    local ok, err = pcall(function() Effects.mask_lib():RemoveAllAkuMasks(pawn) end)
    AP.log("[effect] " .. name .. ": masks " .. tostring(before) .. " -> " .. tostring(Effects.aku_level(pawn)) ..
      (ok and "" or (" failed " .. tostring(err))))
  elseif name == "Lose a Life Trap" then
    local rules = Effects.lives_rules(pawn)
    local have
    pcall(function() have = tonumber(rules:GetPlayerLives(pc)) end)
    if not have then
      AP.log("[effect] " .. name .. ": no lives in this level (Modern mode?)")
      Effects.effect_say("Lose a Life: no lives to lose in this mode")
    elseif have <= 1 then
      AP.log("[effect] " .. name .. ": only 1 life left, skipped (never a game over)")
      Effects.effect_say("Lose a Life: spared (last life)")
    else
      local before, after = Effects.change_lives(pawn, pc, -1)
      AP.log("[effect] " .. name .. ": lives " .. tostring(before) .. " -> " .. tostring(after))
    end
  elseif name == "Shrink" then
    Effects.resize_crash(AP, name, pawn, Effects.SIZE.small)
  elseif name == "Grow Trap" then
    Effects.resize_crash(AP, name, pawn, Effects.SIZE.big)
  elseif name == "Low Gravity Trap" then
    Effects.low_gravity(AP, pawn)
  elseif name == "Nitro Countdown Trap" then
    Effects.nitro_start(AP, pawn)
  else
    AP.log("[effect] " .. tostring(name) .. ": no effect for this item")
  end
end
-- Is the game ready for this effect (the objects it needs exist)? An effect taken off the list that then fails
-- (say, the lives rules are not loaded yet) would be lost, so it waits for them a little. Only "not there yet" waits:
-- once an effect has RUN it is never run again, even if it reported an error (it may have worked half-way, and a second
-- Extra Life or Lose a Life would be wrong).
Effects.effect_max_waits = 5  -- tries 2 s apart while in a level; then it runs anyway (and may fail, as before)
function Effects.effect_ready(name)
  local pawn, pc = Effects.player_pawn()
  if name == "Extra Life" then
    if not (valid(Effects.lives_rules(pawn)) and valid(pc)) then return false, "lives not loaded yet" end
  elseif name == "Wumpa Bundle" or name == "Wumpa Drain Trap" then
    if not valid(Effects.player_state()) then return false, "Wumpa counter not loaded yet" end
  elseif name == "Aku Aku" or name == "Invincibility" or name == "Lose Aku Aku Trap" then
    if not (valid(pawn) and Effects.mask_lib()) then return false, "no Crash / masks yet" end
  elseif name == "Lose a Life Trap" then
    if not (valid(Effects.lives_rules(pawn)) and valid(pc)) then return false, "lives not loaded yet" end
  elseif name == "Shrink" or name == "Grow Trap" then
    if not valid(pawn) then return false, "no Crash yet" end
  elseif name == "Low Gravity Trap" then -- (the gravity lives in the movement part)
    if not (valid(pawn) and movement(pawn)) then return false, "no Crash movement yet" end
  elseif name == "Nitro Countdown Trap" then
    if not (valid(pawn) and valid(pc)) then return false, "no Crash yet" end
    -- (no crate count yet is "wait", not "no crates here")
    if not crates_now() then return false, "no crate count yet" end
  end
  return true
end

function Diag.apply_effect(AP, name)
  AP.pending_effects = AP.pending_effects or {}
  AP.pending_effects[#AP.pending_effects + 1] = name
  if AP.save_state then pcall(AP.save_state) end
  if Effects.in_level() then return Diag.flush_effects(AP) end -- in a level: now (after any still waiting)
  AP.log("[effect] " .. tostring(name) .. ": waiting for the next level (" .. #AP.pending_effects .. " waiting)")
  Effects.effect_say(Effects.effect_label(name) .. " waits for the next level")
end
-- LIVES at the start of a seed (asked for): a save from normal play brought its lives (e.g. 15) into the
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
    if AP.save_state then pcall(AP.save_state) end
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
    local ok, err = pcall(step)
    if not ok then
      AP.log("[effect] queue error, reset: " .. tostring(err))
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
        ExecuteWithDelay(2000, function() ExecuteInGameThread(safe_step) end)
        return
      end
      AP.log("[effect] " .. tostring(q2[1]) .. ": still " .. why .. " after " .. Effects.effect_max_waits ..
        " tries: trying anyway")
    end
    Effects.effect_waits = 0
    local t0 = Diag.now_ms and Diag.now_ms()
    local name = table.remove(q2, 1)
    if AP.save_state then pcall(AP.save_state) end -- removed before running: an effect never runs twice
    local t1 = Diag.now_ms and Diag.now_ms()
    AP.timing_tag = "effect " .. tostring(name) -- (slow lookups during the effect are all logged, see main.lua)
    pcall(Effects.run_effect, AP, name)
    AP.timing_tag = nil
    if t0 and t1 then
      local ms = Diag.now_ms() - t0
      if ms >= (Diag.ui_slow_ms or 15) then
        AP.log(string.format("[time] effect %s took %.0f ms (saving the state %.0f ms, the effect itself %.0f ms)",
          tostring(name), ms, t1 - t0, Diag.now_ms() - t1))
      end
    end
    ExecuteWithDelay(4000, function() ExecuteInGameThread(safe_step) end)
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
