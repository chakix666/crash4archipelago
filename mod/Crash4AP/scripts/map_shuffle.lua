-- MAP: the level shuffle on the map nodes (shuffle_apply, the arrival / Enter hooks in hook_camera), blanking locked
-- nodes, which node you are on, and loading every island / opening every path when the map loads. Part of the
-- game-side mod; core.lua loads it.
local D = require("generated_data")
local Diag = require("diag")
-- (This file's own names live in its own table, Map; only the names other files use stay on the
-- shared Diag table: Diag.arrive_clock, Diag.blank_node, Diag.blanked_now, Diag.current_node, Diag.entry_for,
-- Diag.forget_map_objects, Diag.hook_auto_shuffle, Diag.hook_camera, Diag.hook_map_events, Diag.load_worlds_via_camera,
-- Diag.map_game_ready_gen, Diag.map_open_paths, Diag.map_ready, Diag.node_keys, Diag.on_map, Diag.open_everything,
-- Diag.open_when_game_ready, Diag.shuffle_apply, Diag.shuffle_undo, Diag.t_arrive. Tests reach the rest through
-- require("map_shuffle").)
local Map = {}
local U = require("util")
local try, text_of, norm_name, val, valid, node_name = U.try, U.text_of, U.norm_name, U.val, U.valid, U.node_name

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
    local w = (Map.shuffle_mode == "world") and e.orig:match("^(%d+)%-") or "all"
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
      -- After some levels the map starts the slow way (as when a save is loaded: the player first stands on
      -- FBNode_01 and is put on a node 2-4 s later); a fixed short hold would be over by then, and the game would
      -- find the played level on its own node. So the hold lasts until the game has put the player on a level node
      -- (an arrival after the hold began), at least 1.5 s and at most 8 s.
      local t0 = Diag.now_ms()
      Map.arrive_key = nil
      AP.log("[hold] start-up hold begins: nodes hold the seed's levels until the player is placed")
      local function placed()
        return Diag.t_arrive ~= nil and Diag.t_arrive > t0 and Map.arrive_key ~= nil
          and Map.arrive_key:match("^%d+%-") ~= nil
      end
      local function hold_over(waited)
        -- (the map may be gone, a level entered during the hold: the kept nodes are not touched then)
        if Diag.leaving_map or not Diag.on_map() then AP.log("[hold] start-up hold ended: the map was left"); return end
        if not placed() and waited < (Diag.startup_hold_max_ms or 8000) then
          ExecuteWithDelay(250, function() ExecuteInGameThread(function() hold_over(waited + 250) end) end)
          return
        end
        AP.log(string.format("[hold] start-up hold over after %d ms: %s", waited, placed()
          and ("the player was placed on node " .. Map.arrive_key) or "not placed yet, gave up waiting"))
        if Diag.auto_shuffle then
          pcall(rest_all)
          AP.log("[shuffle] start-up hold over, nodes resting on real levels")
          -- Nudge the camera controller to recompute from the node the player stands on (now real).
          pcall(function()
            local mover = FindFirstOf("LavaOverlandMapMover")
            local inf = FindFirstOf("BP_L111_CameraInfluencer_C")
            if not (mover and mover:IsValid() and inf and inf:IsValid()) then AP.log("[cam] nudge: no mover/influencer"); return end
            local p = mover:K2_GetActorLocation()
            -- The node you stand on: the nearest of ALL map nodes. (Before only the shuffled nodes were
            -- searched; bosses are not shuffled, so standing on Stage Dive (2-BOSS) the camera was told you stood
            -- on its neighbour 2-3, and walking onto 2-3 the first time made the camera jump.)
            local best, bestd
            for _, nd in ipairs(FindAllOf("LavaOverlandMapLocation") or {}) do
              pcall(function()
                if nd:IsValid() then
                  local q = nd:K2_GetActorLocation()
                  local dd = (q.X - p.X) ^ 2 + (q.Y - p.Y) ^ 2 + (q.Z - p.Z) ^ 2
                  if not bestd or dd < bestd then best, bestd = nd, dd end
                end
              end)
            end
            -- its shuffle entry, if it has one (bosses and flashback nodes have none: nothing to hold for them)
            local beste
            local best_name = best and try(function() return best:GetFullName() end)
            for _, e in ipairs(list) do
              pcall(function() if e.node:IsValid() and e.node:GetFullName() == best_name then beste = e end end)
            end
            if best then
              Map.cam_bypass = true
              local okn, errn = pcall(function() inf:ArrivedAtLocation(best) end)
              Map.cam_bypass = false
              AP.log("[camfix] nudge ArrivedAtLocation on " .. tostring(beste and beste.orig or node_name(best)) .. " ok=" .. tostring(okn) .. " " .. tostring(errn))
              -- Also ask that node to load ("un-cull") its own island: after coming back from a shuffled level
              -- the island of the node you stand on sometimes stayed unloaded.
              -- LOAD EVERY ISLAND: the game picks which island to show from the level you just played, so
              -- after a shuffled level the wrong island was loaded. Ask every node to load its island, then
              -- the node you stand on last.
              if Diag.uncull_all then pcall(Map.load_all_islands, AP) end
              local okp, errp = pcall(function() best:PreArrive(false) end)
              AP.log("[camfix] PreArrive on " .. tostring(beste and beste.orig or node_name(best)) .. " ok=" .. tostring(okp) .. " " .. tostring(errp))
              -- The node we stand on keeps its SHUFFLED level (the panel/loader read it when selecting)
              -- until the player leaves it. Wait for the camera to settle first.
              -- The camera nudge above makes the game refill the panel from the node's REAL level (back from The
              -- Crate Escape on node 3-2 it said "Hook, Line, and Sinker"), and the shuffled one is only put back
              -- 1.2 s later. So once it is back, the node's own "hovered" event asks the game to fill the panel again
              -- (from the shuffled level). The node is kept by name, not as an object, across the wait (the crash
              -- rule).
              local held_path = beste and U.path_of(beste.node)
              local held_orig, held_new = beste and beste.orig, beste and beste.new
              ExecuteWithDelay(1200, function() ExecuteInGameThread(function()
                if held_path and Diag.auto_shuffle then
                  Map.hold(AP, held_path, held_orig, held_new, "after the start-up hold")
                end
              end) end)
            end
          end)
        end
      end
      ExecuteWithDelay(Diag.startup_hold_ms or 1500, function() ExecuteInGameThread(function()
        hold_over(Diag.startup_hold_ms or 1500)
      end) end)
    else
      rest_all()
    end
  end
  AP.log("[shuffle] applied to " .. count .. " nodes" .. (Diag.cam_invert and " (resting on real levels)" or ""))
