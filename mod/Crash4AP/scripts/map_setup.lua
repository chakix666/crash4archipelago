-- MAP SET-UP: getting the world map ready each time it loads. Every level unlocked in the save, every path and spot open,
-- every island loaded, the story's cutscenes marked as seen, and waiting for the game on a slow start. Which level sits
-- where, and what runs when, is in map_shuffle.lua (Diag.map_ready). Part of the game-side mod; map_shuffle.lua loads it.
local D = require("generated_data")
local Diag = require("diag")
-- (This file's own names live in its own table, Setup; tests reach them through require("map_setup"). On the shared
-- table, for other files: Diag.load_worlds_via_camera, Diag.map_game_ready_gen, Diag.map_open_paths,
-- Diag.open_everything.)
local Setup = {}
local U = require("util")
local try, node_name = U.try, U.node_name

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
  -- every node closed: the map started the slow way (as when a save is loaded); the game finishes setting the map
  -- up a few seconds later and that hides the routes again, see the 4 s pass
  if nn >= 10 then Diag.slow_start_gen = Diag.map_gen end
end
-- The story's FIRST-ARRIVAL cinematics (e.g. "Arrive5-1", played the first time a node is reached) make no sense on
-- a shuffled map, and the game refills the level panel after one with the node's REAL level (5-1 showed Off Beat
-- instead of Jetboard Jetty). With a seed, every node's one is marked as
-- already seen in the save (SetHasSeenCinematic, the call the F5 test key undoes), so the game never plays it. Each
-- name is done once per save loaded (no game calls on later map loads).
Setup.skip_arrival_cinematics = true
Setup.arrival_marked = {} -- (emptied when another save may be loaded, core.lua)
function Setup.mark_arrival_cinematics_seen(AP, nodes)
  if not Diag.seed_mode() then return end
  local sm = Diag.save_manager()
  if not sm then return end
  local marked, names = 0, {}
  for _, nd in ipairs(nodes) do
    local c
    pcall(function() if nd:IsValid() then c = nd.PlayerFirstArrivesCutscene:ToString() end end)
    if c and c ~= "" and c ~= "None" and not Setup.arrival_marked[c] then
      Setup.arrival_marked[c] = true
      local seen = false
      pcall(function() seen = sm:GetHasSeenCinematic(FName(c)) == true end)
      if not seen and pcall(function() sm:SetHasSeenCinematic(FName(c), true) end) then
        marked = marked + 1
        names[#names + 1] = c
      end
    end
  end
  if marked > 0 then
    table.sort(names)
    AP.log("[cinematic] first-arrival cinematics marked as seen (" .. marked .. "): " .. table.concat(names, ", "))
  end
end
-- Empties one of the lists in every node's "cull activation" part. Returns what was done, for the log.
local function empty_lists(nodes, list_name, entries)
  local emptied, total, err = 0, 0, nil
  for _, nd in ipairs(nodes) do
    pcall(function()
      if not nd:IsValid() then return end
      local list, count = nd.CullComponent[list_name], 0
      pcall(function() count = list:GetArrayNum() end)
      total = total + count
      if count > 0 then
        local ok, e = pcall(function() list:Empty() end)
        if ok then emptied = emptied + 1 else err = e end
      end
    end)
  end
  return string.format("%d nodes (" .. entries .. ")%s", emptied, total, err and (" error: " .. tostring(err)) or "")
end
function Setup.load_all_islands(AP, standing)
  local t0, n = Diag.now_ms(), 0
  local nodes = FindAllOf("LavaOverlandMapLocation") or {}
  -- KEEP ISLANDS LOADED: each node's "cull activation" part has a list of islands to SWITCH OFF when you arrive
  -- there (CullVolumesToDeactivate). That is why an island you were not on disappeared when you moved away.
  -- Empty that list on every node, so arriving anywhere never unloads anything. (Only the map's own nodes are
  -- changed, in memory; levels are not affected.)
  if Diag.keep_islands then
    AP.log("[islands] emptied the 'switch off' list on " .. empty_lists(nodes, "CullVolumesToDeactivate", "%d entries in total"))
  end
  if Setup.skip_arrival_cinematics then U.guard(Setup.mark_arrival_cinematics_seen, AP, nodes) end
  local order = {}
  for _, nd in ipairs(nodes) do
    pcall(function() if nd:IsValid() then nd:PreArrive(false); n = n + 1; order[#order + 1] = node_name(nd) end end)
  end
  AP.log("[islands] load order: " .. table.concat(order, " "))
  if standing then pcall(function() standing:PreArrive(false) end) end
  -- KEEP ISLANDS LOADED, step 2 (emptying the "switch off" lists alone is not enough): the node part also has a
  -- master list of ALL islands it controls (CullVolumes); with its activation type it probably switches off
  -- every listed island that is not its own. Now that every island has been switched on above, empty that
  -- master list too, so later arrivals cannot switch anything off.
  if Diag.keep_islands then
    local types, seen = {}, {}
    for _, nd in ipairs(nodes) do
      pcall(function()
        local t = nd:IsValid() and tostring(nd.CullComponent.CullActivationType)
        if t then types[t] = (types[t] or 0) + 1 end
      end)
    end
    for t, c in pairs(types) do seen[#seen + 1] = t .. " x" .. c end
    AP.log("[islands] emptied the master island list on " .. empty_lists(nodes, "CullVolumes", "%d entries") ..
      "; activation types: " .. table.concat(seen, ", "))
  end
  AP.log(string.format("[mapready] loaded the islands of %d nodes in %.0f ms", n, Diag.now_ms() - t0))
end
-- KEEP ISLANDS: an island STAYS loaded when the map starts while the
-- node you stand on points (shuffle) at a level of that island. At that moment the map's camera controller
-- (BP_L111_CameraInfluencer) "arrives" at the node and loads the world of the node's level. So: point the node
-- you stand on at one level of each dimension in turn, let the camera controller "arrive" each time, then put
-- the real level back and arrive once more so the camera ends up in the right place.
Setup.world_keys = { "1-1", "2-1", "3-1", "4-1", "5-1", "6-1", "7-1", "8-1", "9-1", "10-1" }
function Diag.load_worlds_via_camera(AP)
  local inf = FindFirstOf("BP_L111_CameraInfluencer_C")
  local node = Diag.current_node()
  if not (inf and inf:IsValid() and node) then AP.log("[islands] camera trick: no camera controller or node"); return end
  local real = node_name(node)
  local t0, n = Diag.now_ms(), 0
  Setup.cam_bypass = true -- our own arrival hook must ignore these calls
  for _, key in ipairs(Setup.world_keys) do
    pcall(function()
      node.TargetLevel.RowName = FName(key)
      inf:ArrivedAtLocation(node)
      n = n + 1
    end)
  end
  pcall(function() node.TargetLevel.RowName = FName(real) end)
  pcall(function() inf:ArrivedAtLocation(node) end)
  Setup.cam_bypass = false
  AP.log(string.format("[islands] camera trick: loaded %d worlds via the camera controller in %.0f ms (back on %s)",
    n, Diag.now_ms() - t0, real))
end
-- NEW SAVES: the map only keeps the islands of dimensions whose levels the save calls "unlocked". Unlock every
-- level in the save (in memory; kept when the game saves). This does NOT mark anything completed. The game call
-- is slow (~28 ms), so it is spread out, one level every 40 ms, and only levels still locked are touched.
-- Afterwards the island loading and path drawing are run again.
function Setup.unlock_all_levels(AP)
  local sm = Diag.save_manager()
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
    U.later(i * 40, function()
      pcall(function() Diag.save_manager():SetLevelUnocked(key, true) end) -- (asked for each time: the crash rule)
      if i == #todo then
        U.guard(Diag.open_everything, AP)
        if Diag.camera_world_trick and not Diag.auto_shuffle then U.guard(Diag.load_worlds_via_camera, AP) end
        AP.log("[mapready] all levels unlocked; islands and paths refreshed")
      end
    end)
  end
end
-- MAP START LINE: one line per map start says whether the game opened the map late (a slow start: the mod then
-- waits for it, Setup.open_when_game_ready) and where the player came from. Levels the mod unlocked in the save never
-- had their "unlock cinematic" marked seen (Get/SetHasSeenUnlockCinematic): they are marked seen here, so the map
-- has nothing to show.
-- came_from: text about the level the player comes from, or nothing (map_shuffle.lua, Map.came_from)
function Setup.unlock_cinematics_check(AP, came_from)
  local sm = Diag.save_manager()
  if not sm then return end
  local unseen = {}
  for _, lv in ipairs(D.levels) do
    local key = D.game_keys[lv.name]
    local seen = true
    if key then pcall(function() seen = sm:GetHasSeenUnlockCinematic(FName(key)) == true end) end
    if not seen then unseen[#unseen + 1] = key end
  end
  local slow = Diag.slow_start_gen == Diag.map_gen
  AP.log("[mapstart] " .. (slow and "SLOW start" or "normal start") .. (came_from or "") ..
    "; levels whose unlock cinematic is not seen: " .. #unseen ..
    (#unseen > 0 and (" (" .. table.concat(unseen, " ") .. ")") or ""))
  if Diag.seed_mode() and #unseen > 0 then
    local n = 0
    for _, key in ipairs(unseen) do
      if pcall(function() sm:SetHasSeenUnlockCinematic(FName(key), true) end) then n = n + 1 end
    end
    AP.log("[mapstart] marked " .. n .. " unlock cinematics as seen")
  end
  return slow, unseen
end
-- SLOW STARTS: sometimes the game opens the map LATE (normally every node is open 1.5 s into the map). If the mod
-- opened everything itself first (open_everything sets each node's and path's "unlocked" flag), the game would find
-- every path already unlocked and draw none (no routes). So the mod waits until the game has opened the map itself
-- (fewer than 10 nodes still closed), checking every 250 ms, for at most 10 s, and only then opens what is left.
function Setup.count_closed_nodes()
  local closed = 0
  for _, nd in ipairs(FindAllOf("LavaOverlandMapLocation") or {}) do
    pcall(function() if nd:IsValid() and not nd.bUnlocked then closed = closed + 1 end end)
  end
  return closed
end
function Setup.open_when_game_ready(AP)
  local gen = Diag.map_gen
  local first = Setup.count_closed_nodes()
  -- (a new save's first map: only its 10 flashback nodes are closed, the game has opened the rest: not slow)
  local slow = first >= 20
  if slow then Diag.slow_start_gen = gen end
  local function try_start(waited)
    if Diag.map_gen ~= gen or Diag.leaving_map or not Diag.on_map() then return end
    local closed = waited == 0 and first or Setup.count_closed_nodes()
    -- ready: the game has opened most of the nodes (fewer than 10 closed, or at most half of those closed at first:
    -- on a new save's first map 10 flashback nodes stay closed; waiting for them took the whole 10 s)
    if slow and closed >= 10 and closed > first / 2 and waited < (Diag.map_open_wait_max_ms or 10000) then
      if waited == 0 then
        AP.log("[mapready] waiting for the game to open the map itself (" .. closed .. " nodes closed)")
      end
      U.later(250, try_start, waited + 250)
      return
    end
    if waited > 0 then
      AP.log("[mapready] the game opened the map after " .. waited .. " more ms (" .. closed .. " nodes still closed)")
    end
    Diag.map_game_ready_gen = gen
    U.guard(Diag.open_everything, AP)
    -- (on a slow start the islands were loaded before the game had set the map up, and a new save's first map
    -- would miss them until a level was played: load them again now that it has)
    if waited > 0 and Diag.uncull_all then
      U.guard(Setup.load_all_islands, AP, Diag.current_node())
      AP.log("[mapready] islands loaded again after a slow start (the game has set the map up)")
    end
  end
  try_start(0)
end

-- (a developer tool: open every path, and write each one down)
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

return Setup
