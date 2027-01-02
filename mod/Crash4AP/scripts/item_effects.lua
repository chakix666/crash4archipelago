-- WHAT EACH EXTRA AND TRAP DOES, one entry each in Effects.LIST at the end of this file (effects.lua has the waiting list
-- and says what an entry holds). How each one works was found by research, see docs/branches/traps-and-extras.md.
-- A new one: its number and name in worlds/crash4/data.py, its option weight in options.py, and an entry here.
-- Part of the game-side mod; core.lua loads it.
local Diag = require("diag")
-- (This file's own names live in its own table, Items; tests reach them through require("item_effects"). It puts none
-- on the shared table.)
local Items = {}
local U = require("util")
local Effects, Nitro = require("effects"), require("nitro")
local val, valid = U.val, U.valid

Items.WUMPA_BUNDLE, Items.WUMPA_DRAIN = 10, 25
Items.EFFECT_SECONDS = 10 -- (the timed ones)
Items.SIZE = { small = { scale = 0.6, speed = 1.15 }, big = { scale = 1.5, speed = 0.85 } }
Items.LOW_GRAVITY = 0.35 -- (tried in game: 0.65 and 0.5 were not strong enough)
local MASK_LIB = "/Script/Lava.Default__LavaMaskManagerFunctionLibrary"
function Items.mask_lib() local o = StaticFindObject(MASK_LIB); return valid(o) and o or nil end

-- One timed change of a kind ("size", "gravity") at a time. The first one notes Crash's normal values (base); a
-- second one of the same kind replaces the first (from the same base) and starts the 10 s again; when the last one
-- ends, the base comes back. A new level means a new Crash: nothing to undo then (the old one is gone).
-- Over while Crash rides a vehicle (the player is the vehicle then): undone as soon as he is off it.
-- read_base(pawn) returns the normal values; apply(pawn, base) and restore(pawn, base) get the player of that moment.
Items.timed = {}
function Items.timed_change(AP, kind, label, pawn, read_base, apply, restore)
  local st = Items.timed[kind]
  if not (st and Effects.is_who(pawn, st.who)) then
    local ok, base = pcall(read_base, pawn)
    if not ok then AP.log("[effect] " .. label .. ": could not read Crash's values: " .. tostring(base)); return false end
    st = { who = Effects.who(pawn), base = base, gen = 0 }
    Items.timed[kind] = st
  end
  st.gen = st.gen + 1
  local mine = st.gen
  local ok, err = pcall(apply, pawn, st.base)
  AP.log("[effect] " .. label .. ": " .. (ok and ("on for " .. Items.EFFECT_SECONDS .. " s") or ("failed " ..
    tostring(err))))
  if not ok then return false end
  local visit, waited = Diag.ui_level_gen, false
  local function over()
    local cur = Items.timed[kind]
    if not cur or cur.gen ~= mine then return end -- a newer one of this kind took over
    local now = Effects.player_pawn()
    if Diag.ui_level_gen == visit and valid(now) and not Effects.on_crash(now) then
      if not waited then AP.log("[effect] " .. label .. ": over, but Crash is riding: undone once he is off") end
      waited = true
      return U.later(1000, over)
    end
    Items.timed[kind] = nil
    if not Effects.is_who(now, cur.who) then return end -- another level: nothing to undo
    local ok2, err2 = pcall(restore, now, cur.base)
    AP.log("[effect] " .. label .. ": over" .. (ok2 and "" or (" (restore failed: " .. tostring(err2) .. ")")))
    if ok2 then Effects.effect_say(Effects.effect_label(label) .. " wore off") end
  end
  U.later(Items.EFFECT_SECONDS * 1000, over)
  return true
end
local function movement(pawn)
  local m
  pcall(function() m = pawn.CharacterMovement end)
  return valid(m) and m or nil
