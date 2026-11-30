-- EFFECTS AND DEATHS: death detection (DeathLink out), killing Crash (DeathLink in, Nitro Trap), received filler and
-- trap effects (waiting for a level when needed), the lives reset at a seed's first level. Part of the game-side mod;
-- diagnostics.lua loads it.
local D = require("generated_data")
local Diag = require("diag")
local U = require("util")
local try, text_of, norm_name, val, valid, node_name = U.try, U.text_of, U.norm_name, U.val, U.valid, U.node_name


-- DEATH / LIVES / WUMPA PROBE (2026-11-27, research for DeathLink, the Nitro Trap and Extra Life). Lines start with
-- [death]. The game's GameEvent_PlayerDied hook never fires, so this tries other signals and logs which ones work:
--   hooks (log only): the death and lives rule objects' OnPlayerDied, the game mode's respawn functions
--   watched every 2 s in a level (cached objects, no searching): lives (PlayerLives:GetPlayerLives) and the
--     level's death counter on the HUD blackboard (key from PlayerDeaths.DeathsKey)
--   test keys in a level: Ctrl+K / Ctrl+H = kill Crash (Nitro / fall), Ctrl+L = +1 life,
--     Ctrl+W = +10 Wumpa
Diag.death_probe = false -- research done 2026-11-28; true = [death] logging + the Ctrl test keys
function Diag.death_hooks(AP)
  if Diag.death_hooked then return end
  Diag.death_hooked = true
  local res = {}
  for _, path in ipairs({ "/Script/Lava.ObjectRules_PlayerDeaths:OnPlayerDied",
      "/Script/Lava.ObjectRules_PlayerLives:OnPlayerDied", "/Script/Lava.LavaGameMode:GameEvent_PlayerRespawn",
      "/Script/Lava.LavaGameMode:RespawnPlayer", "/Script/Lava.ObjectRules_PlayerLives:UpdatePlayerLives" }) do
    local name = path:match("%.([%w_]+:[%w_]+)$")
    local is_death = name == "ObjectRules_PlayerDeaths:OnPlayerDied"
    local ok = pcall(RegisterHook, path, function(self)
      if Diag.death_probe then AP.log("[death] game ran " .. name) end
      -- DEATHS (confirmed 2026-11-28): the death rule's OnPlayerDied runs once per death. Tell the client (it
      -- sends a DeathLink only when death_link is on). A death the mod caused itself (a received DeathLink) is
      -- not reported back (AP.death_is_ours: a window of a few seconds after the kill, see main.lua).
      if is_death then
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
-- KILL CRASH (for a received DeathLink and the Nitro Trap). Tried and failed on 2026-11-28: the console command
-- KillMe (not in the released game), the character's ApplyMaxDamage() / SetActorHealth(0) (Crash has no health:
-- -1/-1, every hit is lethal). Now: the combat library's KillPlayer(controller, instigator, victim, damage type),
-- the same kind of call the game's hazards make. The damage type picks the death:
--   Ctrl+K: Nitro      /CharacterCommon/Data/DT_NitroDamage.DT_NitroDamage_C
--   Ctrl+H: fall       /DeathSequences/Data/DamageData_Generic/DT_FallToDeath.DT_FallToDeath_C
-- (paths from the UE4SS object dump; Ctrl+J is UE4SS's own "dump all objects" key, so it is not used)
Diag.kill_damage_types = {
  nitro = "/CharacterCommon/Data/DT_NitroDamage.DT_NitroDamage_C",
  fall = "/DeathSequences/Data/DamageData_Generic/DT_FallToDeath.DT_FallToDeath_C",
}
function Diag.player_pawn()
  local pc = FindFirstOf("LavaPlayerController")
  if not valid(pc) then return nil, nil end
  local pawn
  pcall(function() pawn = pc:K2_GetPawn() end)
  if not valid(pawn) then pcall(function() pawn = pc.Pawn end) end
  return pawn, pc
end
-- kind = "nitro" or "fall". Returns true when the game accepted the call.
function Diag.kill_player(AP, kind)
  local pawn, pc = Diag.player_pawn()
  if not (valid(pawn) and valid(pc)) then AP.log("[death] kill: no player character (in a level?)"); return false end
  local lib = StaticFindObject("/Script/TfbCombat.Default__TfbCombatFunctionLibrary")
  local dt = StaticFindObject(Diag.kill_damage_types[kind] or Diag.kill_damage_types.nitro)
  if not valid(lib) then AP.log("[death] kill: combat library not found"); return false end
  if not valid(dt) then AP.log("[death] kill: damage type " .. tostring(kind) .. " not loaded"); return false end
  local ok, err = pcall(function() lib:KillPlayer(pc, pawn, pawn, dt) end)
  AP.log("[death] kill (" .. tostring(kind) .. "): KillPlayer " .. tostring(ok) .. (ok and "" or (" " .. tostring(err))))
  return ok
end

-- RECEIVED EFFECTS (filler / traps) and DEATHLINK, built on the 2026-11-28 tests:
--   Extra Life       the LEVEL'S OWN lives rules (Diag.lives_rules) UpdatePlayerLives(controller, 1, false) + UpdateUI:
--                    the counter shows it at once (2026-11-30; before, a leftover copy was changed: issue #1). Retro
--                    mode; Modern mode has no lives, so nothing happens there
--   Wumpa Bundle     player state AddWumpa(10) + the Wumpa rules' UpdateUI: the counter shows it at once (2026-11-30)
--   Wumpa Drain Trap AddWumpa(-n) for up to 25 fruit, same redraw (tested 2026-11-30)
--   Nitro Trap       kill with Nitro damage (a real death: it is sent out as a DeathLink like any other)
-- Effects need Crash in a level. Received on the map (or while loading), they wait and are applied one by one,
-- a few seconds into the next level. (Kept over a game restart: EFFECT lines in lua_state.txt.)
-- (the waiting list is AP.pending_effects: main.lua keeps it in lua_state.txt, so it survives a game restart)
Diag.WUMPA_BUNDLE, Diag.WUMPA_DRAIN = 10, 25

-- THE LEVEL'S OWN RULES (Branch 1 research, 2026-11-30; fixes GitHub issue #1): the lives counter on screen belongs
-- to the level's own lives rules (ObjectRules_SPPlayerLives_C inside the level's game state). Leftover copies from
-- earlier levels sit in /Engine/Transient and a "Default__" template exists too; FindFirstOf found those, so a life
-- added or taken never reached the counter until the next change. So: the rules object whose full name holds the
-- map path of the level Crash is in. Looked up fresh each time (never kept: a level change frees it).
function Diag.level_path(pawn)
  local full = ""
  pcall(function() full = pawn:GetFullName() end)
  return full:match("^%S+%s+(.-:PersistentLevel)") or ""
end
-- prefer: a class name containing this text first (e.g. "SPPlayerLives" over its twin "BonusPathLives")
function Diag.level_rules(pawn, class, prefer, find_all)
  local path = Diag.level_path(pawn)
  if path == "" then return nil end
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
function Diag.lives_rules(pawn) return Diag.level_rules(pawn, "ObjectRules_PlayerLives", "SPPlayerLives") end
-- Change the lives by n on the level's own rules and redraw the counter. Returns before, after (nil when the level
-- has no lives: Modern mode, or no level).
function Diag.change_lives(pawn, pc, n)
  local rules = Diag.lives_rules(pawn)
  if not valid(rules) then return nil end
  local before, after
  pcall(function() before = tonumber(rules:GetPlayerLives(pc)) end)
  pcall(function() rules:UpdatePlayerLives(pc, n, false) end)
  pcall(function() rules:UpdateUI(pc, false) end)
  pcall(function() after = tonumber(rules:GetPlayerLives(pc)) end)
  return before, after
