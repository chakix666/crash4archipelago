-- core.lua: the game-side core of the mod. It loads one file per feature (the list below and in
-- docs/DEVELOPMENT.md), sets everything up when the game starts (Diag.install) and runs the 2 s watcher loop: level
-- starts and ends, the map's shuffle and locks, the panels, the save re-sync and the effects queue.
-- Hooks on busy functions only COUNT their calls. They never dump, because
-- UpdateCrateCounts fires on every crate and a dump per call froze the game.

local D = require("generated_data")
local Diag = require("diag")
-- (This file's own names live in its own table, Core; only the names other files use stay on the
-- shared Diag table: Diag.AP, Diag.cam_fix, Diag.cam_invert, Diag.camera_world_trick, Diag.index_map_cinematics,
-- Diag.keep_islands, Diag.level_end_path, Diag.lock_nodes, Diag.lock_special, Diag.lock_text, Diag.locks_off,
-- Diag.map_gen, Diag.map_notify_ok, Diag.open_all, Diag.rename_map_cinematic,
-- Diag.save_may_change, Diag.skip_map_cinematic_soon, Diag.timing_on, Diag.uncull_all,
-- Diag.unlock_levels. Tests reach the rest through Diag.core. Also shared: Diag.install and
-- Diag.level_gen (hooks.lua).)
local Core = {}
local U = require("util")
-- The game-side features, one file each (split out of this file; see each file's header):
require("locks")
require("level_panel")
require("map_shuffle")
require("level_results")
require("effects")
require("ui_common") -- shared UI helpers
require("ui_feed")
require("ui_items")
require("ui_status")
require("ui_connectbox")
require("ui_chat")
require("debug_probes")
require("journal") -- the Level Stats screen (#20)
require("preview") -- the level preview (Play Level / N. Verted)
-- Camera fix attempt: the camera controller picks a camera spot from the node's target level. While
-- its ArrivedAtLocation/PlayerLeftLocation run, show it the node's REAL level, then put the shuffled
-- one back a moment later (the panel and loader read the target after that).
-- SWITCHES, all IN USE by the randomiser (do not switch off).
--   lock_nodes + lock_text: how a locked node is locked and its lock text shown
-- LOG ONLY: timing_on ('[time]' lines)
Diag.cam_fix = true
Diag.cam_invert = true
Diag.uncull_all = true -- after every map load: load every island
Diag.open_all = true    -- after every map load: open every path and node
Core.auto_skip_intro = true -- new save + Archipelago seed: skip Rude Awakening, go to the map
Diag.unlock_levels = true -- unlock every level in the save at map load (needed for islands on new saves)
Diag.camera_world_trick = true -- load every dimension's world through the camera controller at map load
Diag.keep_islands = true -- empty every node's 'islands to switch off on arrival' list at map load
Diag.lock_nodes = true -- a locked node shows the row "Locked" (nothing valid to enter) and is closed (bUnlocked off)
Diag.lock_text = true -- a locked node's panel shows what it needs (Diag.lock_message)
Diag.timing_on = true -- TIMING LOG: '[time]' lines measuring each node move in milliseconds
Diag.lock_special = {} -- extra bosses / B-levels to lock by name (true = all); dimension locks cover the rest

-- Back at the main menu: from here ANOTHER save can be loaded, a new one or
-- an old one, and the re-sync had only matched the save loaded before. A save with the final boss already beaten,
-- loaded this way, could then have sent GOAL at once. So the re-sync is due again: until the next map, checks and
-- GOAL from the save wait (AP.sync_pending), then the loaded save is matched to the seed like after a connect.
function Diag.save_may_change(AP)
  if AP.synced_session ~= nil then
    AP.log("[sync] back at the main menu: the next save loaded is re-synced before anything from it is sent")
  end
  AP.synced_session = nil
  if Diag.sync then Diag.sync.dry_done = nil end
  require("map_shuffle").forget_save()
  Diag.save_mgr_path = nil -- another save may be loaded: find the save manager again (Diag.save_manager)
end

-- The game's "a cinematic has ended" call. The map-cinematic skip below keeps trying until the entered level's one
-- ("Start_...") has ended.
function Core.cinematic_ended(AP, name)
  AP.log("[cinematic] ended: " .. tostring(name))
  -- a new save's intro movie has ended: the game takes the map request now
  if Core.newsave_request and tostring(name):find("LevelIntroCinematic", 1, true) then
    U.guard(Core.newsave_request, "the intro movie ended")
  end
  if tostring(name):find("^Start_") or tostring(name):find("^Enter_") then Core.map_cinematic_skipped = true
  elseif tostring(name):find("OLMap_", 1, true) and Diag.after_map_cinematic then
    -- a map cutscene while travelling (not a level's start): the node keeps its shuffled level (issue #16)
    U.guard(Diag.after_map_cinematic, AP, name)
  end
end
function Core.cinematic_hooks(AP)
  if Core.cine_hooked then return end
  Core.cine_hooked = true
  local ok = pcall(RegisterHook, "/Script/Lava.LavaCinematicController:BP_EndCinematic", function(self)
    local name, cls = "?", "?"
    pcall(function() name = self:get().FriendlyName:ToString() end)
    pcall(function() cls = self:get():GetClass():GetFName():ToString() end)
    U.guard(Core.cinematic_ended, AP, name .. " (" .. cls .. ")")
  end)
  AP.log("[cinematic] end hook: " .. tostring(ok))
end

-- Entering a Tawna / Dingodile / Cortex level from the map plays its map cinematic first: the game moves the camera
-- to where the level happens in the story ("Start_9-3", class OLMap_BuddyStartCinematic_C). Only that one is skipped
-- (the level's own intro stays). The game does not say when one starts (BP_OnCinematicStarted did not fire), so after a
-- level is picked the mod looks a few times over 1.5 s for a running one and calls its own skip (BP_SkipCinematic, what
-- the skip button does). A short search on the map, only after picking a level. Nothing is kept between looks (the
-- crash rule).
Core.skip_map_cinematic_on = true
Core.map_cinematic_tries_ms = { 200, 500, 900, 1500 }
-- The cinematic of the level entered: named "Start_" + its save key, without the B of a hub's second level
-- (The Crate Escape 9-3B -> "Start_9-3"). Every controller answers IsInCinematic() true, so the first running one
-- is not necessarily the right one: they are found by name. Some normal levels have a story cinematic named
-- "Enter_" + the key (Hook, Line, and Sinker 3-2: "Enter_3-2"), so that name is looked for too.
function Core.map_cinematic_names(key)
  key = tostring(key or "")
  local names = { "Start_" .. key }
  local plain = key:gsub("B$", "")
  if plain ~= key then names[#names + 1] = "Start_" .. plain end
  names[#names + 1] = "Enter_" .. key
  return names
end
-- The map's cinematic controllers to look through: the "Start_" ones' class first; the "Enter_" ones' class is not
-- known yet, so also every cinematic controller (the base class; the end hook logs each ended one's class).
Core.map_cinematic_classes = { "OLMap_BuddyStartCinematic_C", "LavaCinematicController" }
-- PERFORMANCE: searching every object in the game when a level is picked caused a big hitch. So the map's Start_ /
-- Enter_ cinematics are indexed ONCE per map load (names and object paths, map_ready); picking a level looks up only
-- the wanted names by path, and the skip tries run only if a wanted cinematic exists and the rename did not work.
Core.cine_index = nil
function Diag.index_map_cinematics(AP)
  local t0 = Diag.now_ms()
  local idx, n = {}, 0
  for _, cls in ipairs(Core.map_cinematic_classes) do
    for _, c in ipairs(FindAllOf(cls) or {}) do
      pcall(function()
        if c:IsValid() then
          local name = c.FriendlyName:ToString()
          if (name:find("^Start_") or name:find("^Enter_")) and not idx[name] then
            idx[name] = U.path_of(c)
            n = n + 1
          end
        end
      end)
    end
  end
  Core.cine_index, Diag.cine_index_gen = idx, Diag.map_gen
  AP.log(string.format("[cinematic] map cinematics indexed: %d (%.0f ms)", n, Diag.now_ms() - t0))
  return n
end
-- The wanted cinematics that exist on this map: { { c = controller, name = its index name } }. From the index (one
-- lookup by path each); without an index for this map load, the old search.
function Core.map_cinematics(wanted)
  local list = {}
  if Core.cine_index and Diag.cine_index_gen == Diag.map_gen then
    for _, name in ipairs(wanted) do
      local c = Core.cine_index[name] and U.find(Core.cine_index[name])
      if c then list[#list + 1] = { c = c, name = name } end
    end
    return list
  end
  local want, seen = {}, {}
  for _, n in ipairs(wanted) do want[n] = true end
  for _, cls in ipairs(Core.map_cinematic_classes) do
    for _, c in ipairs(FindAllOf(cls) or {}) do
      local name
      pcall(function() if c:IsValid() then name = c.FriendlyName:ToString() end end)
      if name and want[name] and not seen[name] then seen[name] = true; list[#list + 1] = { c = c, name = name } end
    end
  end
  return list
end
function Core.skip_map_cinematic(AP)
  if not Core.skip_map_cinematic_on or Core.map_cinematic_skipped or not Diag.entered_level then return end
  local wanted = Core.map_cinematic_names(Diag.entered_level)
  local by_name = {}
  for _, e in ipairs(Core.map_cinematics(wanted)) do by_name[e.name] = e.c end
  for _, name in ipairs(wanted) do
    local c = by_name[name]
    local running = false
    if c then pcall(function() running = c:IsInCinematic() == true end) end
    if running then
      -- (tried again at each look until the game says it ended: a skip sent before it really started does nothing)
      local ok, err = pcall(function() c:BP_SkipCinematic("Archipelago: skipped") end)
      AP.log("[cinematic] skipped the map cinematic " .. name .. " (" .. tostring(Diag.entered_level) .. ") " ..
        (ok and "ok" or ("FAILED: " .. tostring(err))))
      return
    end
  end
end
-- Skipping alone still let the camera jump to the cinematic's first frame. So: the game asks for a level's map
-- cinematic BY NAME when a level is picked. Just before the game handles the pick (the LevelSelect hook runs first),
-- the entered level's controller gets another name, so the game should not find it and play nothing. The skip above
-- stays as the fallback (it also looks for the new name). The map is made again when it next loads, so the rename does
-- not last. Result: no cinematic, no camera jump, and the player comes back on the right node.
Core.rename_map_cinematic_on = true
function Diag.rename_map_cinematic(AP, key)
  Core.map_cinematic_renamed = nil
  if not Core.rename_map_cinematic_on then return end
  local e = Core.map_cinematics(Core.map_cinematic_names(key))[1]
  Core.map_cinematic_found = e ~= nil
  if not e then return end
  local new = e.name .. "_skip"
  local ok, err = pcall(function() e.c.FriendlyName = FName(new) end)
  local now = "?"
  pcall(function() now = e.c.FriendlyName:ToString() end)
  if ok and now == new then Core.map_cinematic_renamed = new end
  AP.log("[cinematic] renamed " .. e.name .. " -> " .. tostring(now) .. " so the game does not start it " ..
    (ok and "ok" or ("FAILED: " .. tostring(err))))
end
function Diag.skip_map_cinematic_soon(AP)
  Core.map_cinematic_skipped = false
  -- nothing to skip: this level has no map cinematic here, or the rename worked (the game will not find it)
  if not Core.map_cinematic_found or Core.map_cinematic_renamed then return end
  for _, ms in ipairs(Core.map_cinematic_tries_ms) do
    ExecuteWithDelay(ms, function() ExecuteInGameThread(function() U.guard(Core.skip_map_cinematic, AP) end) end)
  end
end

-- GAME UPDATE SAFETY: at start-up, check that the game's own classes and functions the mod relies
-- on are still there, and which build of the game this is. A game patch that renames or removes one would otherwise
-- make a feature fail without a word. Only built-in (/Script/) classes and functions: they exist from the start
-- (blueprint screens and panels load later). Properties cannot be looked up by name, so for those (the level's rules
-- list ActiveObjectRules, the N. Verted unlock level BZUnlockLevel) their class is checked. Read-only, once.
Core.game_exe_bytes = 73440520 -- CrashBandicoot4.exe of the Steam build the mod was made and tested on (2026)
Core.game_needs = {
  "Lava.LavaSaveManager:GetLevelCompletionData", "Lava.LavaSaveManager:SetLevelComplete",
  "Lava.LavaSaveManager:SetBizarroLevelComplete", "Lava.LavaSaveManager:SetHasGem",
  "Lava.LavaSaveManager:SetHasVHSFlashbackCollectible", "Lava.LavaSaveManager:SetHasNSaneSkull",
  "Lava.LavaSaveManager:SetTimeTrialRelic", "Lava.LavaSaveManager:SetLevelUnocked",
  "Lava.LavaSaveManager:GetTripleSpinUnlockStatus", "Lava.LavaSaveManager:SetTripleSpinUnlockStatus",
  "Lava.LavaSaveManager:GetHasSeenCinematic", "Lava.LavaSaveManager:SetHasSeenCinematic",
  "Lava.LavaOverlandMapGameFlow:LevelSelect", "Lava.LavaOverlandMapGameFlow:GetCurrentLocation",
  "Lava.LavaOverlandMapLocation:PreArrive", "Lava.LavaCinematicController:BP_SkipCinematic",
  "Lava.LavaCinematicController:IsInCinematic", "Lava.ObjectRules_PlayerLives:UpdatePlayerLives",
  "Lava.ObjectRules_PlayerLives:GetPlayerLives", "Lava.ObjectRules_PlayerLives:UpdateUI",
  "Lava.ObjectRules_TimeAttack:GetTimeTrialSaveTime", "Lava.ObjectRules_SPEndOfLevel:OnEndTriggered",
  "Lava.LavaLevelTableFunctions:IsAnyBZModeUnlocked", "Lava.LavaPlayerState:AddWumpa",
  "Lava.LavaMaskManagerFunctionLibrary:GrantAkuAkuMask", "TfbCombat.TfbCombatFunctionLibrary:KillPlayer",
  "Engine.GameplayStatics:GetGameState", "Engine.GameplayStatics:GetPlayerController",
  "TfbCore.TfbCoreGameState", "Lava.LavaGameSettings",
}
-- The exe's size in bytes, or nil (path unknown or unreadable). Plain Lua: no file dates.
function Core.file_size(path)
  if not path then return nil end
  local f = io.open(path, "rb")
  if not f then return nil end
  local size = f:seek("end")
  f:close()
  return size
end
-- Returns the missing names and the exe's size. Says it in the log always, and in the feed only when something
-- does not match.
function Core.game_check(AP)
  local missing = {}
  for _, name in ipairs(Core.game_needs) do
    local o
    pcall(function() o = StaticFindObject("/Script/" .. name) end)
    local ok = false
    pcall(function() ok = o ~= nil and o:IsValid() end)
    if not ok then missing[#missing + 1] = name end
  end
  local size = Core.file_size(AP.game_dir and (AP.game_dir .. "CrashBandicoot4.exe"))
  local same_build = size == Core.game_exe_bytes
  local miss_text = #missing > 0 and (" (MISSING: " .. table.concat(missing, ", ") .. ")") or ""
  AP.log(string.format("[game] game check: %d of %d game functions found%s; CrashBandicoot4.exe %s bytes (%s)",
    #Core.game_needs - #missing, #Core.game_needs, miss_text, tostring(size or "?"), size == nil and "size unknown"
    or (same_build and "the build the mod was made for" or ("the mod was made for " .. Core.game_exe_bytes))))
  local say
  if #missing > 0 then
    say = "Warning: this game version may not match the mod (" .. #missing .. " game functions missing: " ..
      missing[1] .. (#missing > 1 and ", ..." or "") .. "). Check for a mod update."
  elseif size and not same_build then
    say = "Note: the game was updated since this mod was made. If something does not work, check for a mod update."
  end
  if say and Diag.feed_local then Diag.feed_local({ { "orange", say } }) end
  return missing, size
end

-- NEW SAVE: unlock every level in the save, then ask the intro level's game flow (by name) for the world map.
function Core.newsave_to_map(AP, flow_path, sm)
  Core.skip_gen = (Core.skip_gen or 0) + 1
  local g = Core.skip_gen
  local keys = {}
  for _, lv in ipairs(D.levels) do
    local k = D.game_keys[lv.name]
    if k then keys[#keys + 1] = k end
  end
  local unlocked = 0
  for _, k in ipairs(keys) do
    if pcall(function() sm:SetLevelUnocked(k, true) end) then unlocked = unlocked + 1 end
  end
  AP.log("[newsave] unlocked " .. unlocked .. " levels in the save before the first map")
  -- (The game ignores LoadLevel while the intro movie plays (13-14 s), and the movie has not started yet 1 s in. So the
  -- mod watches for the movie every 0.5 s (found once by a search, then by name) and skips it as soon as it plays (its
  -- own BP_SkipCinematic); the moment it has ended (Core.cinematic_ended) the map is asked for at once. Tries every 5 s
  -- are the fallback; requests made while the movie played do not count.)
  local last_ok, t_start, movie_path, movie_done, skip_logged = nil, Diag.now_ms(), nil, false, false
  local function request(why, force)
    if Core.skip_gen ~= g or Diag.on_map() then return false end -- map reached (or a newer attempt)
    local flow = flow_path and U.find(flow_path)
    if not flow then return false end -- the level is gone: the map is loading
    if not force and last_ok and Diag.now_ms() - last_ok < 6000 then return true end -- one is loading: never two
    local ok, err = pcall(function() flow:LoadLevel(FName("L111_MASTER")) end)
    if ok and (movie_done or not movie_path) then last_ok = Diag.now_ms() end
    AP.log(string.format("[newsave] %s (%.0f ms in): LoadLevel('L111_MASTER') ok=%s %s", why, Diag.now_ms() - t_start,
      tostring(ok), tostring(err)))
    return true
  end
  -- (A request the moment the movie ends is ignored too; one 6 s later works. So after the movie: a request 1.5 s
  -- later, then every 2.5 s until the level is gone, i.e. the map is loading)
  local function after_movie(i)
    if i > 6 or not request("after the intro movie, try " .. i, true) then return end
    ExecuteWithDelay(2500, function() ExecuteInGameThread(function() after_movie(i + 1) end) end)
  end
  Core.newsave_request = function()
    if movie_done then return end
    movie_done = true
    ExecuteWithDelay(1500, function() ExecuteInGameThread(function() after_movie(1) end) end)
  end
  local function try_map(i)
    if i > 8 then AP.log("[newsave] gave up asking for the map"); Core.newsave_request = nil; return end
    if not request("try " .. i) then Core.newsave_request = nil; return end
    ExecuteWithDelay(5000, function() ExecuteInGameThread(function() try_map(i + 1) end) end)
  end
  local function watch_movie(i)
    if movie_done or i > 30 or Core.skip_gen ~= g or Diag.on_map() then return end
    if not (flow_path and U.find(flow_path)) then return end -- the level is gone
    if not movie_path then
      for _, c in ipairs(FindAllOf("LevelIntroCinematicMovieController_C") or {}) do
        pcall(function() if c:IsValid() then movie_path = U.path_of(c) end end)
      end
    end
    local c = movie_path and U.find(movie_path)
    if c then
      local playing = false
      pcall(function() playing = c:IsInCinematic() == true end)
      if playing then
        local ok = pcall(function() c:BP_SkipCinematic("Archipelago: new save") end)
        if not skip_logged then
          skip_logged = true
          AP.log(string.format("[newsave] intro movie playing (%.0f ms in): skipped %s", Diag.now_ms() - t_start,
            ok and "ok" or "FAILED"))
        end
      end
    end
    ExecuteWithDelay(500, function() ExecuteInGameThread(function() watch_movie(i + 1) end) end)
  end
  ExecuteWithDelay(500, function() ExecuteInGameThread(function() watch_movie(1) end) end)
  ExecuteWithDelay(5000, function() ExecuteInGameThread(function() try_map(1) end) end)
end

-- The save, looked at on the map (every 2 s, core.lua's watcher): the save scan (43 save reads) sends what the save says
-- was done, then the save is made to show what was RECEIVED and the clears the server has (Sync.enforce; after the scan,
-- because it takes things out). Every 10 s, and at once when something can have changed: back from a level, new items or
-- new clears (a few ms together).
Core.ENFORCE_TRIES, Core.enforce_tries = 5, 0
function Diag.save_check(AP, tick, lap)
  local sig = Diag.sync and Diag.sync.state_sig(AP)
  local changed = sig ~= nil and sig ~= Core.enforced_sig
  if not AP.scan or not (tick % 5 == 0 or Core.scan_on_map_return or changed) then return end
  Core.scan_on_map_return = false
  U.guard(AP.scan)
  lap("save scan")
  if sig and (Core.after_level or changed) then
    -- (back from a level: its hidden tape may be shown again, unless the next one is chosen already)
    if Core.after_level and not Diag.journal_choosing() then Diag.tape_hidden_for = nil end
    local ok, failed = pcall(Diag.sync.enforce, AP)
    if not ok then failed = { "error: " .. tostring(failed) } end
    if failed and #failed > 0 and Core.enforce_tries < Core.ENFORCE_TRIES then
      -- (tried again in the next step, 2 s; not for ever, so the save is not read in every step from then on)
      Core.enforce_tries = Core.enforce_tries + 1
      AP.log("[sync] could not be put into the save, try " .. Core.enforce_tries .. " of " .. Core.ENFORCE_TRIES ..
        ": " .. table.concat(failed, ", "))
    elseif failed then
      Core.enforced_sig, Core.after_level, Core.enforce_tries = sig, false, 0
    end -- (nil: the re-sync comes first; the next step looks again)
  end
  lap("save items")
end

-- ------------------------------------------------------------------ the map was made (its game flow announces itself)
function Core.map_created(AP, obj)
  Diag.leaving_map = nil -- a new map: we are on it again
  Diag.gameflow_path = U.path_of(obj) -- (by name, the crash rule: Diag.map_flow looks it up)
  -- Back on the map (bug: after a Time Trial the panel still listed the relics just earned until you
  -- walked off the node). The panel text from BEFORE the level was kept and written onto the new map's panel.
  -- Forget it, and redraw the panel of the node you stand on from the current check state (2 s watcher below).
  Diag.top_text, Diag.overlay_done_key, Diag.ov_cache = nil, nil, nil
  Diag.top_empty = false
  Core.redraw_after_map = 5 -- tries, one per 2 s watcher round
  U.guard(Diag.feed_new_screen) -- the message feed moves to the new map screen
  U.guard(Diag.items_new_screen) -- and the collected-items panel is drawn again
  -- Which level's panel to redraw: back from a level you stand on the node you entered, so the level you PLAYED
  -- (Diag.entered_level). Not Diag.overlay_key: after a shuffled level that holds the node's real level (back from
  -- Rude Awakening on node 2-3B it would show Truck Stopped's checks, and the relics would look not counted).
  Core.redraw_key = Core.came_from_level and Diag.entered_level or nil
  Core.came_from_level = false
  ExecuteWithDelay(500, function() ExecuteInGameThread(function()
    U.guard(Diag.hook_camera, AP)
    if not Diag.panel_hooked then U.guard(Diag.hook_panel, AP) end
    if Diag.auto_shuffle then U.guard(Diag.hook_auto_shuffle, AP) end
  end) end)
  -- once the player has been placed on the map: open everything and load every island
  ExecuteWithDelay(Diag.map_ready_ms or 1500, function() ExecuteInGameThread(function() U.guard(Diag.map_ready, AP) end) end)
  local map_gen = (Diag.map_gen or 0) + 1
  Diag.map_gen = map_gen
  for _, ms in ipairs({ 4000, 8000 }) do
    ExecuteWithDelay(ms, function() ExecuteInGameThread(function() U.guard(Core.map_pass, AP, map_gen, ms, 0) end) end)
  end
end

-- When the map is loaded straight from a save (not after a level), the game finishes setting the map up
-- later, which undid the island loading and left paths undrawn. Run the camera trick and path drawing again.
-- These passes redraw every path with the game's own "path unlocked" event, which also moves the map camera.
-- Run while you were walking, that made the camera jump (Stage Dive -> Blast to the Past, at map
-- load and after a level). So each pass waits until you are STANDING on a node (arrived at least 1 s ago),
-- checking again every 0.5 s.
function Core.map_pass(AP, map_gen, ms, tries)
  if Diag.leaving_map then AP.log("[mapready] pass at " .. ms .. " ms skipped: entering a level"); return end
  if Diag.map_gen ~= map_gen or not Diag.on_map() then return end -- a newer map load took over
  local now = Diag.now_ms()
  local walking = Diag.t_left ~= nil and (Diag.t_arrive == nil or Diag.t_left > Diag.t_arrive)
  local just_arrived = Diag.t_arrive ~= nil and now - Diag.t_arrive < 1000
  if (walking or just_arrived) and tries < 60 then
    if tries == 0 then AP.log("[mapready] pass at " .. ms .. " ms waits until you stand still on a node") end
    ExecuteWithDelay(500, function() ExecuteInGameThread(function() U.guard(Core.map_pass, AP, map_gen, ms, tries + 1) end) end)
    return
  end
  -- (not before the game has opened the map itself: Diag.open_when_game_ready)
  if Diag.map_game_ready_gen == map_gen then U.guard(Diag.open_everything, AP, true) end
  -- (no call to every path's own Unlock() here: the game draws the routes itself once it has opened the map, and
  -- the call moved the camera)
  if Diag.camera_world_trick and not Diag.auto_shuffle then U.guard(Diag.load_worlds_via_camera, AP) end
  AP.log("[mapready] repeat pass at " .. ms .. " ms done" .. (tries > 0 and (" (waited " .. tries * 500 .. " ms for you to stand still)") or ""))
end

-- The tape object of a level was made: remember its state shortly after the level starts (to tell "collected in this
-- run" from "already collected before").
function Core.tape_created(AP, obj)
  local path = U.path_of(obj) -- (its name only: the level can be over before the 4 s are)
  if not path or path:find("Default__", 1, true) then return end -- (the class's own template, not a tape)
  Diag.tapes[path] = { made = Diag.now_ms() }
  -- (looked up once behind the loading screen: the first time costs up to 0.3 s, which was felt at the 4 s)
  ExecuteWithDelay(300, function() ExecuteInGameThread(function() U.find(path) end) end)
  ExecuteWithDelay(4000, function() ExecuteInGameThread(function()
    local tape, known = U.find(path), Diag.tapes[path]
    if not (tape and known) then return end
    pcall(function() known.start = tonumber(tape:GetCurrentFlashbackCollectibleState()) end)
    AP.log("[results] tape at level start: state " .. tostring(known.start) .. " (" .. path:match("[^.]*$") .. ")")
  end) end)
end

-- ------------------------------------------------------------------ a game flow was made (one per level / menu / map)
function Core.flow_created(AP, obj)
  -- at once: the old level screen is gone or going (a restart too): the UI forgets it (ui_common.lua)
  U.guard(Diag.ui_game_flow_created, obj)
  -- a level or a menu: the map's objects are gone or going; drop them untouched (the crash rule, map_shuffle.lua)
  if not tostring(Diag.ui_flow_class):find("MapCrash", 1, true) then U.guard(Diag.forget_map_objects) end
  -- the main menu: another save may be loaded from here, so it must be re-synced again (variables only)
  if Diag.ui_flow_class == "LavaMenuGameFlow" then U.guard(Diag.save_may_change, AP) end
  local name, flow_path = "?", U.path_of(obj) -- (read now: the flow can be gone when the 300 ms are over)
  pcall(function() name = obj:GetFullName() end)
  ExecuteWithDelay(300, function() ExecuteInGameThread(function() U.guard(Core.flow_step, AP, name, flow_path) end) end)
end

-- 0.3 s later
function Core.flow_step(AP, name, flow_path)
  local is_level = name:find("LavaSPGameFlow", 1, true) ~= nil
  local st = {}
  pcall(function()
    local sm = Diag.save_manager()
    for _, k in ipairs({ "1-1", "1-2", "2-1" }) do
      local r = sm:GetLevelCompletionData(k)
      st[#st + 1] = k .. " unlocked=" .. tostring(r.bUnlocked) .. " completed=" .. tostring(r.bCompleted)
    end
  end)
  AP.log("[newsave] game flow created: " .. name .. " | " .. table.concat(st, "; "))
  if is_level then Core.level_loaded(flow_path)
  elseif Diag.level_watch then
    -- left the level (map / menu): one last look, then stop watching
    U.guard(Diag.watch_level_poll, AP, "leaving the level")
    Diag.level_watch = nil
  end
  U.guard(Diag.relic_hooks, AP)
  U.guard(Diag.eol_hooks, AP)
  U.guard(Core.cinematic_hooks, AP) -- when the map cinematic ends
  -- the save re-sync calls this first, so a clear made during the level visit is seen before it is compared
  AP.before_resync = function() U.guard(Diag.watch_level_poll, AP, "before the save re-sync") end
  U.guard(Diag.death_hooks, AP) -- death detection (DeathLink) is always on; its extra logging only with the probe
  if is_level then Core.level_steps(AP, name) end
  if Core.auto_skip_intro and AP.slot and name:find("/L134/", 1, true) then Core.skip_intro(AP, flow_path) end
end

-- A level: what is remembered of the one before is over.
function Core.level_loaded(flow_path)
  -- (its name is needed a few seconds from now; the first lookup costs 0.2-0.3 s, here behind the loading screen)
  U.find(flow_path)
  Diag.leaving_map = nil -- the level has loaded
  Diag.eol_fresh, Diag.eol_rules, Diag.eol_called = false, nil, {}
  -- a new level visit: delayed work started for the level before is now stale (see Diag.level_later)
  Diag.level_gen = (Diag.level_gen or 0) + 1
  U.guard(Diag.feed_new_screen) -- the message feed moves to the level HUD
  Core.came_from_level = true -- the next map load comes back from this level
  -- (no results reset: writing the results values never works (UpdateData fails); the
  --  end-of-level hooks tell when the results are this level's instead. reset_result_gems is kept, unused.)
  Diag.tt_reported, Diag.tt_active, Diag.tt_completed, Diag.tt_rules = false, false, false, nil
end

-- A level: what the mod does in it, now and during its first seconds.
function Core.level_steps(AP, name)
  U.guard(Diag.journal_level_loaded, AP, name) -- (started from the Journal? then it is the level played now)
  U.guard(Diag.watch_level_start, AP)
  U.guard(Diag.reset_effect_queue) -- a new level: a stuck or leftover effect run is dropped
  ExecuteWithDelay(4000, function() ExecuteInGameThread(function() U.guard(Diag.reset_lives_once, AP) end) end)
  -- the effects' lookups, done now so the first extra or trap of the level does not stall play
  -- (its last step applies the items that arrived during loading; the later timer is a safety net for when
  -- the warm-up could not run)
  local warm_ms, safety_ms = 4500, 9000
  pcall(function() local E = require("effects"); warm_ms, safety_ms = E.warm_start_ms, E.warm_safety_ms end)
  ExecuteWithDelay(warm_ms, function() ExecuteInGameThread(function() U.guard(Diag.warm_level_lookups, AP) end) end)
  ExecuteWithDelay(safety_ms, function() ExecuteInGameThread(function()
    if #(AP.pending_effects or {}) > 0 and AP.log then
      AP.log("[rules] level start: safety timer, applying the items that came while loading")
    end
    U.guard(Diag.flush_effects, AP)
  end) end)
end

-- AUTO SKIP: with an Archipelago seed active, a brand-new save does not play the intro levels. The mod marks
-- Rude Awakening and N. Sanity Peak as COMPLETED (that is how the game knows the intro is done, so it does
-- not send you back into Rude Awakening next time), then sends the game to the world map. The game is
-- still loading at first, so the map request is repeated (see below) until the map appears.
function Core.skip_intro(AP, flow_path)
  local sm, fresh = Diag.save_manager(), false
  pcall(function()
    fresh = not sm:GetLevelCompletionData("1-1").bCompleted or not sm:GetLevelCompletionData("1-2").bCompleted
  end)
  if not fresh then return end
  pcall(function() sm:SetLevelComplete("1-1", true) end)
  pcall(function() sm:SetLevelComplete("1-2", true) end)
  Diag.new_save_spawn = true -- first map load: start on node 1-1 (see shuffle_apply)
  AP.log("[newsave] intro levels marked completed; going to the world map")
  -- (1) Every level is unlocked in the save BEFORE the map loads, so the game draws the first map with every
  -- level open (green); at the map's start-up it would be too late for the first map. (2) The first map
  -- request goes out right after that (about 1 s in). (3) Another request only if the level is still there 6 s
  -- after a request that worked, so two loads never overlap. (4) The level's
  -- game flow is kept by name, not as an object (the crash rule).
  U.guard(Core.newsave_to_map, AP, flow_path, sm)
end

-- ------------------------------------------------------------------ every 2 s
-- Hook set-up retries (each failed try looks the game function up, which costs time): only on the
-- map, or every 10 s as a fallback. The map notification also triggers them at once.
-- (only on the map: retrying while in a menu or a level cost ~37 ms every 10 s = a stutter in levels;
--  the map notification sets the hooks up as soon as the map exists)
function Core.retry_hooks(AP)
  if Diag.on_map() or (not Diag.map_notify_ok and Core.tick % 5 == 0) then
    if Diag.auto_shuffle then U.guard(Diag.hook_auto_shuffle, AP) end
    U.guard(Diag.hook_camera, AP) -- the map-node hook is needed for the level overlay even with the shuffle off
    if not Diag.panel_hooked then U.guard(Diag.hook_panel, AP) end
  end
end

-- Redraw the open level's outlines / "Left:" if its check state changed (save scan, new seed settings).
-- Cheap: apply_level_overlay returns at once when nothing changed.
-- Only while the cached panel is alive (inside a level there is no panel: no widget search every 2 s).
function Core.refresh_panel(AP)
  -- just back on the map: redraw the panel of the node you stand on once the new panel exists
  if Core.redraw_after_map and (Core.redraw_key or Diag.overlay_key) and not Diag.lock_pending then
    Core.redraw_after_map = Core.redraw_after_map > 1 and Core.redraw_after_map - 1 or nil
    local live = Diag.live_panel(Core.redraw_after_map == nil or Core.redraw_after_map <= 2) -- (search: late tries)
    if live then
      Core.redraw_after_map = nil
      local key = Core.redraw_key or Diag.overlay_key
      Diag.overlay_key = key
      U.guard(Diag.apply_level_overlay, AP, key, true)
      AP.log("[mapready] level panel redrawn after coming back: " .. tostring(key) ..
        " -> " .. tostring(Diag.top_text))
    end
  end
  if Diag.overlay_key and not Diag.lock_pending then
    if Diag.live_panel() then U.guard(Diag.apply_level_overlay, AP, Diag.overlay_key) end
  end
end

function Core.watch(AP)
  local t0 = Diag.now_ms()
  Core.tick = (Core.tick or 0) + 1
  -- where the time goes: each part taking 2 ms or more is named in the "[time] background
  -- check took" line, e.g. "[save scan 31, panel 74]"
  local laps, last = {}, t0
  local function lap(name)
    local now = Diag.now_ms()
    if now - last >= 2 then laps[#laps + 1] = string.format("%s %.0f", name, now - last) end
    last = now
  end
  Core.retry_hooks(AP)
  lap("hooks")
  if Diag.dev_mode then U.guard(Diag.load_debug_state, AP) end -- the debug panel: developer mode only
  U.guard(Diag.poll_level_end, AP)
  lap("level end")
  -- PERFORMANCE: everything below that searches for game objects only runs on the world map.
  -- Inside a level these searches (FindAllOf / FindFirstOf over every object) cost frame time for nothing.
  local on_map = Diag.on_map()
  if on_map and Core.tick % 3 == 0 then U.guard(Diag.apply_top_text, AP) end -- safety net only
  lap("top line")
  if on_map then Core.refresh_panel(AP) end
  lap("panel")
  U.guard(Diag.apply_nverted_block, AP) -- cheap: only writes when the value is wrong
  U.guard(Diag.apply_triple_spin, AP)   -- once per level and value
  U.guard(Diag.log_progress, AP)        -- logs passes / keys / open dimensions when they change
  lap("unlocks")
  if on_map and Diag.sync then U.guard(Diag.sync.tick, AP) end -- save re-sync after a (re)connect
  lap("re-sync")
  U.guard(Diag.poll_bz, AP)
  lap("N. Verted")

  if on_map then Diag.save_check(AP, Core.tick, lap) end
  -- an item arrived that opens what is on screen: the spot you stand on, the list of Level Stats
  if on_map then U.guard(Diag.lock_refresh, AP) end
  U.guard(Diag.journal_refresh, AP)
  U.guard(Diag.preview_refresh, AP)
  lap("locks")
  if not on_map then Core.scan_on_map_return = true; Core.after_level = true end
  if not on_map then U.guard(Diag.watch_level_poll, AP, "in the level") end
  lap("level watch")
  local dt = Diag.now_ms() - t0
  if Diag.timing_on and dt >= 4 then
    AP.log(string.format("[time] background check took %.1f ms (%s)%s", dt, on_map and "on map" or "in a level",
      #laps > 0 and (" [" .. table.concat(laps, ", ") .. "]") or ""))
  end
end

-- ------------------------------------------------------------------ set-up, when the game starts
-- The test keys, developer mode only (Diag.test_key registers nothing otherwise)
function Core.bind_test_keys(AP)
  local ok, err = pcall(Diag.test_key, Key.F9, function()
    ExecuteInGameThread(function()
      Diag.dump(AP, "F9")
    end)
  end)
  -- Ctrl+O: object scan (a finished research probe). Not F11: that also leaves fullscreen. Developer mode only, like
  -- every test key.
  U.guard(Diag.test_key, Key.O, function() ExecuteInGameThread(function() U.guard(Diag.obj_scan, AP) end) end,
    { ModifierKey.CONTROL })
  -- F7: switch ALL locks off/on (test the shuffle on its own). Takes effect from the next node you walk onto.
  U.guard(Diag.test_key, Key.F7, function() ExecuteInGameThread(function()
    Diag.locks_off = not Diag.locks_off
    AP.log("[keys] F7: locks " .. (Diag.locks_off and "OFF (nothing is locked)" or "ON"))
  end) end)
  -- F4: toggle the FULL node shuffle (all nodes rotated across dimensions, applied at map start-up).
  U.guard(Diag.test_key, Key.F4, function() ExecuteInGameThread(function()
    pcall(function()
      Diag.hook_auto_shuffle(AP)
      Diag.auto_shuffle = not Diag.auto_shuffle
      AP.log("[keys] F4: full shuffle " .. (Diag.auto_shuffle and "ON" or "OFF"))
      if Diag.auto_shuffle then Diag.shuffle_apply(AP) else Diag.shuffle_undo(AP) end
    end)
  end) end)
  -- F5: REPLAY the "first arrival" cutscenes (e.g. entering Eggipus / Sn@xx for the first time) for testing.
  -- Marks every map node's first-arrival cinematic as NOT seen, in the game's memory (saved when the game saves).
  U.guard(Diag.test_key, Key.F5, function() ExecuteInGameThread(function() U.guard(Diag.reset_arrival_cutscenes, AP) end) end)
  U.guard(Diag.test_key, Key.F6, function() ExecuteInGameThread(function() U.guard(Diag.map_open_paths, AP) end) end)
  -- (only in developer mode: otherwise nothing is bound, and "F9 keybind: true" would mislead)
  if Diag.dev_mode then AP.log("[diag] F9 keybind: " .. tostring(ok) .. (ok and "" or (" " .. tostring(err)))) end
end

-- What the mod asks the game to tell it: a map, a finish line, a tape, a game flow was made.
function Core.watch_new_objects(AP)
  -- The map object announces itself when it is created: remember it (no searching) and set up the map hooks.
  local okn, errn = pcall(NotifyOnNewObject, "/Script/Lava.LavaOverlandMapGameFlow", function(obj)
    U.guard(Core.map_created, AP, obj)
  end)
  Diag.map_notify_ok = okn
  -- LEVEL END (clear detection that does not rely on the save): every level has one finish-line actor
  -- (LD_LevelEnd_C) whose LevelEnded flag turns true when you finish. The game tells us when it is created;
  -- the 2 s watcher then only reads one flag. Used for the two intro levels, whose "completed" save flag the
  -- mod sets itself (see AP.intro_levels).
  -- (registered on the game's own C++ class: the Blueprint class is not loaded yet when the mod starts, and a
  --  notification on it never fired)
  local okle = pcall(NotifyOnNewObject, "/Script/Lava.LavaLevelEnd", function(obj)
    Diag.level_end_path = Diag.obj_path(obj) -- its name only, looked up for each read (level_results.lua)
    Diag.level_end_reported = false
  end)
  AP.log("[diag] level-end notification: " .. tostring(okle))
  pcall(NotifyOnNewObject, "/Script/Lava.LavaFlashbackCollectible", function(obj) U.guard(Core.tape_created, AP, obj) end)
  pcall(NotifyOnNewObject, "/Script/Lava.LavaGameFlow", function(obj) U.guard(Core.flow_created, AP, obj) end)
  AP.log("[diag] map notification: " .. tostring(okn) .. (okn and "" or (" " .. tostring(errn))))
end

function Core.watch_loop(AP)
  ExecuteInGameThread(function() U.guard(Core.watch, AP) end)
  return false -- (keep looping)
end

function Diag.install(AP)
  Diag.AP = AP
  -- a check of a level still locked in the seed is kept until it opens (main.lua), and the player is told once
  AP.level_locked = Diag.level_locked
  AP.say_locked = function(name)
    Diag.ap_say(name .. " is still locked: its checks are sent once it opens", "yellow")
  end
  U.guard(Diag.feed_install, AP) -- in-game message feed (ui_feed.lua)
  U.guard(Diag.ui_watch_level_screen, AP) -- new level screens (restart!): forget the old one's widgets (ui_common.lua)
  U.guard(Diag.cbox_install, AP) -- connect box, F1 (ui_connectbox.lua)
  U.guard(Diag.chat_install, AP) -- chat box, F2 (ui_chat.lua)
  -- Seed settings: apply now if already loaded, and again whenever the client rewrites them.
  if AP.on_slot then
    AP.on_slot[#AP.on_slot + 1] = function(slot)
      Diag.apply_slot(slot)
      ExecuteInGameThread(function()
        U.guard(Diag.apply_nverted_block, AP)
        if Diag.overlay_key then U.guard(Diag.apply_level_overlay, AP, Diag.overlay_key, true) end
      end)
    end
  end
  if AP.slot then U.guard(Diag.apply_slot, AP.slot) end
  Core.watch_new_objects(AP)
  local oks, sync = pcall(require, "sync")
  if oks then Diag.sync = sync else AP.log("[sync] module not loaded: " .. tostring(sync)) end
  Core.bind_test_keys(AP)
  U.guard(Diag.hook_map_events, AP)
  -- game update safety: a few seconds in (the feed is ready to say it), once
  ExecuteWithDelay(3000, function() ExecuteInGameThread(function() U.guard(Core.game_check, AP) end) end)
  local ok2, err2 = pcall(LoopAsync, 2000, function() return Core.watch_loop(AP) end)
  AP.log("[diag] watcher loop: " .. tostring(ok2) .. (ok2 and "" or (" " .. tostring(err2))))
end

-- (hooks.lua uses what require("core") returns as the shared table: Diag.install, Diag.level_gen,
-- Diag.apply_effect...; this file's own table is reachable as Diag.core, for the tests)
Diag.core = Core
return Diag
