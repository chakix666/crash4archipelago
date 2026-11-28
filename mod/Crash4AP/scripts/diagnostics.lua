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
  if Diag.level_end_hooks == false then return end -- OFF: suspect in the flashback-menu crash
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
-- Apply the rotation to all live nodes (idempotent while the same nodes are alive).
function Diag.shuffle_apply(AP, startup)
  if shuffle_state then
    local ok = false
    pcall(function() ok = shuffle_state[1].node:IsValid() end)
    if ok then return end -- already applied to these nodes
    shuffle_state = nil
  end
  local nodes = FindAllOf("LavaOverlandMapLocation")
  if not nodes then AP.log("[shuffle] no map nodes yet"); return end
  local list = {}
  for _, nd in ipairs(nodes) do
    if nd:IsValid() then
      local key = node_name(nd)
      -- all non-boss level nodes (normal "3-2" AND B nodes "3-1B"); bosses and flashback nodes stay
      if key:match("^%d+%-%d+B?$") then list[#list + 1] = { node = nd, orig = key } end
    end
  end
  table.sort(list, function(x, y) return x.orig < y.orig end)
  -- Rotate within each dimension (key prefix before the dash) so the camera/world logic stays valid.
  local groups, order = {}, {}
  for _, e in ipairs(list) do
    local w = (Diag.shuffle_mode == "world") and e.orig:match("^(%d+)%-") or "all"
    if not groups[w] then groups[w] = {}; order[#order + 1] = w end
    table.insert(groups[w], e)
  end
  local count = 0
  -- WITH A SEED: the seed decides which level sits on which node (slot data "shuffle": node -> level).
  local seed_map = Diag.seed_mode() and Diag.AP.slot.shuffle or nil
  if seed_map then
    for _, e in ipairs(list) do
      e.new = seed_map[e.orig] or e.orig
      pcall(function() e.node.TargetLevel.RowName = FName(e.new) end)
      count = count + 1
    end
    order = {}
    -- NEW SAVE: the game places the player on the node that holds the last level played, which after the intro
    -- skip is Rude Awakening ("1-1"), wherever the shuffle put it. For this first map load only, node 1-1 holds
    -- "1-1" during the start-up hold, so the player starts on node 1-1. (The hold ends by putting every node
    -- back to its real level anyway, so nothing needs undoing.)
    if startup and Diag.new_save_spawn then
      Diag.new_save_spawn = false
      local home, holder
      for _, e in ipairs(list) do
        if e.orig == "1-1" then home = e end
        if e.new == "1-1" then holder = e end
      end
      if home and holder and home ~= holder then
        pcall(function() home.node.TargetLevel.RowName = FName("1-1") end)
        pcall(function() holder.node.TargetLevel.RowName = FName(home.new) end)
        AP.log("[newsave] start on node 1-1 (Rude Awakening is on node " .. holder.orig .. " in this seed)")
      end
    end
  end
  for _, w in ipairs(order) do
    local g = groups[w]
    if #g >= 2 then
      for i, e in ipairs(g) do
        e.new = g[(i % #g) + 1].orig
        pcall(function() e.node.TargetLevel.RowName = FName(e.new) end)
        count = count + 1
      end
    else
      g[1].new = g[1].orig
    end
  end
  if count < 2 then AP.log("[shuffle] only " .. count .. " eligible nodes"); return end
  shuffle_state = list
  if Diag.cam_invert then
    local function rest_all()
      for _, e in ipairs(list) do
        local alive = false
        pcall(function() alive = e.node:IsValid() end)
        if alive then pcall(function() e.node.TargetLevel.RowName = FName(e.orig) end) end
      end
    end
    if startup then
      -- keep the shuffled levels while the game places the player on the node it entered, then rest.
      ExecuteWithDelay(Diag.startup_hold_ms or 1500, function() ExecuteInGameThread(function()
        if Diag.auto_shuffle then
          pcall(rest_all)
          AP.log("[shuffle] start-up hold over, nodes resting on real levels")
          -- Nudge the camera controller to recompute from the node the player stands on (now real).
          pcall(function()
            local mover = FindFirstOf("LavaOverlandMapMover")
            local inf = FindFirstOf("BP_L111_CameraInfluencer_C")
            if not (mover and mover:IsValid() and inf and inf:IsValid()) then AP.log("[cam] nudge: no mover/influencer"); return end
            local p = mover:K2_GetActorLocation()
            local best, bestd, beste
            for _, e in ipairs(list) do
              if e.node:IsValid() then
                local q = e.node:K2_GetActorLocation()
                local dd = (q.X - p.X) ^ 2 + (q.Y - p.Y) ^ 2 + (q.Z - p.Z) ^ 2
                if not bestd or dd < bestd then best, bestd, beste = e.node, dd, e end
              end
            end
            if best then
              Diag.cam_bypass = true
              local okn, errn = pcall(function() inf:ArrivedAtLocation(best) end)
              Diag.cam_bypass = false
              AP.log("[camfix] nudge ArrivedAtLocation on " .. tostring(beste and beste.orig) .. " ok=" .. tostring(okn) .. " " .. tostring(errn))
              -- Also ask that node to load ("un-cull") its own island: after coming back from a shuffled level
              -- the island of the node you stand on sometimes stayed unloaded.
              -- LOAD EVERY ISLAND: the game picks which island to show from the level you just played, so
              -- after a shuffled level the wrong island was loaded. Ask every node to load its island, then
              -- the node you stand on last.
              if Diag.uncull_all then pcall(Diag.load_all_islands, AP) end
              local okp, errp = pcall(function() best:PreArrive(false) end)
              AP.log("[camfix] PreArrive on " .. tostring(beste and beste.orig) .. " ok=" .. tostring(okp) .. " " .. tostring(errp))
              -- The node we stand on keeps its SHUFFLED level (the panel/loader read it when selecting)
              -- until the player leaves it. Wait for the camera to settle first.
              ExecuteWithDelay(1200, function() ExecuteInGameThread(function()
                local alive = false
                pcall(function() alive = beste.node:IsValid() end)
                if alive and Diag.auto_shuffle then
                  pcall(function() beste.node.TargetLevel.RowName = FName(beste.new) end)
                  Diag.held = beste
                  AP.log("[shuffle] standing on " .. beste.orig .. ": holding shuffled level " .. beste.new .. " until you move")
                end
              end) end)
            end
          end)
        end
      end) end)
    else
      rest_all()
    end
  end
  AP.log("[shuffle] applied to " .. count .. " nodes" .. (Diag.cam_invert and " (resting on real levels)" or ""))
end

function Diag.shuffle_undo(AP)
  local n = 0
  for _, e in ipairs(shuffle_state or {}) do
    local alive = false
    pcall(function() alive = e.node:IsValid() end)
    if alive then pcall(function() e.node.TargetLevel.RowName = FName(e.orig) end); n = n + 1 end
  end
  shuffle_state = nil
  AP.log("[shuffle] restored " .. n .. " nodes")
end

-- Auto mode: whenever the map's UI widgets are built (map load) re-apply the shuffle.
Diag.auto_shuffle = false
-- "world": rotate within each dimension; "all": rotate across all dimensions (mixed hubs)
Diag.shuffle_mode = "all"
local auto_hooked = {}
local AUTO_PATHS = {
  "/UserInterfaceSPProduction/Menus/Widgets/OverlandMap/UI_SP_OverlandMapTooltipOverlay.UI_SP_OverlandMapTooltipOverlay_C:Construct",
  "/UserInterfaceSPProduction/Menus/Widgets/OverlandMap/UI_SP_Map_Level_Info.UI_SP_Map_Level_Info_C:Construct",
  -- earlier map start-up states (Blueprint); log when they fire relative to the shuffle
  "/L111/Blueprints/State_OLMap_DefaultState.State_OLMap_DefaultState_C:BP_Enter",
  "/L111/Blueprints/State_OLMap_GrabPlayer.State_OLMap_GrabPlayer_C:BP_Enter",
}
-- Camera fix attempt: the camera controller picks a camera spot from the node's target level. While
-- its ArrivedAtLocation/PlayerLeftLocation run, show it the node's REAL level, then put the shuffled
-- one back a moment later (the panel and loader read the target after that).
Diag.cam_fix = true
Diag.cam_invert = true
Diag.uncull_target = true
Diag.uncull_all = true -- after every map load: load every island
Diag.open_all = true    -- after every map load: open every path and node
Diag.probe_results = false -- RESEARCH (done): log what the game knows at level end (Option A)
Diag.probe_timetrial = false -- RESEARCH (done 2026-11-27, relic detection): log what the game knows during / after a Time Trial
Diag.paths_unlock_call = true -- experiment: the game's own path Unlock() at the 8 s map pass
Diag.auto_skip_intro = true -- new save + Archipelago seed: skip Rude Awakening, go to the map
Diag.no_culling = false -- (no cheat manager in this game build: did nothing) map: switch off the game's scenery unloading (DisableCulling debug command)
Diag.unlock_levels = true -- unlock every level in the save at map load (needed for islands on new saves)
Diag.camera_world_trick = true -- load every dimension's world through the camera controller at map load
Diag.keep_islands = true -- empty every node's 'islands to switch off on arrival' list at map load
Diag.reload_after_arrival = false -- re-load islands after every arrival (made islands flash; off)
Diag.unlock_node = false
Diag.arrive_node = false
Diag.cull_activate = false
Diag.lock_controls_test = false
Diag.lock_active_test = false
Diag.lock_invalid_test = true
Diag.lock_text_test = true
Diag.timing_on = true -- TIMING LOG: set true to get '[time]' lines measuring each node move in milliseconds
Diag.lock_special = {} -- extra bosses / B-levels to lock by name (true = all); dimension locks cover the rest
Diag.level_end_hooks = false
Diag.log_signal_hook = false -- the SignalEvent logger is not needed any more (suspect in the flashback-menu crash)
local Req = require("requirements")
-- TEST: items "owned" for now (later these come from Archipelago). Everything else needing a mask/character is locked.
Diag.held_masks = { ["Akano"] = true }
Diag.held_chars = { ["Tawna"] = true }
Diag.lock_levels = {} -- individual levels to lock (level name -> true); empty for the dimension test
Diag.lock_dims = {} -- TEST: locked dimensions, by NODE position (key number: nodes 6-1, 6-2, 6-3, 6-BOSS, 6-xB)
-- SEED vs TEST MODE. Once the client has written slot_data.lua (AP.slot), owned masks, characters and
-- dimension passes come from the items received from Archipelago. Before that (no seed), the test values
-- above and the debug panel are used.
function Diag.seed_mode() return Diag.AP ~= nil and Diag.AP.slot ~= nil end
function Diag.has_mask(m)
  if Diag.seed_mode() then
    if Diag.AP.slot.shuffle_masks == false then return true end -- masks not shuffled: never a lock
    return Diag.AP.received.mask[m] == true
  end
  return Diag.held_masks[m] == true
end
function Diag.has_char(c)
  if Diag.seed_mode() then
    if Diag.AP.slot.shuffle_characters == false then return true end
    return Diag.AP.received.character[c] == true
  end
  return Diag.held_chars[c] == true
end
-- d = dimension number of the NODE (1 = N. Sanity Island, always open)
function Diag.dim_locked(d)
  if d == nil then return false end
  if Diag.seed_mode() then
    if d <= 1 or Diag.AP.slot.shuffle_dimensions == false then return false end
    return not Diag.AP.received.pass[Diag.dim_names[d] or ""]
  end
  return Diag.lock_dims ~= nil and Diag.lock_dims[d] == true
end
-- Masks / characters a level needs: from the seed (slot data "requirements"), else the test data.
-- Returns two lists (masks, characters). Test data may use single values (mask = "...", character = "...").
function Diag.level_reqs(shown_level)
  local r
  if Diag.seed_mode() then
    local all = Diag.AP.slot.requirements
    r = all and all[shown_level]
  else
    r = Req.by_level[shown_level]
  end
  if not r then return {}, {} end
  local masks = r.masks or (r.mask and { r.mask }) or {}
  local chars = r.characters or (r.character and { r.character }) or {}
  return masks, chars
end
-- Count requirements of a level: from the seed (slot data "locks"), else the test data.
function Diag.level_counts(shown_level)
  if not shown_level then return nil end
  if Diag.seed_mode() then
    local locks = Diag.AP.slot.locks
    return locks and locks[shown_level] or nil
  end
  return Req.counts[shown_level]
end
-- FINAL BOSS (The Past Unmasked, node 10-BOSS): its own requirement from the seed. Returns a list of
-- what is missing (empty = open). Parts: Dimension Passes, Final Boss Pass, gem and relic items.
Diag.final_boss_key = "10-BOSS"
function Diag.final_boss_missing()
  local out = {}
  if not Diag.seed_mode() then return out end
  local fb = Diag.AP.slot.final_boss
  if not fb then return out end
  local rec = Diag.AP.received
  if fb.passes then
    if Diag.AP.slot.shuffle_dimensions ~= false then
      local n = 0
      for d = 2, 10 do if rec.pass[Diag.dim_names[d]] then n = n + 1 end end
      if n < 9 then out[#out + 1] = n .. "/9 Passes" end
    end
    if not rec.finalpass then out[#out + 1] = "Final Boss Pass" end
  end
  local c = rec.counts or {}
  if (fb.gems or 0) > 0 and (c.gems or 0) < fb.gems then
    out[#out + 1] = (c.gems or 0) .. "/" .. fb.gems .. ' <img id="Gem"/>'
  end
  if (fb.relics or 0) > 0 and (c.relics or 0) < fb.relics then
    out[#out + 1] = (c.relics or 0) .. "/" .. fb.relics .. ' <img id="RelicT1"/>'
  end
  return out
end
-- A node is locked if its dimension is locked (whatever level the shuffle put on it), or if the
-- level shown on it is individually listed in lock_levels.
function Diag.is_node_locked(node_key, shown_level)
  if Diag.locks_off then return false end -- F7 test switch
  local d = tonumber(tostring(node_key or ""):match("^(%d+)%-"))
  if Diag.dim_locked(d) then return true end
  if shown_level and Diag.lock_levels and Diag.lock_levels[shown_level] then return true end
  -- Mask / character requirements of the level that is shown on this node.
  if shown_level then
    local masks, chars = Diag.level_reqs(shown_level)
    for _, m in ipairs(masks) do if not Diag.has_mask(m) then return true end end
    for _, c in ipairs(chars) do if not Diag.has_char(c) then return true end end
  end
  local c = Diag.level_counts(shown_level)
  if c then
    local have = Diag.counts_now()
    for kind, need in pairs(c) do if (have[kind] or 0) < need then return true end end
  end
  if shown_level == Diag.final_boss_key and #Diag.final_boss_missing() > 0 then return true end
  return false
end
Diag.dim_names = { "N. Sanity Island", "The Hazardous Wastes", "Salty Wharf", "Tranquility Falls", "Mosquito Marsh",
  "The 11th Dimension", "Eggipus Dimension", "Bermugula's Orbit", "The Sn@xx Dimension", "Cortex Island" }
-- Text for the level-name line of a locked node: says what is missing.
local GD = require("generated_data")
Diag.key_to_name = {}
for name, key in pairs(GD.game_keys or {}) do Diag.key_to_name[key] = name end
for name, key in pairs(GD.game_keys_alt or {}) do if not Diag.key_to_name[key] then Diag.key_to_name[key] = name end end
-- Sets the two lines written on the info panel of a locked node:
--   top (dimension line):  "Requires: <what is missing>"
--   name (level name line): "Locked: <name of the locked level>"
-- Inline icons (<img id="Gem"/>) are NOT drawn by this panel's text boxes (tested: the tag shows as plain text), so
-- they are off. Ids that exist in the game: Gem GemNverted GemEmpty GemNvertedEmpty RelicT1-3 FlashbackT1-3 Nsane VHS WUMPA.
Diag.use_text_icons = true -- WorldName (top line) wrapper has the image decorator; the plain scramble text is hidden
Diag.text_icons = { gems = "Gem", relics = "RelicT1", tapes = "VHS" } -- clears: no icon, stays as the word
function Diag.lock_message(node_key, shown_level)
  local parts = {}
  local d = tonumber(tostring(node_key or ""):match("^(%d+)%-"))
  if Diag.dim_locked(d) then
    -- A locked dimension hides every other requirement: only the pass is shown.
    Diag.cur_lock_top = "Requires: " .. (Diag.dim_names[d] or ("Dimension " .. d)) .. " Pass"
    Diag.cur_lock_name = "Dimension Locked"
    return Diag.cur_lock_name
  end
  if shown_level then
    local masks, chars = Diag.level_reqs(shown_level)
    for _, m in ipairs(masks) do
      if not Diag.has_mask(m) then parts[#parts + 1] = m end
    end
    for _, c in ipairs(chars) do
      if not Diag.has_char(c) then
        local ic = Diag.use_text_icons and Diag.char_icons[c]
        parts[#parts + 1] = ic and ('<img id="' .. ic .. '"/>') or c
      end
    end
  end
  if shown_level == Diag.final_boss_key then
    for _, m in ipairs(Diag.final_boss_missing()) do parts[#parts + 1] = m end
  end
  local c = Diag.level_counts(shown_level)
  if c then
    local have = Diag.counts_now()
    for _, kind in ipairs(Diag.count_kinds) do
      local need = c[kind]
      if need and (have[kind] or 0) < need then
        -- The game's rich text has these icons (RichTextBlockControlImageTable): <img id="Gem"/> etc.
        local label
        if kind == "relics" then
          -- any relic: the tiers that are checks in this seed, e.g.  0/5 [Sapphire]/[Gold]
          local ics, names = {}, {}
          for t = 1, 4 do
            if Diag.relic_enabled[t] then
              local ic = Diag.relic_tiers[t][1]
              ics[#ics + 1] = (Diag.use_text_icons and ic) and ('<img id="' .. ic .. '"/>') or Diag.relic_tiers[t][2]
              names[#names + 1] = Diag.relic_tiers[t][2]
            end
          end
          label = #ics > 0 and table.concat(ics, "/") or "relics"
        elseif kind:match("^relics_") then
          local t
          for i = 1, 4 do if Diag.tier_kinds[i] == kind then t = i end end
          local ic = Diag.relic_tiers[t][1]
          label = (Diag.use_text_icons and ic) and ('<img id="' .. ic .. '"/>') or Diag.relic_tiers[t][2]
        else
          local icon = Diag.use_text_icons and Diag.text_icons[kind] or nil
          label = icon and ('<img id="' .. icon .. '"/>') or kind
        end
        parts[#parts + 1] = (have[kind] or 0) .. "/" .. need .. " " .. label
      end
    end
  end
  if #parts == 0 then parts[1] = "an item" end
  Diag.cur_lock_top = "Requires: " .. table.concat(parts, ", ")
  Diag.cur_lock_name = "Locked: " .. tostring(Diag.key_to_name[shown_level or ""] or shown_level or "this level")
  return Diag.cur_lock_name
end
-- The counts used for gem/relic/tape/clear requirements: fake ones from the debug panel, else the real save scan.
Diag.count_kinds = { "gems", "relics", "relics_sapphire", "relics_gold", "relics_platinum", "relics_developer", "tapes", "clears" }
Diag.tier_kinds = { "relics_sapphire", "relics_gold", "relics_platinum", "relics_developer" }
function Diag.counts_now()
  if Diag.fake_counts then return Diag.fake_counts end
  -- With a seed: locks count the gem / relic / tape ITEMS received from Archipelago (not the save).
  if Diag.seed_mode() then return (Diag.AP.received and Diag.AP.received.counts) or {} end
  local c = (Diag.AP and Diag.AP.counts) or {}
  -- "any relic" = the relics of every tier that is a check in this seed, added up (a level with Sapphire and Gold counts 2)
  local out = {}
  for k, v in pairs(c) do out[k] = v end
  local any, have_tiers = 0, false
  for t = 1, 4 do
    if c[Diag.tier_kinds[t]] ~= nil then have_tiers = true end
    if Diag.relic_enabled[t] then any = any + (c[Diag.tier_kinds[t]] or 0) end
  end
  if have_tiers then out.relics = any end
  return out
end

-- DEBUG PANEL: debug_panel.py writes %LOCALAPPDATA%\Crash4AP\debug_state.lua. We re-read it every 2 s and,
-- when its text changed, replace the test values (owned items, locked dimensions, fake counts, requirements).
Diag.debug_last_text = nil
function Diag.load_debug_state(AP)
  local f = io.open(AP.root .. "debug_state.lua", "r")
  if not f then return end
  local text = f:read("*a")
  f:close()
  if not text or text == "" or text == Diag.debug_last_text then return end
  local chunk, err = load(text, "debug_state", "t", {})
  if not chunk then AP.log("[debug] debug_state.lua does not parse: " .. tostring(err)); return end
  local ok, st = pcall(chunk)
  if not ok or type(st) ~= "table" then AP.log("[debug] debug_state.lua did not return a table"); return end
  Diag.debug_last_text = text
  -- A sync request is carried out only when its id CHANGES while the game runs (never from an old file at start-up).
  local sid = st.sync and st.sync.id
  if Diag.debug_loaded_once and sid and sid ~= Diag.sync_done_id then
    Diag.sync_done_id = sid
    local n = tonumber(st.sync.gems) or 0
    AP.log("[sync] request: " .. n .. " gems")
    Diag.sync_gems(AP, n)
  else
    Diag.sync_done_id = sid or Diag.sync_done_id
  end
  local iid = st.iconprobe and st.iconprobe.id
  if Diag.debug_loaded_once and iid and iid ~= Diag.iconprobe_done_id then
    Diag.iconprobe_done_id = iid
    pcall(Diag.icon_probe, AP)
  else
    Diag.iconprobe_done_id = iid or Diag.iconprobe_done_id
  end
  local pid = st.probe and st.probe.id
  if Diag.debug_loaded_once and pid and pid ~= Diag.probe_done_id then
    Diag.probe_done_id = pid
    pcall(Diag.panel_probe, AP)
  else
    Diag.probe_done_id = pid or Diag.probe_done_id
  end
  Diag.debug_loaded_once = true
  local function set_of(list, num)
    local out = {}
    for _, v in ipairs(list or {}) do out[num and tonumber(v) or v] = true end
    return out
  end
  Diag.held_masks = set_of(st.masks)
  Diag.held_chars = set_of(st.chars)
  Diag.lock_dims = set_of(st.dims, true)
  Diag.fake_counts = st.fake
  local by_level, counts = {}, {}
  for key, e in pairs(st.reqs or {}) do
    if e.mask or e.character then by_level[key] = { mask = e.mask, character = e.character } end
    local c
    for _, kind in ipairs(Diag.count_kinds) do
      if e[kind] and e[kind] > 0 then c = c or {}; c[kind] = e[kind] end
    end
    if c then counts[key] = c end
  end
  Diag.panel_checks = st.checks or {}
  Req.by_level = by_level
  Req.counts = counts
  AP.log("[debug] debug panel state loaded (fake counts: " .. tostring(st.fake ~= nil) .. ")")
  -- Redraw the level panel right away if the player is standing on a level.
  if Diag.overlay_key then
    local k = Diag.overlay_key
    ExecuteInGameThread(function() pcall(Diag.apply_level_overlay, AP, k) end)
  end
end
-- SAVE SYNC EXPERIMENT (debug panel button): make the save hold exactly N gem flags, so the game's own screens
-- show N gems. Sets the first N flags (normal levels, normal-mode gems first, then Bizarro) to true and the rest to
-- false. Sending of Archipelago checks is paused for the rest of this game session so these are not reported.
function Diag.sync_gems(AP, n)
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then AP.log("[sync] no LavaSaveManager"); return end
  AP.suppress_checks = true
  if AP.scan then pcall(AP.scan) end
  local before = AP.counts and AP.counts.gems or -1
  local slots = {}
  for _, bz in ipairs({ false, true }) do
    for _, lv in ipairs(D.levels) do
      local key = D.game_keys[lv.name]
      if key and not lv.boss and not key:match("B$") then
        for gt = 0, 5 do slots[#slots + 1] = { key = key, bz = bz, gt = gt } end
      end
    end
  end
  local okc, failc = 0, 0
  for i, sl in ipairs(slots) do
    local want = i <= n
    local ok = pcall(function() sm:SetHasGem(sl.key, sl.bz, sl.gt, want) end)
    if ok then okc = okc + 1 else failc = failc + 1 end
  end
  AP.log("[sync] set " .. #slots .. " gem flags (first " .. n .. " true): ok=" .. okc .. " failed=" .. failc)
  ExecuteWithDelay(1000, function() ExecuteInGameThread(function()
    if AP.scan then pcall(AP.scan) end
    AP.log("[sync] gems before=" .. tostring(before) .. " after=" .. tostring(AP.counts and AP.counts.gems))
  end) end)
end

-- PANEL PROBE (read-only): lists every Image / TextBlock / RichTextBlock under the live map info panel, with
-- visibility, the texture an image shows, and the text a text block holds. Triggered by the debug panel button.
function Diag.panel_probe(AP)
  local live
  for _, w in ipairs(FindAllOf("UI_SP_Map_Level_Info_C") or {}) do
    pcall(function()
      if w:IsValid() then
        local fn = w:GetFullName()
        if not fn:find("WidgetArchetype", 1, true) and fn:find("Crash_C_", 1, true) then live = w end
      end
    end)
  end
  if not live then AP.log("[probe] no live info panel (hover a node on the map first)"); return end
  local tail = live:GetFullName():match("(UI_SP_Map_Screen_C_%d+%.WidgetTree_0%.UI_SP_Map_Level_Info)")
  if not tail then AP.log("[probe] could not work out the panel path"); return end
  AP.log("[probe] ---- info panel probe, path tail: " .. tail)
  local n = 0
  for _, cls in ipairs({ "Image", "TextBlock", "RichTextBlock" }) do
    for _, w in ipairs(FindAllOf(cls) or {}) do
      pcall(function()
        if not w:IsValid() then return end
        local full = w:GetFullName()
        if not full:find(tail, 1, true) or full:find("WidgetArchetype", 1, true) then return end
        n = n + 1
        if n > 160 then return end
        local rest = full:match(tail .. "(.*)$") or full
        local vis = "?"
        pcall(function() vis = tostring(w.Visibility) end)
        local extra = ""
        if cls == "Image" then
          local tex = "?"
          pcall(function() tex = w.Brush.ResourceObject:GetFullName() end)
          extra = " texture=" .. tostring(tex):sub(-70)
        else
          local txt = "?"
          pcall(function() txt = w:GetText():ToString() end)
          extra = " text=[" .. tostring(txt):sub(1, 60) .. "]"
        end
        AP.log("[probe] " .. cls .. " vis=" .. vis .. " " .. rest:sub(-90) .. extra)
      end)
    end
  end
  AP.log("[probe] ---- end (" .. n .. " widgets)")
end

-- TEXT ICON PROBE (read-only): which image decorators exist, which table they use, and which on-screen rich texts
-- already contain tags like <img id="..."/>. Triggered by the debug panel button.
function Diag.icon_probe(AP)
  AP.log("[icons] ---- text icon probe")
  for _, cls in ipairs({ "LavaRichTextAndImageDecorator", "RichTextBlockImageDecorator" }) do
    for _, d in ipairs(FindAllOf(cls) or {}) do
      pcall(function()
        if not d:IsValid() then return end
        local tbl = "?"
        pcall(function() tbl = d.ImageSet:GetFullName() end)
        AP.log("[icons] decorator " .. cls .. " " .. d:GetFullName():sub(-80) .. " ImageSet=" .. tostring(tbl))
      end)
    end
  end
  local seen, n = {}, 0
  for _, w in ipairs(FindAllOf("RichTextBlock") or {}) do
    pcall(function()
      if not w:IsValid() then return end
      local txt = w:GetText():ToString()
      if txt:find("<", 1, true) and not seen[txt] and n < 80 then
        seen[txt] = true
        n = n + 1
        AP.log("[icons] tagged text from " .. w:GetFullName():sub(-70) .. " = [" .. txt:sub(1, 160) .. "]")
      end
    end)
  end
  AP.log("[icons] ---- end (" .. n .. " tagged texts)")
end

Diag.depart_after_ms = 300
Diag.unlock_shown = true -- nodes rest on their REAL level; shuffled level only right after arrival
Diag.cam_delay_ms = 600
local cam_hooked = false
local function entry_for(node)
  -- Each shuffle entry remembers its node's full name (computed once), so a lookup is one string compare per entry.
  local nm
  pcall(function() nm = node:GetFullName() end)
  if not nm then return end
  for _, e in ipairs(shuffle_state or {}) do
    if not e.fname then pcall(function() e.fname = e.node:GetFullName() end) end
    if e.fname == nm then return e end
  end
end
-- ONE place that answers "which node am I on, which level does it show, is it locked?".
-- Used by the arrival hook, the panel hook (DataUpdate) and the Enter key (LevelSelect), so every path gives
-- the same answer, including arrivals the arrival hook never sees (the Eggipus / Sn@xx entry cutscenes).
Diag.blanked_orig = {} -- node full name -> its real level key, while we have blanked its row to "Locked"
function Diag.node_keys(node)
  local e = entry_for(node)
  if e then return e.orig, e.new end
  local k = node_name(node)
  if k == "Locked" then
    local fn
    pcall(function() fn = node:GetFullName() end)
    k = (fn and Diag.blanked_orig[fn]) or k
  end
  return k, k
end
-- Blank a node's level row ("Locked" = no level, Enter does nothing) until the player leaves it.
Diag.blanked_now = nil -- { node = ..., row = real row }
function Diag.blank_node(node, row)
  pcall(function() Diag.blanked_orig[node:GetFullName()] = row end)
  node.TargetLevel.RowName = FName("Locked")
  Diag.blanked_now = { node = node, row = row }
end
function Diag.restore_blanked(AP)
  local b = Diag.blanked_now
  Diag.blanked_now = nil
  if not b then return end
  local alive = false
  pcall(function() alive = b.node:IsValid() end)
  if alive then pcall(function() b.node.TargetLevel.RowName = FName(b.row) end) end
end
-- Are we on the world map? The game TELLS us when the map object is created (NotifyOnNewObject, set up in
-- install), so normally no search is needed at all. Searching for it cost ~50 ms inside a level (the
-- lag spike every 10 s). The search below is only a fallback if that notification could not be set up.
function Diag.on_map()
  local gf = Diag.gameflow
  local ok = false
  if gf then pcall(function() ok = gf:IsValid() end) end
  if ok then return true end
  Diag.gameflow = nil
  if Diag.map_notify_ok then return false end
  Diag.on_map_tick = (Diag.on_map_tick or 0) + 1
  if Diag.on_map_tick % 5 ~= 1 then return false end
  gf = FindFirstOf("LavaOverlandMapGameFlow")
  ok = false
  if gf then pcall(function() ok = gf:IsValid() end) end
  if ok then Diag.gameflow = gf end
  return ok
end
function Diag.current_node()
  local gf = Diag.gameflow
  local ok = false
  if gf then pcall(function() ok = gf:IsValid() end) end
  if not ok then gf = FindFirstOf("LavaOverlandMapGameFlow"); Diag.gameflow = gf end
  local node
  pcall(function() node = gf:GetCurrentLocation() end)
  local valid = false
  if node then pcall(function() valid = node:IsValid() end) end
  return valid and node or nil
end
-- Prepare and show the lock text for a node (title + "Requires:" line), with quick re-writes in case the
-- game's own panel code overwrites it. Same code for dimension locks and level locks.
function Diag.show_lock(AP, orig, shown)
  Diag.cur_lock_msg = Diag.lock_message(orig, shown)
  Diag.overlay_key = nil
  Diag.lock_pending = true
  pcall(Diag.write_lock_text, AP)
  local gen = Diag.node_gen
  -- The game writes its own level name a frame or two AFTER us (~5-10 ms), so re-check quickly at first.
  -- Each re-check only writes if the text on screen is wrong, so it costs almost nothing.
  for _, ms in ipairs({ 8, 16, 33, 50, 75, 100, 250, 500 }) do
    ExecuteWithDelay(ms, function() ExecuteInGameThread(function()
      if Diag.lock_pending and Diag.node_gen == gen then pcall(Diag.write_lock_text, AP) end
    end) end)
  end
end
-- Writes the lock message into the live level-info panel (top line + level name).
function Diag.write_lock_text(AP)
  pcall(function()
    if not Diag.live_panel() then return end
    -- top line: "Requires: ..." (rich WorldName, can draw icons); big title: "Locked: <name>" (levelName wrapper)
    Diag.top_text = Diag.cur_lock_top or "LOCKED"
    Diag.lock_title = Diag.cur_lock_name or "Locked"
    pcall(Diag.apply_top_text, AP)
    -- gem outlines: purple (not in logic) instead of the colours of the level shown before
    pcall(Diag.apply_level_overlay, AP, "Locked", true, "off")
  end)
end

-- ARCHIPELAGO CHECK STATE per level (what is still "to do"), shown on the info panel of an unlocked level.
-- check kinds: key used by the debug panel, and the location kind number (see generated_data.lua D.kind)
Diag.check_kinds = {
  { "clear", 0 }, { "nvclear", 11 },
  { "g1", 1 }, { "g2", 2 }, { "g3", 3 }, { "g4", 4 }, { "g5", 5 }, { "g6", 6 },
  { "n1", 12 }, { "n2", 13 }, { "n3", 14 }, { "n4", 15 }, { "n5", 16 }, { "n6", 17 },
  { "tape", 30 }, { "nsane", 31 },
  { "r1", 40 }, { "r2", 41 }, { "r3", 42 }, { "r4", 43 }, -- time-trial relics: Sapphire, Gold, Platinum, Developer
}
-- which tiers are checks in this seed (later: from slot data). Tiers not enabled show as "off" (nothing left).
Diag.relic_enabled = { true, true, true, true } -- Sapphire, Gold, Platinum, Developer (TEST: all on; default is Sapphire + Gold)
-- WHICH CHECKS EXIST in this seed. The real defaults (apworld) are: N. Verted OFF, N. Sane relic OFF, relics Sapphire+Gold.
-- ALL ON FOR TESTING. Later these come from the slot data.
Diag.nverted_enabled = true -- N. Verted clear + N. Verted gems
Diag.nsane_enabled = true   -- N. Sane relic
Diag.gems_enabled = true    -- the six gems (normal and N. Verted)
Diag.wumpa_enabled = true   -- of those, the three Wumpa gems (40/60/80%): g1-g3 and n1-n3
Diag.tapes_enabled = true   -- flashback tapes
-- Replace the test values above with the seed's settings (called by main.lua when slot_data.lua is loaded).
function Diag.apply_slot(slot)
  local function on(v, default) if v == nil then return default end return v == true end
  Diag.gems_enabled = on(slot.include_gems, true)
  Diag.wumpa_enabled = on(slot.include_wumpa_gems, true)
  Diag.tapes_enabled = on(slot.include_tapes, true)
  Diag.nverted_enabled = on(slot.include_nverted, false)
  Diag.nsane_enabled = on(slot.include_nsane, false)
  Diag.show_items = on(slot.show_level_items, true)
  local tiers = tonumber(slot.relic_checks) or 2
  for t = 1, 4 do Diag.relic_enabled[t] = t <= tiers end
  -- The seed's level shuffle is always on: switch the shuffle machinery on (as F4 did) with the seed's list.
  if slot.shuffle then
    Diag.auto_shuffle = true
    ExecuteInGameThread(function()
      pcall(Diag.hook_auto_shuffle, Diag.AP)
      if Diag.on_map() then
        pcall(Diag.shuffle_undo, Diag.AP) -- drop a test rotation, if any
        pcall(Diag.shuffle_apply, Diag.AP)
      end
    end)
  end
  if Diag.AP then
    Diag.AP.log(string.format("[slot] checks: gems=%s wumpa=%s tapes=%s nverted=%s nsane=%s relic tiers=%d",
      tostring(Diag.gems_enabled), tostring(Diag.wumpa_enabled), tostring(Diag.tapes_enabled),
      tostring(Diag.nverted_enabled), tostring(Diag.nsane_enabled), tiers))
  end
end
Diag.clear_icon = "Crash"     -- icon id for "Level Clear" (nil = the words)
Diag.nv_clear_icon = "BERRY" -- icon id for "N. Verted Clear" (nil = the words)
Diag.relic_tiers = { { "RelicT1", "Sapphire" }, { "RelicT2", "Gold" }, { "RelicT3", "Platinum" }, { "TFB", "Developer" } }
Diag.panel_checks = {} -- from the debug panel: { ["1-1"] = { g1 = "done", tape = "off" } }  (missing = "todo")
local function norm_name(s) return (tostring(s):lower():gsub("[^%w]", "")) end
Diag.level_index_by_norm = {}
for _, lv in ipairs(D.levels) do Diag.level_index_by_norm[norm_name(lv.name)] = lv.index end
-- Which levels have a flashback tape (from the game data) and which have an N. Sane relic (normal levels; bosses and B levels do not).
Diag.tape_level_norm = {}
for _, nm in pairs(D.tape_levels or {}) do Diag.tape_level_norm[norm_name(nm)] = true end
function Diag.level_has_tape(key)
  local name = Diag.key_to_name[key]
  return name ~= nil and Diag.tape_level_norm[norm_name(name)] == true
end
function Diag.level_has_relic(key)
  -- all 38 normal levels, B levels included (keys like 2-1 and 2-3B); not the bosses (2-BOSS)
  return tostring(key):match("^%d+%-%d+B?$") ~= nil
end
-- N. VERTED unlock: by default N. Verted opens once N. Brio (Trouble Brewing, key 4-BOSS) is beaten.
-- Until then its checks (clear + gems) are "off": nothing "left", outlines purple.
Diag.nverted_unlock_key = "4-BOSS"
Diag.nverted_force = nil -- set to true/false to pretend (testing); nil = use the game's own answer
-- The game's own answer: ULavaLevelTableFunctions:IsAnyBZModeUnlocked() ("BZ" = Bizarro = N. Verted). Polled every 2 s.
function Diag.poll_bz(AP)
  local ok, res = pcall(function()
    local cdo = Diag.level_fns_cdo
    if not (cdo and cdo:IsValid()) then
      cdo = StaticFindObject("/Script/Lava.Default__LavaLevelTableFunctions")
      if not (cdo and cdo:IsValid()) then error("no CDO") end
      Diag.level_fns_cdo = cdo
    end
    return cdo:IsAnyBZModeUnlocked()
  end)
  local v = nil
  if ok and type(res) == "boolean" then v = res end
  if ok and v == nil then pcall(function() v = res:get() end) end -- some UE4SS versions return a wrapper
  if v ~= Diag.bz_real then
    AP.log("[bz] IsAnyBZModeUnlocked -> " .. tostring(v) .. " (call ok=" .. tostring(ok) .. ", raw=" .. tostring(res) .. ")")
    Diag.bz_real = v
  end
end
-- TURN N. VERTED OFF when the seed does not use it. The game's settings object (ULavaGameSettings) names the
-- level that unlocks N. Verted (BZUnlockLevel, normally N. Brio / 2-BOSS). Pointing it at a level that does
-- not exist should make the game treat N. Verted as never unlocked. Restored when the seed uses N. Verted.
Diag.nverted_block_row = "AP_NVerted_Off"
function Diag.apply_nverted_block(AP)
  local want_block = Diag.seed_mode() and not Diag.nverted_enabled
  local ok, err = pcall(function()
    local gs = Diag.game_settings
    if not (gs and gs:IsValid()) then
      gs = StaticFindObject("/Script/Lava.Default__LavaGameSettings")
      if not (gs and gs:IsValid()) then error("no LavaGameSettings") end
      Diag.game_settings = gs
    end
    local cur = gs.BZUnlockLevel.RowName:ToString()
    if Diag.nverted_orig_row == nil and cur ~= Diag.nverted_block_row then Diag.nverted_orig_row = cur end
    local target = want_block and Diag.nverted_block_row or Diag.nverted_orig_row
    if target and cur ~= target then
      gs.BZUnlockLevel.RowName = FName(target)
      local now = gs.BZUnlockLevel.RowName:ToString()
      AP.log("[nverted] unlock level " .. cur .. " -> " .. now .. (want_block and " (N. Verted OFF for this seed)" or " (restored)"))
      Diag.bz_real = nil -- ask the game again
      pcall(Diag.poll_bz, AP)
    end
  end)
  if not ok and not Diag.nverted_block_err then
    Diag.nverted_block_err = true
    AP.log("[nverted] could not change the unlock level: " .. tostring(err))
  end
end
function Diag.nverted_unlocked()
  if Diag.nverted_force ~= nil then return Diag.nverted_force end
  if Diag.bz_real ~= nil then return Diag.bz_real end
  return Diag.check_state(Diag.nverted_unlock_key, Diag.check_kinds[1]) == "done"
end
-- returns "todo", "done" or "off" (check not in this seed: shown as nothing left)
function Diag.check_state(key, ck)
  local p = Diag.panel_checks[key]
  if p and p[ck[1]] then return p[ck[1]] end
  local name = Diag.key_to_name[key]
  local idx = name and Diag.level_index_by_norm[norm_name(name)]
  if (ck[1] == "nvclear" or ck[1]:match("^n%d$")) and not (p and p[ck[1]]) and not Diag.nverted_unlocked() then return "off" end
  if ck[1] == "nvclear" and not Diag.nverted_enabled and not (p and p.nvclear) then return "off" end
  if ck[1] == "nsane" and not Diag.nsane_enabled and not (p and p.nsane) then return "off" end
  local gn = tonumber(ck[1]:match("^[gn](%d)$"))
  if gn and not (p and p[ck[1]]) then
    if not Diag.gems_enabled then return "off" end
    if gn <= 3 and not Diag.wumpa_enabled then return "off" end
  end
  if ck[1] == "tape" and not Diag.tapes_enabled and not (p and p.tape) then return "off" end
  if ck[1]:match("^n%d$") and not Diag.nverted_enabled and not (p and p[ck[1]]) then return "off" end
  local rt = ck[1]:match("^r(%d)$")
  if rt and not Diag.relic_enabled[tonumber(rt)] then return "off" end
  if idx and ck[2] >= 0 and Diag.AP then
    local id = D.location_base + idx * 100 + ck[2]
    if Diag.AP.sent and Diag.AP.sent[id] then return "done" end
    local srv = Diag.AP.server
    if srv and srv.checked[id] then return "done" end -- checked on the server
    -- the server lists this seed's locations: one it doesn't list is not in this seed (e.g. relics on the B levels
    -- in seeds made before 2026-11-27)
    if srv and (next(srv.missing) or next(srv.checked)) and not srv.missing[id] then return "off" end
  end
  return "todo"
end

-- Gem icons follow the Archipelago state instead of the save: an icon looks "missing" only for a check that is
-- still to do. Everything else on the level that is still to do is added to the top line (dimension name) as text.
-- One-time probe: what is the gem outline picture made of, and which colour parameters does its material have?
Diag.outline_probed = true -- probe finished; answers are in docs
function Diag.outline_probe(AP, gem)
  if Diag.outline_probed then return end
  Diag.outline_probed = true
  pcall(function()
    local img = gem.OutlineColor
    local res
    pcall(function() res = img.Brush.ResourceObject end)
    local tint = "?"
    pcall(function() local t = img.Brush.TintColor.SpecifiedColor; tint = string.format("%.2f,%.2f,%.2f,%.2f", t.R, t.G, t.B, t.A) end)
    local cc = "?"
    pcall(function() local t = img.ColorAndOpacity; cc = string.format("%.2f,%.2f,%.2f,%.2f", t.R, t.G, t.B, t.A) end)
    AP.log("[outline] brush tint=" .. tint .. " colorAndOpacity=" .. cc)
    if not (res and res:IsValid()) then AP.log("[outline] no resource object"); return end
    AP.log("[outline] resource=" .. res:GetFullName())
    -- Read the instance's own parameter lists (names + values). Log before each step so a crash shows where.
    local function dump_params(prop, label)
      AP.log("[outline] reading " .. label .. " ...")
      local arr = res[prop]
      AP.log("[outline] " .. label .. " count=" .. tostring(#arr))
      for i = 1, #arr do
        local e = arr[i]
        local nm = "?"
        pcall(function() nm = e.ParameterInfo.Name:ToString() end)
        local val = "?"
        pcall(function()
          local v = e.ParameterValue
          if type(v) == "number" then val = tostring(v) else val = string.format("%.3f,%.3f,%.3f,%.3f", v.R, v.G, v.B, v.A) end
        end)
        AP.log("[outline] " .. label .. "[" .. i .. "] " .. nm .. " = " .. val)
      end
    end
    pcall(dump_params, "VectorParameterValues", "vectors")
    pcall(dump_params, "ScalarParameterValues", "scalars")
    AP.log("[outline] param lists done")
    -- Other materials built from the same master: their parameter names/values show which settings set the colour.
    local shown = 0
    for _, m in ipairs(FindAllOf("MaterialInstanceConstant") or {}) do
      if shown >= 25 then break end
      pcall(function()
        if not m:IsValid() then return end
        local par = m.Parent
        if not (par and par:IsValid()) then return end
        if not par:GetFullName():find("UI_MC_Gradient_C6_C5_Container", 1, true) then return end
        local arr = m.VectorParameterValues
        if #arr == 0 then return end
        shown = shown + 1
        local parts = {}
        for i = 1, #arr do
          local e = arr[i]
          local nm = "?"
          pcall(function() nm = e.ParameterInfo.Name:ToString() end)
          local v = e.ParameterValue
          parts[#parts + 1] = string.format("%s=%.2f,%.2f,%.2f", nm, v.R, v.G, v.B)
        end
        AP.log("[outline] sibling " .. m:GetName() .. ": " .. table.concat(parts, " | "))
      end)
    end
    AP.log("[outline] siblings listed=" .. shown)
    if true then return end
    local names = { "Color", "Colour", "Tint", "TintColor", "OutlineColor", "Outline", "BaseColor", "Color_1", "Colour_1",
      "Color1", "Color2", "Emissive", "Glow", "GemColor", "Gem_Color", "Fill", "Rim", "Edge", "Param", "Blue", "Mask",
      "Opacity", "Brightness", "Intensity", "Hue", "Saturation" }
    local more = { "Outline_Color", "OutlineColour", "Outline Color", "Color_Outline", "Glow_Color", "Emissive_Color",
      "Gem_Colour", "Colour_Outline", "Base_Color", "Main_Color", "MainColor", "Color A", "Color B", "ColorA", "ColorB",
      "Tint_Color", "Tint Color", "Border", "BorderColor", "Border_Color", "Light", "Dark", "Primary", "Secondary" }
    for _, n in ipairs(more) do names[#names + 1] = n end
    -- Master material is "Gradient_C6_C5_Container": try names built around C1..C9
    for i = 1, 9 do
      for _, pat in ipairs({ "C%d", "c%d", "Color%d", "Color %d", "Color_%d", "Colour%d", "Colour %d", "Colour_%d",
        "Color_C%d", "Colour_C%d", "Color C%d", "Colour C%d", "Gradient_C%d", "Gradient C%d", "Gradient Color %d",
        "Gradient_Color_%d", "GradientColor%d", "Gradient%d", "Col%d", "Col_%d", "Tint%d", "Tint_%d" }) do
        names[#names + 1] = string.format(pat, i)
      end
    end
    for _, n in ipairs({ "Gradient", "Gradient_Color", "GradientColor", "Gradient Color", "Gradient_Colour", "Color_Top",
      "Color_Bottom", "Top", "Bottom", "Top_Color", "Bottom_Color", "ColorTop", "ColorBottom", "Color_Start", "Color_End",
      "Start", "End", "Start_Color", "End_Color", "Container", "Container_Color", "Container Color", "Fill_Color" }) do
      names[#names + 1] = n
    end
    local mats = { res }
    pcall(function()
      local par = res.Parent
      if par and par:IsValid() then
        AP.log("[outline] parent=" .. par:GetFullName())
        mats[#mats + 1] = par
        local gp = par.Parent
        if gp and gp:IsValid() then AP.log("[outline] grandparent=" .. gp:GetFullName()); mats[#mats + 1] = gp end
      end
    end)
    for mi, m in ipairs(mats) do
      for _, n in ipairs(names) do
        pcall(function()
          local c = m:K2_GetVectorParameterValue(FName(n))
          if c and not (c.R == 0 and c.G == 0 and c.B == 0 and c.A == 1) and (c.R ~= 0 or c.G ~= 0 or c.B ~= 0 or c.A ~= 0) then
            AP.log(string.format("[outline] FOUND vector (level %d) '%s' = %.2f,%.2f,%.2f,%.2f", mi, n, c.R, c.G, c.B, c.A))
          end
        end)
        pcall(function()
          local v = m:K2_GetScalarParameterValue(FName(n))
          if v and v ~= 0 then AP.log(string.format("[outline] FOUND scalar (level %d) '%s' = %.3f", mi, n, v)) end
        end)
      end
    end
    AP.log("[outline] probe finished")
  end)
end

-- LIVE OUTLINE TEST: reads %LOCALAPPDATA%\Crash4AP\outline_test.lua every tick and applies it to the 6+6 gem outlines of the
-- open info panel through a per-image dynamic material. Format: return { vec = { MenuColor5 = {1,0,0,1}, ... }, scal = { UseGlobal = 0 } }
function Diag.outline_test(AP)
  local c = Diag.ov_cache
  if not (c and c.panel) then return end
  local ok = false
  pcall(function() ok = c.panel:IsValid() end)
  if not ok then return end
  local f = io.open(AP.root .. "outline_test.lua", "r")
  if not f then return end
  local text = f:read("*a"); f:close()
  if text == Diag.outline_test_last then return end
  local chunk = load(text)
  if not chunk then AP.log("[otest] file does not parse"); return end
  local okc, cfg = pcall(chunk)
  if not okc or type(cfg) ~= "table" then AP.log("[otest] file did not return a table"); return end
  Diag.outline_test_last = text
  Diag.outline_mids = Diag.outline_mids or {}
  local applied = 0
  for i = 1, 12 do
    local okall, err = pcall(function()
      local g = c.gems[i]
      if not (g and g:IsValid()) then error("gem widget invalid") end
      local img = g.OutlineColor
      local key = img:GetFullName()
      local mid = Diag.outline_mids[key]
      if not (mid and mid:IsValid()) then
        mid = img:GetDynamicMaterial()
        Diag.outline_mids[key] = mid
        if i == 1 then AP.log("[otest] new dynamic material: " .. tostring(mid and mid:IsValid() and mid:GetFullName())) end
      end
      if not (mid and mid:IsValid()) then error("no dynamic material") end
      for name, col in pairs(cfg.vec or {}) do
        local ok1, e1 = pcall(function() mid:SetVectorParameterValue(FName(name), { R = col[1], G = col[2], B = col[3], A = col[4] or 1 }) end)
        if i == 1 then
          local back = "?"
          pcall(function() local v = mid:K2_GetVectorParameterValue(FName(name)); back = string.format("%.2f,%.2f,%.2f", v.R, v.G, v.B) end)
          AP.log("[otest] set vec " .. name .. " ok=" .. tostring(ok1) .. " err=" .. tostring(e1) .. " readback=" .. back)
        end
      end
      for name, v in pairs(cfg.scal or {}) do
        local ok2, e2 = pcall(function() mid:SetScalarParameterValue(FName(name), v) end)
        if i == 1 then
          local back = "?"
          pcall(function() back = tostring(mid:K2_GetScalarParameterValue(FName(name))) end)
          AP.log("[otest] set scalar " .. name .. " ok=" .. tostring(ok2) .. " err=" .. tostring(e2) .. " readback=" .. back)
        end
      end
      if i == 1 then
        local still = "?"
        pcall(function() still = tostring(img.Brush.ResourceObject:GetFullName()) end)
        AP.log("[otest] image brush resource now: " .. still)
      end
    end)
    if okall then applied = applied + 1 elseif i == 1 then AP.log("[otest] gem 1 error: " .. tostring(err)) end
  end
  AP.log("[otest] applied to " .. applied .. " outlines")
end

Diag.outline_colors = {
  todo = { 3.0, 0.1, 0.1 }, done = { 0.2, 3.0, 0.4 }, off = { 1.8, 0.4, 3.0 }, -- >1 = extra bright (the outline glows additively)
}
Diag.outline_scale = 1.10 -- outline drawn slightly larger so it sits outside the white gem fill
-- LIVE TEXT TEST: %LOCALAPPDATA%\Crash4AP\text_test.lua = return { levelName = "text", worldName = "text" } ; applied to the
-- open info panel's own text boxes. Also logs once which text boxes exist under the panel.
function Diag.text_test(AP)
  local c = Diag.ov_cache
  if not (c and c.panel) then return end
  local ok = false
  pcall(function() ok = c.panel:IsValid() end)
  if not ok then return end
  if not Diag.text_listed then
    Diag.text_listed = true
    local tail = c.panel:GetFullName():match("(UI_SP_Map_Screen_C_%d+%.WidgetTree_0%.UI_SP_Map_Level_Info)")
    for _, cls in ipairs({ "TextBlock", "RichTextBlock", "TfbUISingleLineRichText", "TfbUIRichTextBlock" }) do
      for _, w in ipairs(FindAllOf(cls) or {}) do
        pcall(function()
          if w:IsValid() and tail and w:GetFullName():find(tail, 1, true) and not w:GetFullName():find("WidgetArchetype", 1, true) then
            local t = "?"
            pcall(function() t = w:GetText():ToString() end)
            AP.log("[ttest] " .. cls .. " " .. w:GetFullName():match("[^%.]+%.[^%.]+$") .. " text=" .. t)
          end
        end)
      end
    end
  end
  local f = io.open(AP.root .. "text_test.lua", "r")
  if not f then return end
  local text = f:read("*a"); f:close()
  local chunk = load(text)
  if not chunk then return end
  local okc, cfg = pcall(chunk)
  if not okc or type(cfg) ~= "table" then return end
  if next(cfg) == nil then return end
  local first = (text ~= Diag.text_test_last)
  Diag.text_test_last = text
  if cfg._vis then
    -- visibility of text wrappers anywhere under the panel: { RichText = 4, richTextnew = 4 }  (0 visible, 1 collapsed, 2 hidden, 4 self-hit-test-invisible)
    local tail = c.panel:GetFullName():match("(UI_SP_Map_Screen_C_%d+%.WidgetTree_0%.UI_SP_Map_Level_Info)")
    for _, w in ipairs(FindAllOf("TfbUISingleLineRichText") or {}) do
      pcall(function()
        if not (w:IsValid() and tail and w:GetFullName():find(tail, 1, true) and not w:GetFullName():find("WidgetArchetype", 1, true)) then return end
        local short = w:GetFullName():match("([^%.]+)$"):gsub("_%d+$", "")
        local v = cfg._vis[short]
        if v then
          w:SetVisibility(v)
          if first then AP.log("[ttest] visibility " .. w:GetFullName():match("[^%.]+%.[^%.]+$") .. " -> " .. v) end
        end
      end)
    end
  end
  for name, str in pairs(cfg) do
    if name == "_vis" then goto continue end
    local ok2, e2 = pcall(function()
      if name == "_title" then
        -- the inner rich text box that really draws the big level name (newest RichTextBlock under the panel)
        local tail = c.panel:GetFullName():match("(UI_SP_Map_Screen_C_%d+%.WidgetTree_0%.UI_SP_Map_Level_Info)")
        local last
        for _, w3 in ipairs(FindAllOf("RichTextBlock") or {}) do
          pcall(function()
            local n3 = w3:GetFullName()
            if w3:IsValid() and tail and n3:find(tail, 1, true) and not n3:find("TextScramble", 1, true)
               and not n3:find("WidgetArchetype", 1, true) then last = w3 end
          end)
        end
        last:SetText(FText(str))
      else
        local w = c.panel[name]
        local okr = pcall(function() w:SetTextAndRebuild(FText(str)) end)
        if not okr then w:SetText(FText(str)) end
      end
    end)
    if first then AP.log("[ttest] set " .. name .. " ok=" .. tostring(ok2) .. " err=" .. tostring(e2)) end
    ::continue::
  end
end

-- DECORATOR PROBE (one-shot, risky: reads TArray of classes). Logs before each step so a crash shows where.
-- For every TfbUISingleLineRichText wrapper under the open panel: how many DecoratorClasses, and which.
function Diag.decorator_probe(AP)
  local c = Diag.ov_cache
  if not (c and c.panel) or Diag.deco_probed then return end
  Diag.deco_probed = true
  local tail = c.panel:GetFullName():match("(UI_SP_Map_Screen_C_%d+%.WidgetTree_0%.UI_SP_Map_Level_Info)")
  for _, w in ipairs(FindAllOf("TfbUISingleLineRichText") or {}) do
    pcall(function()
      if not (w:IsValid() and tail and w:GetFullName():find(tail, 1, true)) then return end
      local short = w:GetFullName():match("[^%.]+%.[^%.]+$")
      AP.log("[deco] reading " .. short .. " ...")
      local arr = w.DecoratorClasses
      local n = #arr
      AP.log("[deco] " .. short .. " DecoratorClasses count=" .. tostring(n))
      for i = 1, n do
        pcall(function() AP.log("[deco]   [" .. i .. "] " .. tostring(arr[i]:GetFullName())) end)
      end
    end)
  end
  AP.log("[deco] probe finished")
end

-- TOP LINE: the visible top line is drawn twice: plain scramble text plus the rich "WorldName" wrapper at the same spot.
-- We write our text (with <img id=".."/> icons) into WorldName and hide the plain scramble text.
Diag.top_text = nil
-- MASK ICON PICTURES (exported from the game, checked by eye): texture file -> mask. Confirmed by the user.
Diag.mask_textures = {
  ["Lani-Loli"] = "UI_OptionsMasks_001", ["Kupuna-Wa"] = "UI_OptionsMasks_002",
  ["Akano"] = "UI_OptionsMasks_003", ["Ika-Ika"] = "UI_OptionsMasks_004",
}
-- (The icon-table probe was removed: reading DataTable rows from Lua is not possible here, and calling
--  DataTableFunctionLibrary:GetDataTableRowNames CRASHED the game. Do not call it again.)
Diag.char_icons = { Tawna = "Tawna", Dingodile = "Dingo", Cortex = "Cortex" } -- ids in the game's rich-text icon table

-- The live level-info panel, cached (a full FindAllOf scan every call was slow).
Diag.panel_cache = nil
function Diag.live_panel()
  local p = Diag.panel_cache
  if p then
    local ok = false
    pcall(function() ok = p:IsValid() end)
    if ok then return p end
    Diag.panel_cache = nil
  end
  for _, w in ipairs(FindAllOf("UI_SP_Map_Level_Info_C") or {}) do
    pcall(function()
      if w:IsValid() then
        local fn = w:GetFullName()
        if not fn:find("WidgetArchetype", 1, true) and fn:find("Crash_C_", 1, true) then Diag.panel_cache = w end
      end
    end)
  end
  return Diag.panel_cache
end

-- Leaving a node: hide our top line and forget our text at once (called straight from the "player left" hook).
function Diag.clear_top(AP)
  Diag.top_text = nil; Diag.top_last = nil; Diag.lock_title = nil; Diag.title_last = nil
  local live = Diag.live_panel()
  if not live then return end
  pcall(function()
    local wn = live.WorldName
    if wn and wn:IsValid() then
      wn:SetTextAndRebuild(FText(""))
      wn:SetVisibility(1)
    end
  end)
end

function Diag.apply_top_text(AP)
  local text = Diag.top_text
  if not text then return end
  local live = Diag.live_panel()
  if not live then return end
  if Diag.lock_title then
    pcall(function()
      local ln = live.levelName
      if ln and ln:IsValid() and ln:GetText():ToString() ~= Diag.lock_title then
        ln:SetTextAndRebuild(FText(Diag.lock_title))
        if Diag.timing_on then AP.log("[time] we wrote title '" .. Diag.lock_title .. "' " .. Diag.since_arrive()) end
        Diag.title_last = Diag.lock_title
        Diag.title_widget = ln:GetFullName()
        if Diag.title_logged ~= Diag.lock_title then Diag.title_logged = Diag.lock_title; AP.log("[title] " .. Diag.lock_title) end
      end
    end)
  end
  pcall(function()
    local sw = live.UI_SP_TextScramble_Widget
    if sw and sw:IsValid() then sw:SetVisibility(1) end
  end)
  pcall(function()
    local wn = live.WorldName
    if wn and wn:IsValid() then
      wn:SetVisibility(4)
      -- compare with what the widget REALLY shows (the game may have rewritten it); write only if different
      if wn:GetText():ToString() ~= text then
        wn:SetTextAndRebuild(FText(text))
        if Diag.timing_on then AP.log("[time] we wrote top line '" .. text:sub(1, 40) .. "' " .. Diag.since_arrive()) end
        Diag.top_last = text
        Diag.top_widget = wn:GetFullName()
        if Diag.top_logged ~= text then Diag.top_logged = text; AP.log("[top] " .. text) end
      end
    end
  end)
end

-- all_state (optional): paint every gem outline in that state's colour and stop (used for locked nodes: "off").
function Diag.apply_level_overlay(AP, key, force, all_state)
  -- Cheap path: only touch the 12 gem widgets of the live info panel, and only when something changed.
  local sig = tostring(key)
  for i = 1, 20 do sig = sig .. (Diag.check_state(key, Diag.check_kinds[i]) or "?"):sub(1, 1) end
  local c = Diag.ov_cache
  local valid = false
  if c and c.panel then pcall(function() valid = c.panel:IsValid() end) end
  -- The panel the game is SHOWING is the one its DataUpdate last handed us (Diag.panel_cache). Levels of other
  -- characters (e.g. Dingodile's Thar He Blows!) use a different panel than Crash's; drawing on the "Crash" one left
  -- the shown outlines untouched (bug found 2026-11-27). So: a different shown panel = rebuild the cache.
  local shown = Diag.panel_cache
  local shown_ok = false
  if shown then pcall(function() shown_ok = shown:IsValid() end) end
  if valid and shown_ok then
    local same = false
    pcall(function() same = shown:GetFullName() == c.panel_name end)
    if not same then valid = false end
  end
  if not force and valid and c.sig == sig then return end
  if not valid then -- (force only redraws; it reuses the cached widgets instead of scanning every widget again)
    c = { gems = {} }
    if shown_ok then c.panel = shown end
    if not c.panel then
      for _, w in ipairs(FindAllOf("UI_SP_Map_Level_Info_C") or {}) do
        pcall(function()
          if w:IsValid() then
            local fn = w:GetFullName()
            if not fn:find("WidgetArchetype", 1, true) and fn:find("Crash_C_", 1, true) then c.panel = w end
          end
        end)
      end
    end
    if not c.panel then c.panel = Diag.live_panel() end
    if not c.panel then Diag.ov_cache = nil; return end
    pcall(function() c.panel_name = c.panel:GetFullName() end)
    if c.panel_name and c.panel_name ~= Diag.ov_logged_panel then
      Diag.ov_logged_panel = c.panel_name
      AP.log("[overlay] gem outlines drawn on panel ..." .. c.panel_name:sub(-70))
    end
    local p = c.panel
    for n = 1, 6 do
      pcall(function() c.gems[n] = p["Normal_Gem_00" .. n] end)
      pcall(function() c.gems[6 + n] = p["Nverted_Gem_00" .. n] end)
    end
    Diag.ov_cache = c
    if c.gems[1] then Diag.outline_probe(AP, c.gems[1]) end
  end
  local setv = 0
  for i = 1, 12 do
    local w = c.gems[i]
    pcall(function()
      if w and w:IsValid() then
        local state = all_state or Diag.check_state(key, Diag.check_kinds[i + 2])
        w:SetVisibility(4)
        -- locked node: empty every gem (the game sometimes keeps the fills of the level shown before, because a
        -- locked node hands it an invalid level row). SetValue is the gem widget's own fill switch.
        if all_state then pcall(function() w:SetValue(false) end) end
        -- The gem fill is left to the game (real save, later synced from received multiworld gems).
        -- Only the OUTLINE shows the location check.
        -- Outline colour: red = check still to do, green = done, purple = not in logic / not a check in this seed.
        local col = Diag.outline_colors[state] or Diag.outline_colors.todo
        local img = w.OutlineColor
        pcall(function() img:SetRenderScale({ X = Diag.outline_scale, Y = Diag.outline_scale }) end)
        img:SetVisibility(0) -- the game hides the outline on collected gems; the check outline must always show
        local mid = c.mids and c.mids[i]
        if not (mid and mid:IsValid()) then
          mid = img:GetDynamicMaterial()
          c.mids = c.mids or {}
          c.mids[i] = mid
        end
        mid:SetScalarParameterValue(FName("UseGlobal"), 1)
        mid:SetScalarParameterValue(FName("GlobalColorOn"), 1)
        mid:SetScalarParameterValue(FName("TeamColorOn"), 0)
        mid:SetVectorParameterValue(FName("GlobalColor"), { R = col[1], G = col[2], B = col[3], A = 1 })
        setv = setv + 1
      end
    end)
  end
  if all_state then c.sig = nil; return end -- outlines only; the next real level is drawn in full again
  local left = {}
  if Diag.check_state(key, Diag.check_kinds[1]) == "todo" then
    left[#left + 1] = (Diag.use_text_icons and Diag.clear_icon) and ('<img id="' .. Diag.clear_icon .. '"/>') or "Level Clear"
  end
  if not tostring(key):find("BOSS", 1, true) and Diag.check_state(key, Diag.check_kinds[2]) == "todo" then
    left[#left + 1] = (Diag.use_text_icons and Diag.nv_clear_icon) and ('<img id="' .. Diag.nv_clear_icon .. '"/>') or "N. Verted Clear"
  end
  if Diag.level_has_tape(key) and Diag.check_state(key, Diag.check_kinds[15]) == "todo" then left[#left + 1] = Diag.use_text_icons and '<img id="VHS"/>' or "Flashback Tape" end
  if Diag.level_has_relic(key) and Diag.check_state(key, Diag.check_kinds[16]) == "todo" then left[#left + 1] = Diag.use_text_icons and '<img id="Nsane"/>' or "N. Sane Relic" end
  if Diag.level_has_relic(key) then
    for t = 1, 4 do
      if Diag.check_state(key, Diag.check_kinds[16 + t]) == "todo" then
        local ic = Diag.relic_tiers[t][1]
        left[#left + 1] = (Diag.use_text_icons and ic) and ('<img id="' .. ic .. '"/>') or (Diag.relic_tiers[t][2] .. " Relic")
      end
    end
  end
  local parts = {}
  if #left > 0 then parts[#parts + 1] = "Checks: " .. table.concat(left, ", ") end
  local items = Diag.show_items and Diag.items_summary(key) or nil
  if items then parts[#parts + 1] = "Items: " .. items end
  local text = #parts > 0 and table.concat(parts, "   ") or nil
  Diag.overlay_done_key = key
  Diag.lock_pending = false
  Diag.top_text = text
  Diag.lock_title = nil -- unlocked level: the game draws the real name
  Diag.top_last = nil -- force a rewrite
  pcall(Diag.apply_top_text, AP)
  c.text = text
  c.sig = sig
  AP.log("[overlay] " .. tostring(key) .. ": gem widgets=" .. setv .. " left=" .. tostring(text))
end

-- ITEMS BEHIND A LEVEL'S CHECKS (option "show_level_items"). The client scouts every location still to do and
-- passes the answers in the inbox (SCOUT lines -> AP.server.scouts). For the level shown, every check that is still
-- "todo" is looked up and summed into short entries: a game icon where one exists ("2 <gem>", "<Tawna>"), else a
-- short word ("Pass", "2 Masks"); items for other games are "3 for others".
Diag.show_items = true -- from slot data (show_level_items); default on
-- Display groups, in this order. icon = rich-text image id (nil = word). One entry per group, counted.
local ITEM_GROUPS = {
  { id = "pass", word = { "Pass", "Passes" } },
  { id = "finalpass", word = { "Boss Pass", "Boss Passes" } },
  { id = "mask", word = { "Mask", "Masks" } },
  { id = "char_Tawna", icon = "Tawna" }, { id = "char_Dingodile", icon = "Dingo" }, { id = "char_Cortex", icon = "Cortex" },
  { id = "gem", icon = "Gem" },
  { id = "relic1", icon = "RelicT1" }, { id = "relic2", icon = "RelicT2" }, { id = "relic3", icon = "RelicT3" },
  { id = "relic4", icon = "TFB" },
  { id = "nsane", icon = "Nsane" }, { id = "tape", icon = "VHS" },
  { id = "filler", icon = "WUMPA" }, -- every filler item (Extra Life, Wumpa Bundle, ...) shown as one Wumpa type
  { id = "trap", icon = "Death" },
  { id = "other", word = { "Item", "Items" } },
}
local function item_group(it)
  if not it then return "other" end
  local k = it.kind
  if k == "character" then return "char_" .. tostring(it.name) end
  if k == "relic" then return "relic" .. tostring((it.loc_kind or 40) - 39) end
  if k == "pass" or k == "finalpass" or k == "mask" or k == "gem" or k == "nsane" or k == "tape" or k == "trap"
     or k == "filler" then
    return k
  end
  return "other"
end
function Diag.items_summary(key)
  local AP = Diag.AP
  local scouts = AP and AP.server and AP.server.scouts
  if not scouts or not next(scouts) then return nil end
  local name = Diag.key_to_name[key]
  local idx = name and Diag.level_index_by_norm[norm_name(name)]
  if not idx then return nil end
  local counts, others = {}, 0
  for _, ck in ipairs(Diag.check_kinds) do
    local sc = scouts[D.location_base + idx * 100 + ck[2]]
    if sc and Diag.check_state(key, ck) == "todo" then
      if sc.own then
        local g = item_group(D.items[sc.item])
        counts[g] = (counts[g] or 0) + 1
      else
        others = others + 1
      end
    end
  end
  local out = {}
  for _, g in ipairs(ITEM_GROUPS) do
    local c = counts[g.id]
    if c then
      if g.icon and Diag.use_text_icons then
        out[#out + 1] = (c > 1 and (c .. " ") or "") .. '<img id="' .. g.icon .. '"/>'
      else
        local w = g.word or { g.id, g.id }
        out[#out + 1] = c > 1 and (c .. " " .. w[2]) or w[1]
      end
    end
  end
  if others > 0 then out[#out + 1] = others .. " for others" end
  return #out > 0 and table.concat(out, ", ") or nil
end

-- PANEL HOOKS (speed + polish). The level-info panel is a Blueprint with its own functions:
--   DataUpdate  = the game has (re)filled the panel for the node you stand on  -> write our text right after it
--   PlayOutro   = the panel is going away -> hide our top line at once (it used to stay up with no title under it)
-- LevelRowName on the panel is the level key it shows ("1-2", or our blank "Locked" row), so this also covers the
-- first node when the map loads (no "arrived" event happens then).
function Diag.on_panel_update(AP, self)
  if Diag.outro_active() then pcall(Diag.keep_outro_title, AP); return end -- fading out: nothing else to do
  local key
  pcall(function() key = self.LevelRowName:ToString() end)
  if not key then return end
  if key == "Locked" or Diag.lock_pending then
    if Diag.lock_pending then
      pcall(Diag.write_lock_text, AP)
      -- The game writes its own level name a frame or two AFTER this event (seen after entry cutscenes, where
      -- the panel is refilled seconds after arriving): check again quickly. Writes only if the text is wrong.
      local gen = Diag.node_gen
      for _, ms in ipairs({ 8, 16, 33, 50, 75, 100, 250, 500 }) do
        ExecuteWithDelay(ms, function() ExecuteInGameThread(function()
          if Diag.lock_pending and Diag.node_gen == gen then pcall(Diag.write_lock_text, AP) end
        end) end)
      end
    end
    return
  end
  if not key:match("^%d+%-") then return end
  -- Is the node we stand on locked? (Catches arrivals the arrival hook missed, e.g. entry cutscenes.)
  local node = Diag.current_node()
  if node then
    local orig, shown = Diag.node_keys(node)
    if orig and orig:match("^%d+%-") and Diag.is_node_locked(orig, shown) then
      if Diag.timing_on then AP.log("[time] panel: node " .. orig .. " locked, lock text " .. Diag.since_arrive()) end
      -- arrival missed (not blanked yet, not a shuffled node): blank it now so Enter cannot load it
      if not Diag.blanked_now and not entry_for(node) and key ~= "Locked" then
        pcall(Diag.blank_node, node, orig)
        AP.log("[enter] node " .. orig .. " was not blanked on arrival: blanked from the panel hook")
      end
      Diag.show_lock(AP, orig, shown)
      return
    end
  end
  -- Already drawn for this level: the game has just refilled the panel from the SAVE (e.g. ~2 s after coming back
  -- from a level), which overwrote our gem outlines. Draw them again on top.
  -- (A locked node already returned above. Only without a known node fall back to the level key: with the shuffle
  --  the level key is NOT the node, e.g. level "5-3" shown on node 2-1 must not be judged by Mosquito Marsh's pass.)
  if not node and Diag.is_node_locked(key, key) then return end
  if Diag.overlay_done_key == key then pcall(Diag.apply_level_overlay, AP, key, true); return end
  Diag.overlay_key = key
  AP.log("[panel] DataUpdate for " .. key .. (Diag.arrive_clock and (" +" .. math.floor((os.clock() - Diag.arrive_clock) * 1000) .. "ms after arrival") or " (no arrival event: map load)"))
  pcall(Diag.apply_level_overlay, AP, key, true)
end


-- TIMING HELPERS -------------------------------------------------------------------------------
function Diag.now_ms() return os.clock() * 1000 end
function Diag.tmark(AP, label)
  if Diag.timing_on and Diag.t_arrive then AP.log(string.format("[time]   step '%s' at %.1f ms", label, Diag.now_ms() - Diag.t_arrive)) end
end
function Diag.since_arrive()
  if not Diag.t_arrive then return "(no arrival yet)" end
  return string.format("+%.0f ms after arrival", Diag.now_ms() - Diag.t_arrive)
end
-- Read the big level name a few times after arrival, to see exactly WHEN its text changes.
function Diag.watch_title(AP)
  local gen = Diag.node_gen
  local last = nil
  for _, ms in ipairs({ 0, 50, 100, 150, 200, 300, 400, 500, 600, 800, 1000, 1300, 1600, 2000 }) do
    ExecuteWithDelay(ms, function() ExecuteInGameThread(function()
      if Diag.node_gen ~= gen then return end
      pcall(function()
        local live = Diag.live_panel()
        local ln = live and live.levelName
        if not (ln and ln:IsValid()) then return end
        local txt = ln:GetText():ToString()
        local vis = ln:GetVisibility()
        local top, topvis, op, lnop = "?", "?", "?", "?"
        pcall(function() top = live.WorldName:GetText():ToString():sub(1, 30); topvis = tostring(live.WorldName:GetVisibility()) end)
        pcall(function() op = string.format("%.2f", live:GetRenderOpacity()) end)       -- whole panel fade
        pcall(function() lnop = string.format("%.2f", ln:GetRenderOpacity()) end)       -- title fade
        local key = tostring(txt) .. "|" .. tostring(vis) .. "|" .. top .. "|" .. topvis .. "|" .. op .. "|" .. lnop
        if key ~= last then
          last = key
          AP.log(string.format("[time] title '%s' (vis %s, opacity %s) | top '%s' (vis %s) | panel opacity %s %s",
            tostring(txt), tostring(vis), lnop, top, topvis, op, Diag.since_arrive()))
        end
      end)
    end) end)
  end
end
-- Log when each step of the game's own panel code happens (only functions without text parameters).
function Diag.hook_panel_timing(AP)
  if Diag.panel_timing_hooked then return end
  local base = "/UserInterfaceSPProduction/Menus/Widgets/OverlandMap/UI_SP_Map_Level_Info.UI_SP_Map_Level_Info_C:"
  local res = {}
  for _, fnname in ipairs({ "RetrieveLevelRowNameFromOverlandMap", "RetrieveLevelInfo", "DataUpdate", "SetRichTextNames",
      "setNormalLayoutInfo", "FillGemInfo", "StartScramble", "PlayIntro", "PlayIntroSubtitle", "PlayOutro", "PlayOutroSubtitle" }) do
    local ok = pcall(RegisterHook, base .. fnname, function(self)
      if Diag.timing_on then AP.log("[time] game: " .. fnname .. " starts " .. Diag.since_arrive()) end
    end, function(self) end)
    res[#res + 1] = fnname .. "=" .. tostring(ok)
    if ok then Diag.panel_timing_hooked = true end
  end
  AP.log("[time] panel timing hooks: " .. table.concat(res, " "))
end

-- While a panel is fading out, put back the title that was on screen when the player left.
-- An outro lasts at most 800 ms (safety: an arrival the hook misses, e.g. a cutscene, must not keep an old title).
function Diag.outro_active()
  if not Diag.outro_title then return false end
  if Diag.now_ms() - (Diag.outro_t or 0) > 800 then Diag.outro_title = nil; return false end
  return true
end
function Diag.keep_outro_title(AP)
  if not Diag.outro_active() then return end
  local t = Diag.outro_title
  if not t or t == "" then return end
  local live = Diag.live_panel()
  local ln = live and live.levelName
  if ln and ln:IsValid() and ln:GetText():ToString() ~= t then
    ln:SetTextAndRebuild(FText(t))
    if Diag.timing_on then AP.log("[time] kept outro title '" .. t .. "'") end
  end
end

function Diag.hook_panel(AP)
  if Diag.panel_hooked then return end
  -- (panel timing hooks OFF: registering a second hook on DataUpdate / PlayIntro / SetRichTextNames stopped OUR
  --  hooks on those functions from running, which is why the 5-1 title was not fixed after its cutscene)
  if Diag.panel_timing then pcall(Diag.hook_panel_timing, AP) end
  local base = "/UserInterfaceSPProduction/Menus/Widgets/OverlandMap/UI_SP_Map_Level_Info.UI_SP_Map_Level_Info_C:"
  -- PRE hook (runs as DataUpdate starts, i.e. right after the game set the names and gems). The POST hooks we used
  -- before never ran (the log never showed them), so the panel was only fixed by our timers. The game writes the
  -- title a frame later, so on_panel_update also re-checks a few times.
  local ok1 = pcall(RegisterHook, base .. "DataUpdate", function(self)
    local t = Diag.now_ms()
    local panel
    pcall(function() panel = self:get() end)
    if panel then Diag.panel_cache = panel; pcall(Diag.on_panel_update, AP, panel) end
    if Diag.timing_on then AP.log(string.format("[time] our DataUpdate work took %.1f ms", Diag.now_ms() - t)) end
  end)
  local ok2 = pcall(RegisterHook, base .. "PlayOutro", function(self)
    pcall(function()
      local live = Diag.live_panel()
      local wn = live and live.WorldName
      if wn and wn:IsValid() then wn:SetVisibility(1) end
      -- LEAVING a node: the game refreshes the panel with the node's REAL level while it fades out, which flashed
      -- the wrong name. Remember the title that is on screen now and keep it until the fade-out is over.
      local ln = live and live.levelName
      if ln and ln:IsValid() then
        Diag.outro_title = ln:GetText():ToString()
        Diag.outro_t = Diag.now_ms()
        Diag.outro_gen = (Diag.outro_gen or 0) + 1
        local g = Diag.outro_gen
        for _, ms in ipairs({ 0, 8, 16, 33, 50, 75, 100, 150, 250, 400, 600 }) do
          ExecuteWithDelay(ms, function() ExecuteInGameThread(function()
            if Diag.outro_gen == g then pcall(Diag.keep_outro_title, AP) end
          end) end)
        end
      end
    end)
  end)
  -- Right after the game writes its own world/level names, or starts its intro, put our top line back on top.
  local function reassert(self)
    if Diag.outro_active() then pcall(Diag.keep_outro_title, AP); return end
    Diag.top_last = nil; Diag.title_last = nil
    pcall(Diag.apply_top_text, AP)
  end
  -- (ScrambleToNewTextIfDifferent is NOT hooked: it takes FText params, which spams errors and is slow)
  local res = {}
  for _, fnname in ipairs({ "SetRichTextNames", "PlayIntro", "PlayIntroSubtitle" }) do
    res[#res + 1] = fnname .. "=" .. tostring(pcall(RegisterHook, base .. fnname, reassert))
  end
  if ok1 and ok2 then
    Diag.panel_hooked = true
    -- The panel of the first node may already be on screen (no "arrived" event when the map loads): fill it now.
    local live = Diag.live_panel()
    if live then pcall(Diag.on_panel_update, AP, live) end
  end
  AP.log("[hooks] panel hooks DataUpdate=" .. tostring(ok1) .. " PlayOutro=" .. tostring(ok2) .. " " .. table.concat(res, " "))
end

function Diag.hook_camera(AP)
  if cam_hooked then return end
  local base = "/L111/Blueprints/BP_L111_CameraInfluencer.BP_L111_CameraInfluencer_C:"
  local any = false
  for _, fn in ipairs({ "ArrivedAtLocation", "PlayerLeftLocation" }) do
    local body = function(self, loc)
      if Diag.cam_bypass then return end
      if fn == "PlayerLeftLocation" then Diag.overlay_key = nil; Diag.overlay_done_key = nil; Diag.lock_pending = false; Diag.cur_lock_top = nil; Diag.cur_lock_name = nil; Diag.node_gen = (Diag.node_gen or 0) + 1; pcall(Diag.clear_top, AP) end
      if fn == "PlayerLeftLocation" and Diag.held then
        local h = Diag.held
        Diag.held = nil
        pcall(function() if h.node:IsValid() then h.node.TargetLevel.RowName = FName(h.orig) end end)
        AP.log("[shuffle] left " .. h.orig .. ": node back to its real level")
      end
      -- Nodes NOT in the shuffle list (bosses, B levels, and every node while the shuffle is off):
      -- lock them with the same blank-name trick. (Before, only bosses/B levels were handled here, so with the
      -- shuffle off nothing was ever locked.)
      if fn == "ArrivedAtLocation" then
        pcall(function()
          local node = loc:get()
          if not (node and node:IsValid()) then return end
          if entry_for(node) then return end
          local lvl = tostring(node_name(node))
          if not lvl:match("^%d+%-") then return end -- flashback tape nodes and others: never locked
          local listed = Diag.lock_special == true or (type(Diag.lock_special) == "table" and Diag.lock_special[lvl])
          if listed or Diag.is_node_locked(lvl, lvl) then
            -- The row stays blank for as long as the player stands here, and is put back when they leave
            -- (Diag.restore_blanked). Before, it was put back after 600 ms, but on the FIRST arrival in a
            -- dimension (entry cutscene) the game only reads the row after the cutscene, so it read the
            -- real level and Enter loaded it.
            Diag.blank_node(node, lvl)
            AP.log("[lockspecial] arrived at " .. lvl .. ": row blanked until the player leaves")
            Diag.show_lock(AP, lvl, lvl) -- the panel hook (DataUpdate) also writes it as soon as the panel is filled
          end
        end)
      end
      if fn == "ArrivedAtLocation" then Diag.tmark(AP, "start") end
      -- Unlocked node: after the game has filled the panel, show the Archipelago check state on it.
      if fn == "ArrivedAtLocation" then
        pcall(function()
          local node = loc:get()
          if not (node and node:IsValid()) then return end
          local nodekey = tostring(node_name(node))
          if not nodekey:match("^%d+%-") then return end -- skip the flashback tape nodes
          local e0 = entry_for(node)
          local shown = e0 and e0.new or nodekey
          if Diag.is_node_locked(nodekey, shown) then return end
          Diag.overlay_key = shown
          Diag.overlay_done_key = nil
          Diag.arrive_clock = os.clock()
          -- Prepare our top line NOW (before the game fills the panel), so it is ready the moment the panel appears.
          pcall(Diag.apply_level_overlay, AP, shown, true)
          -- The panel hook (DataUpdate) applies it as soon as the game has filled the panel; these re-applies
          -- catch anything the game's own intro animation rewrites afterwards.
          local g2 = Diag.node_gen
          for _, ms in ipairs({ 250, 700 }) do
            ExecuteWithDelay(ms, function() ExecuteInGameThread(function()
              if Diag.overlay_key == shown and Diag.node_gen == g2 then pcall(Diag.apply_level_overlay, AP, shown, true) end
            end) end)
          end
        end)
      end
      if fn == "ArrivedAtLocation" then Diag.tmark(AP, "after overlay") end
      if not (Diag.cam_fix and Diag.auto_shuffle) then return end
      if Diag.cam_invert and fn ~= "ArrivedAtLocation" then return end
      pcall(function()
        local node = loc:get()
        local e = node and node:IsValid() and entry_for(node)
        if not e then AP.log("[cam] " .. fn .. ": node not in shuffle list"); return end
        local show, rest = e.orig, e.new
        if Diag.cam_invert then show, rest = e.new, e.orig end -- inverted: shuffled only inside the window
        local locked_here = false
        if Diag.lock_invalid_test and Diag.is_node_locked(e.orig, e.new) then
          Diag.last_locked_real = e.new
          show = "Locked" -- not a real level row: panel and loader get nothing valid to read
          locked_here = true
          Diag.blank_node(e.node, e.orig) -- stays blank until the player leaves (put back to the real level then)
          Diag.show_lock(AP, e.orig, e.new)
          AP.log("[lock] node " .. e.orig .. " would show " .. e.new .. " -> showing invalid row 'Locked' instead")
        end
        e.node.TargetLevel.RowName = FName(show)

        Diag.tmark(AP, "after lock text/row swap")
        -- The game refuses to load a level whose save entry is still locked (its dimension
        -- was never reached). Unlock the level we are about to show, in memory, via the game's
        -- own setter (spelled "SetLevelUnocked" in the game).
        if Diag.cam_invert and Diag.unlock_shown then
          local oku, erru = pcall(function()
            -- Costly (~28 ms): only once per level per session; the save manager is cached.
            Diag.unlocked_rows = Diag.unlocked_rows or {}
            if show ~= "Locked" and not Diag.unlocked_rows[show] then
              local sm = Diag.save_mgr
              local okv = false
              pcall(function() okv = sm ~= nil and sm:IsValid() end)
              if not okv then sm = FindFirstOf("LavaSaveManager"); Diag.save_mgr = sm end
              sm:SetLevelUnocked(show, true)
              Diag.unlocked_rows[show] = true
            end
          end)
          Diag.tmark(AP, "after SetLevelUnocked")
          -- Reveal the dimension of the shown level: ask that level's REAL node to run its
          -- PreArrive (which un-culls the map section listed in its WorldsToUncull).
          if Diag.uncull_target then
            -- The node that needs its island revealed is the one we ARRIVE at (the last node of a
            -- dimension sits on the next dimension's island), not the shuffled level's real node.
            local tn = e.node
            if tn then
              local function flags() return "unlocked=" .. tostring(tn.bUnlocked) .. " active=" .. tostring(tn.bActive) .. " completed=" .. tostring(tn.bCompleted) end
              AP.log("[cam] real node " .. show .. " before: " .. flags())
              AP.log("[cam] AdjacentWorld: arrive-node(" .. e.orig .. ")=" ..
                try(function() return e.node.AdjacentWorld.RowName:ToString() end) ..
                "  real-node(" .. show .. ")=" ..
                try(function() return tn.AdjacentWorld.RowName:ToString() end) ..
                "  PlayerFirstArrivesCutscene(real)=" ..
                try(function() return tn.PlayerFirstArrivesCutscene:ToString() end))
              if Diag.unlock_node then
                local oku2, erru2 = pcall(function() tn:Unlock() end)
                AP.log("[cam] Unlock() on real node " .. show .. " ok=" .. tostring(oku2) .. " " .. tostring(erru2) .. " now: " .. flags())
              end
              local okp, errp = pcall(function() tn:PreArrive(false) end)
              if Diag.cull_activate then
                local comp = tn.CullComponent
                local variants = {
                  { "()",      function() comp:ActivateCullVolumes() end },
                  { "(true)",  function() comp:ActivateCullVolumes(true) end },
                  { "(false)", function() comp:ActivateCullVolumes(false) end },
                }
                for _, v in ipairs(variants) do
                  local okc, errc = pcall(v[2])
                  AP.log("[cam] ActivateCullVolumes" .. v[1] .. " on real node " .. show .. " ok=" .. tostring(okc) ..
                    " err=" .. (type(errc) == "string" and errc or type(errc)))
                  if okc then break end
                end
                
              end
              if Diag.arrive_node then
                Diag.cam_bypass = true
                local oka, erra = pcall(function() tn:Arrive() end)
                Diag.cam_bypass = false
                AP.log("[cam] Arrive() on real node " .. show .. " ok=" .. tostring(oka) .. " " .. tostring(erra) .. " now: " .. flags())
                if Diag.depart_after_ms then
                  ExecuteWithDelay(Diag.depart_after_ms, function() ExecuteInGameThread(function()
                    local alive = false
                    pcall(function() alive = tn:IsValid() end)
                    if not alive then return end
                    Diag.cam_bypass = true
                    local okd, errd = pcall(function() tn:Depart() end)
                    Diag.cam_bypass = false
                    AP.log("[cam] Depart() on real node " .. show .. " ok=" .. tostring(okd) .. " " .. tostring(errd) .. " now: " .. flags())
                  end) end)
                end
              end
              AP.log("[cam] PreArrive on real node " .. show .. " ok=" .. tostring(okp) .. " " .. tostring(errp))
            else
              AP.log("[cam] no real node found for " .. show)
            end
          end
          AP.log("[cam] unlock save entry " .. show .. " ok=" .. tostring(oku) .. " " .. tostring(erru))
        end
        AP.log("[cam] " .. fn .. " node " .. e.orig .. ": showing " .. show .. " now, " .. rest .. " in " .. Diag.cam_delay_ms .. "ms")
        ExecuteWithDelay(Diag.cam_delay_ms, function() ExecuteInGameThread(function()
          local alive = false
          pcall(function() alive = e.node:IsValid() end)
          -- A LOCKED node keeps its blank row (an entry cutscene reads the row late; it must still find nothing).
          if alive and Diag.auto_shuffle and not locked_here then pcall(function() e.node.TargetLevel.RowName = FName(rest) end) end
        end) end)
        -- Lock experiment: after the game has finished arriving, set the node's own bUnlocked
        -- according to whether the SHUFFLED level (show) is in our test lock list.
        if Diag.cam_invert and Diag.lock_levels then
          local locked = Diag.is_node_locked(e.orig, e.new)
          local my_gen = Diag.node_gen
          ExecuteWithDelay(1000, function() ExecuteInGameThread(function()
            if Diag.node_gen ~= my_gen then return end -- player already left this node: do nothing
            local alive = false
            pcall(function() alive = e.node:IsValid() end)
            if not alive then return end
            local okl = pcall(function() e.node.bUnlocked = not locked end)
            local active_before = try(function() return e.node.bActive end)
            if Diag.lock_active_test then
              pcall(function() e.node.bActive = not locked end)
              AP.log("[lock] node " .. e.orig .. " bActive " .. tostring(active_before) .. " -> " ..
                tostring(try(function() return e.node.bActive end)))
            end
            AP.log("[lock] node " .. e.orig .. " shows " .. show .. ": bUnlocked set to " .. tostring(not locked) ..
              " ok=" .. tostring(okl) .. " now=" .. tostring(try(function() return e.node.bUnlocked end)))
            if locked and Diag.lock_text_test then
              -- Slim path: no panel/widget scans. The panel hooks do the drawing; we only supply the text.
              Diag.cur_lock_msg = Diag.lock_message(e.orig, e.new)
              Diag.overlay_key = nil -- a locked node: no "Left:" redraw may overwrite this
              Diag.top_text = Diag.cur_lock_top or "LOCKED"
              Diag.lock_title = Diag.cur_lock_name or "Locked"
              Diag.top_last = nil; Diag.title_last = nil
              pcall(Diag.apply_top_text, AP)
            end
            if locked and Diag.lock_controls_test then
              local gf = FindFirstOf("LavaOverlandMapGameFlow")
              local okc = pcall(function() gf:SetPlayerControlsEnabled(false) end)
              AP.log("[lock] controls DISABLED ok=" .. tostring(okc) .. " (back on in 6 s)")
              ExecuteWithDelay(6000, function() ExecuteInGameThread(function()
                local gf2 = FindFirstOf("LavaOverlandMapGameFlow")
                local alive = false
                pcall(function() alive = gf2 ~= nil and gf2:IsValid() end)
                if alive then
                  local oke = pcall(function() gf2:SetPlayerControlsEnabled(true) end)
                  AP.log("[lock] controls ENABLED again ok=" .. tostring(oke))
                end
              end) end)
            end
          end) end)
        end
      end)
    end
    local ok = pcall(RegisterHook, base .. fn, function(self, loc)
      local t = Diag.now_ms()
      if fn == "ArrivedAtLocation" then
        Diag.t_arrive = t; Diag.t_seen = {}; Diag.outro_title = nil
        pcall(Diag.restore_blanked, AP) -- safety: a node blanked earlier is never left blank behind us
      end
      if fn == "PlayerLeftLocation" then Diag.t_left = t; pcall(Diag.restore_blanked, AP) end
      body(self, loc)
      -- (Re-loading every island after each arrival made islands flash: removed. Islands load once per map load.)
      if fn == "ArrivedAtLocation" and Diag.reload_after_arrival and not Diag.cam_bypass then
        ExecuteWithDelay(400, function() ExecuteInGameThread(function() pcall(Diag.reload_islands_spread, AP) end) end)
      end
      if Diag.timing_on then
        AP.log(string.format("[time] %s: our code took %.1f ms", fn, Diag.now_ms() - t))
        if fn == "ArrivedAtLocation" then Diag.watch_title(AP) end
      end
    end)
    AP.log("[cam] hook " .. fn .. ": " .. tostring(ok))
    any = any or ok
  end
  cam_hooked = any
end

function Diag.hook_auto_shuffle(AP)
  Diag.hook_camera(AP)
  for _, path in ipairs(AUTO_PATHS) do
    if not auto_hooked[path] then
      local ok = pcall(RegisterHook, path, function(self)
        AP.log("[shuffle] trigger: " .. path:match("[^/]+$"))
        if Diag.auto_shuffle then pcall(Diag.shuffle_apply, AP, true) end
      end)
      if ok then auto_hooked[path] = true; AP.log("[shuffle] auto hook ok: " .. path:match("[^/]+$")) end
    end
  end
end

-- F3: toggle auto-shuffle on/off (applies/undoes immediately when on the world map).
-- "Lazy" shuffle: node targets are left alone (camera/world logic stays happy). Instead the map's
-- level-info panel has its own LevelRowName variable; just before it builds the panel
-- (RetrieveLevelInfo) we swap that to the shuffled level.
local LAZY_KEYS = { "1-1","1-2","2-1","2-2","2-3","3-1","3-2","3-3","4-1","4-2","4-3","5-1","5-2","5-3",
  "6-1","6-2","6-3","7-1","7-2","7-3","8-1","8-2","8-3","9-1","9-2","10-1","10-2","10-3" }
local lazy_map = {}
for i, k in ipairs(LAZY_KEYS) do lazy_map[k] = LAZY_KEYS[(i % #LAZY_KEYS) + 1] end
Diag.lazy = false
local lazy_hooked = false
Diag.lazy_orig = {}   -- node full name -> original level key (static; survives map reloads)
local lazy_written = {} -- node full name -> node object, for nodes currently holding a shuffled target
Diag.last_entered = nil -- { id = node full name, new = shuffled level key } of the node last selected

local function lazy_restore_others(keep_id)
  for id, nd in pairs(lazy_written) do
    if id ~= keep_id then
      local alive = false
      pcall(function() alive = nd:IsValid() end)
      if alive then pcall(function() nd.TargetLevel.RowName = FName(Diag.lazy_orig[id]) end) end
      lazy_written[id] = nil
    end
  end
end

-- Lazy shuffle v3.
--  * On arrival (RetrieveLevelRowNameFromOverlandMap PRE hook): put every other node back to its real
--    level (so the camera never sees a cross-dimension target) and give the node you stand on its
--    shuffled level (the panel and loader read it after this point).
--  * At map start-up (BP_Enter hooks): re-apply the shuffled target of the node you last entered so the
--    game places you on it when you return from the level.
function Diag.map_load(AP)
  Diag.lazy = not Diag.lazy
  AP.log("[lazy] arrival-time shuffle " .. (Diag.lazy and "ON" or "OFF"))
  if lazy_hooked then return end
  local base = "/UserInterfaceSPProduction/Menus/Widgets/OverlandMap/UI_SP_Map_Level_Info.UI_SP_Map_Level_Info_C:"
  local ok = pcall(RegisterHook, base .. "RetrieveLevelRowNameFromOverlandMap", function(self)
    if not Diag.lazy then return end
    pcall(function()
      local mover = FindFirstOf("LavaOverlandMapMover")
      local nodes = FindAllOf("LavaOverlandMapLocation")
      if not (mover and mover:IsValid() and nodes) then AP.log("[lazy] no mover/nodes"); return end
      local p = mover:K2_GetActorLocation()
      local best, bestd
      for _, nd in ipairs(nodes) do
        if nd:IsValid() then
          local q = nd:K2_GetActorLocation()
          local dx, dy, dz = q.X - p.X, q.Y - p.Y, q.Z - p.Z
          local dd = dx * dx + dy * dy + dz * dz
          if not bestd or dd < bestd then best, bestd = nd, dd end
        end
      end
      if not best then AP.log("[lazy] no node found"); return end
      local id = best:GetFullName()
      lazy_restore_others(id)
      local orig = Diag.lazy_orig[id]
      if not orig then orig = node_name(best); Diag.lazy_orig[id] = orig end
      local new = lazy_map[orig]
      if new then
        best.TargetLevel.RowName = FName(new)
        lazy_written[id] = best
        AP.log("[lazy] arrived at " .. id:match("[^.]+$") .. ": " .. orig .. " -> " .. node_name(best))
      else
        AP.log("[lazy] arrived at " .. id:match("[^.]+$") .. ": " .. orig .. " not shuffled")
      end
    end)
  end)
  AP.log("[lazy] hook RetrieveLevelRowNameFromOverlandMap: " .. tostring(ok))
  lazy_hooked = ok

  for _, path in ipairs({
    "/L111/Blueprints/State_OLMap_DefaultState.State_OLMap_DefaultState_C:BP_Enter",
    "/L111/Blueprints/State_OLMap_GrabPlayer.State_OLMap_GrabPlayer_C:BP_Enter",
  }) do
    local ok2 = pcall(RegisterHook, path, function(self)
      if not (Diag.lazy and Diag.last_entered) then return end
      pcall(function()
        local want = Diag.last_entered
        local nodes = FindAllOf("LavaOverlandMapLocation")
        for _, nd in ipairs(nodes or {}) do
          if nd:IsValid() and nd:GetFullName() == want.id then
            nd.TargetLevel.RowName = FName(want.new)
            lazy_written[want.id] = nd
            AP.log("[lazy] start-up: " .. want.id:match("[^.]+$") .. " set to " .. want.new .. " (" .. path:match("[^:]+$") .. ")")
          end
        end
      end)
    end)
    AP.log("[lazy] hook " .. path:match("[^/]+$") .. ": " .. tostring(ok2))
  end
end

-- F2: log the current world / map name (read-only). Press on the world map and inside
-- a level to learn the real map package names the game loads.
-- Read-only property dump (incl. Blueprint-added variables) of the map's key objects.
local function dump_props(AP, obj, label)
  if not obj or not obj:IsValid() then AP.log("[props] " .. label .. ": none"); return end
  AP.log("[props] === " .. label .. " = " .. tostring(obj:GetFullName()))
  local cls, n = obj:GetClass(), 0
  while cls and cls:IsValid() and n < 400 do
    local cname = cls:GetFName():ToString()
    if cname == "Actor" or cname == "Object" or cname == "UserWidget" or cname == "Widget" or cname == "Info" then break end
    cls:ForEachProperty(function(prop)
      n = n + 1
      local pname = prop:GetFName():ToString()
      local v = "<unread>"
      pcall(function()
        local x = obj[pname]
        if type(x) == "userdata" then
          local ok1, s1 = pcall(function() return x:ToString() end)
          if ok1 and s1 then v = s1
          else
            local ok2, s2 = pcall(function() return "RowName=" .. x.RowName:ToString() end)
            if ok2 then v = s2 else
              local ok3, s3 = pcall(function() return x:GetFullName() end)
              v = ok3 and s3 or "<userdata>"
            end
          end
        else v = tostring(x) end
      end)
      AP.log("[props]   " .. cname .. "." .. pname .. " = " .. tostring(v):sub(1, 110))
    end)
    cls = cls:GetSuperStruct()
  end
end

-- Names + types only (no value reads: reading values of some Blueprint properties crashed the game).
local function dump_names(AP, obj, label)
  if not obj or not obj:IsValid() then AP.log("[names] " .. label .. ": none"); return end
  AP.log("[names] === " .. label .. " = " .. tostring(obj:GetFullName()))
  local cls, n = obj:GetClass(), 0
  while cls and cls:IsValid() and n < 300 do
    local cname = cls:GetFName():ToString()
    if cname == "Actor" or cname == "Object" or cname == "Info" then break end
    cls:ForEachProperty(function(prop)
      n = n + 1
      local pname, ptype = "?", "?"
      pcall(function() pname = prop:GetFName():ToString() end)
      pcall(function() ptype = prop:GetClass():GetFName():ToString() end)
      AP.log("[names]   " .. cname .. "." .. pname .. " : " .. ptype)
    end)
    cls = cls:GetSuperStruct()
  end
end

function Diag.dump_map_objects(AP)
  -- Simple values only (no arrays/structs: reading an array property crashed the game).
  local gf = FindFirstOf("LavaOverlandMapGameFlow")
  local cur = gf and gf:IsValid() and gf:GetCurrentLocation() or nil
  if not cur then AP.log("[cam] no current node"); return end
  local inf = nil
  pcall(function() inf = cur.CamInfluencer end)
  if not (inf and inf:IsValid()) then AP.log("[cam] no camera influencer"); return end
  local parts = {}
  for _, name in ipairs({ "Index", "Active", "AtLocation", "PathPosition", "SpeedMultiplier", "IsCrash_Saved", "PathSplineLength" }) do
    local v = "?"
    pcall(function() v = tostring(inf[name]) end)
    parts[#parts + 1] = name .. "=" .. v
  end
  for _, name in ipairs({ "CurrentLoc", "NextLoc", "MapLocation" }) do
    local v = "?"
    pcall(function() local o = inf[name]; v = (o and o:IsValid()) and o:GetFullName():match("[^.]+$") or "nil" end)
    parts[#parts + 1] = name .. "=" .. v
  end
  AP.log("[cam] node " .. cur:GetFullName():match("[^.]+$") .. " target=" .. node_name(cur) .. " | influencer " ..
    inf:GetFullName():match("[^.]+$") .. " | " .. table.concat(parts, " "))
end

function Diag.node_list(AP)
  -- READ-ONLY: list every map node with its level and simple flags (no arrays/structs).
  local n = 0
  for _, cname in ipairs({ "BP_MapLocation_C" }) do
    for _, node in ipairs(FindAllOf(cname) or {}) do
      pcall(function()
        if node:IsValid() then
          local full = node:GetFullName()
          if full:find("Default__", 1, true) or full:find("WidgetArchetype", 1, true) then return end
          n = n + 1
          local flags = {}
          for _, f in ipairs({ "bUnlocked", "bCompleted", "bActive" }) do
            local v = "?"
            pcall(function() v = tostring(node[f]) end)
            flags[#flags + 1] = f .. "=" .. v
          end
          local cls = "?"
          pcall(function() cls = node:GetClass():GetFName():ToString() end)
          AP.log("[nodes] " .. n .. " " .. full:match("[^.]+$") .. " (" .. cls .. ") level=" .. tostring(node_name(node)) .. " " .. table.concat(flags, " "))
        end
      end)
    end
  end
  AP.log("[nodes] total " .. n)
end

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
  local pats = { "CameraInfluencer", "CamLoc",
    "LevelSelect", "LevelConfirm", "ConfirmLevel", "LevelInfo", "LevelDetail", "LevelPreview",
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

-- MAP READY (runs once each time the world map loads, ~1.5 s after it appears):
--   1. open every path and node, so every path is drawn and you can walk anywhere (Archipelago locks
--      are done by our own blank-row trick, not by the game's path locks);
--   2. load every island, so moving between dimensions never shows unloaded scenery;
--   3. then load the island of the node you stand on last, so the camera is right.
function Diag.open_everything(AP, force_draw)
  local np, nv, nn = 0, 0, 0
  -- Nodes first (flag only: calling the node's Unlock() could play unlock cutscenes). Remember which ones we opened.
  local opened = {}
  for _, nd in ipairs(FindAllOf("LavaOverlandMapLocation") or {}) do
    pcall(function()
      if nd:IsValid() and not nd.bUnlocked then
        nd.bUnlocked = true; nn = nn + 1
        opened[nd:GetFullName()] = true
      end
    end)
  end
  -- Paths: the game draws a path when the map loads if its nodes are open, so paths next to nodes we just opened
  -- stayed invisible until the next map load. Fire the game's own "path unlocked" visual event for those.
  for _, p in ipairs(FindAllOf("LavaOverlandMapPath") or {}) do
    pcall(function()
      if not p:IsValid() then return end
      local touches = false
      pcall(function() touches = opened[p.StartMapLocation:GetFullName()] or opened[p.EndMapLocation:GetFullName()] end)
      if not p.bUnlocked then p.bUnlocked = true; np = np + 1; touches = true end
      if (touches or force_draw) and pcall(function() p:OnUnlocked() end) then nv = nv + 1 end
    end)
  end
  AP.log(string.format("[mapready] opened %d paths (%d drawn) and %d nodes", np, nv, nn))
end
-- PROBE (dimensions 3 and 4 do not load): once, list for every node which islands ("worlds") it asks the
-- game to load, and its neighbouring world. Read-only.
Diag.island_probed = true -- probe done (2026-11-25: the TMap could not be read; not needed any more)
function Diag.island_probe(AP, nodes)
  if Diag.island_probed then return end
  Diag.island_probed = true
  local rows = {}
  for i, nd in ipairs(nodes) do
    pcall(function()
      if not nd:IsValid() then return end
      local keys = {}
      local okf, errf = pcall(function()
        nd.WorldsToUncull:ForEach(function(k, v)
          local ks = "?"
          pcall(function() ks = k:get():ToString() end)
          if ks == "?" then pcall(function() ks = tostring(k:ToString()) end) end
          keys[#keys + 1] = ks
        end)
      end)
      local adj = "?"
      pcall(function() adj = nd.AdjacentWorld.RowName:ToString() end)
      rows[#rows + 1] = string.format("#%02d %-8s worlds=[%s]%s adjacent=%s unlocked=%s", i, node_name(nd),
        table.concat(keys, ","), okf and "" or (" (map not readable: " .. tostring(errf) .. ")"), adj, tostring(nd.bUnlocked))
    end)
  end
  table.sort(rows)
  for _, r in ipairs(rows) do AP.log("[islands] " .. r) end
end
function Diag.load_all_islands(AP, standing)
  local t0, n = Diag.now_ms(), 0
  local nodes = FindAllOf("LavaOverlandMapLocation") or {}
  pcall(Diag.island_probe, AP, nodes)
  -- KEEP ISLANDS LOADED: each node's "cull activation" part has a list of islands to SWITCH OFF when you arrive
  -- there (CullVolumesToDeactivate). That is why an island you were not on disappeared when you moved away.
  -- Empty that list on every node, so arriving anywhere never unloads anything. (Only the map's own nodes are
  -- changed, in memory; levels are not affected.)
  if Diag.keep_islands then
    local emptied, total, err = 0, 0, nil
    for _, nd in ipairs(nodes) do
      pcall(function()
        if not nd:IsValid() then return end
        local arr = nd.CullComponent.CullVolumesToDeactivate
        local cnt = 0
        pcall(function() cnt = arr:GetArrayNum() end)
        total = total + cnt
        if cnt > 0 then
          local ok, e = pcall(function() arr:Empty() end)
          if ok then emptied = emptied + 1 else err = e end
        end
      end)
    end
    AP.log(string.format("[islands] emptied the 'switch off' list on %d nodes (%d entries in total)%s",
      emptied, total, err and (" error: " .. tostring(err)) or ""))
  end
  local order = {}
  for _, nd in ipairs(nodes) do
    pcall(function() if nd:IsValid() then nd:PreArrive(false); n = n + 1; order[#order + 1] = node_name(nd) end end)
  end
  AP.log("[islands] load order: " .. table.concat(order, " "))
  -- (ActivateCullVolumes experiment removed: it needs 3 parameters and is not needed with the fix below.)
  if standing then pcall(function() standing:PreArrive(false) end) end
  -- KEEP ISLANDS LOADED, step 2 (emptying the "switch off" lists alone was not enough): the node part also has a
  -- master list of ALL islands it controls (CullVolumes); with its activation type it probably switches off
  -- every listed island that is not its own. Now that every island has been switched on above, empty that
  -- master list too, so later arrivals cannot switch anything off.
  if Diag.keep_islands then
    local emptied, total, types, err = 0, 0, {}, nil
    for _, nd in ipairs(nodes) do
      pcall(function()
        if not nd:IsValid() then return end
        local comp = nd.CullComponent
        pcall(function() local t = tostring(comp.CullActivationType); types[t] = (types[t] or 0) + 1 end)
        local arr = comp.CullVolumes
        local cnt = 0
        pcall(function() cnt = arr:GetArrayNum() end)
        total = total + cnt
        if cnt > 0 then
          local ok, e = pcall(function() arr:Empty() end)
          if ok then emptied = emptied + 1 else err = e end
        end
      end)
    end
    local tl = {}
    for t, c in pairs(types) do tl[#tl + 1] = t .. " x" .. c end
    AP.log(string.format("[islands] emptied the master island list on %d nodes (%d entries); activation types: %s%s",
      emptied, total, table.concat(tl, ", "), err and (" error: " .. tostring(err)) or ""))
  end
  AP.log(string.format("[mapready] loaded the islands of %d nodes in %.0f ms", n, Diag.now_ms() - t0))
end
-- Re-load every island, ONE node per frame (no hitch), then the node you stand on last. Used after every
-- arrival: the game's own arrival code unloads the islands it thinks you do not need, so other
-- dimensions disappeared when moving between them.
function Diag.reload_islands_spread(AP)
  local nodes = Diag.map_nodes
  local ok = false
  if nodes and nodes[1] then pcall(function() ok = nodes[1]:IsValid() end) end
  if not ok then nodes = FindAllOf("LavaOverlandMapLocation") or {}; Diag.map_nodes = nodes end
  Diag.island_gen = (Diag.island_gen or 0) + 1
  local g = Diag.island_gen
  for i, nd in ipairs(nodes) do
    ExecuteWithDelay(i * 7, function() ExecuteInGameThread(function()
      if Diag.island_gen ~= g then return end -- a newer reload started (player moved again)
      pcall(function() if nd:IsValid() then nd:PreArrive(false) end end)
      if i == #nodes then
        local cur = Diag.current_node()
        if cur then pcall(function() cur:PreArrive(false) end) end
      end
    end) end)
  end
end
-- KEEP ISLANDS, attempt 3 (based on the user's finding): an island STAYED loaded when the map started while the
-- node you stand on pointed (shuffle) at a level of that island. At that moment the map's camera controller
-- (BP_L111_CameraInfluencer) "arrives" at the node and loads the world of the node's level. So: point the node
-- you stand on at one level of each dimension in turn, let the camera controller "arrive" each time, then put
-- the real level back and arrive once more so the camera ends up in the right place.
Diag.world_keys = { "1-1", "2-1", "3-1", "4-1", "5-1", "6-1", "7-1", "8-1", "9-1", "10-1" }
function Diag.load_worlds_via_camera(AP)
  local inf = FindFirstOf("BP_L111_CameraInfluencer_C")
  local node = Diag.current_node()
  if not (inf and inf:IsValid() and node) then AP.log("[islands] camera trick: no camera controller or node"); return end
  local real = node_name(node)
  local t0, n = Diag.now_ms(), 0
  Diag.cam_bypass = true -- our own arrival hook must ignore these calls
  for _, key in ipairs(Diag.world_keys) do
    pcall(function()
      node.TargetLevel.RowName = FName(key)
      inf:ArrivedAtLocation(node)
      n = n + 1
    end)
  end
  pcall(function() node.TargetLevel.RowName = FName(real) end)
  pcall(function() inf:ArrivedAtLocation(node) end)
  Diag.cam_bypass = false
  AP.log(string.format("[islands] camera trick: loaded %d worlds via the camera controller in %.0f ms (back on %s)",
    n, Diag.now_ms() - t0, real))
end
-- NEW SAVES: the map only keeps the islands of dimensions whose levels the save calls "unlocked". Unlock every
-- level in the save (in memory; kept when the game saves). This does NOT mark anything completed. The game call
-- is slow (~28 ms), so it is spread out, one level every 40 ms, and only levels still locked are touched.
-- Afterwards the island loading and path drawing are run again.
function Diag.unlock_all_levels(AP)
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then return end
  local todo = {}
  for _, lv in ipairs(D.levels) do
    local key = D.game_keys[lv.name]
    pcall(function()
      if key and not sm:GetLevelCompletionData(key).bUnlocked then todo[#todo + 1] = key end
    end)
  end
  if #todo == 0 then return end
  AP.log("[mapready] unlocking " .. #todo .. " levels in the save: " .. table.concat(todo, " "))
  for i, key in ipairs(todo) do
    ExecuteWithDelay(i * 40, function() ExecuteInGameThread(function()
      pcall(function() sm:SetLevelUnocked(key, true) end)
      if i == #todo then
        pcall(Diag.open_everything, AP)
        if Diag.camera_world_trick and not Diag.auto_shuffle then pcall(Diag.load_worlds_via_camera, AP) end
        AP.log("[mapready] all levels unlocked; islands and paths refreshed")
      end
    end) end)
  end
end
-- KEEP ISLANDS, attempt 4 (the island tricks work on an old save but not on a new one): use the game's own
-- debug command "DisableCulling" (TfbCoreCheatManager), which switches off the scenery unloading on the map.
-- Tries, in order: the player's cheat manager, any cheat manager object, then the console command.
function Diag.disable_culling(AP)
  local done = nil
  local pc = FindFirstOf("PlayerController")
  pcall(function()
    local cm = pc.CheatManager
    if cm and cm:IsValid() then cm:DisableCulling(); done = "player's cheat manager" end
  end)
  if not done then
    pcall(function()
      local cm = FindFirstOf("TfbCoreCheatManager")
      if cm and cm:IsValid() then cm:DisableCulling(); done = "cheat manager object" end
    end)
  end
  if not done then
    pcall(function() pc:ConsoleCommand("DisableCulling", true); done = "console command (works only if cheats are on)" end)
  end
  AP.log("[islands] DisableCulling via " .. tostring(done or "nothing (no cheat manager, no console)"))
end
function Diag.map_ready(AP)
  if Diag.no_culling then pcall(Diag.disable_culling, AP) end
  if Diag.unlock_levels then pcall(Diag.unlock_all_levels, AP) end
  -- PROBE (new-save skip): the map's full object name tells us the map's level name.
  pcall(function() AP.log("[newsave] map object: " .. Diag.gameflow:GetFullName()) end)
  if Diag.open_all then pcall(Diag.open_everything, AP) end
  -- with the shuffle on, the shuffle's own start-up code does the island loading (after its camera nudge)
  if Diag.uncull_all and not Diag.auto_shuffle then pcall(Diag.load_all_islands, AP, Diag.current_node()) end
  if Diag.camera_world_trick and not Diag.auto_shuffle then pcall(Diag.load_worlds_via_camera, AP) end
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



-- Best-effort text of a UIEvent's _key (FName or FGameplayTag; API differs by UE4SS version).
local function uievent_key(p)
  local ok, v = pcall(function() return p:get() end)
  if not ok then return "<get failed>" end
  local ok2, k = pcall(function() return v._key end)
  if not ok2 or k == nil then return "<no _key>" end
  local parts = {}
  local function try_(label, f)
    local ok3, r = pcall(f)
    if ok3 and r ~= nil then
      local okn, nm = pcall(function() return r:ToString() end)
      parts[#parts + 1] = label .. "=" .. ((okn and type(nm) == "string") and nm or tostring(r))
    end
  end
  try_("key", function() return k end)
  try_("TagName", function() return k.TagName end)
  try_("name", function() return k.Name end)
  return table.concat(parts, " ")
end

-- Try several ways of looking inside a UE struct parameter (UE4SS API differs by version).
local function probe_struct(AP, tag, p)
  local okg, v = pcall(function() return p:get() end)
  if not okg then AP.log("[" .. tag .. "] get failed"); return end
  local function t(label, f)
    local ok, r = pcall(f)
    if ok then
      local okn, nm = pcall(function() return r:ToString() end)
      AP.log("[" .. tag .. "] " .. label .. " = " .. ((okn and type(nm) == "string") and nm or tostring(r)))
    else
      AP.log("[" .. tag .. "] " .. label .. " FAILED")
    end
  end
  t("type()", function() return type(v) end)
  t("GetFullName", function() return v:GetFullName() end)
  t("GetFName", function() return v:GetFName() end)
  t("GetClass", function() return v:GetClass():GetFullName() end)
  t("GetStruct", function() return v:GetStruct():GetFullName() end)
  for _, nm in ipairs({ "EventName", "Name", "Key", "EventKey", "EventID", "EventId", "Id", "Type", "EventType", "Tag", "Action", "InputEvent", "Data", "Value" }) do
    local ok, r = pcall(function() return v[nm] end)
    if ok and r ~= nil then
      local okn, s2 = pcall(function() return r:ToString() end)
      AP.log("[" .. tag .. "] field " .. nm .. " = " .. ((okn and type(s2) == "string") and s2 or tostring(r)))
    end
  end
  pcall(function()
    v:ForEachProperty(function(pr) AP.log("[" .. tag .. "] struct prop " .. pr:GetFName():ToString()) end)
  end)
end

local function hook_map_events(AP)
  local ok = pcall(RegisterHook, "/Script/Lava.LavaOverlandMapGameFlow:LevelSelect", function(self, ev)
    do local okk, kk = pcall(uievent_key, ev); AP.log("[selkey] LevelSelect event key: " .. tostring(kk)) end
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
      if Diag.lazy and Diag.lazy_orig then
        local id = cur:GetFullName()
        if Diag.lazy_orig[id] then Diag.last_entered = { id = id, new = node_name(cur) } end
      end
      -- ARCHIPELAGO LOCK, last line of defence: if this node is locked, blank its row right now (before the
      -- game reads it), so Enter does nothing even if the arrival hook missed this node (entry cutscenes).
      local orig, shown = Diag.node_keys(cur)
      -- The level that actually LOADS is the shuffled one (shown), not the row the node holds at this moment
      -- (with the shuffle the row rests on the node's own level outside the arrival window). Using the row made
      -- checks go to the node's level instead of the level played (bug found 2026-11-26).
      if key ~= "Locked" then Diag.entered_level = (shown and shown ~= "Locked") and shown or key end
      AP.log("[enter] node " .. tostring(orig) .. " -> playing " .. tostring(Diag.entered_level))
      if key ~= "Locked" then
        pcall(Diag.prepare_level_tape, AP, Diag.entered_level)
        pcall(Diag.prepare_level_nsane, AP, Diag.entered_level)
      end
      if key ~= "Locked" and orig and orig:match("^%d+%-") and Diag.is_node_locked(orig, shown) then
        Diag.blank_node(cur, key)
        AP.log("[enter] Enter on locked node " .. orig .. " (" .. tostring(shown) .. "): row blanked")
        Diag.show_lock(AP, orig, shown)
        return
      end
      if is_locked_node(cur) then apply_strategy(AP, gf, cur) end
    end)
  end, function(self)
    AP.log("[map] LevelSelect finished (post)")
  end)
  AP.log("[map] hook LevelSelect: " .. tostring(ok))

  -- Log-only hook on UI event signalling: does a press of Enter/X go through SignalEvent?
  local sig_count = 0
  local okS = Diag.log_signal_hook == false and "disabled" or pcall(RegisterHook, "/Script/TfbUI.TfbUIEventHandler:SignalEvent", function(self, a)
    sig_count = sig_count + 1
    if sig_count > 300 then return end
    local okk, kk = pcall(uievent_key, a)
    if sig_count <= 6 then
      local oke, erre = pcall(function() local v = a:get(); return v._key end)
      AP.log("[sigerr] #" .. sig_count .. " reading a:get()._key -> ok=" .. tostring(oke) .. " value/err=" .. tostring(erre))
    end

    pcall(function()
      local h = self:get()
      local hn = h:GetFullName():match("([^%.]+)$") or "?"
      local function show(p)
        local okp, v = pcall(function() return p:get() end)
        if not okp then return "<?>" end
        local okt, t = pcall(function() return tostring(v) end)
        local tt = type(v)
        if tt == "userdata" then
          local oks, nm = pcall(function() return v:ToString() end)
          if oks and type(nm) == "string" then return nm end
          local okk, tbl = pcall(function() return v.EventName and v.EventName:ToString() end)
          if okk and tbl then return tbl end
        end
        return okt and t or "<?>"
      end
      -- Read only SIMPLE fields of the event struct (names, strings, numbers, bools); never arrays/structs.
      local simple = { NameProperty = true, StrProperty = true, IntProperty = true, BoolProperty = true,
                       FloatProperty = true, ByteProperty = true, EnumProperty = true, UInt32Property = true }
      local fields = {}
      pcall(function()
        local v = a:get()
        local st = nil
        pcall(function() st = v:GetStruct() end)
        if st then
          if not Diag._sig_struct_logged then
            Diag._sig_struct_logged = true
            AP.log("[sig] event struct type: " .. st:GetFullName())
          end
          st:ForEachProperty(function(p)
            local pn = p:GetFName():ToString()
            local pc = p:GetClass():GetFName():ToString()
            if not Diag._sig_props_logged then AP.log("[sig] prop " .. pn .. " : " .. pc) end
            if simple[pc] then
              local okv, val = pcall(function() return v[pn] end)
              if okv then
                local okn, nm = pcall(function() return val:ToString() end)
                fields[#fields + 1] = pn .. "=" .. ((okn and type(nm) == "string") and nm or tostring(val))
              end
            end
          end)
          Diag._sig_props_logged = true
        end
      end)
      AP.log("[sig] #" .. sig_count .. " handler=" .. hn .. " key: " .. tostring(kk))
    end)
  end)
  AP.log("[map] hook SignalEvent: " .. tostring(okS))

  -- Round 2: log-only hook on the game flow's LoadLevel(FName). Does it fire, and with
  -- which level name? If so, next round rewrites that parameter to redirect the load.
  -- LoadLevel hook disabled: testing whether the hook itself caused the F3 crash.
  local ok2 = false
  AP.log("[map] hook LoadLevel: " .. tostring(ok2))
end


-- F10: read-only probe of the cull component of the node the player stands on:
-- logs the class and the NAMES of its functions and properties (no values).
function Diag.cull_probe(AP)
  local mover = FindFirstOf("LavaOverlandMapMover")
  local nodes = FindAllOf("LavaOverlandMapLocation")
  if not (mover and nodes) then AP.log("[cull] not on the map"); return end
  local p = mover:K2_GetActorLocation()
  local best, bd
  for _, n in ipairs(nodes) do
    if n:IsValid() then
      local q = n:K2_GetActorLocation()
      local d = (q.X-p.X)^2 + (q.Y-p.Y)^2 + (q.Z-p.Z)^2
      if not bd or d < bd then best, bd = n, d end
    end
  end
  AP.log("[cull] nearest node " .. node_name(best))
  local comp = best.CullComponent
  if not (comp and comp:IsValid()) then AP.log("[cull] no CullComponent"); return end
  local cls = comp:GetClass()
  AP.log("[cull] component class: " .. cls:GetFullName())
  local c = cls
  local depth = 0
  while c and depth < 4 do
    AP.log("[cull] --- class " .. c:GetFullName())
    pcall(function()
      c:ForEachFunction(function(f) AP.log("[cull] fn  " .. f:GetFName():ToString()) end)
    end)
    pcall(function()
      c:ForEachProperty(function(pr) AP.log("[cull] prop " .. pr:GetFName():ToString()) end)
    end)
    c = c:GetSuperStruct()
    depth = depth + 1
    if c and c:GetFullName():find("ActorComponent") then break end
  end
  AP.log("[cull] ===== end =====")
end


-- Read-only probe: names of functions/properties of the map state machine and UI event handlers.
local function dump_class_chain(AP, tag, cls, stop_at)
  local c, depth = cls, 0
  while c and depth < 5 do
    local full = c:GetFullName()
    AP.log("[" .. tag .. "] --- class " .. full)
    pcall(function() c:ForEachFunction(function(f) AP.log("[" .. tag .. "] fn  " .. f:GetFName():ToString()) end) end)
    pcall(function() c:ForEachProperty(function(p) AP.log("[" .. tag .. "] prop " .. p:GetFName():ToString()) end) end)
    if stop_at and full:find(stop_at, 1, true) then break end
    c = c:GetSuperStruct()
    depth = depth + 1
  end
end

function Diag.input_probe(AP)
  local gf = FindFirstOf("LavaOverlandMapGameFlow")
  if gf and gf:IsValid() then
    local sm = gf.StateMachine
    if sm and sm:IsValid() then
      AP.log("[sm] state machine: " .. sm:GetClass():GetFullName())
      dump_class_chain(AP, "sm", sm:GetClass(), "/Script/CoreUObject.Object")
    else
      AP.log("[sm] no StateMachine")
    end
  else
    AP.log("[sm] no game flow (not on the map?)")
  end
  -- Info panel widget: property NAMES and TYPES only (no values), to find its text fields.
  do
    local w = FindFirstOf("UI_SP_Map_Level_Info_C")
    if w and w:IsValid() then
      AP.log("[panel] widget: " .. w:GetFullName())
      local c, depth = w:GetClass(), 0
      while c and depth < 3 do
        local full = c:GetFullName()
        AP.log("[panel] --- class " .. full)
        pcall(function() c:ForEachProperty(function(p)
          AP.log("[panel] prop " .. p:GetFName():ToString() .. " : " .. p:GetClass():GetFName():ToString())
        end) end)
        if full:find("UserWidget", 1, true) then break end
        c = c:GetSuperStruct()
        depth = depth + 1
      end
    else
      AP.log("[panel] no UI_SP_Map_Level_Info_C instance")
    end
  end
  for _, cn in ipairs({}) do
    local o = FindFirstOf(cn)
    if o and o:IsValid() then
      AP.log("[inp] " .. cn .. " instance: " .. o:GetFullName())
      dump_class_chain(AP, "inp", o:GetClass(), "/Script/Engine.Actor")
    else
      AP.log("[inp] no " .. cn)
    end
  end
  local hs = FindAllOf("TfbUIEventHandler")
  AP.log("[uiev] handlers alive: " .. tostring(hs and #hs or 0))
  local seen = {}
  for _, h in ipairs(hs or {}) do
    if h:IsValid() then
      local n = h:GetFullName()
      AP.log("[uiev] instance " .. n)
      local cn = h:GetClass():GetFullName()
      seen[cn] = true
    end
  end
  AP.log("[sm] ===== end =====")
end

Diag.map_names = { "L111_MASTER", "/L111/Maps/L111_MASTER", "L111" }
function Diag.try_load_map(AP)
  local gf = FindFirstOf("LavaSPGameFlow")
  if not (gf and gf:IsValid()) then AP.log("[keys] F3: no level game flow (are you inside a level?)"); return end
  Diag.map_try = ((Diag.map_try or 0) % #Diag.map_names) + 1
  local nm = Diag.map_names[Diag.map_try]
  local ok, err = pcall(function() gf:LoadLevel(FName(nm)) end)
  AP.log("[keys] F3: LoadLevel('" .. nm .. "') ok=" .. tostring(ok) .. " " .. tostring(err))
end
-- RESULTS PROBE (read-only, Option A research): at the end of a level, log everything the game knows about
-- what was earned IN THIS RUN, so checks can later come from here instead of from the save.
-- Runs at the moment the finish line is crossed, and again 3 s and 8 s later (results screen up).
local function val(v)
  local ok, s = pcall(function()
    if type(v) ~= "userdata" then return tostring(v) end
    local ok2, t = pcall(function() return v:ToString() end)
    if ok2 then return tostring(t) end
    return tostring(v)
  end)
  return ok and s or "?"
end
function Diag.results_probe(AP, tag)
  local P = "[results " .. tag .. "] "
  -- 1. the finish-line actor: crate / challenge / collectible counters
  pcall(function()
    local a = Diag.level_end_actor
    if not (a and a:IsValid()) then AP.log(P .. "no finish-line actor"); return end
    local parts = {}
    for _, f in ipairs({ "CurrentLevel", "LevelEnded", "Data_Crate_Count", "Data_Crate_Max", "Data_Challenges_Count",
        "Data_Challenges_Max", "Data_Collectibles_Count", "Data_Collectibles_Max", "Data_BuddyPath", "Int_VHS",
        "Int_VHS_Total", "Int_ClearGem", "Int_ClearGem_Total", "Int_BuddyPathsCompleted", "Int_TimeTrialCompleted",
        "LevelDataIndex" }) do
      local v = "?"
      pcall(function() v = val(a[f]) end)
      parts[#parts + 1] = f .. "=" .. v
    end
    AP.log(P .. "finish line: " .. table.concat(parts, " "))
  end)
  -- 2. the end-of-level rules: the names of the result keys, and their values on the results blackboard
  pcall(function()
    local rules = FindAllOf("ObjectRules_SPEndOfLevel") or {}
    AP.log(P .. "end-of-level rules objects: " .. #rules)
    for i, ru in ipairs(rules) do
      if ru:IsValid() then
        local keys = {}
        for _, f in ipairs({ "HasWumpaLowPctGemKey", "HasWumpaMediumPctGemKey", "HasWumpaHighPctGemKey",
            "HasLowDeathsGemKey", "HasCratesGemKey", "HasColorGemKey", "HasCollectiblesGemKey", "MaxDeathsGemKey",
            "WumpaRequiredLowKey", "WumpaRequiredMediumKey", "WumpaRequiredHighKey", "BlackboardKey", "FrontendKey" }) do
          local k = "?"
          pcall(function() k = ru[f]:ToString() end)
          keys[#keys + 1] = { f, k }
        end
        local line = {}
        for _, kv in ipairs(keys) do line[#line + 1] = kv[1] .. "=" .. kv[2] end
        AP.log(P .. "rules #" .. i .. " " .. ru:GetFullName():sub(-60) .. " | " .. table.concat(line, " ") ..
          " | MaxDeathsForGem=" .. val(ru.MaxDeathsForGem))
        -- read each key from every UI blackboard that exists
        for bi, bb in ipairs(FindAllOf("TfbUIBlackboard") or {}) do
          if bb:IsValid() then
            local got = {}
            for _, kv in ipairs(keys) do
              local out = {}
              local ok, res = pcall(function() return bb:GetData(FName(kv[2]), out) end)
              if ok and res then
                local d = out
                pcall(function() d = out.outData or out end)
                got[#got + 1] = kv[2] .. "=(int " .. val(d._dataInt) .. ", float " .. val(d._dataFloat) ..
                  ", str " .. val(d._dataString) .. ")"
              end
            end
            if #got > 0 then AP.log(P .. "  blackboard #" .. bi .. " " .. bb:GetFullName():sub(-50) .. ": " .. table.concat(got, " ; ")) end
          end
        end
      end
    end
  end)
  -- 3. flashback tape(s) in the level: their state (0 collectable, 1 not, 2 already collected, 3 none)
  pcall(function()
    for _, t in ipairs(FindAllOf("LavaFlashbackCollectible") or {}) do
      if t:IsValid() then
        local st = "?"
        pcall(function() st = val(t:GetCurrentFlashbackCollectibleState()) end)
        AP.log(P .. "tape " .. t:GetFullName():sub(-50) .. " state=" .. st)
      end
    end
  end)
  -- 4. gem actors in the level (the hidden gem is one): type and whether still there / hidden
  pcall(function()
    local gems = FindAllOf("LavaCollectibleGem") or {}
    AP.log(P .. "gem actors: " .. #gems)
    for _, g in ipairs(gems) do
      if g:IsValid() then
        local ty, hid = "?", "?"
        pcall(function() ty = g.GemType:ToString() end)
        pcall(function() hid = val(g.bHidden) end)
        AP.log(P .. "  gem " .. g:GetFullName():sub(-50) .. " type=" .. ty .. " hidden=" .. hid)
      end
    end
  end)
  -- 5. the player's wumpa
  pcall(function()
    local ps = FindFirstOf("LavaPlayerState")
    if ps and ps:IsValid() then
      local parts = {}
      for _, f in ipairs({ "CollectedWumpa", "ScoredWumpa", "TotalWumpa" }) do
        local v = "?"
        pcall(function() v = val(ps[f]) end)
        parts[#parts + 1] = f .. "=" .. v
      end
      AP.log(P .. "player state: " .. table.concat(parts, " "))
    end
  end)
end

-- TIME TRIAL PROBE (read-only, relic detection research, 2026-11-27). Logs lines starting with [tt]. It changes
-- nothing. What we want to learn:
--   1. how the save stores a relic: FLevelCompletionData.TimeTrialRelic / TimeTrialTime, before and after a run
--      (the game's tier enum ELavaMedalType is Sapphire 0, Gold 1, Platinum 2, Developer 3; is the save 0-based
--      with "none" = -1, or 1-based with "none" = 0?)
--   2. where the results screen keeps THIS run's time and relic (every entry of the UI blackboards is listed)
--   3. what the Time Trial rules object reports (GetTimeTrialSaveTime = the run's final time?)
--   4. which of the game's Time Trial functions run (hooks that only log)
local function tt_level_key(AP)
  local key
  pcall(function()
    local a = Diag.level_end_actor
    if a and a:IsValid() then key = a.CurrentLevel:ToString() end
  end)
  if not key or key == "" or key == "None" then key = Diag.entered_level end
  return key
end
function Diag.tt_save_line(AP, key)
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then return "no save manager" end
  if not key then return "no level key" end
  local parts = {}
  pcall(function()
    local r = sm:GetLevelCompletionData(key)
    for _, f in ipairs({ "bCompleted", "TimeTrialTime", "TimeTrialRelic", "FlashbackRelic", "bHasNSaneSkull" }) do
      parts[#parts + 1] = f .. "=" .. val(r[f])
    end
  end)
  pcall(function() parts[#parts + 1] = "GetTimeTrialRelic()=" .. val(sm:GetTimeTrialRelic(key)) end)
  pcall(function() parts[#parts + 1] = "GetBestTimeTrialTime()=" .. val(sm:GetBestTimeTrialTime(key)) end)
  pcall(function() parts[#parts + 1] = "IsTimeTrialUnlocked()=" .. val(sm:IsTimeTrialUnlocked()) end)
  return key .. ": " .. table.concat(parts, " ")
end
-- Every entry of every UI blackboard. The results screen's one (FrontendBlackboard) is listed in full; the
-- others only entries whose name mentions time / relic / medal / trial / ghost / record.
Diag.tt_guess_keys = { "timeTrialTime", "timeTrialRelic", "relicType", "relic", "medal", "medalType", "hasRelic",
  "relicEarned", "newRecord", "bestTime", "time", "timeTrialMedal", "TimeTrialRelic", "TimeTrialTime" }
function Diag.tt_dump_blackboards(AP, P)
  for bi, bb in ipairs(FindAllOf("TfbUIBlackboard") or {}) do
    pcall(function()
      if not bb:IsValid() then return end
      local name = bb:GetFullName()
      local front = name:find("FrontendBlackboard", 1, true) ~= nil
      local lines, n = {}, 0
      local ok, err = pcall(function()
        bb._entries:ForEach(function(k, v)
          n = n + 1
          local key, d = "?", nil
          pcall(function() key = k:get():ToString() end)
          pcall(function() d = v:get() end)
          local low = key:lower()
          if front or low:find("time") or low:find("relic") or low:find("medal") or low:find("trial")
              or low:find("ghost") or low:find("record") then
            local s = "?"
            pcall(function() s = "i=" .. val(d._dataInt) .. " f=" .. val(d._dataFloat) .. " s=" .. val(d._dataString) end)
            lines[#lines + 1] = key .. "(" .. s .. ")"
          end
        end)
      end)
      if not ok then
        -- listing the entries is not supported here: ask for some likely names one by one instead
        AP.log(P .. "blackboard #" .. bi .. " " .. name:sub(-50) .. ": cannot list entries (" .. tostring(err) .. ")")
        for _, g in ipairs(Diag.tt_guess_keys) do
          local data = {}
          local ok2, res = pcall(function() return bb:GetData(FName(g), data) end)
          if ok2 and res then
            local d = data
            pcall(function() d = data.outData or data end)
            lines[#lines + 1] = g .. "(i=" .. val(d._dataInt) .. " f=" .. val(d._dataFloat) .. " s=" .. val(d._dataString) .. ")"
          end
        end
      end
      if front or #lines > 0 then
        AP.log(P .. "blackboard #" .. bi .. " " .. name:sub(-50) .. " entries=" .. n .. " shown=" .. #lines)
        for i = 1, #lines, 6 do
          AP.log(P .. "   " .. table.concat(lines, "; ", i, math.min(i + 5, #lines)))
        end
      end
    end)
  end
end
function Diag.tt_probe(AP, tag)
  local P = "[tt " .. tag .. "] "
  -- 1. are we in a Time Trial? (these rule objects only exist then)
  local counts = {}
  for _, cls in ipairs({ "GameRules_TimeTrials", "GameRules_InsaneTimeTrial", "ObjectRules_TimeAttack",
      "ObjectRules_InsaneTimeAttack", "ObjectRules_SPEndOfLevel_TimeTrials", "ObjectRules_TimeTrialTracker",
      "LavaClockTimeTrial" }) do
    local n = 0
    pcall(function() for _, o in ipairs(FindAllOf(cls) or {}) do if o:IsValid() then n = n + 1 end end end)
    counts[#counts + 1] = cls .. "=" .. n
  end
  AP.log(P .. "objects: " .. table.concat(counts, " "))
  -- 2. the Time Trial rules: the run's times
  for _, cls in ipairs({ "ObjectRules_TimeAttack", "ObjectRules_InsaneTimeAttack" }) do
    for i, o in ipairs(FindAllOf(cls) or {}) do
      pcall(function()
        if not o:IsValid() then return end
        local parts = {}
        for _, fn in ipairs({ "GetTimeTrialSaveTime", "GetTotalTimeTrialPauseTime", "GetTimeTrialPauseTime",
            "GetIsTimerShowing", "GetCurrentGhostTime" }) do
          local v = "?"
          pcall(function() v = val(o[fn](o)) end)
          parts[#parts + 1] = fn .. "=" .. v
        end
        AP.log(P .. cls .. " #" .. i .. ": " .. table.concat(parts, " "))
      end)
    end
  end
  -- 3. the finish-line actor's Time Trial counters
  pcall(function()
    local a = Diag.level_end_actor
    if not (a and a:IsValid()) then AP.log(P .. "no finish-line actor"); return end
    local parts = {}
    for _, f in ipairs({ "CurrentLevel", "LevelEnded", "Int_TimeTrialCompleted", "Int_TimeTrialTotals",
        "Int_TimeTrialPlatinum" }) do
      local v = "?"
      pcall(function() v = val(a[f]) end)
      parts[#parts + 1] = f .. "=" .. v
    end
    AP.log(P .. "finish line: " .. table.concat(parts, " "))
  end)
  -- 4. the save record of this level, and the results screen data
  AP.log(P .. "save " .. Diag.tt_save_line(AP, tt_level_key(AP)))
  Diag.tt_dump_blackboards(AP, P)
end
-- Log-only hooks on the game's Time Trial functions (no parameters declared: declaring wrong ones corrupts memory).
function Diag.tt_hooks(AP)
  if Diag.tt_hooked then return end
  Diag.tt_hooked = true
  local base = "/Script/Lava.ObjectRules_TimeAttack:"
  local res = {}
  for _, fn in ipairs({ "SetTimeTrialStartTime", "SetTimeTrialEndTime", "CompletedTimeAttack", "EndTimeAttack",
      "ResetTimeAttack" }) do
    local ok = pcall(RegisterHook, base .. fn, function(self)
      AP.log("[tt] game called " .. fn)
      if fn == "CompletedTimeAttack" then
        for _, ms in ipairs({ 200, 3000, 8000 }) do
          ExecuteWithDelay(ms, function() ExecuteInGameThread(function() pcall(Diag.tt_probe, AP, "completed+" .. ms .. "ms") end) end)
        end
      end
    end)
    res[#res + 1] = fn .. "=" .. tostring(ok)
  end
  local ok = pcall(RegisterHook, "/Script/Lava.LavaSaveManager:SetTimeTrialRelic", function(self)
    AP.log("[tt] game called SetTimeTrialRelic")
  end)
  res[#res + 1] = "SetTimeTrialRelic=" .. tostring(ok)
  AP.log("[tt] hooks: " .. table.concat(res, " "))
end

-- TIME-TRIAL RELICS (checks). When a Time Trial is finished, the Time Trial rules object holds the run's final time
-- (GetTimeTrialSaveTime: crate freezes already taken off; it matched the time the game saved). The relic earned is
-- the best tier whose goal time the run beats (D.relic_times, same table as the apworld). Relics are progressive, so
-- a Gold run sends the Sapphire and Gold checks (only tiers that are checks in this seed). Confirmed 2026-11-27 on
-- A Real Grind: 66.63 s = Gold, 98.18 s = Sapphire.
function Diag.tt_run_time()
  local best = 0
  for _, o in ipairs(FindAllOf("ObjectRules_TimeAttack") or {}) do
    pcall(function()
      if o:IsValid() then
        local v = tonumber(o:GetTimeTrialSaveTime()) or 0
        if v > best then best = v end
      end
    end)
  end
  return best
end
function Diag.time_trial_result(AP, why)
  if Diag.tt_reported then return true end
  local t = Diag.tt_run_time()
  if t <= 0 then return false end
  Diag.tt_reported = true
  local key = tt_level_key(AP)
  local name = key and Diag.key_to_name[key]
  local goals = name and D.relic_times and D.relic_times[name]
  if not goals then
    AP.log(string.format("[relic] time trial finished in %.2f s, but no goal times for %s (%s)", t, tostring(name), tostring(key)))
    return true
  end
  local earned = 0
  for i = 1, 4 do if t <= goals[i] then earned = i end end
  local NAMES = { "Sapphire", "Gold", "Platinum", "Developer" }
  local sent = {}
  for i = 1, earned do
    if Diag.relic_enabled[i] and AP.check_relic then AP.check_relic(name, i); sent[#sent + 1] = NAMES[i] end
  end
  AP.log(string.format("[relic] %s time trial: %.2f s -> %s (goals %.2f / %.2f / %.2f / %.2f, via %s); checks: %s",
    name, t, earned > 0 and NAMES[earned] or "no relic", goals[1], goals[2], goals[3], goals[4], why,
    #sent > 0 and table.concat(sent, ", ") or "none"))
  return true
end
-- Hooks on the game's Time Trial rules: a new attempt (start / restart) clears the "already reported" flag, the
-- finish works the result out. (The level-end watcher does it too, as a fallback.) No parameters declared.
function Diag.relic_hooks(AP)
  if Diag.relic_hooked then return end
  Diag.relic_hooked = true
  local base = "/Script/Lava.ObjectRules_TimeAttack:"
  local ok1 = pcall(RegisterHook, base .. "SetTimeTrialStartTime", function(self)
    Diag.tt_reported = false
    Diag.tt_completed = false
    Diag.tt_active = true -- a Time Trial is running in this level
  end)
  local ok2 = pcall(RegisterHook, base .. "CompletedTimeAttack", function(self)
    Diag.tt_completed = true -- this finish is a Time Trial's: not a level clear
    ExecuteWithDelay(200, function() ExecuteInGameThread(function() pcall(Diag.time_trial_result, AP, "finish") end) end)
  end)
  AP.log("[relic] time trial hooks: start=" .. tostring(ok1) .. " finish=" .. tostring(ok2))
end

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
      -- not reported back (suppress_death_report, set before killing).
      if is_death then
        if not AP.suppress_death_report then
          AP.log("[death] Crash died")
          if AP.died then AP.died() end
        else
          AP.log("[death] Crash died (caused by a received DeathLink: not sent back)")
        end
        AP.suppress_death_report = false
      end
    end)
    res[#res + 1] = name .. "=" .. tostring(ok)
  end
  AP.log("[death] hooks: " .. table.concat(res, " "))
end
local function valid(o)
  local ok = false
  pcall(function() ok = o ~= nil and o:IsValid() end)
  return ok
end
-- level start (+4 s): find the objects once and log their settings
function Diag.death_setup(AP)
  local d = {}
  d.pc = FindFirstOf("LavaPlayerController")
  d.lives = FindFirstOf("ObjectRules_PlayerLives")
  d.deaths = FindFirstOf("ObjectRules_PlayerDeaths")
  local parts = { "controller=" .. tostring(valid(d.pc)), "lives rules=" .. tostring(valid(d.lives)),
    "deaths rules=" .. tostring(valid(d.deaths)) }
  if valid(d.lives) then
    pcall(function() parts[#parts + 1] = "DefaultLives=" .. val(d.lives.DefaultLives) .. " MaxLives=" ..
      val(d.lives.MaxLives) .. " bCanLoseLives=" .. val(d.lives.bCanLoseLives) .. " LivesKey=" .. d.lives.LivesKey:ToString() end)
  end
  if valid(d.deaths) then
    pcall(function()
      d.deaths_key = d.deaths.DeathsKey:ToString()
      d.bb_name = d.deaths.BlackboardKey:ToString()
      parts[#parts + 1] = "DeathsKey=" .. d.deaths_key .. " BlackboardKey=" .. d.bb_name .. " FrontendKey=" ..
        d.deaths.FrontendKey:ToString()
    end)
  end
  -- the blackboards that hold that key
  if d.deaths_key then
    for _, b in ipairs(FindAllOf("TfbUIBlackboard") or {}) do
      pcall(function()
        local data = {}
        if b:IsValid() and b:GetData(FName(d.deaths_key), data) then
          d.bb = d.bb or b
          parts[#parts + 1] = "found on " .. b:GetFullName():sub(-40)
        end
      end)
    end
  end
  Diag.death_objs = d
  d.last_lives, d.last_deaths = Diag.death_read(d)
  AP.log("[death] level start: " .. table.concat(parts, " ") .. " | lives=" .. tostring(d.last_lives) ..
    " deaths=" .. tostring(d.last_deaths))
end
function Diag.death_read(d)
  local lives, deaths
  if valid(d.lives) and valid(d.pc) then pcall(function() lives = tonumber(d.lives:GetPlayerLives(d.pc)) end) end
  if valid(d.bb) and d.deaths_key then
    pcall(function()
      local data = {}
      if d.bb:GetData(FName(d.deaths_key), data) then
        local x = data.outData or data
        deaths = tonumber(x._dataInt)
      end
    end)
  end
  return lives, deaths
end
-- every 2 s in a level: log changes
function Diag.death_poll(AP)
  local d = Diag.death_objs
  if not d then return end
  local lives, deaths = Diag.death_read(d)
  if lives ~= d.last_lives or deaths ~= d.last_deaths then
    AP.log(string.format("[death] changed: lives %s -> %s, deaths %s -> %s", tostring(d.last_lives),
      tostring(lives), tostring(d.last_deaths), tostring(deaths)))
    d.last_lives, d.last_deaths = lives, deaths
  end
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
function Diag.try_kill(AP, way)
  Diag.kill_player(AP, way == "H" and "fall" or "nitro")
end
-- LEVEL WATCH (2026-11-28): a clear seen happening DURING this visit, from the save's completed flags. Bosses have no
-- finish-line object and their end-of-level code does not fire, so their clear was only read from the save on the
-- map, and after a reconnect the re-sync took it back out (seen with Stage Dive). At the level start the level's
-- bCompleted / bBizarroCompleted are noted; every 2 s in the level (one save read, objects cached) and once when the
-- map flow is created they are read again. A flag that switched on during the visit = beaten now: the clear is sent
-- as played (held through a pending re-sync). Also a backup for normal levels; a check is only ever sent once.
function Diag.watch_level_start(AP)
  Diag.level_watch = nil
  local key = Diag.entered_level
  local name = key and Diag.key_to_name[key]
  local sm = FindFirstOf("LavaSaveManager")
  if not (name and valid(sm)) then return end
  local done, bz = false, false
  local ok = pcall(function()
    local r = sm:GetLevelCompletionData(key)
    done, bz = r.bCompleted == true, r.bBizarroCompleted == true
  end)
  if ok then Diag.level_watch = { key = key, name = name, sm = sm, done = done, bz = bz } end
end
function Diag.watch_level_poll(AP, why)
  local w = Diag.level_watch
  if not (w and valid(w.sm)) then return end
  local done, bz
  local ok = pcall(function()
    local r = w.sm:GetLevelCompletionData(w.key)
    done, bz = r.bCompleted == true, r.bBizarroCompleted == true
  end)
  if not ok then return end
  if done and not w.done then
    w.done = true
    AP.log("[levelwatch] " .. w.name .. " was beaten during this visit (" .. why .. ")")
    if AP.check_clear and not Diag.tt_completed then AP.check_clear(w.name, false) end
  end
  if bz and not w.bz then
    w.bz = true
    AP.log("[levelwatch] " .. w.name .. " was beaten in N. Verted during this visit (" .. why .. ")")
    if AP.check_clear then AP.check_clear(w.name, true) end
  end
end

-- RECEIVED EFFECTS (filler / traps) and DEATHLINK, built on the 2026-11-28 tests:
--   Extra Life       lives rules UpdatePlayerLives(controller, 1, false): real, counter redraws (Retro mode;
--                    Modern mode has no lives, so nothing happens there)
--   Wumpa Bundle     player state AddWumpa(10): real; the counter on screen catches up at the next fruit picked up
--   Wumpa Drain Trap AddWumpa(-n) for up to 25 fruit (not tested yet)
--   Nitro Trap       kill with Nitro damage (a real death: it is sent out as a DeathLink like any other)
-- Effects need Crash in a level. Received on the map (or while loading), they wait and are applied one by one,
-- a few seconds into the next level. (Kept over a game restart: EFFECT lines in lua_state.txt.)
-- (the waiting list is AP.pending_effects: main.lua keeps it in lua_state.txt, so it survives a game restart)
Diag.WUMPA_BUNDLE, Diag.WUMPA_DRAIN = 10, 25
function Diag.in_level()
  if Diag.on_map() then return false end
  local pawn = Diag.player_pawn()
  return valid(pawn)
end
function Diag.run_effect(AP, name)
  local pawn, pc = Diag.player_pawn()
  if name == "Extra Life" then
    local rules = FindFirstOf("ObjectRules_PlayerLives")
    local ok, err = pcall(function() rules:UpdatePlayerLives(pc, 1, false) end)
    AP.log("[effect] Extra Life: " .. (ok and "+1 life" or ("failed " .. tostring(err))))
  elseif name == "Wumpa Bundle" or name == "Wumpa Drain Trap" then
    local ps = FindFirstOf("LavaPlayerState")
    local have = 0
    pcall(function() have = tonumber(ps.CollectedWumpa) or 0 end)
    local n = name == "Wumpa Bundle" and Diag.WUMPA_BUNDLE or -math.min(Diag.WUMPA_DRAIN, have)
    local ok, err = true, nil
    if n ~= 0 then ok, err = pcall(function() ps:AddWumpa(n) end) end
    local now = "?"
    pcall(function() now = val(ps.CollectedWumpa) end)
    AP.log(string.format("[effect] %s: %+d Wumpa %s (%d -> %s)", name, n, ok and "" or ("failed " .. tostring(err)),
      have, now))
  elseif name == "Nitro Trap" then
    local ok = Diag.kill_player(AP, "nitro")
    AP.log("[effect] Nitro Trap: " .. (ok and "boom" or "could not kill"))
  else
    AP.log("[effect] " .. tostring(name) .. ": no effect for this item")
  end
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
  local rules = FindFirstOf("ObjectRules_PlayerLives") -- normal levels only (Time Trial / flashback lives are other classes)
  local pc = FindFirstOf("LavaPlayerController")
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
    if #q2 == 0 or not Diag.in_level() then Diag.flushing = false; return end
    local name = table.remove(q2, 1)
    if AP.save_state then pcall(AP.save_state) end -- removed before running: an effect never runs twice
    pcall(Diag.run_effect, AP, name)
    ExecuteWithDelay(4000, function() ExecuteInGameThread(step) end)
  end
  step()
end
-- A received DeathLink: kill Crash with Nitro. Only in a level (on the map there is nothing to kill: the death is
-- skipped, as most Archipelago games do). The death it causes is not sent back (suppress_death_report).
function Diag.deathlink_kill(AP)
  if not Diag.in_level() then
    AP.suppress_death_report = false
    AP.log("[deathlink] received a death while not in a level: skipped")
    return
  end
  AP.log("[deathlink] received a death: Crash goes boom")
  if not Diag.kill_player(AP, "nitro") then AP.suppress_death_report = false end
end

-- Ctrl+L: one extra life, then ask the lives rules to redraw the lives counter
function Diag.try_extra_life(AP)
  local d = Diag.death_objs or {}
  local rules, pc = d.lives, d.pc
  if not valid(rules) then rules = FindFirstOf("ObjectRules_PlayerLives") end
  if not valid(pc) then pc = FindFirstOf("LavaPlayerController") end
  local before, after
  pcall(function() before = rules:GetPlayerLives(pc) end)
  local ok, err = pcall(function() rules:UpdatePlayerLives(pc, 1, false) end)
  local okui, errui = pcall(function() rules:UpdateUI(pc, false) end)
  pcall(function() after = rules:GetPlayerLives(pc) end)
  AP.log("[death] Ctrl+L: +1 life: " .. tostring(ok) .. (ok and "" or (" " .. tostring(err))) .. ", redraw: " ..
    tostring(okui) .. (okui and "" or (" " .. tostring(errui))) .. " | lives " .. tostring(before) .. " -> " .. tostring(after))
end
-- Ctrl+W: ten Wumpa (AddWumpa)
function Diag.try_wumpa(AP)
  local pawn, pc = Diag.player_pawn()
  local ps = FindFirstOf("LavaPlayerState")
  local gm = FindFirstOf("LavaGameMode")
  if not (valid(ps) and valid(gm) and valid(pc)) then AP.log("[death] Ctrl+W: missing player state / game mode"); return end
  local function counts()
    local out = "?"
    pcall(function() out = "Collected " .. val(ps.CollectedWumpa) .. " Scored " .. val(ps.ScoredWumpa) ..
      " Total " .. val(ps.TotalWumpa) .. " TotalCollected " .. val(ps.TotalCollectedWumpa) end)
    return out
  end
  local before = counts()
  -- (the game mode's GameEvent_WumpaCollected changed nothing, 2026-11-28; AddWumpa raises the count but the
  --  counter on screen is only redrawn when real fruit is picked up: does it then show the added fruit too?)
  local ok, err = pcall(function() ps:AddWumpa(10) end)
  AP.log("[death] Ctrl+W: AddWumpa(10): " .. tostring(ok) .. (ok and "" or (" " .. tostring(err))) ..
    " | " .. before .. " -> " .. counts())
end

-- CHECKS FROM THE LEVEL ITSELF (Option A): what was earned in THIS run, read from the game's results, never
-- from the save (the save only shows received items).
--   gems : the results screen's blackboard (FrontendBlackboard), filled ~3 s after the finish line
--   tape : the level's tape object: 2 = collected this run (1 = not collectable: died before it)
Diag.result_gems = { { "hasWumpaGem1", "40% Fruit" }, { "hasWumpaGem2", "60% Fruit" }, { "hasWumpaGem3", "80% Fruit" },
  { "hasCratesGem", "All Crates" }, { "hasDeathsGem", "Deaths 3 or Fewer" }, { "hasAllCollectibles", "Hidden Gem" } }
function Diag.read_result_gems()
  local bb
  for _, b in ipairs(FindAllOf("TfbUIBlackboard") or {}) do
    pcall(function() if b:IsValid() and b:GetFullName():find("FrontendBlackboard", 1, true) then bb = b end end)
  end
  if not bb then return nil end
  local out, found = {}, 0
  for _, g in ipairs(Diag.result_gems) do
    local data = {}
    local ok, res = pcall(function() return bb:GetData(FName(g[1]), data) end)
    if ok and res then
      local d = data
      pcall(function() d = data.outData or data end)
      local v = nil
      pcall(function() v = tonumber(d._dataInt) end)
      if v == 0 or v == 1 then out[g[2]] = (v == 1); found = found + 1 end -- -1 = not worked out yet
    end
  end
  return found == #Diag.result_gems and out or nil
end
-- When a level STARTS, mark the results as "not known yet" (-1), so the previous level's results can never be
-- read by mistake. Values 0 / 1 only appear once this level's results screen has worked them out.
-- How: read each value (the game hands back a complete result struct), set its number to -1 and write that back.
-- (Until 2026-11-27 the mod built the struct itself from 3 of its 5 fields and every write failed.) Then read it
-- again to make sure. Diag.results_reset_ok says whether this level's reset worked.
local function bb_get(b, key)
  local data = {}
  local ok, res = pcall(function() return b:GetData(FName(key), data) end)
  if not (ok and res) then return nil end
  local d = data
  pcall(function() d = data.outData or data end)
  return d
end
function Diag.reset_result_gems(AP)
  local n, verified, err = 0, 0, nil
  for _, b in ipairs(FindAllOf("TfbUIBlackboard") or {}) do
    pcall(function()
      if b:IsValid() and b:GetFullName():find("FrontendBlackboard", 1, true) then
        for _, g in ipairs(Diag.result_gems) do
          local d = bb_get(b, g[1])
          local ok, e = pcall(function()
            if d == nil then error("no value " .. g[1]) end
            d._dataInt = -1
            return b:UpdateData(FName(g[1]), d)
          end)
          if not ok then
            -- second way: let the game turn a text into a complete struct
            ok, e = pcall(function()
              local out = {}
              b:ConvertStringToBlackboardData("-1", out)
              local d2 = out.outData or out
              d2._dataInt = -1
              return b:UpdateData(FName(g[1]), d2)
            end)
          end
          if ok then n = n + 1
          elseif not err then
            -- the error came back as a function: try calling it, it may hand back the message
            local msg = tostring(e)
            if type(e) == "function" then
              local okm, m = pcall(e)
              msg = "function, calling it gave: " .. tostring(okm) .. " / " .. tostring(m)
            end
            err = msg
          end
          local after = bb_get(b, g[1])
          local v
          pcall(function() v = tonumber(after._dataInt) end)
          if v == -1 then verified = verified + 1 end
        end
      end
    end)
  end
  Diag.results_reset_ok = verified == #Diag.result_gems
  AP.log(string.format("[results] level start: %d result values reset, %d of %d confirmed%s", n, verified,
    #Diag.result_gems, err and (" (error: " .. err .. ")") or ""))
end
-- END-OF-LEVEL HOOKS (2026-11-27): the level-start reset of the results cannot be written (UpdateData fails), so
-- instead the mod watches the game's own end-of-level code. When one of these runs in a level, that level's results
-- are being worked out (Diag.eol_fresh). The end-of-level object also answers "which gems?" itself; that answer is
-- logged next to the results screen's, to see whether it can be used directly.
Diag.eol_functions = { "OnEndTriggered", "UpdateUI", "UpdateHasGemUI", "UpdateGemRequirementsUI",
  "UpdateLevelCompletion", "BP_UpdateUI", "BP_OnEndTriggered" }
Diag.rule_getters = { { "GetHasWumpaLowPctGem", "40% Fruit" }, { "GetHasWumpaMediumPctGem", "60% Fruit" },
  { "GetHasWumpaHighPctGem", "80% Fruit" }, { "GetHasCratesGem", "All Crates" },
  { "GetHasLowDeathsGem", "Deaths 3 or Fewer" }, { "GetHasCollectiblesGem", "Hidden Gem" } }
function Diag.eol_hooks(AP)
  if Diag.eol_hooked then return end
  Diag.eol_hooked = true
  local res = {}
  for _, fn in ipairs(Diag.eol_functions) do
    local ok = pcall(RegisterHook, "/Script/Lava.ObjectRules_SPEndOfLevel:" .. fn, function(self)
      local first = not Diag.eol_fresh
      Diag.eol_fresh = true
      pcall(function() Diag.eol_rules = self:get() end)
      Diag.eol_called = Diag.eol_called or {}
      if not Diag.eol_called[fn] then
        Diag.eol_called[fn] = true
        AP.log("[results] game ran end-of-level " .. fn .. (first and " (results of this level from now on)" or ""))
      end
    end)
    res[#res + 1] = fn .. "=" .. tostring(ok)
  end
  AP.log("[results] end-of-level hooks: " .. table.concat(res, " "))
end
function Diag.compare_rule_gems(AP, gems)
  local ru = Diag.eol_rules
  local ok = false
  pcall(function() ok = ru ~= nil and ru:IsValid() end)
  if not ok then AP.log("[results] compare: no end-of-level object seen in this level"); return end
  local parts, same = {}, true
  for _, g in ipairs(Diag.rule_getters) do
    local v = "?"
    pcall(function() v = tostring(ru[g[1]](ru)) end)
    local bbv = gems and tostring(gems[g[2]]) or "?"
    if v ~= bbv then same = false end
    parts[#parts + 1] = g[2] .. " " .. v .. "/" .. bbv
  end
  AP.log("[results] compare (end-of-level object / results screen): " .. table.concat(parts, ", ") ..
    (same and "  -> same" or "  -> DIFFERENT"))
end
function Diag.level_results(AP, name, bz, try)
  if not (AP.slot and name) then return end
  local gems = Diag.read_result_gems()
  if not gems then
    if try < 5 then
      ExecuteWithDelay(2000, function() ExecuteInGameThread(function() pcall(Diag.level_results, AP, name, bz, try + 1) end) end)
    else
      AP.log("[results] " .. name .. ": no gem results found on the results screen")
    end
    return
  end
  -- The results are only trusted once they are THIS level's: either the level-start reset worked, or the game's
  -- end-of-level code ran in this level (Diag.eol_fresh, set by the hooks below). Otherwise wait and try again.
  if not Diag.results_reset_ok and not Diag.eol_fresh then
    if try < 5 then
      ExecuteWithDelay(2000, function() ExecuteInGameThread(function() pcall(Diag.level_results, AP, name, bz, try + 1) end) end)
      return
    end
    AP.log("[results] warning: no sign that the results screen was worked out for this level; using them anyway")
  end
  pcall(Diag.compare_rule_gems, AP, gems)
  local got = {}
  for _, g in ipairs(Diag.result_gems) do
    if gems[g[2]] then got[#got + 1] = g[2]; if AP.check_gem then AP.check_gem(name, g[2], bz) end end
  end
  AP.log("[results] " .. name .. (bz and " (N. Verted)" or "") .. " gems this run: " .. (#got > 0 and table.concat(got, ", ") or "none"))
  pcall(Diag.level_nsane, AP, name, bz, gems, 1)
end
-- A tape whose ITEM was received shows as collected in the save, so in the level it starts "already collected" and
-- picking it up changes nothing we can see. On entering a level whose tape check is still to do, hide the received
-- tape for this run (save flag off). Back on the map Sync.enforce puts received items into the save again.
function Diag.prepare_level_tape(AP, key)
  if not (AP.slot and AP.server and key) then return end
  local name = Diag.key_to_name[key]
  local idx = name and Diag.level_index_by_norm[norm_name(name)]
  if not idx then return end
  local id = D.location_base + idx * 100 + D.kind.tape
  if not AP.server.missing[id] or (AP.sent and AP.sent[id]) then return end -- no tape check to do here
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then return end
  local has = false
  pcall(function() has = sm:GetLevelCompletionData(key).bHasVHSFlashbackCollectible == true end)
  if has then
    local ok = pcall(function() sm:SetHasVHSFlashbackCollectible(key, false) end)
    AP.log("[tape] " .. name .. ": received tape hidden for this run, so picking it up counts (" ..
      (ok and "done" or "FAILED") .. "; it comes back on the map)")
  end
end
-- N. SANELY PERFECT RELIC (all gems except the hidden one in one run, without dying). The game keeps it as one flag
-- per level in the save (bHasNSaneSkull) and switches it on at the finish. Like the tape: on Enter, a relic shown only
-- because its ITEM was received is hidden for the run (when its check is still to do); the flag at the start is
-- remembered; after the finish, flag on now but not at the start = earned in this run.
function Diag.nsane_location(name)
  local idx = name and Diag.level_index_by_norm[norm_name(name)]
  return idx and (D.location_base + idx * 100 + D.kind.nsane)
end
function Diag.prepare_level_nsane(AP, key)
  Diag.nsane_start = nil
  if not key then return end
  local name = Diag.key_to_name[key]
  if not (name and Diag.level_has_relic(key)) then return end
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then return end
  local has, deaths = false, nil
  pcall(function()
    local r = sm:GetLevelCompletionData(key)
    has = r.bHasNSaneSkull == true
    deaths = tonumber(r.DeathCount)
  end)
  local id = Diag.nsane_location(name)
  local todo = AP.slot and AP.server and id and AP.server.missing[id] and not (AP.sent and AP.sent[id])
  if has and todo then
    local ok = pcall(function() sm:SetHasNSaneSkull(key, false) end)
    if ok then has = false end
    AP.log("[nsane] " .. name .. ": received N. Sanely Perfect relic hidden for this run (" ..
      (ok and "done" or "FAILED") .. "; it comes back on the map)")
  end
  Diag.nsane_start = { key = key, name = name, had = has, deaths = deaths }
end
-- After the finish (called with this run's gem results). Reads the flag now and twice more a little later.
function Diag.level_nsane(AP, name, bz, gems, try)
  local st = Diag.nsane_start
  if bz or not (st and st.name == name) then return end
  try = try or 1
  local sm = FindFirstOf("LavaSaveManager")
  local now, deaths = false, nil
  pcall(function()
    local r = sm:GetLevelCompletionData(st.key)
    now = r.bHasNSaneSkull == true
    deaths = tonumber(r.DeathCount)
  end)
  local earned = now and not st.had
  if not earned and try < 3 then
    ExecuteWithDelay(3000, function() ExecuteInGameThread(function() pcall(Diag.level_nsane, AP, name, bz, gems, try + 1) end) end)
    return
  end
  -- cross-check with the rule: the four non-hidden gems this run and no deaths. (The death hook does not fire in
  -- this game, so deaths come from the save's DeathCount: it changed 0 -> 6 after a run with deaths; whether it is
  -- the last run or the best one is not known yet, so this is only a rough check.)
  local rule = gems and gems["40% Fruit"] and gems["60% Fruit"] and gems["80% Fruit"] and gems["All Crates"]
    and deaths == 0
  AP.log(string.format("[nsane] %s: N. Sanely Perfect %s (save flag at start %s, now %s; save deaths %s -> %s; " ..
    "rule says %s%s)", name, earned and "EARNED" or (st.had and "already had" or "not earned"), tostring(st.had),
    tostring(now), tostring(st.deaths), tostring(deaths), tostring(rule == true),
    (rule == true) == earned and "" or " -> DIFFERENT"))
  if earned and AP.check_nsane then AP.check_nsane(name) end
  Diag.nsane_start = nil
end
function Diag.level_tape(AP, name)
  if not (AP.slot and name) then return end
  for _, t in ipairs(FindAllOf("LavaFlashbackCollectible") or {}) do
    pcall(function()
      if not t:IsValid() then return end
      local st = tonumber(t:GetCurrentFlashbackCollectibleState())
      local start = Diag.tape_start_state
      AP.log("[results] " .. name .. " tape: state " .. tostring(st) .. " (at level start " .. tostring(start) .. ")")
      if st == 2 and start ~= 2 and AP.check_tape then AP.check_tape(name) end
      if st == 2 and start == 2 then AP.log("[results] tape was already marked collected when the level started: cannot tell this run") end
    end)
  end
end

function Diag.poll_level_end(AP)
  local a = Diag.level_end_actor
  if not a or Diag.level_end_reported then return end
  local ok, ended, key = false, false, nil
  pcall(function() ok = a:IsValid() end)
  if not ok then Diag.level_end_actor = nil; return end
  pcall(function() ended = a.LevelEnded == true end)
  if not ended then return end
  Diag.level_end_reported = true
  if Diag.probe_timetrial then
    pcall(Diag.tt_probe, AP, "finish")
    for _, ms in ipairs({ 3000, 8000 }) do
      ExecuteWithDelay(ms, function() ExecuteInGameThread(function() pcall(Diag.tt_probe, AP, "finish+" .. ms .. "ms") end) end)
    end
  end
  if Diag.probe_results then
    pcall(Diag.results_probe, AP, "at finish")
    for _, ms in ipairs({ 3000, 8000 }) do
      ExecuteWithDelay(ms, function() ExecuteInGameThread(function() pcall(Diag.results_probe, AP, "+" .. ms .. "ms") end) end)
    end
  end
  pcall(function() key = a.CurrentLevel:ToString() end)
  -- CurrentLevel came back EMPTY in the test, so fall back to the level the player entered from the map
  -- (remembered when Enter was pressed on a node: that is the level actually loaded, also with the shuffle on).
  if (not key or key == "") and Diag.entered_level then key = Diag.entered_level end
  local name = key and Diag.key_to_name[key]
  local bz = false
  pcall(function()
    local gs = StaticFindObject("/Script/Lava.Default__LavaGameBPLibrary")
    bz = gs:GetIsInBZMode(a) == true
  end)
  AP.log("[levelend] finished " .. tostring(key) .. " (" .. tostring(name) .. ")" .. (bz and " in N. Verted" or ""))
  -- LEVEL CLEAR from the finish line (2026-11-28; before, only the two intro levels: other clears were read from the
  -- save on the map). Reading the save failed after a reconnect in the middle of a level: during the pending re-sync
  -- save-read checks are dropped (old-save protection) and the re-sync then took the new clear out of the save.
  -- From here it counts as played, so it is held if the re-sync is still waiting. The save scan still finds clears
  -- too (bosses, and anything missed here); a check is only ever sent once. Not after a completed Time Trial run.
  if name and AP.check_clear and not Diag.tt_completed then AP.check_clear(name, bz) end
  -- (Time-trial relics: only from the game's "Time Trial completed" hook. A level-end fallback was removed on
--  2026-11-27: picking up the clock and dying cancels the Time Trial, and the normal run then looked like one.)
  if name then
    pcall(Diag.level_tape, AP, name)
    ExecuteWithDelay(3000, function() ExecuteInGameThread(function() pcall(Diag.level_results, AP, name, bz, 1) end) end)
  end
end
function Diag.reset_arrival_cutscenes(AP)
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then AP.log("[keys] F5: no save manager (load a save first)"); return end
  local names, seen = {}, {}
  for _, nd in ipairs(FindAllOf("LavaOverlandMapLocation") or {}) do
    pcall(function()
      if not nd:IsValid() then return end
      local c = nd.PlayerFirstArrivesCutscene:ToString()
      if c ~= "" and c ~= "None" and not seen[c] then
        seen[c] = true
        local before = "?"
        pcall(function() before = tostring(sm:GetHasSeenCinematic(FName(c))) end)
        sm:SetHasSeenCinematic(FName(c), false)
        names[#names + 1] = node_name(nd) .. ":" .. c .. "(was " .. before .. ")"
      end
    end)
  end
  -- Dimension entry / unlock cutscenes are stored per level instead ("has seen unlock cinematic").
  local unl = {}
  for _, key in pairs(D.game_keys) do
    pcall(function()
      if sm:GetHasSeenUnlockCinematic(FName(key)) then
        sm:SetHasSeenUnlockCinematic(FName(key), false)
        unl[#unl + 1] = key
      end
    end)
  end
  -- Guess other cinematic names (only names the save marks as SEEN are reset and listed).
  local guessed = {}
  for _, key in pairs(D.game_keys) do
    for _, pat in ipairs({ "Arrive%s", "Unlock%s", "Enter%s", "Intro%s", "%s", "Arrive_%s", "Unlock_%s", "OL_%s", "Map%s" }) do
      local nm = string.format(pat, key)
      pcall(function()
        if sm:GetHasSeenCinematic(FName(nm)) == true then
          sm:SetHasSeenCinematic(FName(nm), false)
          guessed[#guessed + 1] = nm
        end
      end)
    end
  end
  table.sort(guessed)
  AP.log("[keys] F5: other seen cinematics reset (" .. #guessed .. "): " .. table.concat(guessed, ", "))
  table.sort(unl)
  AP.log("[keys] F5: first-arrival cutscenes reset (" .. #names .. "): " .. table.concat(names, ", "))
  AP.log("[keys] F5: unlock cutscenes reset (" .. #unl .. "): " .. table.concat(unl, ", "))
end

function Diag.install(AP)
  Diag.AP = AP
  -- Seed settings: apply now if already loaded, and again whenever the client rewrites them.
  if AP.on_slot then
    AP.on_slot[#AP.on_slot + 1] = function(slot)
      Diag.apply_slot(slot)
      ExecuteInGameThread(function()
        pcall(Diag.apply_nverted_block, AP)
        if Diag.overlay_key then pcall(Diag.apply_level_overlay, AP, Diag.overlay_key, true) end
      end)
    end
  end
  if AP.slot then pcall(Diag.apply_slot, AP.slot) end
  -- The map object announces itself when it is created: remember it (no searching) and set up the map hooks.
  local okn, errn = pcall(NotifyOnNewObject, "/Script/Lava.LavaOverlandMapGameFlow", function(obj)
    Diag.gameflow = obj
    ExecuteWithDelay(500, function() ExecuteInGameThread(function()
      pcall(Diag.hook_camera, AP)
      if not Diag.panel_hooked then pcall(Diag.hook_panel, AP) end
      if Diag.auto_shuffle then pcall(Diag.hook_auto_shuffle, AP) end
    end) end)
    -- once the player has been placed on the map: open everything and load every island
    ExecuteWithDelay(Diag.map_ready_ms or 1500, function() ExecuteInGameThread(function() pcall(Diag.map_ready, AP) end) end)
    -- When the map is loaded straight from a save (not after a level), the game finishes setting the map up
    -- later, which undid the island loading and left paths undrawn. Run the camera trick and path drawing again.
    for _, ms in ipairs({ 4000, 8000 }) do
      ExecuteWithDelay(ms, function() ExecuteInGameThread(function()
        if not Diag.on_map() then return end
        pcall(Diag.open_everything, AP, true)
        if ms == 8000 and Diag.paths_unlock_call then
          local n = 0
          for _, p in ipairs(FindAllOf("LavaOverlandMapPath") or {}) do
            pcall(function() if p:IsValid() then p:Unlock(); n = n + 1 end end)
          end
          AP.log("[mapready] called the game's own path Unlock() on " .. n .. " paths")
        end
        if Diag.camera_world_trick and not Diag.auto_shuffle then pcall(Diag.load_worlds_via_camera, AP) end
        AP.log("[mapready] repeat pass at " .. ms .. " ms done")
      end) end)
    end
  end)
  Diag.map_notify_ok = okn
  -- LEVEL END (clear detection that does not rely on the save): every level has one finish-line actor
  -- (LD_LevelEnd_C) whose LevelEnded flag turns true when you finish. The game tells us when it is created;
  -- the 2 s watcher then only reads one flag. Used for the two intro levels, whose "completed" save flag the
  -- mod sets itself (see AP.intro_levels).
  -- (registered on the game's own C++ class: the Blueprint class is not loaded yet when the mod starts, and a
  --  notification on it never fired)
  local okle = pcall(NotifyOnNewObject, "/Script/Lava.LavaLevelEnd", function(obj)
    Diag.level_end_actor = obj
    Diag.level_end_reported = false
  end)
  AP.log("[diag] level-end notification: " .. tostring(okle))
  -- the tape object of a level: remember its state shortly after the level starts (to tell "collected in this
  -- run" from "already collected before")
  pcall(NotifyOnNewObject, "/Script/Lava.LavaFlashbackCollectible", function(obj)
    Diag.tape_start_state = nil
    ExecuteWithDelay(4000, function() ExecuteInGameThread(function()
      pcall(function() if obj:IsValid() then Diag.tape_start_state = tonumber(obj:GetCurrentFlashbackCollectibleState()) end end)
      AP.log("[results] tape at level start: state " .. tostring(Diag.tape_start_state))
    end) end)
  end)
  -- PROBE (new-save skip): log every game-flow object the game creates (one per level / menu / map), with the
  -- save state of the first levels at that moment. Read-only.
  pcall(NotifyOnNewObject, "/Script/Lava.LavaGameFlow", function(obj)
    ExecuteWithDelay(300, function() ExecuteInGameThread(function()
      local name = "?"
      pcall(function() name = obj:GetFullName() end)
      local st = {}
      pcall(function()
        local sm = FindFirstOf("LavaSaveManager")
        for _, k in ipairs({ "1-1", "1-2", "2-1" }) do
          local r = sm:GetLevelCompletionData(k)
          st[#st + 1] = k .. " unlocked=" .. tostring(r.bUnlocked) .. " completed=" .. tostring(r.bCompleted)
        end
      end)
      AP.log("[newsave] game flow created: " .. name .. " | " .. table.concat(st, "; "))
      if not name:find("LavaSPGameFlow", 1, true) and Diag.level_watch then
        -- left the level (map / menu): one last look, then stop watching
        pcall(Diag.watch_level_poll, AP, "leaving the level")
        Diag.level_watch = nil
      end
      if name:find("LavaSPGameFlow", 1, true) then
        Diag.eol_fresh, Diag.eol_rules, Diag.eol_called = false, nil, {}
        -- (no results reset: writing the results values never works (UpdateData fails, 2026-11-27); the
        --  end-of-level hooks tell when the results are this level's instead. reset_result_gems is kept, unused.)
        Diag.results_reset_ok = false
        Diag.tt_reported, Diag.tt_active, Diag.tt_completed = false, false, false
      end
      pcall(Diag.relic_hooks, AP)
      pcall(Diag.eol_hooks, AP)
      -- the save re-sync calls this first, so a clear made during the level visit is seen before it is compared
      AP.before_resync = function() pcall(Diag.watch_level_poll, AP, "before the save re-sync") end
      pcall(Diag.death_hooks, AP) -- death detection (DeathLink) is always on; its extra logging only with the probe
      if name:find("LavaSPGameFlow", 1, true) then
        pcall(Diag.watch_level_start, AP)
        ExecuteWithDelay(4000, function() ExecuteInGameThread(function() pcall(Diag.reset_lives_once, AP) end) end)
        ExecuteWithDelay(6000, function() ExecuteInGameThread(function() pcall(Diag.flush_effects, AP) end) end)
      end
      if Diag.death_probe then
        Diag.death_objs = nil
        if name:find("LavaSPGameFlow", 1, true) then
          ExecuteWithDelay(4000, function() ExecuteInGameThread(function() pcall(Diag.death_setup, AP) end) end)
        end
      end
      if Diag.probe_timetrial then
        pcall(Diag.tt_hooks, AP)
        -- level start: the save record of the level being entered, before the run (the rules exist after loading)
        if name:find("LavaSPGameFlow", 1, true) then
          ExecuteWithDelay(4000, function() ExecuteInGameThread(function()
            pcall(Diag.tt_probe, AP, "level start")
          end) end)
        end
      end
      -- AUTO SKIP: with an Archipelago seed active, a brand-new save does not play the intro levels. The mod marks
      -- Rude Awakening and N. Sanity Peak as COMPLETED (that is how the game knows the intro is done, so it does
      -- not send you back into Rude Awakening next time), then sends the game to the world map. The game is
      -- still loading at first, so the map request is repeated every 5 s until the map appears.
      if Diag.auto_skip_intro and AP.slot and name:find("/L134/", 1, true) then
        local sm, fresh = FindFirstOf("LavaSaveManager"), false
        pcall(function()
          fresh = not sm:GetLevelCompletionData("1-1").bCompleted or not sm:GetLevelCompletionData("1-2").bCompleted
        end)
        if fresh then
          pcall(function() sm:SetLevelComplete("1-1", true) end)
          pcall(function() sm:SetLevelComplete("1-2", true) end)
          Diag.new_save_spawn = true -- first map load: start on node 1-1 (see shuffle_apply)
          AP.log("[newsave] intro levels marked completed; going to the world map")
          Diag.skip_gen = (Diag.skip_gen or 0) + 1
          local g = Diag.skip_gen
          for i = 1, 6 do
            ExecuteWithDelay(i * 5000, function() ExecuteInGameThread(function()
              if Diag.skip_gen ~= g or Diag.on_map() then return end -- map reached (or a newer attempt)
              local ok, err = pcall(function() obj:LoadLevel(FName("L111_MASTER")) end)
              AP.log("[newsave] try " .. i .. ": LoadLevel('L111_MASTER') ok=" .. tostring(ok) .. " " .. tostring(err))
            end) end)
          end
        end
      end
    end) end)
  end)
  AP.log("[diag] map notification: " .. tostring(okn) .. (okn and "" or (" " .. tostring(errn))))
  local oks, sync = pcall(require, "sync")
  if oks then Diag.sync = sync else AP.log("[sync] module not loaded: " .. tostring(sync)) end
  local ok, err = pcall(RegisterKeyBind, Key.F9, function()
    ExecuteInGameThread(function()
      pcall(hook_level_end, AP)
      Diag.dump(AP, "F9")
    end)
  end)
  pcall(RegisterKeyBind, Key.F1, function() ExecuteInGameThread(function() pcall(Diag.obj_scan, AP) end) end)
  -- F2: TEST (does un-completing the intro levels send a loaded save back into Rude Awakening?)
  -- 1st press: Rude Awakening + N. Sanity Peak NOT completed, automatic intro skip OFF for this game session.
  -- 2nd press: both completed again, skip back on.
  pcall(RegisterKeyBind, Key.F2, function() ExecuteInGameThread(function()
    local sm = FindFirstOf("LavaSaveManager")
    if not (sm and sm:IsValid()) then AP.log("[keys] F2: no save manager"); return end
    Diag.intro_test = not Diag.intro_test
    local done = not Diag.intro_test
    pcall(function() sm:SetLevelComplete("1-1", done) end)
    pcall(function() sm:SetLevelComplete("1-2", done) end)
    Diag.auto_skip_intro = done
    AP.log("[keys] F2: intro levels completed=" .. tostring(done) .. ", automatic skip " .. (done and "ON" or "OFF"))
  end) end)
  -- F3: EXPERIMENT (new-save skip): from inside a level, ask the level's game flow to load the world map.
  -- Each press tries the next way of naming the map.
  pcall(RegisterKeyBind, Key.F3, function() ExecuteInGameThread(function() pcall(Diag.try_load_map, AP) end) end)
  -- F7: switch ALL locks off/on (test the shuffle on its own). Takes effect from the next node you walk onto.
  pcall(RegisterKeyBind, Key.F7, function() ExecuteInGameThread(function()
    Diag.locks_off = not Diag.locks_off
    AP.log("[keys] F7: locks " .. (Diag.locks_off and "OFF (nothing is locked)" or "ON"))
  end) end)
  pcall(hook_map_events, AP)
  -- F4: toggle the FULL node shuffle (all nodes rotated across dimensions, applied at map start-up).
  pcall(RegisterKeyBind, Key.F4, function() ExecuteInGameThread(function()
    pcall(function()
      Diag.hook_auto_shuffle(AP)
      Diag.auto_shuffle = not Diag.auto_shuffle
      AP.log("[keys] F4: full shuffle " .. (Diag.auto_shuffle and "ON" or "OFF"))
      if Diag.auto_shuffle then Diag.shuffle_apply(AP) else Diag.shuffle_undo(AP) end
    end)
  end) end)
  -- F5: REPLAY the "first arrival" cutscenes (e.g. entering Eggipus / Sn@xx for the first time) for testing.
  -- Marks every map node's first-arrival cinematic as NOT seen, in the game's memory (saved when the game saves).
  pcall(RegisterKeyBind, Key.F5, function() ExecuteInGameThread(function() pcall(Diag.reset_arrival_cutscenes, AP) end) end)
  pcall(RegisterKeyBind, Key.F6, function() ExecuteInGameThread(function() pcall(Diag.map_open_paths, AP) end) end)
  -- death / lives / Wumpa probe keys (see Diag.death_probe): only when the probe is on (Ctrl+K kills Crash!)
  if Diag.death_probe then
  local okk = pcall(RegisterKeyBind, Key.K, { ModifierKey.CONTROL }, function() ExecuteInGameThread(function() pcall(Diag.try_kill, AP, "K") end) end)
  pcall(RegisterKeyBind, Key.H, { ModifierKey.CONTROL }, function() ExecuteInGameThread(function() pcall(Diag.try_kill, AP, "H") end) end)
  pcall(RegisterKeyBind, Key.L, { ModifierKey.CONTROL }, function() ExecuteInGameThread(function() pcall(Diag.try_extra_life, AP) end) end)
  pcall(RegisterKeyBind, Key.W, { ModifierKey.CONTROL }, function() ExecuteInGameThread(function() pcall(Diag.try_wumpa, AP) end) end)
  AP.log("[death] test keys Ctrl+K / Ctrl+H / Ctrl+L / Ctrl+W: " .. tostring(okk))
  end
  AP.log("[diag] F9 keybind: " .. tostring(ok) .. (ok and "" or (" " .. tostring(err))))

  -- Every 2 s: retry the level-end hooks until the class has loaded, and watch deaths.
  local ok2, err2 = pcall(LoopAsync, 2000, function()
    ExecuteInGameThread(function()
      local t0 = Diag.now_ms()
      Diag.tick = (Diag.tick or 0) + 1
      -- Hook set-up retries (each failed try looks the game function up, which costs time): only on the
      -- map, or every 10 s as a fallback. The map notification also triggers them at once.
      -- (only on the map: retrying while in a menu or a level cost ~37 ms every 10 s = a stutter in levels;
      --  the map notification sets the hooks up as soon as the map exists)
      if Diag.on_map() or (not Diag.map_notify_ok and Diag.tick % 5 == 0) then
        if not level_end_hooked then pcall(hook_level_end, AP) end
        if Diag.auto_shuffle then pcall(Diag.hook_auto_shuffle, AP) end
        pcall(Diag.hook_camera, AP) -- the map-node hook is needed for the level overlay even with the shuffle off
        if not Diag.panel_hooked then pcall(Diag.hook_panel, AP) end
      end
      pcall(Diag.load_debug_state, AP)
      pcall(Diag.poll_level_end, AP)
      -- (text_test removed: finished experiment that read a file every 2 s)
      -- PERFORMANCE: everything below that searches for game objects only runs on the world map.
      -- Inside a level these searches (FindAllOf / FindFirstOf over every object) cost frame time for nothing.
      local on_map = Diag.on_map()
      if on_map and Diag.tick % 3 == 0 then Diag.top_last = nil; pcall(Diag.apply_top_text, AP) end -- safety net only
      -- Redraw the open level's outlines / "Left:" if its check state changed (save scan, new seed settings).
      -- Cheap: apply_level_overlay returns at once when nothing changed.
      -- Only while the cached panel is alive (inside a level there is no panel: no widget search every 2 s).
      if on_map and Diag.overlay_key and not Diag.lock_pending then
        local pc, alive = Diag.panel_cache, false
        if pc then pcall(function() alive = pc:IsValid() end) end
        if alive then pcall(Diag.apply_level_overlay, AP, Diag.overlay_key) end
      end
      pcall(Diag.apply_nverted_block, AP) -- cheap: only writes when the value is wrong
      if on_map and Diag.sync then pcall(Diag.sync.tick, AP) end -- save re-sync after a (re)connect
      pcall(Diag.poll_bz, AP)

      -- Save scan (43 save reads): on the map only. Level results are picked up as soon as you are back on the map.
      if on_map and (Diag.tick % 5 == 0 or Diag.scan_on_map_return) and AP.scan then
        Diag.scan_on_map_return = false
        pcall(AP.scan)
        -- gems / relics / tapes in the save follow RECEIVED items (after the scan has sent any new checks).
        -- Only when something can have changed: back from a level, or new items received (it costs ~25 ms).
        local nrec = 0
        for _ in pairs((AP.received and AP.received.collect) or {}) do nrec = nrec + 1 end
        if Diag.sync and Diag.sync.enforce and (Diag.after_level or nrec ~= Diag.enforced_count) then
          pcall(Diag.sync.enforce, AP)
          Diag.enforced_count = nrec
          Diag.after_level = false
        end
      end
      if not on_map then Diag.scan_on_map_return = true; Diag.after_level = true end
      if not on_map and Diag.death_probe then pcall(Diag.death_poll, AP) end
      if not on_map then pcall(Diag.watch_level_poll, AP, "in the level") end
      -- Death polling is OFF while we hunt the level-exit crash: it calls a method on a cached
      -- game-state object that can be mid-destruction when a level is torn down.
      if Diag.poll_deaths then
        local okd, e = pcall(check_deaths, AP)
        if not okd and not Diag.werr then Diag.werr = true; AP.log("[diag] death watcher error: " .. tostring(e)) end
      end
      local dt = Diag.now_ms() - t0
      if Diag.timing_on and dt >= 4 then
        AP.log(string.format("[time] background check took %.1f ms (%s)", dt, on_map and "on map" or "in a level"))
      end
    end)
    return false
  end)
  AP.log("[diag] watcher loop: " .. tostring(ok2) .. (ok2 and "" or (" " .. tostring(err2))))
end

return Diag