end

-- THE CRASH RULE for the map: objects kept from one map to the next (the shuffle list, the held node, the map flow,
-- the level panel) crash the game when the next map's start-up checks them with IsValid(), which itself reads the
-- deleted object (after the main menu and a new save the memory is reused). So the moment a level or menu starts (its
-- game flow is created), every object kept from the map is dropped WITHOUT touching it.
-- The panel's text of the spot you stood on is forgotten too. Walking off a spot does that as well, but a level can be
-- started from Level Stats while you stand on a LOCKED spot: back on the map you are put on another spot, whose panel
-- would still say "Locked: ..." with the name of the old one.
function Map.forget_panel_text()
  Diag.lock_pending, Diag.cur_lock_top, Diag.cur_lock_name, Diag.cur_lock_msg = false, nil, nil, nil
  Diag.lock_title, Diag.title_last, Diag.top_text, Diag.top_last, Diag.top_empty = nil, nil, nil, nil, false
  Diag.overlay_key, Diag.overlay_done_key = nil, nil
  Diag.node_gen = (Diag.node_gen or 0) + 1 -- (stops the delayed re-writes of the old text)
end
function Diag.forget_map_objects()
  if Diag.lock_pending and Diag.AP then
    Diag.AP.log("[panel] level started from a locked spot: '" .. tostring(Diag.cur_lock_name) .. "' forgotten")
  end
  Map.forget_panel_text()
  shuffle_state = nil
  Map.held = nil
  Diag.gameflow_path = nil
  Diag.panel_path = nil
  Diag.ov_cache = nil
  Diag.blanked_now = nil
  pcall(function() require("util").drop_all() end) -- (kept widgets: util.lua)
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
Map.shuffle_mode = "all"
local auto_hooked = {}
local AUTO_PATHS = {
  "/UserInterfaceSPProduction/Menus/Widgets/OverlandMap/UI_SP_OverlandMapTooltipOverlay.UI_SP_OverlandMapTooltipOverlay_C:Construct",
  "/UserInterfaceSPProduction/Menus/Widgets/OverlandMap/UI_SP_Map_Level_Info.UI_SP_Map_Level_Info_C:Construct",
  -- earlier map start-up states (Blueprint); log when they fire relative to the shuffle
  "/L111/Blueprints/State_OLMap_DefaultState.State_OLMap_DefaultState_C:BP_Enter",
  "/L111/Blueprints/State_OLMap_GrabPlayer.State_OLMap_GrabPlayer_C:BP_Enter",
}

Map.unlock_shown = true -- nodes rest on their REAL level; shuffled level only right after arrival
Map.cam_delay_ms = 600
local cam_hooked = false
function Diag.entry_for(node)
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
Map.blanked_orig = {} -- node full name -> its real level key, while we have blanked its row to "Locked"
function Diag.node_keys(node)
  local e = Diag.entry_for(node)
  if e then return e.orig, e.new end
  local k = node_name(node)
  if k == "Locked" then
    local fn
    pcall(function() fn = node:GetFullName() end)
    k = (fn and Map.blanked_orig[fn]) or k
  end
  return k, k