end
function Items.resize_crash(AP, label, pawn, size)
  return Items.timed_change(AP, "size", label, pawn, function(crash)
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
function Items.low_gravity(AP, pawn)
  if not movement(pawn) then AP.log("[effect] Low Gravity Trap: no movement component"); return false end
  return Items.timed_change(AP, "gravity", "Low Gravity Trap", pawn,
    function(crash) return movement(crash).GravityScale end,
    function(crash, base) movement(crash).GravityScale = base * Items.LOW_GRAVITY end,
    function(crash, base) movement(crash).GravityScale = base end)
end
-- Aku Aku: one level more (0 none, 1, 2 gold, 3 invincible), like a mask crate; Invincibility: straight to 3.
function Items.aku_level(pawn)
  local l
  pcall(function() l = tonumber(Items.mask_lib():GetAkuMaskPowerLevel(pawn)) end)
  return l
end
-- Returns whether the mask level reached `level` (nil when it cannot be read: then it is not checked).
function Items.grant_aku(AP, label, pawn, level)
  local before = Items.aku_level(pawn)
  local ok, err = pcall(function() Items.mask_lib():GrantAkuAkuMask(pawn, level, true) end)
  local after = Items.aku_level(pawn)
  AP.log("[effect] " .. label .. ": masks " .. tostring(before) .. " -> " .. tostring(after) ..
    (ok and "" or (" failed " .. tostring(err))))
  if after == nil then return nil end
  return after >= level
end

function Items.run_mask(AP, name, pawn)
  local have = Items.aku_level(pawn) or 0
  local want = name == "Invincibility" and 3 or math.min(have + 1, 3)
  if name == "Aku Aku" and have >= 3 then Effects.effect_say("Aku Aku: already at full power") end
  local got = Items.grant_aku(AP, name, pawn, want)
  -- (already at that level before: nothing to wait for)
  if got == false and have < want then return Effects.crash_defer(AP, name, pawn, "the game did not give the mask") end
  Effects.crash_done(AP, name)
  if name == "Invincibility" then Items.watch_invincibility(AP, pawn) end
end

-- Invincibility is ended by the game itself (the mask level drops from 3): check once a second, for up to a minute,
-- and say when it is over. A newer Invincibility takes over the watch.
function Items.watch_invincibility(AP, pawn)
  Items.invinc_id = (Items.invinc_id or 0) + 1
  local id, gen, who, tries = Items.invinc_id, Diag.ui_level_gen, Effects.who(pawn), 0
  local function check()
    if Items.invinc_id ~= id or Diag.ui_level_gen ~= gen or Diag.feed_level_over then return end
    tries = tries + 1
    local now = Effects.player_pawn()
    if not Effects.is_who(now, who) then return end
    local l = Items.aku_level(now)
    if l and l < 3 then
      AP.log("[effect] Invincibility: over (masks " .. l .. ")")
      Effects.effect_say("Invincibility wore off")
      return
    end
    if tries < 60 then U.later(1000, check) end
  end
  U.later(1000, check)
end

-- up to WUMPA_DRAIN fruit taken, or WUMPA_BUNDLE given
function Items.wumpa(AP, name, pawn, pc, bundle)
  local ps = Effects.player_state()
  local have = 0
  pcall(function() have = tonumber(ps.CollectedWumpa) or 0 end)
  local n = bundle and Items.WUMPA_BUNDLE or -math.min(Items.WUMPA_DRAIN, have)
  if n == 0 then Effects.effect_say("Wumpa Drain: no Wumpa to take") end
  local ok, err = true, nil
  if n ~= 0 then ok, err = pcall(function() ps:AddWumpa(n) end) end
  local redrawn = Effects.wumpa_redraw(pawn, pc) -- the counter shows it at once (issue #1)
  local now = "?"
  pcall(function() now = val(ps.CollectedWumpa) end)
  AP.log(string.format("[effect] %s: %+d Wumpa %s (%d -> %s, counter redrawn: %s)", name, n,
    ok and "" or ("failed " .. tostring(err)), have, now, tostring(redrawn)))
end
function Items.lose_life(AP, name, pawn, pc)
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
end

-- ------------------------------------------------------------------ what each one needs
local function lives_ready(pawn, pc)
  if not (valid(Effects.lives_rules(pawn)) and valid(pc)) then return "lives not loaded yet" end
end
local function wumpa_ready() if not valid(Effects.player_state()) then return "Wumpa counter not loaded yet" end end
local function masks_ready(pawn) if not (valid(pawn) and Items.mask_lib()) then return "no Crash / masks yet" end end
local function crash_ready(pawn) if not valid(pawn) then return "no Crash yet" end end

-- ------------------------------------------------------------------ the list
local LIST = Effects.LIST
-- The LEVEL'S OWN lives rules (Effects.lives_rules): the counter shows it at once (issue #1). Modern mode has no lives.
LIST["Extra Life"] = { ready = lives_ready, run = function(AP, _, pawn, pc)
  local before, after = Effects.change_lives(pawn, pc, 1)
  AP.log("[effect] Extra Life: " .. (before and ("lives " .. tostring(before) .. " -> " .. tostring(after))
    or "no lives in this level (Modern mode?)"))
  if not before then Effects.effect_say("Extra Life: no lives to add in this mode") end
end }
LIST["Lose a Life Trap"] = { ready = lives_ready, run = Items.lose_life } -- (never below 1)
LIST["Wumpa Bundle"] = { ready = wumpa_ready, run = function(AP, name, pawn, pc) Items.wumpa(AP, name, pawn, pc, true) end }
LIST["Wumpa Drain Trap"] = { ready = wumpa_ready, run = Items.wumpa }
-- One mask level more (at most 3 = invincible); Invincibility: straight to 3.
LIST["Aku Aku"] = { needs_crash = true, done_itself = true, ready = masks_ready, run = Items.run_mask }
LIST["Invincibility"] = { needs_crash = true, done_itself = true, ready = masks_ready, run = Items.run_mask }
LIST["Lose Aku Aku Trap"] = { needs_crash = true, ready = masks_ready, run = function(AP, name, pawn)
  local before = Items.aku_level(pawn)
  if before == 0 then Effects.effect_say("Lose Aku Aku: no Aku Aku to lose") end
  local ok, err = pcall(function() Items.mask_lib():RemoveAllAkuMasks(pawn) end)
  AP.log("[effect] " .. name .. ": masks " .. tostring(before) .. " -> " .. tostring(Items.aku_level(pawn)) ..
    (ok and "" or (" failed " .. tostring(err))))
end }
LIST["Shrink"] = { needs_crash = true, ready = crash_ready,
  run = function(AP, name, pawn) Items.resize_crash(AP, name, pawn, Items.SIZE.small) end }
LIST["Grow Trap"] = { needs_crash = true, ready = crash_ready,
  run = function(AP, name, pawn) Items.resize_crash(AP, name, pawn, Items.SIZE.big) end }
LIST["Low Gravity Trap"] = { needs_crash = true, run = function(AP, _, pawn) Items.low_gravity(AP, pawn) end,
  ready = function(pawn) -- (the gravity lives in the movement part)
    if not (valid(pawn) and movement(pawn)) then return "no Crash movement yet" end
  end }
LIST["Nitro Countdown Trap"] = { needs_crash = true, ready = Nitro.ready, deferred = Nitro.deferred,
  run = function(AP, _, pawn) Nitro.start(AP, pawn) end }

return Items
