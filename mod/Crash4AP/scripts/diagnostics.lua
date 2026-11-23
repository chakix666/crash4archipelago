-- diagnostics.lua: development aids. Nothing here sends checks; it only writes to
-- UE4SS.log so we can see what the game is doing.
--   F9 = one snapshot (world, player state, level table rows, key probe).
-- Hooks on busy functions only COUNT their calls. They never dump, because
-- UpdateCrateCounts fires on every crate and a dump per call froze the game.

local D = require("generated_data")
local Diag = {}

local function try(f)
  local ok, v = pcall(f)
  if ok then return tostring(v) end
  return "ERR " .. tostring(v)
end

local function text_of(v)
  if type(v) == "userdata" and v.ToString then return v:ToString() end
  return tostring(v)
end

local LEVEL_TABLES = {
  "/UserInterfaceSPProduction/Data/SP_GameLevels.SP_GameLevels",
  "/UserInterfaceSPProduction/Data/SP_SPLevelList.SP_SPLevelList",
}

-- NOTE: reading the level table's rows from Lua crashed the game (an out-array
-- parameter can't be faked with a Lua table). The keys are captured instead
-- when a level finishes (see hook_level_end). Do not call
-- GetDataTableRowNames / ForEachRow from here.
local function dump_table(AP, path)
  local ok, tbl = pcall(StaticFindObject, path)
  AP.log("[diag] table " .. path .. " exists=" .. tostring(ok and tbl and tbl:IsValid()))
  return {}
end

local function probe_keys(AP, sm, names)
  local shown = 0
  for _, n in ipairs(names) do
    local ok, res = pcall(function() return sm:IsLevelUnlocked(n) end)
    if shown < 3 then
      shown = shown + 1
      AP.log("[diag] IsLevelUnlocked('" .. n .. "') ok=" .. tostring(ok) .. " -> " .. tostring(res))
    end
    if ok and res == true then AP.log("[diag] unlocked key: " .. n) end
  end
end

