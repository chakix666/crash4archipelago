-- MAP: the level shuffle on the map nodes (shuffle_apply, the arrival / Enter hooks in hook_camera), blanking locked
-- nodes, which node you are on, and loading every island / opening every path when the map loads. Part of the
-- game-side mod; diagnostics.lua loads it.
local D = require("generated_data")
local Diag = require("diag")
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
              Diag.cam_bypass = true
              local okn, errn = pcall(function() inf:ArrivedAtLocation(best) end)
              Diag.cam_bypass = false
              AP.log("[camfix] nudge ArrivedAtLocation on " .. tostring(beste and beste.orig or node_name(best)) .. " ok=" .. tostring(okn) .. " " .. tostring(errn))
              -- Also ask that node to load ("un-cull") its own island: after coming back from a shuffled level
              -- the island of the node you stand on sometimes stayed unloaded.
              -- LOAD EVERY ISLAND: the game picks which island to show from the level you just played, so
              -- after a shuffled level the wrong island was loaded. Ask every node to load its island, then
              -- the node you stand on last.
              if Diag.uncull_all then pcall(Diag.load_all_islands, AP) end
              local okp, errp = pcall(function() best:PreArrive(false) end)
              AP.log("[camfix] PreArrive on " .. tostring(beste and beste.orig or node_name(best)) .. " ok=" .. tostring(okp) .. " " .. tostring(errp))
              -- The node we stand on keeps its SHUFFLED level (the panel/loader read it when selecting)
              -- until the player leaves it. Wait for the camera to settle first.
              ExecuteWithDelay(1200, function() ExecuteInGameThread(function()
                local alive = false
                pcall(function() alive = beste ~= nil and beste.node:IsValid() end)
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

Diag.depart_after_ms = 300
Diag.unlock_shown = true -- nodes rest on their REAL level; shuffled level only right after arrival
Diag.cam_delay_ms = 600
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
Diag.blanked_orig = {} -- node full name -> its real level key, while we have blanked its row to "Locked"
function Diag.node_keys(node)
  local e = Diag.entry_for(node)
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
-- LEAVING THE MAP (code review, #5; crash 17:35: Enter on a level 4 s after arriving, just as
-- the map's 4 s pass redraws every path and moves the camera). From Enter on an open level until the next game flow,
-- the mod counts as "not on the map": the map passes, the feed and the items panel leave the map alone (the feed and
-- the panel let go of it without touching it). If no level loads within LEAVING_MAP_MS, the map is back.
Diag.LEAVING_MAP_MS = 10000
function Diag.leaving_map_start(AP)
  Diag.leaving_map = Diag.now_ms()
  AP.log("[map] entering a level: the mod leaves the map alone from now on")
  ExecuteWithDelay(Diag.LEAVING_MAP_MS, function() ExecuteInGameThread(function()
    if Diag.leaving_map and Diag.now_ms() - Diag.leaving_map >= Diag.LEAVING_MAP_MS - 100 then
      Diag.leaving_map = nil
      AP.log("[map] no level loaded after Enter: back on the map")
    end
  end) end)
end
function Diag.on_map()
  if Diag.leaving_map then return false end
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
          if Diag.entry_for(node) then return end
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
              local sm = Diag.save_manager()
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
-- Polish item 3: the story's FIRST-ARRIVAL cinematics (e.g. "Arrive5-1", played the first time a node is reached)
-- make no sense on a shuffled map, and the game refilled the level panel after one with the node's REAL level
-- (owner's test 2026-12-11: 5-1 showed Off Beat instead of Jetboard Jetty). With a seed, every node's one is marked as
-- already seen in the save (SetHasSeenCinematic, the call the F5 test key undoes), so the game never plays it. Each
-- name is done once per game session (no game calls on later map loads).
Diag.skip_arrival_cinematics = true
Diag.arrival_marked = {}
function Diag.mark_arrival_cinematics_seen(AP, nodes)
  if not Diag.seed_mode() then return end
  local sm = Diag.save_manager()
  if not sm then return end
  local marked, names = 0, {}
  for _, nd in ipairs(nodes) do
    local c
    pcall(function() if nd:IsValid() then c = nd.PlayerFirstArrivesCutscene:ToString() end end)
    if c and c ~= "" and c ~= "None" and not Diag.arrival_marked[c] then
      Diag.arrival_marked[c] = true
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
  if Diag.skip_arrival_cinematics then pcall(Diag.mark_arrival_cinematics_seen, AP, nodes) end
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
  if Diag.leaving_map then AP.log("[mapready] map set-up skipped: entering a level"); return end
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
    local sm = Diag.save_manager()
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
      -- checks go to the node's level instead of the level played (bug found).
      if key ~= "Locked" then Diag.entered_level = (shown and shown ~= "Locked") and shown or key end
      AP.log("[enter] node " .. tostring(orig) .. " -> playing " .. tostring(Diag.entered_level))
      if key ~= "Locked" then
        -- Polish item 3: a character level's map cinematic (the jump to its story spot) is skipped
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
      if is_locked_node(cur) then apply_strategy(AP, gf, cur) end
      if key ~= "Locked" then Diag.leaving_map_start(AP) end
    end)
  end, function(self)
    AP.log("[map] LevelSelect finished (post)")
    -- research: where the game says the player stands after the pick, and just before the level loads
    pcall(function()
      local fp = U.path_of(self:get())
      pcall(Diag.log_map_location, AP, "after the pick", fp)
      for _, ms in ipairs({ 1000, 2500 }) do
        ExecuteWithDelay(ms, function() ExecuteInGameThread(function()
          pcall(Diag.log_map_location, AP, ms .. " ms after the pick", fp)
        end) end)
      end
    end)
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

return Diag