end
-- Redraw the Wumpa counter (the Wumpa rules' own UpdateUI; research 2026-11-30: shows the new count at once).
function Diag.wumpa_redraw(pawn, pc)
  local rules = Diag.level_rules(pawn, "ObjectRules_Wumpa") or FindFirstOf("ObjectRules_Wumpa")
  return valid(rules) and pcall(function() rules:UpdateUI(pc, pawn, pawn, 0) end)
end
function Diag.in_level()
  if Diag.on_map() then return false end
  local pawn = Diag.player_pawn()
  return valid(pawn)
end
function Diag.run_effect(AP, name)
  local pawn, pc = Diag.player_pawn()
  if name == "Extra Life" then
    local before, after = Diag.change_lives(pawn, pc, 1)
    AP.log("[effect] Extra Life: " .. (before and ("lives " .. tostring(before) .. " -> " .. tostring(after))
      or "no lives in this level (Modern mode?)"))
  elseif name == "Wumpa Bundle" or name == "Wumpa Drain Trap" then
    local ps = FindFirstOf("LavaPlayerState")
    local have = 0
    pcall(function() have = tonumber(ps.CollectedWumpa) or 0 end)
    local n = name == "Wumpa Bundle" and Diag.WUMPA_BUNDLE or -math.min(Diag.WUMPA_DRAIN, have)
    local ok, err = true, nil
    if n ~= 0 then ok, err = pcall(function() ps:AddWumpa(n) end) end
    local redrawn = Diag.wumpa_redraw(pawn, pc) -- the counter shows it at once (issue #1)
    local now = "?"
    pcall(function() now = val(ps.CollectedWumpa) end)
    AP.log(string.format("[effect] %s: %+d Wumpa %s (%d -> %s, counter redrawn: %s)", name, n,
      ok and "" or ("failed " .. tostring(err)), have, now, tostring(redrawn)))
  elseif name == "Nitro Trap" then
    local ok = Diag.kill_player(AP, "nitro")
    AP.log("[effect] Nitro Trap: " .. (ok and "boom" or "could not kill"))
  else
    AP.log("[effect] " .. tostring(name) .. ": no effect for this item")
  end
end
-- Is the game ready for this effect (the objects it needs exist)? Code review 2026-11-29 (CR4-009): an effect was
-- taken off the list and then failed when, say, the lives rules were not loaded yet, and it was lost. Now it waits
-- for them a little. Only "not there yet" waits: once an effect has RUN it is never run again, even if it reported
-- an error (it may have worked half-way, and a second Extra Life or Nitro Trap would be wrong).
Diag.effect_max_waits = 5  -- tries 2 s apart while in a level; then it runs anyway (and may fail, as before)
function Diag.effect_ready(name)
  local pawn, pc = Diag.player_pawn()
  if name == "Extra Life" then
    if not (valid(Diag.lives_rules(pawn)) and valid(pc)) then return false, "lives not loaded yet" end
  elseif name == "Wumpa Bundle" or name == "Wumpa Drain Trap" then
    if not valid(FindFirstOf("LavaPlayerState")) then return false, "Wumpa counter not loaded yet" end
  elseif name == "Nitro Trap" then
    if not (valid(pawn) and valid(pc)) then return false, "no Crash to hit yet" end
  end
  return true
end

function Diag.apply_effect(AP, name)
  AP.pending_effects = AP.pending_effects or {}
  AP.pending_effects[#AP.pending_effects + 1] = name
  if AP.save_state then pcall(AP.save_state) end
  if Diag.in_level() then return Diag.flush_effects(AP) end -- in a level: now (after any still waiting)
  AP.log("[effect] " .. tostring(name) .. ": waiting for the next level (" .. #AP.pending_effects .. " waiting)")
end
-- LIVES at the start of a seed (asked for 2026-11-28): a save from normal play brought its lives (e.g. 15) into the
-- seed. The first time a level is played with a seed, lives are set back to the game's default (4), by adding the
-- difference with the lives rules' UpdatePlayerLives (which also redraws the counter). Done once per seed (LIVES_RESET in lua_state.txt), so reconnecting never
-- refills lives. Extra Life items received are added on top as usual (effects come 2 s later).
function Diag.reset_lives_once(AP)
  if not AP.slot or AP.lives_reset then return end
  local pawn, pc = Diag.player_pawn()
  local rules = Diag.lives_rules(pawn) -- the level's own lives rules (see Diag.level_rules: a search found leftovers)
  if not (valid(rules) and valid(pc)) then return end
  -- (SetPlayerLivesToDefault changed the value but not the counter on screen, 2026-11-28; UpdatePlayerLives redraws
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

-- level start: apply what waited, one every 4 s (so two Nitro Traps are two deaths, not one)
function Diag.flush_effects(AP)
  local q = AP.pending_effects or {}
  if #q == 0 or Diag.flushing then return end
  Diag.flushing = true
  local function step()
    local q2 = AP.pending_effects or {}
    if #q2 == 0 or not Diag.in_level() then Diag.flushing = false; Diag.effect_waits = 0; return end
    local ready, why = Diag.effect_ready(q2[1])
    if not ready then
      Diag.effect_waits = (Diag.effect_waits or 0) + 1
      if Diag.effect_waits <= Diag.effect_max_waits then
        if Diag.effect_waits == 1 then AP.log("[effect] " .. tostring(q2[1]) .. ": " .. why .. ", waiting (kept on the list)") end
        ExecuteWithDelay(2000, function() ExecuteInGameThread(step) end)
        return
      end
      AP.log("[effect] " .. tostring(q2[1]) .. ": still " .. why .. " after " .. Diag.effect_max_waits .. " tries: trying anyway")
    end
    Diag.effect_waits = 0
    local name = table.remove(q2, 1)
    if AP.save_state then pcall(AP.save_state) end -- removed before running: an effect never runs twice
    pcall(Diag.run_effect, AP, name)
    ExecuteWithDelay(4000, function() ExecuteInGameThread(step) end)
  end
  step()
end
-- A received DeathLink: kill Crash with Nitro. Only in a level (on the map there is nothing to kill: the death is
-- skipped, as most Archipelago games do). The death it causes is not sent back (AP.death_is_ours).
function Diag.deathlink_kill(AP)
  if not Diag.in_level() then
    AP.suppress_death_until = nil
    AP.log("[deathlink] received a death while not in a level: skipped")
    return
  end
  AP.log("[deathlink] received a death: Crash goes boom")
  if not Diag.kill_player(AP, "nitro") then AP.suppress_death_until = nil end
end

return Diag