local function describe_class(AP, cls, fields)
  local ok, objs = pcall(FindAllOf, cls)
  if not ok or not objs then AP.log("[diag] " .. cls .. ": none"); return end
  AP.log("[diag] " .. cls .. ": count=" .. #objs)
  for i, o in ipairs(objs) do
    if i > 2 then break end
    AP.log("[diag]   " .. try(function() return o:GetFullName() end))
    for _, f in ipairs(fields or {}) do
      AP.log("[diag]     " .. f .. " = " .. try(function() return text_of(o[f]) end))
    end
  end
end

function Diag.dump(AP, label)
  AP.log("[diag] ===== snapshot " .. (label or "") .. " =====")
  AP.log("[diag] world: " .. try(function() return FindFirstOf("World"):GetFullName() end))

  local names = {}
  for _, path in ipairs(LEVEL_TABLES) do
    for _, n in ipairs(dump_table(AP, path)) do names[#names + 1] = n end
  end

  local sm = FindFirstOf("LavaSaveManager")
  if sm and sm:IsValid() then probe_keys(AP, sm, names) else AP.log("[diag] no save manager") end

  describe_class(AP, "LavaPlayerState", { "CollectedWumpa", "TotalWumpa", "LivesWumpaKey" })
  describe_class(AP, "LD_LevelEnd_C", { "CurrentLevel", "LevelEnded", "Int_ClearGem", "Int_VHS" })
  describe_class(AP, "LavaCollectibleGem", { "GemType" })
  AP.log("[diag] ===== end snapshot =====")
end

-- Count calls of the level-end Blueprint's functions (cheap, no dumping).
local counts = {}
local level_end_hooked = false
local LEVEL_END_FUNCS = { "Calculate Values", "Force Level End", "Update_OLMap_Data",
                          "OnLevelRestart", "UpdateCrateCounts", "Show All Crate Gem?" }

-- Ask the save for completion data under guessed key spellings built from the
-- map id (e.g. /L134/Maps/... -> "L134"). The right spelling returns bCompleted
-- = true / a non-zero crate count for a level you have finished.
local probed = {}
local function probe_save(AP, world)
  local n = world:match("/L(%d+)/")
  if not n or probed[n] then return end
  probed[n] = true
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then AP.log("[diag] probe: no save manager"); return end
  local cands = { "L" .. n, n, "Level" .. n, "Level_" .. n, "L" .. n .. "_Main", "LS" .. n,
                  "L" .. n .. "_Gameplay", "L0" .. n, "RudeAwakening", "Rude Awakening", "Rude_Awakening" }
  for _, c in ipairs(cands) do
    local ok, r = pcall(function() return sm:GetLevelCompletionData(c) end)
    local desc = tostring(ok)
    if ok and r ~= nil then
      desc = desc .. " type=" .. type(r)
      pcall(function()
        desc = desc .. " completed=" .. tostring(r.bCompleted) .. " unlocked=" .. tostring(r.bUnlocked) ..
          " crates=" .. tostring(r.NumCratesCollected) .. " hidden=" .. tostring(r.bHasHiddenGem) ..
          " deaths=" .. tostring(r.DeathCount)
      end)
    end
    local ok2, dc = pcall(function() return sm:GetDeathCountInLevel(c, false) end)
    AP.log("[diag] probe key [" .. c .. "]: " .. desc .. " | deathCount ok=" .. tostring(ok2) .. " -> " .. tostring(dc))
  end
end

local LEVEL_END_PATH = "/GP_LevelMechanics/Blueprints/LD_LevelEnd.LD_LevelEnd_C"
local seen_keys = {}
local function read_level(self)
  local key, display, idx = "?", "?", "?"
  pcall(function()
    local o = self:get()
    key = text_of(o.CurrentLevel)
    display = text_of(o.DataTableRow.DisplayName)
    idx = tostring(o.LevelDataIndex)
  end)
  return key, display, idx
end
local function hook_level_end(AP)
  if level_end_hooked then return end
  local okc = 0
  for _, fn in ipairs(LEVEL_END_FUNCS) do
    local quiet = (fn == "UpdateCrateCounts" or fn == "Show All Crate Gem?")
    local ok = pcall(RegisterHook, LEVEL_END_PATH .. ":" .. fn, function(self)
      counts[fn] = (counts[fn] or 0) + 1
      if counts[fn] == 1 or counts[fn] % 200 == 0 then
        AP.log("[diag] level-end function " .. fn .. " calls so far: " .. counts[fn])
      end
      if quiet or fn == "Calculate Values" or fn == "OnLevelRestart" then return end
      -- The fields are only filled in after the function has run, so read them later.
      local obj
      pcall(function() obj = self:get() end)
      for _, delay in ipairs({ 300, 1500, 4000 }) do
        ExecuteWithDelay(delay, function()
          ExecuteInGameThread(function()
            pcall(function()
              if not (obj and obj:IsValid()) then return end
              local key = text_of(obj.CurrentLevel)
              local disp = try(function() return text_of(obj.DataTableRow.DisplayName) end)
              AP.log("[diag] " .. fn .. " +" .. delay .. "ms: key=[" .. key .. "] display=[" .. disp ..
                "] idx=" .. tostring(obj.LevelDataIndex) .. " clearGem=" .. tostring(obj.Int_ClearGem) ..
                " vhs=" .. tostring(obj.Int_VHS) .. " world=" ..
                try(function() return FindFirstOf("World"):GetFullName() end))
              if delay == 300 and AP.on_level_end then AP.on_level_end() end
            end)
          end)
        end)
      end
    end)
    if ok then okc = okc + 1 end
  end
  -- Test_Current_OLMapData(inString) is called with candidate level keys: log each once.
  local okt = pcall(RegisterHook, LEVEL_END_PATH .. ":Test_Current_OLMapData", function(self, inString)
    local s = "?"
    pcall(function() s = text_of(inString:get()) end)
    if not seen_keys[s] then
      seen_keys[s] = true
      AP.log("[diag] OLMap candidate key: [" .. s .. "]")
    end
  end)
  AP.log("[diag] Test_Current_OLMapData hook: " .. tostring(okt))
  if okc == #LEVEL_END_FUNCS then
    level_end_hooked = true
    AP.log("[diag] level-end class hooked (" .. okc .. " functions)")
  end
end

-- Death detection: the game's death events are native C++ and never reach Lua
-- hooks, so we watch ALavaGameMode:GetPlayerDeaths() instead. The object is
-- cached; FindFirstOf only runs when the cache is invalid (level change).
local gm, last_deaths
Diag.poll_deaths = false
local function check_deaths(AP)
  if not (gm and gm:IsValid()) then
    gm = FindFirstOf("BP_GameState_Crash_C") or FindFirstOf("LavaSPGameState") or FindFirstOf("LavaGameState")
    last_deaths = nil
    if not (gm and gm:IsValid()) then return end
  end
  local ok, n = pcall(function() return gm:GetPlayerDeaths() end)
  if not ok or type(n) ~= "number" then
    if not ok and not Diag.warned then Diag.warned = true; AP.log("[diag] GetPlayerDeaths error on " .. try(function() return gm:GetFullName() end) .. ": " .. type(n)) end
    return
  end
  if last_deaths == nil then
    last_deaths = n
    AP.log("[diag] death watcher attached, deaths=" .. n)
  elseif n > last_deaths then
    AP.log("[diag] DEATH detected: " .. last_deaths .. " -> " .. n)
    last_deaths = n
    if AP.died then AP.died() end
  elseif n < last_deaths then
    last_deaths = n
  end
end


-- ===== world-map probe (read-only) =====
-- F7: list every overland map node (ALavaOverlandMapLocation) with the level it
-- targets and its unlocked/completed flags. One FindAllOf per key press only.
-- Also logs each node the first time it is hovered, so you can say "this is the
-- one I'm pointing at" and we can match names to nodes.
local function handle_row(h)
  local s = "?"
  pcall(function() s = h.RowName:ToString() end)
  return s
end

local function describe_node(n)
  local name = try(function() return n:GetFullName() end)
  local short = name:match("([^%.:]+)$") or name
  return short .. " target=" .. try(function() return handle_row(n.TargetLevel) end) ..
    " unlocked=" .. try(function() return n.bUnlocked end) ..
    " completed=" .. try(function() return n.bCompleted end) ..
    " active=" .. try(function() return n.bActive end) ..
    " adjacentWorld=" .. try(function() return handle_row(n.AdjacentWorld) end)
end

local node_name -- assigned further down
-- F3: shuffle test. Rotates TargetLevel across all normal level nodes (keys like "3-2";
-- skips bosses, B-levels and flashback nodes) by one position. Press again to undo.
-- Walk onto nodes AFTER pressing: the info panel and the loader read the target on arrival.
local shuffle_state = nil -- { {node=, orig=, new=}, ... }
function Diag.map_load(AP)
  if shuffle_state then
    local n = 0
    for _, e in ipairs(shuffle_state) do
      local alive = false
      pcall(function() alive = e.node:IsValid() end)
      if alive then pcall(function() e.node.TargetLevel.RowName = FName(e.orig) end); n = n + 1 end
    end
    AP.log("[shuffle] restored " .. n .. " nodes")
    shuffle_state = nil
    return
  end
  local nodes = FindAllOf("LavaOverlandMapLocation")
  if not nodes then AP.log("[shuffle] no map nodes (not on the world map?)"); return end
  local list = {}
  for _, nd in ipairs(nodes) do
    if nd:IsValid() then
      local key = node_name(nd)
      if key:match("^%d+%-%d$") then list[#list + 1] = { node = nd, orig = key } end
    end
  end
  table.sort(list, function(x, y) return x.orig < y.orig end)
  local count = #list
  if count < 2 then AP.log("[shuffle] only " .. count .. " eligible nodes"); return end
  for i, e in ipairs(list) do
    e.new = list[(i % count) + 1].orig
    pcall(function() e.node.TargetLevel.RowName = FName(e.new) end)
    AP.log("[shuffle] node " .. e.orig .. " -> " .. e.new .. " (readback " .. node_name(e.node) .. ")")
  end
  shuffle_state = list
  AP.log("[shuffle] applied to " .. count .. " nodes. Walk onto nodes now; press F3 again to undo.")
end

-- F2: log the current world / map name (read-only). Press on the world map and inside
-- a level to learn the real map package names the game loads.
function Diag.world_name(AP)
  local gm = FindFirstOf("LavaGameMode")
  local names = {}
  if gm and gm:IsValid() then
    pcall(function() names[#names+1] = "world=" .. gm:GetWorld():GetFullName() end)
    pcall(function() names[#names+1] = "levelID=" .. gm:GetCurrentLevelID(gm):ToString() end)
  else
    names[#names+1] = "no LavaGameMode"
  end
  local gf = FindFirstOf("LavaGameFlow") or FindFirstOf("LavaOverlandMapGameFlow")
  if gf and gf:IsValid() then pcall(function() names[#names+1] = "flowWorld=" .. gf:GetWorld():GetFullName() end) end
  AP.log("[map] F2 " .. table.concat(names, " | "))
end

-- F1: one-off read-only scan of all UObjects; writes names that look related to level
-- selection / loading to Win64\\objscan.txt (may freeze a few seconds).
function Diag.obj_scan(AP)
  local pats = { "LevelSelect", "LevelConfirm", "ConfirmLevel", "LevelInfo", "LevelDetail", "LevelPreview",
    "OLMap", "OverlandMap", "LevelLoad", "LoadLevel", "StartLevel", "EnterLevel", "PlayLevel",
    "OpenLevel", "TravelTo", "LevelButton", "LevelNode", "LevelPopup" }
  local out, n, total = {}, 0, 0
  ForEachUObject(function(obj)
    total = total + 1
    if n >= 6000 then return end
    local ok, name = pcall(function() return obj:GetFullName() end)
    if ok and type(name) == "string" then
      for _, p in ipairs(pats) do
        if name:find(p, 1, true) then
          -- keep functions and classes, skip noisy per-instance sub-objects
          if name:find("^Function ") or name:find("^BlueprintGeneratedClass ") or name:find("^Class ") then
            n = n + 1; out[n] = name
          end
          break
        end
      end
    end
  end)
  local path = "objscan.txt" -- relative to the game exe folder (Win64), which Claude can read
  local f = io.open(path, "w")
  if f then f:write(table.concat(out, "\n")); f:close() end
  AP.log("[scan] scanned " .. total .. " objects, kept " .. n .. " -> " .. path)
end

function Diag.map_probe(AP)
  local nodes = FindAllOf("LavaOverlandMapLocation")
  if not nodes then AP.log("[map] no LavaOverlandMapLocation objects (not on the world map?)"); return end
  AP.log("[map] ===== " .. #nodes .. " map nodes =====")
  for _, n in ipairs(nodes) do
    if n:IsValid() then AP.log("[map] " .. describe_node(n)) end
  end
  local gf = FindFirstOf("LavaOverlandMapGameFlow")
  AP.log("[map] game flow: " .. (gf and gf:IsValid() and try(function() return gf:GetFullName() end) or "none"))
  AP.log("[map] ===== end =====")
end

local hovered_seen = {}
local function hook_map(AP)
  local ok = pcall(RegisterHook, "/Script/Lava.LavaOverlandMapLocation:OnLocationHovered", function(self)
    pcall(function()
      local n = self:get()
      local key = describe_node(n)
      if not hovered_seen[key] then
        hovered_seen[key] = true
        AP.log("[map] HOVER " .. key)
      end
    end)
  end)
  AP.log("[map] hover hook: " .. tostring(ok))
end


-- F6: open every path between map nodes by setting ALavaOverlandMapPath.bUnlocked.
-- Experiment: can the player then walk to levels that are still locked, and what
-- happens when they try to enter one? (Property write only; no Unlock() call, to
-- avoid triggering cutscenes.)
node_name = function(n)
  if not n then return "nil" end
  local ok, v = pcall(function() return n:IsValid() and n.TargetLevel.RowName:ToString() or "invalid" end)
  return ok and v or "?"
end

function Diag.map_open_paths(AP)
  local paths = FindAllOf("LavaOverlandMapPath")
  if not paths then AP.log("[map] no paths found (not on the world map?)"); return end
  local changed = 0
  AP.log("[map] ===== " .. #paths .. " paths =====")
  for _, p in ipairs(paths) do
    if p:IsValid() then
      local before = try(function() return p.bUnlocked end)
      local s, e = "?", "?"
      pcall(function() s = node_name(p.StartMapLocation); e = node_name(p.EndMapLocation) end)
      pcall(function() p.bUnlocked = true end)
      local after = try(function() return p.bUnlocked end)
      if before ~= after then changed = changed + 1 end
      AP.log("[map] path " .. s .. " -> " .. e .. " unlocked " .. before .. " => " .. after)
    end
  end
  AP.log("[map] opened " .. changed .. " paths")
end


-- ===== block / redirect experiments =====
-- F4 cycles the strategy used by the LevelSelect hook for locked levels:
--   0 = do nothing (control)
--   1 = SetPlayerControlsEnabled(false) for 1 s
--   2 = REDIRECT: point the node at "1-1" (Rude Awakening) for 10 s. If Rude
--       Awakening loads when you select a far level, node targets are writable,
--       which proves level shuffling is possible.
Diag.strategy = 0
local STRATEGY_NAMES = { [0] = "none", [1] = "disable controls", [2] = "redirect to 1-1" }

-- "Locked" for the experiments = the save says the level is not unlocked and
-- not completed. (The node's own bUnlocked flips to true after you visit it.)
local function is_locked_node(cur)
  local ok, r = pcall(function()
    local sm = FindFirstOf("LavaSaveManager")
    local rec = sm:GetLevelCompletionData(cur.TargetLevel.RowName:ToString())
    return rec.bUnlocked == false and rec.bCompleted == false
  end)
  return ok and r
end

local function apply_strategy(AP, gf, cur)
  local s = Diag.strategy
  if s == 1 then
    pcall(function() gf:SetPlayerControlsEnabled(false) end)
    ExecuteWithDelay(1000, function() ExecuteInGameThread(function()
      pcall(function() gf:SetPlayerControlsEnabled(true) end) end) end)
  elseif s == 2 then
    local before = node_name(cur)
    local ok = pcall(function() cur.TargetLevel.RowName = FName("1-1") end)
    AP.log("[map] redirect set ok=" .. tostring(ok) .. " target now " .. node_name(cur) .. " (was " .. before .. ")")
    -- Keep the redirect for 10 s: the level takes a while to start loading and may
    -- read the target late (a 1 s restore in the first test could have undone it).
    ExecuteWithDelay(10000, function() ExecuteInGameThread(function()
      -- The map may have been unloaded (a level loaded): the node is then a dangling
      -- pointer and writing to it crashes the game. Only restore if still alive.
      local alive = false
      pcall(function() alive = cur:IsValid() end)
      if not alive then AP.log("[map] node gone (level loaded), nothing to restore"); return end
      pcall(function() cur.TargetLevel.RowName = FName(before) end)
      AP.log("[map] target restored to " .. node_name(cur)) end) end)
  end
end

-- F5: list the widget classes alive on screen (one-off scan) to find a text
-- widget we can reuse for lock messages.
function Diag.widget_dump(AP)
  local ws = FindAllOf("UserWidget")
  if not ws then AP.log("[ui] no UserWidget objects"); return end
  local counts = {}
  for _, w in ipairs(ws) do
    if w:IsValid() then
      local c = try(function() return w:GetClass():GetFullName() end)
      c = c:gsub("^%S+%s+", "")
      counts[c] = (counts[c] or 0) + 1
    end
  end
  AP.log("[ui] ===== " .. #ws .. " user widgets =====")
  local names = {}
  for c in pairs(counts) do names[#names + 1] = c end
  table.sort(names)
  for _, c in ipairs(names) do AP.log("[ui] " .. counts[c] .. "x " .. c) end
  AP.log("[ui] ===== end =====")
end

local function hook_map_events(AP)
  local ok = pcall(RegisterHook, "/Script/Lava.LavaOverlandMapGameFlow:LevelSelect", function(self)
    pcall(function()
      local gf = self:get()
      local cur = gf:GetCurrentLocation()
      local key = node_name(cur)
      local saved = "?"
      pcall(function()
        local sm = FindFirstOf("LavaSaveManager")
        local r = sm:GetLevelCompletionData(key)
        saved = "save.bUnlocked=" .. tostring(r.bUnlocked) .. " save.bCompleted=" .. tostring(r.bCompleted)
      end)
      AP.log("[map] LevelSelect pressed at " .. key .. " node.bUnlocked=" ..
        try(function() return cur.bUnlocked end) .. " " .. saved .. " strategy=" .. STRATEGY_NAMES[Diag.strategy])
      if is_locked_node(cur) then apply_strategy(AP, gf, cur) end
    end)
  end, function(self)
    AP.log("[map] LevelSelect finished (post)")
  end)
  AP.log("[map] hook LevelSelect: " .. tostring(ok))

  -- Round 2: log-only hook on the game flow's LoadLevel(FName). Does it fire, and with
  -- which level name? If so, next round rewrites that parameter to redirect the load.
  -- LoadLevel hook disabled: testing whether the hook itself caused the F3 crash.
  local ok2 = false
  AP.log("[map] hook LoadLevel: " .. tostring(ok2))
end

function Diag.install(AP)
  local ok, err = pcall(RegisterKeyBind, Key.F9, function()
    ExecuteInGameThread(function()
      pcall(hook_level_end, AP)
      Diag.dump(AP, "F9")
    end)
  end)
  pcall(RegisterKeyBind, Key.F1, function() ExecuteInGameThread(function() pcall(Diag.obj_scan, AP) end) end)
  pcall(RegisterKeyBind, Key.F2, function() ExecuteInGameThread(function() pcall(Diag.world_name, AP) end) end)
  pcall(RegisterKeyBind, Key.F3, function() ExecuteInGameThread(function() pcall(Diag.map_load, AP) end) end)
  pcall(RegisterKeyBind, Key.F7, function() ExecuteInGameThread(function() pcall(Diag.map_probe, AP) end) end)
  pcall(hook_map_events, AP)
  pcall(RegisterKeyBind, Key.F4, function()
    Diag.strategy = (Diag.strategy + 1) % 3
    AP.log("[map] strategy -> " .. Diag.strategy .. " (" .. STRATEGY_NAMES[Diag.strategy] .. ")")
  end)
  pcall(RegisterKeyBind, Key.F5, function() ExecuteInGameThread(function() pcall(Diag.widget_dump, AP) end) end)
  pcall(RegisterKeyBind, Key.F6, function() ExecuteInGameThread(function() pcall(Diag.map_open_paths, AP) end) end)
  AP.log("[diag] F9 keybind: " .. tostring(ok) .. (ok and "" or (" " .. tostring(err))))

  -- Every 2 s: retry the level-end hooks until the class has loaded, and watch deaths.
  local ok2, err2 = pcall(LoopAsync, 2000, function()
    ExecuteInGameThread(function()
      if not level_end_hooked then pcall(hook_level_end, AP) end
      Diag.tick = (Diag.tick or 0) + 1
      if Diag.tick % 5 == 0 and AP.scan then pcall(AP.scan) end  -- every ~10 s
      -- Death polling is OFF while we hunt the level-exit crash: it calls a method on a cached
      -- game-state object that can be mid-destruction when a level is torn down.
      if Diag.poll_deaths then
        local okd, e = pcall(check_deaths, AP)
        if not okd and not Diag.werr then Diag.werr = true; AP.log("[diag] death watcher error: " .. tostring(e)) end
      end
    end)
    return false
  end)
  AP.log("[diag] watcher loop: " .. tostring(ok2) .. (ok2 and "" or (" " .. tostring(err2))))
end

return Diag
