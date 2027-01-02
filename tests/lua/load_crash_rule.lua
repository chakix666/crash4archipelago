-- The mod on stand-ins for UE4SS (see standins.lua): the crash rule. A level starts, things happen in it, and the game
-- deletes all its objects at several moments (a quick restart, Quit to Map). Nothing of the old level may be asked anything.
dofile(arg[2] .. "/standins.lua")
local Diag = require("diag")
local Effects = require("effects")

local AP = Diag.AP
AP.pending_effects = {}
local STATICS = "/Script/Engine.Default__GameplayStatics"
local n = 0

-- a class name as the game gives it
local function named(o, class)
  o.GetClass = function() return { GetFName = function() return { ToString = function() return class end } end } end
  return o
end
-- an object of a level: fields it does not have answer like a game function that returns nothing
local function object(path, class, fields)
  local o = named(fields or {}, class)
  o.IsValid = o.IsValid or function() return true end
  setmetatable(o, { __index = function() return function() return nil end end })
  return test_object(path, o)
end

-- start a level as the game does: the flow, then the tape, the finish line and the screen. Returns its objects' names.
local function start_level()
  n = n + 1
  local L = "/L074/Maps/L074_MASTER.L074_MASTER:PersistentLevel."
  local names = {}
  local function make(name, class, fields)
    local path = name:sub(1, 1) == "/" and name or (L .. name .. "_" .. n)
    names[#names + 1] = path
    return object(path, class, fields)
  end
  local state = make("PlayerState", "LavaPlayerState")
  local move = make("Movement", "CharacterMovementComponent", { GravityScale = 1, MaxWalkSpeed = 600 })
  local pawn = make("BP_Crash_C", "BP_Crash_C", { CharacterMovement = move, GetAddress = function() return 1000 + n end,
    GetActorScale3D = function() return { X = 1, Y = 1, Z = 1 } end })
  local pc = make("Controller", "LavaPlayerController", { PlayerState = state, Pawn = pawn })
  test_object(STATICS, { IsValid = function() return true end, GetPlayerController = function() return pc end,
    GetGameState = function() return nil end, IsGamePaused = function() return false end })
  local flow = make("LavaSPGameFlow", "LavaSPGameFlow")
  local tape = make("Tape", "BP_Tape_C", { GetCurrentFlashbackCollectibleState = function() return 0 end })
  local finish_line = make("LevelEnd", "LavaLevelEnd")
  local screen = "/Engine/Transient.GameEngine_0:GameInstance_0.UI_SP_HUD_Screen_PC_C_" .. n
  local root = make(screen .. ".WidgetTree_0.Overlay_0", "Overlay")
  local tree = make(screen .. ".WidgetTree_0", "WidgetTree", { RootWidget = root })
  local hud = make(screen, "UI_SP_HUD_Screen_PC_C", { WidgetTree = tree })
  for class, o in pairs({ LavaGameFlow = flow, LavaFlashbackCollectible = tape, LavaLevelEnd = finish_line,
    TfbHUDWidgetBase = hud }) do
    for path, fn in pairs(notify) do if path:match("[^.]+$") == class then guard("notify " .. class, fn, o) end end
  end
  return names
end
local function delete_level(names) for _, path in ipairs(names) do delete_object(path) end end
local function steps(rounds)
  for _ = 1, rounds do
    for _, fn in ipairs(loops) do guard("loop", fn) end
    run_delayed(1)
  end
end

-- the stand-in itself works: a kept object is noticed, also inside a pcall
object("/Test/Kept", "Thing")
local kept = test_objects["/Test/Kept"]
delete_object("/Test/Kept")
pcall(function() return kept:IsValid() end)
check(#touched == 1 and touched[1] == "/Test/Kept.IsValid", "a deleted object that is asked something is noticed")
touched = {}

delayed = {}
for _, rounds in ipairs({ 0, 1, 2, 4, 8 }) do
  local level = start_level()
  steps(rounds)
  if rounds >= 1 then
    for _, name in ipairs({ "Shrink", "Low Gravity Trap", "Nitro Countdown Trap", "Invincibility", "Extra Life" }) do
      pcall(Effects.run_effect, AP, name)
    end
  end
  delete_level(level)
  steps(2) -- (before the next flow: the old level is gone, the new one is not there yet)
  level = start_level()
  steps(6)
  delete_level(level)
  steps(2)
  check(#touched == 0, "a level deleted after " .. rounds .. " steps, restarted and left: nothing of it is asked anything (" ..
    tostring(touched[1]) .. ")")
end

finish()
