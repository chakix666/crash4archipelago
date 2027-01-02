-- A SCRIPTED VISIT: the mod plays a fixed story on stand-ins for the game and writes down everything it does, one line
-- each: log lines, game functions called, values written. Run by tools/compare_visit.py (the same visit with an older mod:
-- what is different?) and tests/test_searches.py (how often does it search the whole game?).
-- arg[1] = the scripts folder, arg[2] = this folder, arg[3] = "new save" or "old save".
dofile(arg[2] .. "/standins.lua")
local Diag, D = require("diag"), require("generated_data")
local AP = Diag.AP

-- ---------------------------------------------------------------- what is written down
local part, searches = "", {}
local function note(text) print("STEP " .. tostring(text):gsub("\n", "\\n")) end
local function chapter(name) part = name; note("== " .. name) end
local function searched(what)
  local key = part .. "|" .. what
  searches[key] = (searches[key] or 0) + 1
end

-- ---------------------------------------------------------------- time: a clock that only the story moves
local clock = 1e6
Diag.now_ms = function() return clock end
os.clock = function() return clock / 1000 end
os.time = function() return 1700000000 + clock // 1000 end
local waiting, order = {}, 0
local function run(fn)
  local ok, err = pcall(fn)
  if not ok then note("ERROR " .. tostring(err)) end