end
-- Blank a node's level row ("Locked" = no level, Enter does nothing) until the player leaves it.
Diag.blanked_now = nil -- { node = ..., row = real row }
function Diag.blank_node(node, row)
  pcall(function() Map.blanked_orig[node:GetFullName()] = row end)
  node.TargetLevel.RowName = FName("Locked")
  Diag.blanked_now = { path = U.path_of(node), row = row } -- (by name: the crash rule)
end
function Map.restore_blanked(AP)
  local b = Diag.blanked_now
  Diag.blanked_now = nil
  if not b then return end
  local bn = b.path and U.find(b.path)
  if bn then pcall(function() bn.TargetLevel.RowName = FName(b.row) end) end
end
-- Are we on the world map? The game TELLS us when the map object is created (NotifyOnNewObject, set up in
-- install), so normally no search is needed at all. Searching for it cost ~50 ms inside a level (the
-- lag spike every 10 s). The search below is only a fallback if that notification could not be set up.
-- LEAVING THE MAP (a crash when Enter on a level came 4 s after arriving, just as the map's 4 s pass redraws every
-- path and moves the camera). From Enter on an open level until the next game flow,
-- the mod counts as "not on the map": the map passes, the feed and the items panel leave the map alone (the feed and
-- the panel let go of it without touching it). If no level loads within LEAVING_MAP_MS, the map is back.
Map.LEAVING_MAP_MS = 10000
function Map.leaving_map_start(AP)
  Diag.leaving_map = Diag.now_ms()
  AP.log("[map] entering a level: the mod leaves the map alone from now on")
  ExecuteWithDelay(Map.LEAVING_MAP_MS, function() ExecuteInGameThread(function()
    if Diag.leaving_map and Diag.now_ms() - Diag.leaving_map >= Map.LEAVING_MAP_MS - 100 then
      Diag.leaving_map = nil
      AP.log("[map] no level loaded after Enter: back on the map")
    end
  end) end)
end
-- The map's game flow, kept by NAME (asking a deleted object IsValid() can crash, docs/FINDING_HOOKS.md). Found by name
-- while the map exists.
function Diag.map_flow()
  local gf = U.find(Diag.gameflow_path)
  if not gf then Diag.gameflow_path = nil end
  return gf
end
local function search_map_flow()
  local gf = FindFirstOf("LavaOverlandMapGameFlow")
  local ok = false
  if gf then pcall(function() ok = gf:IsValid() end) end
  if not ok then return nil end
  Diag.gameflow_path = U.path_of(gf)
  return gf
end
function Diag.on_map()
  if Diag.leaving_map then return false end
  if Diag.map_flow() then return true end
  if Diag.map_notify_ok then return false end
  Map.on_map_tick = (Map.on_map_tick or 0) + 1
  if Map.on_map_tick % 5 ~= 1 then return false end
  return search_map_flow() ~= nil
end
function Diag.current_node()
  local gf = Diag.map_flow() or search_map_flow()
  local node
  pcall(function() node = gf:GetCurrentLocation() end)
  local valid = false
  if node then pcall(function() valid = node:IsValid() end) end
  return valid and node or nil
end

