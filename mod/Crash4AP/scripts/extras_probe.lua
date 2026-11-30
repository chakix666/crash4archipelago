-- RESEARCH ROUND for Branch 1 "Traps and Extras" (2026-11-30). Developer mode only (Diag.test_key registers nothing
-- otherwise). One Ctrl + key per effect: the owner presses it in a level and reports what happened; every key writes
-- a "[probe] ..." log line with the values before and after. Nothing here is used by the real items yet: what works
-- is built properly afterwards, and this file can then go.
--
-- ROUND 2 (2026-11-30, after the owner's first test): Ctrl+1 steps up one mask level; timed effects now really
-- end (the old "same Crash?" check compared two copies of one object and never matched); Ctrl+8 heavy gravity cut;
-- low gravity 0.5 -> 0.65; counters (issue #1) through the rules' own UpdateUI; crates on Ctrl+B (Ctrl+R is UE4SS's
-- "reload all mods" key); N. Verted kept open for the test; the HUD timer as minutes:seconds, updated by us.
--
--   Ctrl+1  one Aku Aku mask (one level up)  Ctrl+2  invincibility (the game's own third mask)
--   Ctrl+3  lose all Aku Aku masks           Ctrl+4  lose a life (only with more than 1) + counter refresh
--   Ctrl+5  Small Crash for 10 s             Ctrl+6  Big Crash for 10 s
--   Ctrl+7  low gravity for 10 s             Ctrl+9  Wumpa Drain + counter refresh
--   Ctrl+0  Extra Life + counter refresh     Ctrl+T  triple spin on / off
--   Ctrl+N  N. Verted open / blocked         Ctrl+B  how many crates broken so far
--   Ctrl+H  the game's own HUD timer: 30 s countdown as 0:30, counting down by itself or by us
-- ROUND 3: the lives counter. Ctrl+0 Extra Life, then the lives widget's own ExtraLifeEvent (the "+1" animation),
-- and the lives read again 3 s later (is the life "banked" and only counted later?). Ctrl+4 lose a life, then the
-- widget's DeathUpdate(new value). Ctrl+H passes tenths (3.0 = 0:30; round 2 showed "0:300").
-- Ctrl+8 (owner's request): Wumpa Bundle (+10) with the same Wumpa counter redraw that fixed the Wumpa Drain.
-- ROUND 4: Extra Life added nothing even at 4 lives (it worked on 2026-11-28): Ctrl+0 now logs the difficulty
-- rules first (Modern = infinite lives, no counter?). Ctrl+H: the timer shows a stray last digit ("0:020" for 2 s);
-- each press tries the next format with 30.0 (1 = M:SS.t, 2 = M:SS.tt, 4 = S.t, 0 = M:SS).
-- Owner: Retro mode. New suspect: FindFirstOf("ObjectRules_PlayerLives") may return a LEFTOVER copy from an earlier
-- level (the 2026-11-28 test ran right after the game started, with only one copy). Ctrl+0 / Ctrl+4 now take the
-- lives rules from the current game mode's own ActiveObjectRules list and log both.
local Diag = require("diag")
local U = require("util")
local valid = U.valid

local P = {}
P.SECONDS = 10                       -- timed effects (owner: 10 s)
P.SMALL = { scale = 0.6, speed = 1.15 }
P.BIG = { scale = 1.5, speed = 0.85 }
P.LOW_GRAVITY = 0.65 -- owner: 0.5 was great but a bit too floaty

local function log(AP, text) AP.log("[probe] " .. text) end
local function lib(path) local o = StaticFindObject(path); return valid(o) and o or nil end
local MASKS = "/Script/Lava.Default__LavaMaskManagerFunctionLibrary"
local function aku_level(pawn)
  local l = "?"
  pcall(function() l = tostring(lib(MASKS):GetAkuMaskPowerLevel(pawn)) end)
  return l
end
-- counter refresh (issue #1): the lives rules' own UpdateUI(controller, bMaxWumpaReached)
local function lives_ui(AP, rules, pc)
  local ok, err = pcall(function() rules:UpdateUI(pc, false) end)
  log(AP, "  lives UpdateUI: " .. tostring(ok) .. (ok and "" or (" " .. tostring(err))))
end
-- counter refresh (issue #1): the Wumpa rules' UpdateUI(controller, actor, collectible, method)
local function wumpa_ui(AP, pawn, pc)
  local rules = FindFirstOf("ObjectRules_Wumpa")
  if not valid(rules) then log(AP, "  Wumpa UpdateUI: no Wumpa rules"); return end
  local ok, err = pcall(function() rules:UpdateUI(pc, pawn, pawn, 0) end)
  log(AP, "  Wumpa UpdateUI: " .. tostring(ok) .. (ok and "" or (" " .. tostring(err))))
end
-- the lives counter on screen (UI_SP_Icon_Lives_C): looked up fresh on every press, never kept
local function lives_widget()
  for _, w in ipairs(FindAllOf("UI_SP_Icon_Lives_C") or {}) do
    local ok, shown = pcall(function()
      return w:IsValid() and not w:GetFullName():find("Default__", 1, true) and w:IsVisible()
    end)
    if ok and shown then return w end
  end
  return nil
end
-- the lives rules of THIS level: from the current game mode's ActiveObjectRules (not a search, which can find a
-- leftover copy from an earlier level). Logs every active rule's class once per press when asked.
local function current_lives_rules(AP, pawn, say)
  local gm
  pcall(function() gm = StaticFindObject("/Script/Engine.Default__GameplayStatics"):GetGameMode(pawn) end)
  if not valid(gm) then if say then log(AP, "  no current game mode") end; return nil end
  local found, names = nil, {}
  pcall(function()
    gm.ActiveObjectRules:ForEach(function(_, elem) -- (UE4SS arrays: ForEach hands a wrapper, :get() the object)
      local r = elem:get()
      local cls = "?"
      pcall(function() cls = r:GetClass():GetFName():ToString() end)
      names[#names + 1] = cls
      if not found and cls:find("Lives", 1, true) then found = r end
    end)
  end)
  if say then log(AP, "  active rules of this level: " .. table.concat(names, ", ")) end
  return found
end
local function lives(pc, rules)
  rules = rules or FindFirstOf("ObjectRules_PlayerLives")
  local n
  pcall(function() n = tonumber(rules:GetPlayerLives(pc)) end)
  return n, rules
end
-- the same Crash? (two copies of one game object are never ==: compare where they live in memory)
local function same(a, b)
  local ok, r = pcall(function() return a:GetAddress() == b:GetAddress() end)
  if ok then return r end
  local ok2, r2 = pcall(function() return a:GetFullName() == b:GetFullName() end)
  return ok2 and r2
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
    if not (valid(now) and same(now, pawn)) then log(AP, name .. ": level changed, nothing to undo"); return end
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


-- the map path of the level Crash is in, e.g. "/L062/Maps/L062_MASTER.L062_MASTER:PersistentLevel"
local function level_path(pawn)
  local full = ""
  pcall(function() full = pawn:GetFullName() end)
  return full:match("^%S+%s+(.-:PersistentLevel)") or ""
end
function P.lives_change(AP, pawn, pc, n)
  local path = level_path(pawn)
  log(AP, (n > 0 and "extra life" or "lose a life") .. ": Crash's level is " .. (path ~= "" and path or "?"))
  local pick
  for _, cls in ipairs({ "ObjectRules_PlayerLives", "ObjectRules_BonusPathLives", "ObjectRules_FlashbackLives",
      "ObjectRules_TimeTrialPlayerLives", "ObjectRules_CouchPlay_PlayerLives" }) do
    for _, r in ipairs(FindAllOf(cls) or {}) do
      local full, lv, can = "?", "?", "?"
      pcall(function() full = r:GetFullName() end)
      pcall(function() lv = tostring(r:GetPlayerLives(pc)) end)
      pcall(function() can = tostring(r:GetCanLoseLives()) end)
      local here = path ~= "" and full:find(path, 1, true) ~= nil and not full:find("Default__", 1, true)
      log(AP, "  " .. (here and "THIS LEVEL " or "") .. full .. " | lives " .. lv .. ", can lose " .. can)
      if here and not pick then pick = r end
    end
  end
  if not pick then log(AP, "  no lives rules of this level found: nothing changed"); return end
  local before = "?"
  pcall(function() before = tostring(pick:GetPlayerLives(pc)) end)
  if n < 0 and tonumber(before) and tonumber(before) <= 1 then log(AP, "  only 1 life: skipped (never a game over)"); return end
  local ok, err = pcall(function() pick:UpdatePlayerLives(pc, n, false) end)
  local okui = pcall(function() pick:UpdateUI(pc, false) end)
  local after = "?"
  pcall(function() after = tostring(pick:GetPlayerLives(pc)) end)
  log(AP, "  changed by " .. n .. ": " .. before .. " -> " .. after .. (ok and "" or (" FAILED " .. tostring(err))) ..
    ", redraw " .. tostring(okui) .. " (did the counter show it at once?)")
end

P.keys = {
  { "ONE", "one Aku Aku", function(AP, pawn)
    local before = aku_level(pawn)
    local nxt = math.min((tonumber(before) or 0) + 1, 3) -- one level up, like a mask crate (2 masks + 1 = invincible)
    local ok, r = pcall(function() return lib(MASKS):GrantAkuAkuMask(pawn, nxt, true) end)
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
  { "FIVE", "Small Crash", function(AP, pawn) resize(AP, "Small Crash", pawn, P.SMALL) end },
  { "SIX", "Big Crash", function(AP, pawn) resize(AP, "Big Crash", pawn, P.BIG) end },
  { "SEVEN", "low gravity", function(AP, pawn) gravity(AP, "low gravity", pawn, P.LOW_GRAVITY) end },
  { "EIGHT", "Wumpa Bundle + refresh", function(AP, pawn, pc)
    local ok = pcall(Diag.run_effect, AP, "Wumpa Bundle")
    log(AP, "Wumpa Bundle ran " .. tostring(ok) .. " (did the counter go up at once?)")
    wumpa_ui(AP, pawn, pc)
  end },
  { "NINE", "Wumpa Drain + refresh", function(AP, pawn, pc)
    local ok = pcall(Diag.run_effect, AP, "Wumpa Drain Trap")
    log(AP, "Wumpa Drain ran " .. tostring(ok) .. " (did the counter on screen change this time?)")
    wumpa_ui(AP, pawn, pc)
  end },
  -- ROUND 5 (owner: "start from scratch"): every lives-rules object in memory is listed; the one that belongs to the
  -- level you are in (its full name holds the same map path as Crash's) gets the change, never a "Default__" template.
  { "ZERO", "Extra Life (from scratch)", function(AP, pawn, pc) P.lives_change(AP, pawn, pc, 1) end },
  { "FOUR", "lose a life (from scratch)", function(AP, pawn, pc) P.lives_change(AP, pawn, pc, -1) end },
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
    -- keep it the way the test set it (otherwise "N. Verted OFF for this seed" closes it again a second later)
    Diag.nverted_probe_open = target == "1-1"
    gs.BZUnlockLevel.RowName = FName(target)
    Diag.bz_real = nil
    pcall(Diag.poll_bz, AP)
    log(AP, "N. Verted unlock level " .. cur .. " -> " .. gs.BZUnlockLevel.RowName:ToString() ..
      "; the game says N. Verted unlocked = " .. tostring(Diag.bz_real) .. " (try N. Verted on a level panel)")
  end, true },
  { "B", "crates broken", function(AP)
    local gstate = FindFirstOf("LavaGameState")
    local scored, total = "?", "?"
    pcall(function() scored = gstate:GetScoredCrateCount() end)
    pcall(function() total = gstate:GetTotalCrateCount() end)
    log(AP, "crates broken so far: " .. tostring(scored) .. " of " .. tostring(total))
  end },
  { "H", "HUD timer", function(AP)
    local ui = lib("/Script/Lava.Default__LavaUIFunctionLibrary")
    local pawn = Diag.player_pawn()
    local formats = { 1, 2, 4, 0 }
    P.timer_try = (P.timer_try or 0) % #formats + 1
    local fmt = formats[P.timer_try]
    local ok, err = pcall(function() ui:HudTimerShow(pawn, 30.0, fmt) end)
    log(AP, "HUD timer show 30.0 in format " .. fmt .. ": " .. tostring(ok) .. (ok and "" or (" " .. tostring(err))) ..
      " (what does it look like?)")
    for i = 1, 10 do
      ExecuteWithDelay(i * 1000, function() ExecuteInGameThread(function()
        pcall(function() ui:HudTimerUpdateTime(pawn, 30.0 - i) end)
      end) end)
    end
    ExecuteWithDelay(11000, function() ExecuteInGameThread(function()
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
  if Diag.dev_mode then log(AP, "research keys round 5: Ctrl+1..0, T, N, B, H ready (" .. bound .. ")") end
end

Diag.extras_probe = P
return P
