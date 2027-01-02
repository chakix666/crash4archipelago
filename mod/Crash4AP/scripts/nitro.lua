-- NITRO COUNTDOWN TRAP: "Nitro in 30 s unless you break 10 crates". The game's own HUD timer
-- shows the time (style: Nitro.SET.timer_format; it does not count by itself, so it is updated every second, and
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
--     it; a feed line says the time and crates left every Nitro.TEXT_EVERY seconds instead (the clock is untouched).
--     The clock picked up while a countdown runs: it moves to the feed at once (Diag.nitro_to_text, called from the
--     time trial start hook in level_results.lua, and checked every second as well); the timer is not hidden then
--     (it is the time trial's now).
--     The game does not count crates in a time trial (GetScoredCrateCount stays 0); its crates
--     freeze the clock for 1-3 s each instead, and the time trial rules add that up (GetTotalTimeTrialPauseTime:
--     0 -> 2 -> 5 -> 7 ... while crates were broken). So in a time trial the goal is to freeze the clock for
--     Nitro.SET.freeze seconds (about 5 crates); a second countdown adds as much again.
-- timer_format: the HUD timer's style (1 = M:SS.t, 2 = M:SS.tt, 4 = S.t, 0 = M:SS); 4 reads best.
-- Part of the game-side mod; item_effects.lua loads it.
local Diag = require("diag")
-- (This file's own names live in its own table, Nitro; tests reach them through require("nitro"). On the shared table,
-- for other files: Diag.nitro_died, Diag.nitro_to_text.)
local Nitro = {}
local U = require("util")
local Effects = require("effects")
local valid = U.valid

Nitro.TEXT_EVERY = 5
Nitro.SET = { seconds = 30, crates = 10, freeze = 10, timer_format = 4 }
Nitro.now = nil
local TIMER_LIB = "/Script/Lava.Default__LavaUIFunctionLibrary"
local function hud_timer(fn) local ui = StaticFindObject(TIMER_LIB); if valid(ui) then U.guard(fn, ui) end end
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
function Nitro.in_time_trial()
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
local function freeze_goal(n)
  n.time_trial = true
  -- the frozen time when the goal starts; nil until it can be read (not 0: that would count the time frozen before
  -- the trap, and it could defuse at once)
  n.freeze_start = frozen_now(n)
  n.frozen = 0
  n.freeze_need = Nitro.SET.freeze
end
local function freeze_left(n) return math.max(0, math.ceil((n.freeze_need or 0) - (n.frozen or 0))) end
local function say_left(n)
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
  local n = Nitro.now
  if not n or n.time_trial or n.gen ~= Diag.ui_level_gen then return end
  freeze_goal(n)
  AP.log("[effect] Nitro Countdown Trap: a time trial started: the countdown moves to the feed (" .. n.left .. " s left)")
  say_left(n)
end
-- No crates here (a boss level, or all broken): the countdown is not wasted, it waits for the next level with crates.
-- It goes back on the effects list (kept in lua_state.txt like any waiting effect); the list
-- skips it for the rest of this level visit (Effects.effect_deferred) and runs it at the next one.
function Nitro.defer(AP, why, say)
  Nitro.defer_gen = Diag.ui_level_gen
  AP.pending_effects = AP.pending_effects or {}
  table.insert(AP.pending_effects, 1, "Nitro Countdown Trap")
  if AP.save_state then U.guard(AP.save_state) end
  AP.log("[effect] Nitro Countdown Trap: " .. why .. ": waits for the next level with crates")
  Effects.effect_say(say or "Nitro Countdown: no crates here, waits for the next level")
end
-- (for the waiting list: not in this level any more)
function Nitro.deferred() return Nitro.defer_gen ~= nil and Nitro.defer_gen == Diag.ui_level_gen end
-- Can it start? nil, or what is missing (no crate count yet is "wait", not "no crates here")
function Nitro.ready(pawn, pc)
  if not (valid(pawn) and valid(pc)) then return "no Crash yet" end
  if not crates_now() then return "no crate count yet" end
end
function Nitro.start(AP, pawn)
  local scored, total = crates_now()
  if not scored then return Nitro.defer(AP, "no crate count in this level") end
  local n = Nitro.now
  if n and n.gen == Diag.ui_level_gen and Effects.is_who(pawn, n.who) then
    if n.time_trial then
      n.left = Nitro.SET.seconds
      n.freeze_need = n.freeze_need + Nitro.SET.freeze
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
      return Nitro.defer(AP, "another one, but no crates to spare here",
        "Another Nitro: no crates to spare here, waits for the next level")
    end
    n.left = Nitro.SET.seconds
    n.need = n.need + math.min(Nitro.SET.crates, spare)
    AP.log("[effect] Nitro Countdown Trap: another one: back to " .. n.left .. " s, now " .. n.need .. " crates" ..
      (spare < Nitro.SET.crates and (" (only " .. spare .. " more in the level)") or ""))
    if Diag.ap_say then Diag.ap_say("Another Nitro! " .. (n.need - n.broken) .. " crates to go, " .. n.left .. " seconds", "salmon") end
    if not n.time_trial then hud_timer(function(ui) ui:HudTimerUpdateTime(pawn, n.left + 0.0) end) end
    return
  end
  local need = math.min(Nitro.SET.crates, math.max(0, (total or scored) - scored))
  if need == 0 then return Nitro.defer(AP, "no crates left in this level") end
  n = { who = Effects.who(pawn), gen = Diag.ui_level_gen, start = scored, broken = 0, need = need, left = Nitro.SET.seconds,
    deaths = Diag.death_count or 0, id = (Nitro.id or 0) + 1 }
  Nitro.id = n.id
  Nitro.now = n
  if Nitro.in_time_trial() then freeze_goal(n) end
  if not n.time_trial then
    hud_timer(function(ui)
      ui:HudTimerUpdateTime(pawn, n.left + 0.0)
      ui:HudTimerShow(pawn, n.left + 0.0, Nitro.SET.timer_format)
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
  U.later(1000, Nitro.tick, AP, n.id)
end
-- the end of a countdown: hide the timer only while the level still runs (never on a screen being taken down)
local function stop(n, hide)
  if Nitro.now == n then Nitro.now = nil end
  if hide and not n.time_trial and not Diag.feed_level_over and n.gen == Diag.ui_level_gen then
    local pawn = Effects.player_pawn()
    if valid(pawn) then hud_timer(function(ui) ui:HudTimerHide(pawn) end) end
  end
end
-- Crash died of something else while a countdown runs (death hook above): stop it and say so in the feed
function Diag.nitro_died(AP)
  local n = Nitro.now
  if not n then return end
  AP.log("[effect] Nitro Countdown Trap: Crash died anyway: stopped")
  if Diag.ap_say then Diag.ap_say("Nitro stopped: Crash died", "white") end
  stop(n, not n.time_trial)
end
-- Crash got on a vehicle, or off it
local function riding_changed(AP, n, pawn, riding)
  n.riding = riding
  AP.log("[effect] Nitro Countdown Trap: " .. (riding and "Crash is riding: it waits (" or "Crash is off it: it goes on (") ..
    n.left .. " s left)")
  Effects.effect_say(riding and "Nitro waits while you ride" or ("Nitro goes on: " .. n.left .. " seconds left"))
  if n.time_trial then return end
  hud_timer(function(ui)
    if riding then return ui:HudTimerHide(pawn) end
    ui:HudTimerUpdateTime(pawn, n.left + 0.0)
    ui:HudTimerShow(pawn, n.left + 0.0, Nitro.SET.timer_format)
  end)
end
-- Enough done? Returns what, for the log, or nil. In a time trial: the clock frozen long enough.
local function froze_enough(n)
  local f = frozen_now(n)
  if not f then return nil end
  if n.freeze_start == nil or f < n.freeze_start then n.freeze_start = f end -- first read, or a restart
  n.frozen = f - n.freeze_start
  return n.frozen >= n.freeze_need and ("defused in a time trial (" .. n.frozen .. " s frozen, ") or nil
end
-- Otherwise: enough crates broken.
local function broke_enough(n)
  local scored = crates_now()
  if not scored then return nil end
  if scored < n.start then n.start = scored end -- crates came back (a checkpoint): count from there
  n.broken = math.max(n.broken, scored - n.start)
  return n.broken >= n.need and ("defused (" .. n.broken .. " crates, ") or nil
end
-- One second less, and what the player sees of it
local function count_down(n, pawn)
  if not game_paused(pawn) then
    n.left = n.left - 1
    if n.left > 0 and n.left <= 3 then Effects.effect_say("Nitro! " .. n.left .. "...", "salmon") -- (the last seconds)
    elseif n.time_trial and n.left > 0 and n.left % Nitro.TEXT_EVERY == 0 then say_left(n) end
  end
  if not n.time_trial then hud_timer(function(ui) ui:HudTimerUpdateTime(pawn, math.max(0, n.left) + 0.0) end) end
end
function Nitro.tick(AP, id)
  local n = Nitro.now
  if not n or n.id ~= id then return end
  local pawn = Effects.player_pawn()
  local same_level = n.gen == Diag.ui_level_gen and not Diag.feed_level_over and valid(pawn)
  local riding = same_level and not Effects.on_crash(pawn)
  if same_level and n.riding and not riding then n.who = Effects.who(pawn) end -- (off it: whoever is Crash now)
  if not same_level or not (riding or Effects.is_who(pawn, n.who)) then
    -- still in a level and not at the finish line: a new screen in the same level? Say so
    local odd = not Diag.feed_level_over and Effects.in_level()
    AP.log("[effect] Nitro Countdown Trap: " .. (odd and "stopped (new screen in the same level?)" or "the level ended or changed: stopped"))
    if odd then Effects.effect_say("Nitro stopped") end
    return stop(n, false)
  end
  if (Diag.death_count or 0) ~= n.deaths then return Diag.nitro_died(AP) end -- (in case the death hook missed it)
  if riding ~= (n.riding == true) then riding_changed(AP, n, pawn, riding) end
  if not n.time_trial and Nitro.in_time_trial() then Diag.nitro_to_text(AP) end -- (in case the hook missed it)
  local defused
  if n.time_trial then defused = froze_enough(n) else defused = broke_enough(n) end
  if defused then
    AP.log("[effect] Nitro Countdown Trap: " .. defused .. n.left .. " s left)")
    if Diag.ap_say then Diag.ap_say("Nitro defused!", "green") end
    return stop(n, true)
  end
  if not riding then count_down(n, pawn) end
  if n.left <= 0 then
    AP.log("[effect] Nitro Countdown Trap: time is up (" .. (n.time_trial and (tostring(n.frozen) .. " of " ..
      n.freeze_need .. " s frozen") or (n.broken .. " of " .. n.need .. " crates")) .. "): boom")
    stop(n, true)
    Effects.kill_player(AP, "nitro")
    return
  end
  U.later(1000, Nitro.tick, AP, id)
end

return Nitro