end
ExecuteWithDelay = function(ms, fn)
  order = order + 1
  waiting[#waiting + 1] = { at = clock + ms, order = order, fn = fn }
end
ExecuteInGameThread = run
local function wait(ms)
  local stop, next_loop = clock + ms, clock + 2000 -- (the mod's loops: every 2 s)
  while true do
    table.sort(waiting, function(a, b) return a.at < b.at or (a.at == b.at and a.order < b.order) end)
    local at = waiting[1] and waiting[1].at or math.huge
    if math.min(at, next_loop) > stop then break end
    if at <= next_loop then
      clock = math.max(clock, at)
      run(table.remove(waiting, 1).fn)
    else
      clock, next_loop = next_loop, next_loop + 2000
      for _, loop in ipairs(loops) do run(loop) end
    end
  end
  clock = stop
end

-- ---------------------------------------------------------------- game objects that note what is done to them
local function text(s) return { ToString = function() return s end } end
FName, FText = text, text
local function show(v)
  if type(v) ~= "table" then return tostring(v) end
  return v.ToString and v:ToString() or "object"
end
local function object(path, class, fields)
  fields = fields or {}
  local name = path:match("[^.]*$")
  fields.IsValid = function() return true end
  fields.GetClass = function() return { GetFName = function() return text(class) end,
    GetFullName = function() return "BlueprintGeneratedClass /Game/" .. class end } end
  local o = test_object(path, {})
  return setmetatable(o, {
    __index = function(_, key)
      if fields[key] ~= nil then return fields[key] end
      if not tostring(key):match("^[A-Z]") then return nil end
      return function(_, a, b) note(name .. ":" .. key .. "(" .. show(a) .. ", " .. show(b) .. ")") end
    end,
    __newindex = function(_, key, v) note(name .. "." .. key .. " = " .. show(v)); fields[key] = v end,
  })
end
local function widget(path, name)
  local now = "game text"
  return object(path .. "." .. name, "Widget", { GetText = function() return text(now) end,
    SetTextAndRebuild = function(_, v) now = show(v); note(name .. " says " .. now) end })
end

-- the save: nothing done yet
local save = {}
local save_manager = object("/Engine/Transient.Save_0", "LavaSaveManager", {
  GetLevelCompletionData = function(_, key)
    key = show(key)
    save[key] = save[key] or { bUnlocked = false, bCompleted = false, bBizarroCompleted = false }
    return save[key]
  end })
Diag.save_manager = function() return save_manager end

-- the player's controller, asked for by name as in the game
local controller = object("/Engine/Transient.Controller_0", "LavaPlayerController", {})
object("/Script/Engine.Default__GameplayStatics", "GameplayStatics", {
  GetPlayerController = function() return controller end })

-- ---------------------------------------------------------------- the map
local MAP = "/L111/Maps/L111_MASTER.L111_MASTER:PersistentLevel."
local visits, spots, by_key, map, standing, panel = 0, {}, {}, {}, nil, nil
local function make_spot(key, i)
  local row_name = key
  local row = setmetatable({}, { __index = function(_, k) return k == "RowName" and text(row_name) or nil end,
    __newindex = function(_, _, v) row_name = show(v); note("spot " .. key .. " holds " .. row_name) end })
  local spot = object(MAP .. "Spot_" .. key .. "_" .. visits, "LavaOverlandMapLocation", { TargetLevel = row,
    bUnlocked = false, K2_GetActorLocation = function() return { X = i * 100, Y = 0, Z = 0 } end })
  spots[#spots + 1], by_key[key] = spot, spot
end
local function make_map()
  visits = visits + 1
  spots, by_key = {}, {}
  local keys = {}
  for _, key in pairs(D.game_keys) do keys[#keys + 1] = key end
  table.sort(keys)
  for i, key in ipairs(keys) do make_spot(key, i) end
  standing = by_key["1-1"]
  local flow = object(MAP .. "Flow_" .. visits, "BP_GameFlow_MapCrash_C",
    { GetCurrentLocation = function() return standing end })
  map = { BP_GameFlow_MapCrash_C = flow, LavaOverlandMapGameFlow = flow, LavaSaveManager = save_manager,
    BP_L111_CameraInfluencer_C = object(MAP .. "Camera_" .. visits, "BP_L111_CameraInfluencer_C"),
    UI_SP_Map_Screen_C = object("/Engine/Transient.MapScreen_" .. visits, "UI_SP_Map_Screen_C", { WidgetTree =
      object("/Engine/Transient.MapScreen_" .. visits .. ".WidgetTree_0", "WidgetTree") }),
    LavaOverlandMapMover = object(MAP .. "Mover_" .. visits, "LavaOverlandMapMover",
      { K2_GetActorLocation = function() return standing:K2_GetActorLocation() end }) }
  notify["/Script/Lava.LavaGameFlow"](flow)
  notify["/Script/Lava.LavaOverlandMapGameFlow"](flow)
end
local function make_panel()
  local screen = "/Engine/Transient.Panel_" .. visits
  local parts = { levelName = widget(screen, "levelName"), WorldName = widget(screen, "WorldName"),
    UI_SP_TextScramble_Widget = widget(screen, "Scramble") }
  for i = 1, 6 do
    parts["Normal_Gem_00" .. i], parts["Nverted_Gem_00" .. i] = widget(screen, "Gem_" .. i), widget(screen, "NvGem_" .. i)
  end
  panel = object(screen .. ".UI_SP_Map_Level_Info_C_0", "UI_SP_Map_Level_Info_C", parts)
  Diag.panel_path = screen .. ".UI_SP_Map_Level_Info_C_0"
end
-- the two parts of the map's screen where the mod draws
local function overlays()
  local tree, parts = "/Engine/Transient.MapScreen_" .. visits .. ".WidgetTree_0", {}
  for _, side in ipairs({ "Left", "Right" }) do
    parts[#parts + 1] = test_objects[tree .. ".Overlay_Button_Bottom_" .. side] or object(tree ..
      ".Overlay_Button_Bottom_" .. side, "Overlay", { GetOuter = function() return test_objects[tree] end })
  end
  return parts
end
local function delete_map()
  local gone = {}
  for path in pairs(test_objects) do
    if path:find(MAP, 1, true) or path:find("/Engine/Transient.MapScreen_", 1, true)
      or path:find("/Engine/Transient.Panel_", 1, true) then gone[#gone + 1] = path end
  end
  for _, path in ipairs(gone) do delete_object(path) end
  spots, map = {}, {}
end
FindAllOf = function(class)
  searched("FindAllOf " .. class)
  if class == "Overlay" and map.UI_SP_Map_Screen_C then return overlays() end
  return class == "LavaOverlandMapLocation" and #spots > 0 and spots or nil
end
FindFirstOf = function(class) searched("FindFirstOf " .. class); return map[class] end

-- ---------------------------------------------------------------- what the player and the game do
local function param(o) return { get = function() return o end } end
local function game_calls(name, ...) -- every hook of the mod on this game function
  for path, fn in pairs(hooks) do if path:sub(-#name) == name then pcall(fn, ...) end end
end
local function arrive(key)
  standing = by_key[key]
  game_calls(":ArrivedAtLocation", param(map.BP_L111_CameraInfluencer_C), param(standing))
end
local function leave() game_calls(":PlayerLeftLocation", param(map.BP_L111_CameraInfluencer_C), param(standing)) end
local function walk_to(key, stay_ms)
  game_calls(":PlayOutro", param(panel))
  leave()
  wait(300)
  arrive(key)
  game_calls(":DataUpdate", param(panel))
  wait(stay_ms)
end
local function press_enter() game_calls(":LevelSelect", param(map.BP_GameFlow_MapCrash_C), param({})); wait(500) end
local function start_level(n)
  local level = "/L074/Maps/L074_MASTER.L074_MASTER:PersistentLevel."
  notify["/Script/Lava.LavaGameFlow"](object(level .. "LavaSPGameFlow_" .. n, "LavaSPGameFlow"))
  notify["/Script/Lava.LavaFlashbackCollectible"](object(level .. "Tape_" .. n, "BP_Tape_C",
    { GetCurrentFlashbackCollectibleState = function() return 1 end }))
  notify["/Script/Lava.LavaLevelEnd"](object(level .. "End_" .. n, "LD_LevelEnd_C", { LevelEnded = false }))
end

-- ---------------------------------------------------------------- the story
AP.log = function(m) note("LOG " .. tostring(m)) end
AP.send_location = function(id) note("sends check " .. tostring(id)) end

chapter("a seed")
-- (the dimensions open in story order; the final boss wants 4 keys)
local slot = { shuffle = {}, locks = {}, shuffle_masks = true, shuffle_characters = false, dimension_passes = 1,
  dimension_order = {}, final_boss_keys = { in_seed = 8, needed = 4 } }
for d = 2, #Diag.dim_names do slot.dimension_order[d - 1] = Diag.dim_names[d] end
local levels = {}
for _, key in pairs(D.game_keys) do if key:match("^%d+%-%dB?$") then levels[#levels + 1] = key end end
table.sort(levels)
for i, key in ipairs(levels) do slot.shuffle[key] = levels[(i * 7) % #levels + 1] end
slot.locks[slot.shuffle["1-2"]] = { gems = 2 } -- the level on spot 1-2 wants 2 gems
AP.slot = slot
AP.received = { pass = {}, mask = {}, character = {}, counts = { gems = 1 }, progpass = 0, bosskeys = 0 }
for _, fn in ipairs(AP.on_slot) do fn(slot) end
Diag.new_save_spawn = arg[3] == "new save"

chapter("the map opens")
make_map()
make_panel()
wait(700)
Diag.shuffle_apply(AP, true) -- (the game's own start-up steps call it)
wait(300)
arrive("1-1")
wait(6000)

chapter("walking")
walk_to("1-2", 3000)
press_enter() -- (locked: 1 of 2 gems)
AP.received.counts.gems = 2
wait(5000) -- (it opens while the player stands on it)
walk_to("2-BOSS", 3000) -- (its dimension is locked)
press_enter()
walk_to("2-1", 3000)
AP.received.progpass = 1
wait(5000) -- (the whole dimension opens)
walk_to("3-2", 2500)
AP.received.mask = { ["Lani-Loli"] = true, Akano = true, ["Kupuna-Wa"] = true, ["Ika-Ika"] = true }
AP.received.progpass = 7
wait(3000)
Diag.lock_nodes = false -- (spots can be locked behind the back of the arrival, e.g. by a cutscene)
walk_to("9-1", 2000)
Diag.lock_nodes = true
press_enter()

chapter("Enter on three spots")
for _, key in ipairs({ "1-1", "5-1", "10-BOSS" }) do walk_to(key, 1500); press_enter() end

chapter("a level starts")
delete_map()
start_level(1)
wait(12000)
chapter("playing a level")
wait(60000)
chapter("a quick restart")
start_level(2)
wait(12000)

chapter("back on the map")
make_map()
wait(1000)
make_panel()
wait(5000)
Diag.shuffle_apply(AP, true)
wait(14000)
walk_to("4-1", 3000)
chapter("standing on the map")
wait(60000)

chapter("the main menu")
delete_map()
notify["/Script/Lava.LavaGameFlow"](object("/UI005_SPMenu/Maps/Menu.Flow", "LavaMenuGameFlow"))
wait(3000)
chapter("a new save")
save = {}
notify["/Script/Lava.LavaGameFlow"](object("/L134/Maps/L134_MASTER.L134_MASTER:PersistentLevel.Flow", "LavaSPGameFlow"))
wait(8000)

for key, count in pairs(searches) do
  local where, what = key:match("^(.-)|(.*)$")
  print("SEARCH " .. where .. "|" .. count .. "|" .. what)
end
for _, what in ipairs(touched) do print("TOUCHED " .. what) end -- (a deleted object was asked something: the crash rule)
