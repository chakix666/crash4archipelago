-- RESEARCH ROUND for Branch 1 "Traps and Extras" (2026-11-30). Developer mode only (Diag.test_key registers nothing
-- otherwise). One Ctrl + key per effect: the owner presses it in a level and reports what happened; every key writes
-- a "[probe] ..." log line with the values before and after. Nothing here is used by the real items yet: what works
-- is built properly afterwards, and this file can then go.
--
--   Ctrl+1  one Aku Aku mask              Ctrl+2  invincibility (the game's own third mask)
--   Ctrl+3  lose all Aku Aku masks        Ctrl+4  lose a life (only when you have more than 1)
--   Ctrl+5  Small Crash for 10 s          Ctrl+6  Big Crash for 10 s
--   Ctrl+7  low gravity for 10 s          Ctrl+8  heavy gravity for 10 s
--   Ctrl+9  Wumpa Drain, then a counter-refresh try (issue #1)
--   Ctrl+0  Extra Life the "100 Wumpa" way (UpdatePlayerLives(..., true): does the counter show it?)
--   Ctrl+T  triple spin on / off           Ctrl+N  N. Verted open (unlock level -> Rude Awakening) / blocked
--   Ctrl+R  how many crates broken so far  Ctrl+H  the game's own HUD timer: show a 30 s countdown
local Diag = require("diag")
local U = require("util")
local valid = U.valid

local P = {}
P.SECONDS = 10                       -- timed effects (owner: 10 s)
P.SMALL = { scale = 0.6, speed = 1.15 }
P.BIG = { scale = 1.5, speed = 0.85 }
P.LOW_GRAVITY, P.HEAVY_GRAVITY = 0.5, 1.8

local function log(AP, text) AP.log("[probe] " .. text) end
local function lib(path) local o = StaticFindObject(path); return valid(o) and o or nil end
local MASKS = "/Script/Lava.Default__LavaMaskManagerFunctionLibrary"
local function aku_level(pawn)
  local l = "?"
  pcall(function() l = tostring(lib(MASKS):GetAkuMaskPowerLevel(pawn)) end)
  return l
end
local function lives(pc)
  local rules = FindFirstOf("ObjectRules_PlayerLives")
  local n
  pcall(function() n = tonumber(rules:GetPlayerLives(pc)) end)
  return n, rules
end
local function move(pawn)
  local m
  pcall(function() m = pawn.CharacterMovement end)
  return valid(m) and m or nil
end

-- Run fn now and undo after P.SECONDS, but only on the same Crash (a new level makes a new one: nothing to undo).
local function for_a_while(AP, name, pawn, fn, undo)
  local ok, err = pcall(fn)
  log(AP, name .. ": " .. (ok and "on" or ("FAILED " .. tostring(err))))
  if not ok then return end
  ExecuteWithDelay(P.SECONDS * 1000, function() ExecuteInGameThread(function()
    local now = Diag.player_pawn()
    if not (valid(now) and now == pawn) then log(AP, name .. ": level changed, nothing to undo"); return end
    local ok2, err2 = pcall(undo)
    log(AP, name .. ": back to normal" .. (ok2 and "" or (" FAILED " .. tostring(err2))))
  end) end)
end

local function resize(AP, name, pawn, size)
  local m = move(pawn)
  local scale0, speed0 = nil, nil
  pcall(function() local s = pawn:GetActorScale3D(); scale0 = { X = s.X, Y = s.Y, Z = s.Z } end)
  pcall(function() speed0 = m.MaxWalkSpeed end)
  log(AP, name .. ": scale " .. tostring(scale0 and scale0.X) .. ", walk speed " .. tostring(speed0))
  for_a_while(AP, name, pawn, function()
    pawn:SetActorScale3D({ X = size.scale, Y = size.scale, Z = size.scale })
    if m and speed0 then m.MaxWalkSpeed = speed0 * size.speed end
    local s = pawn:GetActorScale3D()
    log(AP, name .. ": now scale " .. tostring(s.X) .. ", walk speed " .. tostring(m and m.MaxWalkSpeed))
  end, function()
    pawn:SetActorScale3D(scale0 or { X = 1, Y = 1, Z = 1 })
    if m and speed0 then m.MaxWalkSpeed = speed0 end
  end)
end

local function gravity(AP, name, pawn, factor)
  local m = move(pawn)
  if not m then log(AP, name .. ": no movement component"); return end
  local g0 = m.GravityScale
  log(AP, name .. ": gravity scale " .. tostring(g0))
  for_a_while(AP, name, pawn, function()
    m.GravityScale = g0 * factor
    log(AP, name .. ": now gravity scale " .. tostring(m.GravityScale))
  end, function() m.GravityScale = g0 end)
end

P.keys = {
  { "ONE", "one Aku Aku", function(AP, pawn)
    local before = aku_level(pawn)
    local ok, r = pcall(function() return lib(MASKS):GrantAkuAkuMask(pawn, 1, true) end)
    log(AP, "one Aku Aku: level " .. before .. " -> " .. aku_level(pawn) .. " (call " .. tostring(ok) .. ", " .. tostring(r) .. ")")
  end },
  { "TWO", "invincibility", function(AP, pawn)
    local before = aku_level(pawn)
    local ok, r = pcall(function() return lib(MASKS):GrantAkuAkuMask(pawn, 3, true) end)
    log(AP, "invincibility: level " .. before .. " -> " .. aku_level(pawn) .. " (call " .. tostring(ok) .. ", " .. tostring(r) .. ")")
    ExecuteWithDelay(P.SECONDS * 1000, function() ExecuteInGameThread(function()
      log(AP, "invincibility: after " .. P.SECONDS .. " s the level is " .. aku_level(pawn) .. " (does the game end it by itself?)")
    end) end)
  end },
  { "THREE", "lose Aku Aku", function(AP, pawn)
    local before = aku_level(pawn)
    local ok, r = pcall(function() return lib(MASKS):RemoveAllAkuMasks(pawn) end)
    log(AP, "lose Aku Aku: level " .. before .. " -> " .. aku_level(pawn) .. " (call " .. tostring(ok) .. ", " .. tostring(r) .. ")")
  end },
  { "FOUR", "lose a life", function(AP, pawn, pc)
    local n, rules = lives(pc)
    if not n then log(AP, "lose a life: no lives rules (Modern mode?)"); return end
    if n <= 1 then log(AP, "lose a life: only " .. n .. " left, skipped (never a game over)"); return end
    local ok, err = pcall(function() rules:UpdatePlayerLives(pc, -1, false) end)
    log(AP, "lose a life: " .. n .. " -> " .. tostring(lives(pc)) .. (ok and "" or (" FAILED " .. tostring(err))))
  end },
  { "FIVE", "Small Crash", function(AP, pawn) resize(AP, "Small Crash", pawn, P.SMALL) end },
  { "SIX", "Big Crash", function(AP, pawn) resize(AP, "Big Crash", pawn, P.BIG) end },
  { "SEVEN", "low gravity", function(AP, pawn) gravity(AP, "low gravity", pawn, P.LOW_GRAVITY) end },
  { "EIGHT", "heavy gravity", function(AP, pawn) gravity(AP, "heavy gravity", pawn, P.HEAVY_GRAVITY) end },
  { "NINE", "Wumpa Drain + refresh", function(AP, pawn, pc)
    local ok = pcall(Diag.run_effect, AP, "Wumpa Drain Trap")
    -- counter refresh try (issue #1, idea 3): tell the game mode "Wumpa collected" with 0, like a real pickup would
    local ps = FindFirstOf("LavaPlayerState")
    local gm = FindFirstOf("LavaGameMode")
    local ok2, err2 = pcall(function() gm:GameEvent_WumpaCollected(pawn, pc, ps, 0) end)
    log(AP, "Wumpa Drain ran " .. tostring(ok) .. "; GameEvent_WumpaCollected(0): " .. tostring(ok2) ..
      (ok2 and "" or (" " .. tostring(err2))) .. " (did the counter on screen change?)")
  end },
  { "ZERO", "Extra Life (100 Wumpa way)", function(AP, pawn, pc)
    local n, rules = lives(pc)
    if not n then log(AP, "extra life: no lives rules (Modern mode?)"); return end
    local ok, err = pcall(function() rules:UpdatePlayerLives(pc, 1, true) end)
    log(AP, "extra life (bMaxWumpaReached=true): " .. n .. " -> " .. tostring(lives(pc)) ..
      (ok and "" or (" FAILED " .. tostring(err))) .. " (did the counter on screen show it?)")
  end },
  { "T", "triple spin", function(AP)
    local sm = FindFirstOf("LavaSaveManager")
    if not valid(sm) then log(AP, "triple spin: no save manager"); return end
    local before
    pcall(function() before = sm:GetTripleSpinUnlockStatus() end)
    local ok, err = pcall(function() sm:SetTripleSpinUnlockStatus(not before, false) end)
    local after
    pcall(function() after = sm:GetTripleSpinUnlockStatus() end)
    local row = "?"
    pcall(function() row = FindFirstOf("LavaOverlandMapGameFlow").TripleSpinUnlockLevel.RowName:ToString() end)
    log(AP, "triple spin: " .. tostring(before) .. " -> " .. tostring(after) .. (ok and "" or (" FAILED " .. tostring(err)))
      .. " (unlock level row on the map: " .. row .. "; does Crash spin faster now? not saved to disk)")
  end, true },
  { "N", "N. Verted open / blocked", function(AP)
    local gs = StaticFindObject("/Script/Lava.Default__LavaGameSettings")
    if not valid(gs) then log(AP, "N. Verted: no LavaGameSettings"); return end
    local cur = gs.BZUnlockLevel.RowName:ToString()
    local target = cur == "1-1" and (Diag.nverted_block_row or "AP_NVerted_Off") or "1-1"
    gs.BZUnlockLevel.RowName = FName(target)
    Diag.bz_real = nil
    pcall(Diag.poll_bz, AP)
    log(AP, "N. Verted unlock level " .. cur .. " -> " .. gs.BZUnlockLevel.RowName:ToString() ..
      "; the game says N. Verted unlocked = " .. tostring(Diag.bz_real) .. " (try N. Verted on a level panel)")
  end, true },
  { "R", "crates broken", function(AP)
    local gstate = FindFirstOf("LavaGameState")
    local scored, total = "?", "?"
    pcall(function() scored = gstate:GetScoredCrateCount() end)
    pcall(function() total = gstate:GetTotalCrateCount() end)
    log(AP, "crates broken so far: " .. tostring(scored) .. " of " .. tostring(total))
  end },
  { "H", "HUD timer", function(AP)
    local ui = lib("/Script/Lava.Default__LavaUIFunctionLibrary")
    local pawn = Diag.player_pawn()
    local ok, err = pcall(function() ui:HudTimerShow(pawn, 30.0, 3) end) -- 3 = Seconds
    log(AP, "HUD timer show 30 s: " .. tostring(ok) .. (ok and "" or (" " .. tostring(err))) .. " (is a timer on screen?)")
    for i = 1, 3 do
      ExecuteWithDelay(i * 1000, function() ExecuteInGameThread(function()
        pcall(function() ui:HudTimerUpdateTime(pawn, 30.0 - i) end)
      end) end)
    end
    ExecuteWithDelay(6000, function() ExecuteInGameThread(function()
      local ok2 = pcall(function() ui:HudTimerHide(pawn) end)
      log(AP, "HUD timer hidden: " .. tostring(ok2))
    end) end)
  end },
}

-- map_ok: the key also works on the world map (the rest need Crash in a level)
function P.install(AP)
  local bound = 0
  for _, k in ipairs(P.keys) do
    local key, name, fn, map_ok = k[1], k[2], k[3], k[4]
    local ok = pcall(Diag.test_key, Key[key], function()
      ExecuteInGameThread(function()
        local pawn, pc = Diag.player_pawn()
        if not map_ok and not (valid(pawn) and not Diag.on_map()) then log(AP, name .. ": go into a level first"); return end
        local ok2, err = pcall(fn, AP, pawn, pc)
        if not ok2 then log(AP, name .. ": error " .. tostring(err)) end
      end)
    end, { ModifierKey.CONTROL })
    if ok then bound = bound + 1 end
  end
  if Diag.dev_mode then log(AP, "research keys Ctrl+1..0, Ctrl+T, N, R, H ready (" .. bound .. ")") end
end

Diag.extras_probe = P
return P
