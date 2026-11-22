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

function Diag.install(AP)
  local ok, err = pcall(RegisterKeyBind, Key.F9, function()
    ExecuteInGameThread(function()
      pcall(hook_level_end, AP)
      Diag.dump(AP, "F9")
    end)
  end)
  AP.log("[diag] F9 keybind: " .. tostring(ok) .. (ok and "" or (" " .. tostring(err))))

  -- Every 2 s: retry the level-end hooks until the class has loaded, and watch deaths.
  local ok2, err2 = pcall(LoopAsync, 2000, function()
    ExecuteInGameThread(function()
      if not level_end_hooked then pcall(hook_level_end, AP) end
      Diag.tick = (Diag.tick or 0) + 1
      if Diag.tick % 5 == 0 and AP.scan then pcall(AP.scan) end  -- every ~10 s
      local okd, e = pcall(check_deaths, AP)
      if not okd and not Diag.werr then Diag.werr = true; AP.log("[diag] death watcher error: " .. tostring(e)) end
    end)
    return false
  end)
  AP.log("[diag] watcher loop: " .. tostring(ok2) .. (ok2 and "" or (" " .. tostring(err2))))
end

return Diag