-- AFTER A MAP CUTSCENE (e.g. "Forward_6B", class OLMap_CinematicController_C: the camera travels along a route to a
-- new node). A node shows its shuffled level only for a short window after the player arrives (the arrival hook);
-- a cutscene makes the game read the node's row AFTER it ends, when it is back on the node's REAL level, so the panel
-- showed the real level and Enter started it (GitHub issue #16). So when a map cutscene ends, the node the player
-- stands on holds its shuffled level (like after the start-up hold: until the player leaves it) and is asked to
-- fill the panel again. Locked nodes are left alone (their own blank row stays).
function Diag.after_map_cinematic(AP, name)
  if not (Diag.auto_shuffle and Diag.on_map()) then return end
  local node = Diag.current_node()
  local e = node and Diag.entry_for(node)
  if not e then return end
  if Diag.is_node_locked(e.orig, e.new) then return end
  local row = node_name(node)
  local okh = Map.hold(AP, U.path_of(node), e.orig, e.new, "after " .. tostring(name))
  AP.log("[cinematic] after " .. tostring(name) .. ": node " .. e.orig .. " (row was " .. tostring(row) ..
    ") holds its shuffled level " .. e.new .. " until you move; panel refilled: " .. tostring(okh))
end

-- The end of the short window after arriving at a node: the node goes back to the level it rests on (`rest`).
-- A LOCKED node keeps its blank row (an entry cutscene reads the row late; it must still find nothing).
-- A HELD node keeps its shuffled level (a map cutscene that ended inside the window held it).
function Map.after_arrival_wait(AP, e, rest, locked_here)
  if Diag.leaving_map or not Diag.on_map() then return end -- (the map is going: the node is not touched)
  if Map.held and Map.held.orig == e.orig then
    AP.log("[cam] node " .. e.orig .. " is held: its shuffled level stays (not put back to " .. tostring(rest) .. ")")
    return
  end
  local alive = false
  pcall(function() alive = e.node:IsValid() end)
  if alive and Diag.auto_shuffle and not locked_here then
    pcall(function() e.node.TargetLevel.RowName = FName(rest) end)
  end
end

-- HOLD a node on its shuffled level until the player leaves it (Map.held, by NAME: the crash rule), and ask it to
-- fill the panel again. Only one node is held at a time: a node held before is put back on its real level first.
-- Returns whether the panel refill call worked.
function Map.hold(AP, path, orig, new, why)
  local old = Map.held
  if old and old.path ~= path then
    local on = old.path and U.find(old.path)
    if on then pcall(function() on.TargetLevel.RowName = FName(old.orig) end) end
    AP.log("[hold] " .. old.orig .. " back to its real level (" .. tostring(why) .. ": " .. orig .. " is held now)")
  end
  local nd = path and U.find(path)
  if not nd then Map.held = nil; return false end
  pcall(function() nd.TargetLevel.RowName = FName(new) end)
  Map.held = { path = path, orig = orig, new = new }
  AP.log("[shuffle] standing on " .. orig .. ": holding shuffled level " .. new .. " until you move")
  local okh, errh = pcall(function() nd:OnLocationHovered() end)
  AP.log("[hold] " .. tostring(why) .. ": asked node " .. orig .. " to refill the panel (" .. new .. ") " ..
    (okh and "ok" or ("FAILED: " .. tostring(errh))))
  return okh
end

-- The game refuses to load a level whose save entry is still locked (its dimension was never reached): unlock the one
-- about to be shown, in memory, with the game's own setter (spelled "SetLevelUnocked" there). Once per level and game
-- session (~28 ms).
function Map.unlock_entry(AP, show)
  local ok, err = pcall(function()
    Map.unlocked_rows = Map.unlocked_rows or {}
    if show ~= "Locked" and not Map.unlocked_rows[show] then
      Diag.save_manager():SetLevelUnocked(show, true)
      Map.unlocked_rows[show] = true
    end
  end)
  AP.log("[cam] unlock save entry " .. show .. " ok=" .. tostring(ok) .. " " .. tostring(err))
end

-- THE LEVEL ENTER STARTS is not read from the spot when you press it: the game writes the spot's level on a UI
-- blackboard ("map-levelRowName") when you arrive, and Enter uses that. It cannot be written from Lua
-- (docs/FINDING_HOOKS.md), only read.
function Map.enter_key()
  local key
  for _, b in ipairs(FindAllOf("TfbUIBlackboard") or {}) do
    pcall(function()
      if key or not b:IsValid() then return end
      local data = {}
      if b:GetData(FName("map-levelRowName"), data) then
        local text = (data.outData or data)._dataString
        text = type(text) == "string" and text or text:ToString()
        if text ~= "" then key = text end
      end
    end)
  end
  return key
end

-- The spot you stand on just got another level (it opened): let the game read it again, with its own steps, one after
-- the other until Enter would start that level. When none helps, the panel says to walk off the spot and back.
Map.enter_steps = {
  { "PathToLocation", function(node) Diag.map_flow():PathToLocation(node) end }, -- (walk to where you are)
  { "Depart and Arrive", function(node) node:Depart(); node:Arrive() end },
}
function Map.refresh_enter(AP, path, shown, i)
  i = i or 1
  if Diag.leaving_map or not Diag.on_map() then return end
  local node = Diag.current_node()
  if not node or U.path_of(node) ~= path then return end -- (walked on: the next arrival does it)
  local key = Map.enter_key()
  if key == shown then return AP.log("[lock] Enter starts " .. shown .. " now (after " .. (i - 1) .. " steps)") end
  local step = Map.enter_steps[i]
  if not step then
    AP.log("[lock] Enter would still start " .. tostring(key) .. ": the panel says to walk off and back")
    Diag.top_text = "Now open! Step off and back on to play it"
    return pcall(Diag.apply_top_text, AP)
  end
  AP.log("[lock] Enter would start " .. tostring(key) .. ", not " .. shown .. ": trying " .. step[1]) -- (should it crash)
  local ok, err = pcall(step[2], node)
  if not ok then AP.log("[lock] " .. step[1] .. " FAILED: " .. tostring(err)) end
  ExecuteWithDelay(1500, function() ExecuteInGameThread(function() Map.refresh_enter(AP, path, shown, i + 1) end) end)
end

-- THE LOCK OF THE SPOT YOU STAND ON, looked at again every 2 s (core.lua's watcher). The arrival hook decides it once, so
-- without this an item that arrives while you stand there would only count after walking off the spot and back.
--   still locked: the "Requires: ..." line is written again when its numbers changed;
--   open now:     the spot gets its level, as a spot held after a map cutscene does, and the panel shows it.
-- Not while Level Stats is open over the map: the panel would be drawn behind it (done as soon as it is closed).
function Diag.lock_refresh(AP)
  if not (Diag.lock_pending and Diag.seed_mode()) or Diag.leaving_map then return end
  if Diag.journal_showing and Diag.journal_showing() then return end
  local node = Diag.current_node()
  if not node then return end
  local orig, shown = Diag.node_keys(node)
  if not (orig and orig:match("^%d+%-")) then return end
  if Diag.is_node_locked(orig, shown) then
    local before = Diag.cur_lock_top
    Diag.cur_lock_msg = Diag.lock_message(orig, shown)
    if Diag.cur_lock_top ~= before then
      AP.log("[lock] node " .. orig .. ": now " .. tostring(Diag.cur_lock_top))
      pcall(Diag.write_lock_text, AP)
    end
    return
  end
  AP.log("[lock] node " .. orig .. ": " .. shown .. " opened while you stand on it") -- (should this ever crash)
  Map.forget_panel_text() -- (also stops the delayed steps of the arrival, which still say "locked")
  Map.restore_blanked(AP)
  Map.unlock_entry(AP, shown)
  pcall(function() node.bUnlocked = true end)
  Map.hold(AP, U.path_of(node), orig, shown, "opened")
  Diag.refill_panel(AP, shown)
  Map.refresh_enter(AP, U.path_of(node), shown)
end

function Diag.hook_camera(AP)
  if cam_hooked then return end
  local base = "/L111/Blueprints/BP_L111_CameraInfluencer.BP_L111_CameraInfluencer_C:"
  local any = false
  for _, fn in ipairs({ "ArrivedAtLocation", "PlayerLeftLocation" }) do
    local body = function(self, loc)
      if Map.cam_bypass then return end
      if fn == "PlayerLeftLocation" then Diag.overlay_key = nil; Diag.overlay_done_key = nil; Diag.lock_pending = false; Diag.cur_lock_top = nil; Diag.cur_lock_name = nil; Diag.node_gen = (Diag.node_gen or 0) + 1; pcall(Diag.clear_top, AP) end
      if fn == "PlayerLeftLocation" and Map.held then
        local h = Map.held
        Map.held = nil
        local hn = h.path and U.find(h.path)
        if hn then pcall(function() hn.TargetLevel.RowName = FName(h.orig) end) end
        AP.log("[shuffle] left " .. h.orig .. ": node back to its real level")
      end
      -- Nodes NOT in the shuffle list (bosses, B levels, and every node while the shuffle is off):
      -- lock them with the same blank-name trick. (Before, only bosses/B levels were handled here, so with the
      -- shuffle off nothing was ever locked.)
      if fn == "ArrivedAtLocation" then
        pcall(function()
          local node = loc:get()
          if not (node and node:IsValid()) then return end
          if Diag.entry_for(node) then return end
          local lvl = tostring(node_name(node))
          if not lvl:match("^%d+%-") then return end -- flashback tape nodes and others: never locked
          local listed = Diag.lock_special == true or (type(Diag.lock_special) == "table" and Diag.lock_special[lvl])
          if listed or Diag.is_node_locked(lvl, lvl) then
            -- The row stays blank for as long as the player stands here, and is put back when they leave
            -- (Map.restore_blanked). Before, it was put back after 600 ms, but on the FIRST arrival in a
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
          local e0 = Diag.entry_for(node)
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
        local e = node and node:IsValid() and Diag.entry_for(node)
        if not e then AP.log("[cam] " .. fn .. ": node not in shuffle list"); return end
        local show, rest = e.orig, e.new
        if Diag.cam_invert then show, rest = e.new, e.orig end -- inverted: shuffled only inside the window
        local locked_here = false
        if Diag.lock_nodes and Diag.is_node_locked(e.orig, e.new) then
          Map.last_locked_real = e.new
          show = "Locked" -- not a real level row: panel and loader get nothing valid to read
          locked_here = true
          Diag.blank_node(e.node, e.orig) -- stays blank until the player leaves (put back to the real level then)
          Diag.show_lock(AP, e.orig, e.new)
          AP.log("[lock] node " .. e.orig .. " would show " .. e.new .. " -> showing invalid row 'Locked' instead")
        end
        e.node.TargetLevel.RowName = FName(show)

        Diag.tmark(AP, "after lock text/row swap")
        if Diag.cam_invert and Map.unlock_shown then
          Map.unlock_entry(AP, show)
          Diag.tmark(AP, "after SetLevelUnocked")
        end
        AP.log("[cam] " .. fn .. " node " .. e.orig .. ": showing " .. show .. " now, " .. rest .. " in " ..
          Map.cam_delay_ms .. "ms")
        ExecuteWithDelay(Map.cam_delay_ms, function() ExecuteInGameThread(function()
          Map.after_arrival_wait(AP, e, rest, locked_here)
        end) end)
        -- Locks: after the game has finished arriving, set the node's own bUnlocked
        -- according to whether the SHUFFLED level (show) is in our test lock list.
        if Diag.cam_invert and Diag.lock_levels then
          local locked = Diag.is_node_locked(e.orig, e.new)
          local my_gen = Diag.node_gen
          ExecuteWithDelay(1000, function() ExecuteInGameThread(function()
            if Diag.node_gen ~= my_gen then return end -- player already left this node: do nothing
            if Diag.leaving_map or not Diag.on_map() then return end -- (the map is going)
            local alive = false
            pcall(function() alive = e.node:IsValid() end)
            if not alive then return end
            local okl = pcall(function() e.node.bUnlocked = not locked end)
            AP.log("[lock] node " .. e.orig .. " shows " .. show .. ": bUnlocked set to " .. tostring(not locked) ..
              " ok=" .. tostring(okl) .. " now=" .. tostring(try(function() return e.node.bUnlocked end)))
            if locked and Diag.lock_text then
              -- Slim path: no panel/widget scans. The panel hooks do the drawing; we only supply the text.
              Diag.cur_lock_msg = Diag.lock_message(e.orig, e.new)
              Diag.overlay_key = nil -- a locked node: no "Left:" redraw may overwrite this
              Diag.top_text = Diag.cur_lock_top or "LOCKED"
              Diag.lock_title = Diag.cur_lock_name or "Locked"
              Diag.top_last = nil; Diag.title_last = nil
              pcall(Diag.apply_top_text, AP)
            end
          end) end)
        end
      end)
    end
    local ok = pcall(RegisterHook, base .. fn, function(self, loc)
      local t = Diag.now_ms()
      if fn == "ArrivedAtLocation" then
        Diag.t_arrive = t; Diag.t_seen = {}; Diag.outro_title = nil
        Map.arrive_key = nil
        pcall(function() Map.arrive_key = node_name(loc:get()) end)
        pcall(Map.restore_blanked, AP) -- safety: a node blanked earlier is never left blank behind us
      end
      if fn == "PlayerLeftLocation" then Diag.t_left = t; pcall(Map.restore_blanked, AP) end
      body(self, loc)
      if Diag.timing_on then
        AP.log(string.format("[time] %s: our code took %.1f ms", fn, Diag.now_ms() - t))
        -- (the title watch reads the panel 14 times after each arrival: developer mode only)
      end
    end)
    AP.log("[cam] hook " .. fn .. ": " .. tostring(ok))
    any = any or ok
  end
  cam_hooked = any
end

-- (each failure to set these hooks up is logged once, with the reason)
local auto_fail_logged = {}
function Diag.hook_auto_shuffle(AP)
  local okc, errc = pcall(Diag.hook_camera, AP)
  if not okc and not auto_fail_logged.camera then
    auto_fail_logged.camera = true
    AP.log("[shuffle] camera hook set-up FAILED: " .. tostring(errc))
  end
  for _, path in ipairs(AUTO_PATHS) do
    if not auto_hooked[path] then
      local ok, err = pcall(RegisterHook, path, function(self)
        AP.log("[mapevents] map start-up step: " .. path:match("[^/]+$"))
        if Diag.auto_shuffle then pcall(Diag.shuffle_apply, AP, true) end
      end)
      if ok then auto_hooked[path] = true; AP.log("[shuffle] auto hook ok: " .. path:match("[^/]+$"))
      elseif not auto_fail_logged[path] then
        auto_fail_logged[path] = true
        AP.log("[shuffle] auto hook FAILED (will retry): " .. path:match("[^/]+$") .. ": " .. tostring(err))
      end
    end
  end
end

-- F3: toggle auto-shuffle on/off (applies/undoes immediately when on the world map).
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
      Map.our_map_calls = true
      if (touches or force_draw) and pcall(function() p:OnUnlocked() end) then nv = nv + 1 end
      Map.our_map_calls = false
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
-- name is done once per game session (no game calls on later map loads).
Map.skip_arrival_cinematics = true
Map.arrival_marked = {}
function Map.mark_arrival_cinematics_seen(AP, nodes)
  if not Diag.seed_mode() then return end
  local sm = Diag.save_manager()
  if not sm then return end
  local marked, names = 0, {}
  for _, nd in ipairs(nodes) do
    local c
    pcall(function() if nd:IsValid() then c = nd.PlayerFirstArrivesCutscene:ToString() end end)
    if c and c ~= "" and c ~= "None" and not Map.arrival_marked[c] then
      Map.arrival_marked[c] = true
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
function Map.load_all_islands(AP, standing)
  local t0, n = Diag.now_ms(), 0
  local nodes = FindAllOf("LavaOverlandMapLocation") or {}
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
  if Map.skip_arrival_cinematics then pcall(Map.mark_arrival_cinematics_seen, AP, nodes) end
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
-- KEEP ISLANDS, attempt 3 (based on the user's finding): an island STAYED loaded when the map started while the
-- node you stand on pointed (shuffle) at a level of that island. At that moment the map's camera controller
-- (BP_L111_CameraInfluencer) "arrives" at the node and loads the world of the node's level. So: point the node
-- you stand on at one level of each dimension in turn, let the camera controller "arrive" each time, then put
-- the real level back and arrive once more so the camera ends up in the right place.
Map.world_keys = { "1-1", "2-1", "3-1", "4-1", "5-1", "6-1", "7-1", "8-1", "9-1", "10-1" }
function Diag.load_worlds_via_camera(AP)
  local inf = FindFirstOf("BP_L111_CameraInfluencer_C")
  local node = Diag.current_node()
  if not (inf and inf:IsValid() and node) then AP.log("[islands] camera trick: no camera controller or node"); return end
  local real = node_name(node)
  local t0, n = Diag.now_ms(), 0
  Map.cam_bypass = true -- our own arrival hook must ignore these calls
  for _, key in ipairs(Map.world_keys) do
    pcall(function()
      node.TargetLevel.RowName = FName(key)
      inf:ArrivedAtLocation(node)
      n = n + 1
    end)
  end
  pcall(function() node.TargetLevel.RowName = FName(real) end)
  pcall(function() inf:ArrivedAtLocation(node) end)
  Map.cam_bypass = false
  AP.log(string.format("[islands] camera trick: loaded %d worlds via the camera controller in %.0f ms (back on %s)",
    n, Diag.now_ms() - t0, real))
end
-- NEW SAVES: the map only keeps the islands of dimensions whose levels the save calls "unlocked". Unlock every
-- level in the save (in memory; kept when the game saves). This does NOT mark anything completed. The game call
-- is slow (~28 ms), so it is spread out, one level every 40 ms, and only levels still locked are touched.
-- Afterwards the island loading and path drawing are run again.
function Map.unlock_all_levels(AP)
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
-- MAP START LINE: one line per map start says whether the game opened the map late (a slow start: the mod then
-- waits for it, Diag.open_when_game_ready) and where the player came from. Levels the mod unlocked in the save never
-- had their "unlock cinematic" marked seen (Get/SetHasSeenUnlockCinematic): they are marked seen here, so the map
-- has nothing to show.
function Map.unlock_cinematics_check(AP)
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
  local v, after = Map.visit, ""
  if v then
    after = string.format(" after %s from node %s (%s, %d deaths, %d s in the level)", tostring(v.level),
      tostring(v.node), Diag.level_end_reported and "finished" or "not finished", (Diag.death_count or 0) - v.deaths0,
      os.time() - v.t0)
    Map.visit = nil
  end
  AP.log("[mapstart] " .. (slow and "SLOW start" or "normal start") .. after ..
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
function Map.count_closed_nodes()
  local closed = 0
  for _, nd in ipairs(FindAllOf("LavaOverlandMapLocation") or {}) do
    pcall(function() if nd:IsValid() and not nd.bUnlocked then closed = closed + 1 end end)
  end
  return closed
end
function Diag.open_when_game_ready(AP)
  local gen = Diag.map_gen
  local first = Map.count_closed_nodes()
  -- (a new save's first map: only its 10 flashback nodes are closed, the game has opened the rest: not slow)
  local slow = first >= 20
  if slow then Diag.slow_start_gen = gen end
  local function try(waited)
    if Diag.map_gen ~= gen or Diag.leaving_map or not Diag.on_map() then return end
    local closed = waited == 0 and first or Map.count_closed_nodes()
    -- ready: the game has opened most of the nodes (fewer than 10 closed, or at most half of those closed at first:
    -- on a new save's first map 10 flashback nodes stay closed; waiting for them took the whole 10 s)
    if slow and closed >= 10 and closed > first / 2 and waited < (Diag.map_open_wait_max_ms or 10000) then
      if waited == 0 then
        AP.log("[mapready] waiting for the game to open the map itself (" .. closed .. " nodes closed)")
      end
      ExecuteWithDelay(250, function() ExecuteInGameThread(function() try(waited + 250) end) end)
      return
    end
    if waited > 0 then
      AP.log("[mapready] the game opened the map after " .. waited .. " more ms (" .. closed .. " nodes still closed)")
    end
    Diag.map_game_ready_gen = gen
    pcall(Diag.open_everything, AP)
    -- (on a slow start the islands were loaded before the game had set the map up, and a new save's first map
    -- would miss them until a level was played: load them again now that it has)
    if waited > 0 and Diag.uncull_all then
      pcall(Map.load_all_islands, AP, Diag.current_node())
      AP.log("[mapready] islands loaded again after a slow start (the game has set the map up)")
    end
  end
  try(0)
end
function Diag.map_ready(AP)
  if Diag.leaving_map then AP.log("[mapready] map set-up skipped: entering a level"); return end
  if Diag.unlock_levels then pcall(Map.unlock_all_levels, AP) end
  if Diag.open_all then pcall(Diag.open_when_game_ready, AP) end
  pcall(Diag.index_map_cinematics, AP)
  pcall(Map.unlock_cinematics_check, AP)
  -- with the shuffle on, the shuffle's own start-up code does the island loading (after its camera nudge)
  if Diag.uncull_all and not Diag.auto_shuffle then pcall(Map.load_all_islands, AP, Diag.current_node()) end
  if Diag.camera_world_trick and not Diag.auto_shuffle then pcall(Diag.load_worlds_via_camera, AP) end
  if Map.return_expected then
    ExecuteWithDelay(2500, function() ExecuteInGameThread(function() pcall(Map.check_return, AP) end) end)
  end
end
-- THE RETURN SPOT (after some alternate-character levels, e.g. The Crate Escape and Truck Stopped, the game can put
-- the player back on another node than the one the level was entered from). Once the player is back on the map and
-- placed, one line says where the game put the player and where they should be. Always written (also for players' bug
-- reports): "[return] back on node X after <level> (entered from node Y): OK / WRONG NODE".
function Map.check_return(AP)
  local want = Map.return_expected
  if not want or not Diag.on_map() then return end
  Map.return_expected = nil
  local node = Diag.current_node()
  local here = node and Diag.node_keys(node) or nil
  local row = "?"
  if node then pcall(function() row = node.TargetLevel.RowName:ToString() end) end
  AP.log(string.format("[return] back on node %s (it holds %s) after %s (entered from node %s): %s", tostring(here),
    row, tostring(want.level), tostring(want.node), here == want.node and "OK" or "WRONG NODE"))
  return here == want.node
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

function Diag.hook_map_events(AP)
  local ok = pcall(RegisterHook, "/Script/Lava.LavaOverlandMapGameFlow:LevelSelect", function(self, ev)
    local t_sel = Diag.now_ms()
    do local okk, kk = pcall(uievent_key, ev); AP.log("[selkey] LevelSelect event key: " .. tostring(kk)) end
    pcall(function()
      local gf = self:get()
      local cur = gf:GetCurrentLocation()
      local key = node_name(cur)
      local saved = "?"
      pcall(function()
        local sm = Diag.save_manager()
        local r = sm:GetLevelCompletionData(key)
        saved = "save.bUnlocked=" .. tostring(r.bUnlocked) .. " save.bCompleted=" .. tostring(r.bCompleted)
      end)
      AP.log("[map] LevelSelect pressed at " .. key .. " node.bUnlocked=" ..
        try(function() return cur.bUnlocked end) .. " " .. saved)
      -- ARCHIPELAGO LOCK, last line of defence: if this node is locked, blank its row right now (before the
      -- game reads it), so Enter does nothing even if the arrival hook missed this node (entry cutscenes).
      local orig, shown = Diag.node_keys(cur)
      -- The level that actually LOADS is the shuffled one (shown), not the row the node holds at this moment
      -- (with the shuffle the row rests on the node's own level outside the arrival window). Using the row made
      -- checks go to the node's level instead of the level played (bug found).
      if key ~= "Locked" then Diag.entered_level = (shown and shown ~= "Locked") and shown or key end
      AP.log("[enter] node " .. tostring(orig) .. " -> playing " .. tostring(Diag.entered_level))
      if key ~= "Locked" then
        pcall(Diag.journal_forget) -- (a level chosen in Level Stats but never started is not the one that loads now)
        Map.return_expected = { node = orig, level = Diag.entered_level }
        -- (slow starts research: what happened in the level, for the [mapstart] line)
        Map.visit = { node = orig, level = Diag.entered_level, deaths0 = Diag.death_count or 0, t0 = os.time() }
      end
      if key ~= "Locked" then
        -- a character level's map cinematic (the jump to its story spot) is skipped
        if Diag.rename_map_cinematic then pcall(Diag.rename_map_cinematic, AP, Diag.entered_level) end
        if Diag.skip_map_cinematic_soon then pcall(Diag.skip_map_cinematic_soon, AP) end
        pcall(Diag.prepare_level_tape, AP, Diag.entered_level)
        pcall(Diag.prepare_level_nsane, AP, Diag.entered_level)
      end
      if key ~= "Locked" and orig and orig:match("^%d+%-") and Diag.is_node_locked(orig, shown) then
        Diag.blank_node(cur, key)
        AP.log("[enter] Enter on locked node " .. orig .. " (" .. tostring(shown) .. "): row blanked")
        Diag.show_lock(AP, orig, shown)
        return
      end
      if key ~= "Locked" then Map.leaving_map_start(AP) end
    end)
    AP.log(string.format("[time] LevelSelect: our code took %.0f ms", Diag.now_ms() - t_sel))
  end, function(self)
    AP.log("[map] LevelSelect finished (post)")
  end)
  AP.log("[map] hook LevelSelect: " .. tostring(ok))
end

return Map
