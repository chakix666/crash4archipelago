-- diagnostics.lua: development aids. Nothing here sends checks; it only writes to
-- UE4SS.log so we can see what the game is doing.
--   F9 = one snapshot (world, player state, level table rows, key probe).
-- Hooks on busy functions only COUNT their calls. They never dump, because
-- UpdateCrateCounts fires on every crate and a dump per call froze the game.

local D = require("generated_data")
local Diag = require("diag")
local U = require("util")
local try, text_of, norm_name, val, valid, node_name = U.try, U.text_of, U.norm_name, U.val, U.valid, U.node_name
-- The game-side features, one file each (split out of this file; see each file's header):
require("locks")
require("level_panel")
require("map_shuffle")
require("level_results")
require("effects")
require("ui_common") -- shared UI helpers (UI experiment 1, the former ui_overlay.lua, is in the git history)
require("ui_feed")
require("ui_items")
require("ui_status")
require("ui_connectbox")
require("ui_chat")
require("debug_probes")
-- Camera fix attempt: the camera controller picks a camera spot from the node's target level. While
-- its ArrivedAtLocation/PlayerLeftLocation run, show it the node's REAL level, then put the shuffled
-- one back a moment later (the panel and loader read the target after that).
-- SWITCHES, all IN USE by the randomiser (do not switch off). The always-off experiment switches were removed in the
-- clean-up (Branch 3 item 10); they and their code are in the git history.
--   lock_invalid_test + lock_text_test: despite the names, these ARE how a node is locked and its lock text shown
-- LOG ONLY: timing_on ('[time]' lines)
Diag.cam_fix = true
Diag.cam_invert = true
-- (2026-12-12, performance: off. On every arrival this asked the shown level's REAL node to load its island
-- (PreArrive), from before every island was loaded once per map load (uncull_all + keep_islands); the island load was
-- the likely hitch when walking onto a node. Back to true if islands go missing when arriving somewhere.)
Diag.uncull_target = false
Diag.uncull_all = true -- after every map load: load every island
Diag.open_all = true    -- after every map load: open every path and node
Diag.paths_unlock_call = true -- the game's own path Unlock() at the 8 s map pass
Diag.auto_skip_intro = true -- new save + Archipelago seed: skip Rude Awakening, go to the map
Diag.unlock_levels = true -- unlock every level in the save at map load (needed for islands on new saves)
Diag.camera_world_trick = true -- load every dimension's world through the camera controller at map load
Diag.keep_islands = true -- empty every node's 'islands to switch off on arrival' list at map load
Diag.lock_invalid_test = true
Diag.lock_text_test = true
Diag.timing_on = true -- TIMING LOG: '[time]' lines measuring each node move in milliseconds
Diag.lock_special = {} -- extra bosses / B-levels to lock by name (true = all); dimension locks cover the rest

-- Back at the main menu (found in the owner's test): from here ANOTHER save can be loaded, a new one or
-- an old one, and the re-sync had only matched the save loaded before. A save with the final boss already beaten,
-- loaded this way, could then have sent GOAL at once. So the re-sync is due again: until the next map, checks and
-- GOAL from the save wait (AP.sync_pending), then the loaded save is matched to the seed like after a connect.
function Diag.save_may_change(AP)
  if AP.synced_session ~= nil then
    AP.log("[sync] back at the main menu: the next save loaded is re-synced before anything from it is sent")
  end
  AP.synced_session = nil
  if Diag.sync then Diag.sync.dry_done = nil end
  Diag.save_mgr_path = nil -- another save may be loaded: find the save manager again (Diag.save_manager)
end

-- POLISH ITEM 3: the game's "a cinematic has ended" call. The map-cinematic skip below keeps trying until the
-- entered level's one ("Start_...") has ended. (The research hooks that found how cinematics work were removed in the
-- clean-up, Branch 3 item 10; they are in the git history.)
function Diag.cinematic_ended(AP, name)
  AP.log("[cinematic] ended: " .. tostring(name))
  -- a new save's intro movie has ended: the game takes the map request now
  if Diag.newsave_request and tostring(name):find("LevelIntroCinematic", 1, true) then
    pcall(Diag.newsave_request, "the intro movie ended")
  end
  if tostring(name):find("^Start_") or tostring(name):find("^Enter_") then Diag.map_cinematic_skipped = true end
end
function Diag.cinematic_hooks(AP)
  if Diag.cine_hooked then return end
  Diag.cine_hooked = true
  local ok = pcall(RegisterHook, "/Script/Lava.LavaCinematicController:BP_EndCinematic", function(self)
    local name, cls = "?", "?"
    pcall(function() name = self:get().FriendlyName:ToString() end)
    pcall(function() cls = self:get():GetClass():GetFName():ToString() end)
    pcall(Diag.cinematic_ended, AP, name .. " (" .. cls .. ")")
  end)
  AP.log("[cinematic] end hook: " .. tostring(ok))
end

-- POLISH ITEM 3: entering a Tawna / Dingodile / Cortex level from the map plays its map cinematic first: the game
-- moves the camera to where the level happens in the story ("Start_9-3", class OLMap_BuddyStartCinematic_C; owner's
-- test 2026-12-11). The owner's choice: skip that one only (the level's own intro stays). The game never told us when
-- one starts (BP_OnCinematicStarted did not fire), so after a level is picked the mod looks a few times over 1.5 s for
-- a running one and calls its own skip (BP_SkipCinematic, what the skip button does). A short search on the map,
-- only after picking a level. Nothing is kept between looks (the crash rule).
Diag.skip_map_cinematic_on = true
Diag.map_cinematic_tries_ms = { 200, 500, 900, 1500 }
-- The cinematic of the level entered: named "Start_" + its save key, without the B of a hub's second level
-- (The Crate Escape 9-3B -> "Start_9-3"; owner's test). Every controller answered IsInCinematic() true, so the first
-- running one was the wrong one (Start_5-3B skipped while Start_9-3 played, owner's test 2026-12-11).
-- 2026-12-12 (owner): Hook, Line, and Sinker (3-2) played "Enter_3-2", a story cinematic of a normal level, so
-- "Enter_" + the key is looked for too.
function Diag.map_cinematic_names(key)
  key = tostring(key or "")
  local names = { "Start_" .. key }
  local plain = key:gsub("B$", "")
  if plain ~= key then names[#names + 1] = "Start_" .. plain end
  names[#names + 1] = "Enter_" .. key
  return names
end
-- The map's cinematic controllers to look through: the "Start_" ones' class first; the "Enter_" ones' class is not
-- known yet, so also every cinematic controller (the base class; the end hook logs each ended one's class).
Diag.map_cinematic_classes = { "OLMap_BuddyStartCinematic_C", "LavaCinematicController" }
-- PERFORMANCE (owner 2026-12-12: a big hitch when entering a level): picking a level searched every object in the
-- game twice (two FindAllOf) to rename the cinematic, and the skip looked 4 more times over 1.5 s (8 more searches),
-- for every level, also those without a map cinematic. Now the map's Start_ / Enter_ cinematics are indexed ONCE per
-- map load (names and object paths, map_ready); picking a level looks up only the wanted names by path, and the skip
-- tries run only if a wanted cinematic exists and the rename did not work.
Diag.cine_index = nil
function Diag.index_map_cinematics(AP)
  local t0 = Diag.now_ms()
  local idx, n = {}, 0
  for _, cls in ipairs(Diag.map_cinematic_classes) do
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
  Diag.cine_index, Diag.cine_index_gen = idx, Diag.map_gen
  AP.log(string.format("[cinematic] map cinematics indexed: %d (%.0f ms)", n, Diag.now_ms() - t0))
  return n
end
-- The wanted cinematics that exist on this map: { { c = controller, name = its index name } }. From the index (one
-- lookup by path each); without an index for this map load, the old search.
function Diag.map_cinematics(wanted)
  local list = {}
  if Diag.cine_index and Diag.cine_index_gen == Diag.map_gen then
    for _, name in ipairs(wanted) do
      local c = Diag.cine_index[name] and U.find(Diag.cine_index[name])
      if c then list[#list + 1] = { c = c, name = name } end
    end
    return list
  end
  local want, seen = {}, {}
  for _, n in ipairs(wanted) do want[n] = true end
  for _, cls in ipairs(Diag.map_cinematic_classes) do
    for _, c in ipairs(FindAllOf(cls) or {}) do
      local name
      pcall(function() if c:IsValid() then name = c.FriendlyName:ToString() end end)
      if name and want[name] and not seen[name] then seen[name] = true; list[#list + 1] = { c = c, name = name } end
    end
  end
  return list
end
function Diag.skip_map_cinematic(AP)
  if not Diag.skip_map_cinematic_on or Diag.map_cinematic_skipped or not Diag.entered_level then return end
  local wanted = Diag.map_cinematic_names(Diag.entered_level)
  local by_name = {}
  for _, e in ipairs(Diag.map_cinematics(wanted)) do by_name[e.name] = e.c end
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
-- ROUND 4 (experiment, owner 2026-12-11: the camera still jumped to the cinematic's first frame before the skip):
-- the game asks for a level's map cinematic BY NAME when a level is picked. Just before the game handles the pick
-- (the LevelSelect hook runs first), the entered level's controller gets another name, so the game should not find
-- it and play nothing. The skip above stays as the fallback (it also looks for the new name). The map is made again
-- when it next loads, so the rename does not last.
-- Owner's tests 2026-12-11: no cinematic and no camera jump; the player comes back on the right node (the one wrong
-- return after The Crate Escape happened with the plain skip too, and not again since). The final choice.
Diag.rename_map_cinematic_on = true
function Diag.rename_map_cinematic(AP, key)
  Diag.map_cinematic_renamed = nil
  if not Diag.rename_map_cinematic_on then return end
  Diag.map_cinematic_found = false
  for _, e in ipairs(Diag.map_cinematics(Diag.map_cinematic_names(key))) do
    local c, name = e.c, e.name
    Diag.map_cinematic_found = true
    do
      local new = name .. "_skip"
      local ok, err = pcall(function() c.FriendlyName = FName(new) end)
      local now = "?"
      pcall(function() now = c.FriendlyName:ToString() end)
      if ok and now == new then Diag.map_cinematic_renamed = new end
      AP.log("[cinematic] renamed " .. name .. " -> " .. tostring(now) .. " so the game does not start it " ..
        (ok and "ok" or ("FAILED: " .. tostring(err))))
      return
    end
  end
end
function Diag.skip_map_cinematic_soon(AP)
  Diag.map_cinematic_skipped = false
  -- nothing to skip: this level has no map cinematic here, or the rename worked (the game will not find it)
  if not Diag.map_cinematic_found or Diag.map_cinematic_renamed then return end
  for _, ms in ipairs(Diag.map_cinematic_tries_ms) do
    ExecuteWithDelay(ms, function() ExecuteInGameThread(function() pcall(Diag.skip_map_cinematic, AP) end) end)
  end
end

-- GAME UPDATE SAFETY (Branch 3, item 9): at start-up, check that the game's own classes and functions the mod relies
-- on are still there, and which build of the game this is. A game patch that renames or removes one would otherwise
-- make a feature fail without a word. Only built-in (/Script/) classes and functions: they exist from the start
-- (blueprint screens and panels load later). Properties cannot be looked up by name, so for those (the level's rules
-- list ActiveObjectRules, the N. Verted unlock level BZUnlockLevel) their class is checked. Read-only, once.
Diag.game_exe_bytes = 73440520 -- CrashBandicoot4.exe of the Steam build the mod was made and tested on (2026)
Diag.game_needs = {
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
function Diag.file_size(path)
  if not path then return nil end
  local f = io.open(path, "rb")
  if not f then return nil end
  local size = f:seek("end")
  f:close()
  return size
end
-- Returns the missing names and the exe's size. Says it in the log always, and in the feed only when something
-- does not match.
function Diag.game_check(AP)
  local missing = {}
  for _, name in ipairs(Diag.game_needs) do
    local o
    pcall(function() o = StaticFindObject("/Script/" .. name) end)
    local ok = false
    pcall(function() ok = o ~= nil and o:IsValid() end)
    if not ok then missing[#missing + 1] = name end
  end
  local size = Diag.file_size(AP.game_dir and (AP.game_dir .. "CrashBandicoot4.exe"))
  local same_build = size == Diag.game_exe_bytes
  local miss_text = #missing > 0 and (" (MISSING: " .. table.concat(missing, ", ") .. ")") or ""
  AP.log(string.format("[game] game check: %d of %d game functions found%s; CrashBandicoot4.exe %s bytes (%s)",
    #Diag.game_needs - #missing, #Diag.game_needs, miss_text, tostring(size or "?"), size == nil and "size unknown"
    or (same_build and "the build the mod was made for" or ("the mod was made for " .. Diag.game_exe_bytes))))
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

-- The game's own path Unlock() on every path (the 8 s pass after a save is loaded from the menu, as before 2026-12-12).
function Diag.unlock_paths(AP, why)
  local n = 0
  for _, p in ipairs(FindAllOf("LavaOverlandMapPath") or {}) do
    pcall(function() if p:IsValid() then p:Unlock(); n = n + 1 end end)
  end
  AP.log("[routes] called the game's own path Unlock() on " .. n .. " paths (" .. tostring(why) .. ")")
  return n
end

-- RESEARCH (owner 2026-12-12: the routes' redraw must follow a game event, not a time, so it works on slower and
-- faster PCs). Log, in groups, when the GAME (not the mod) calls the map's own unlock / complete events during the
-- map's start-up: "[mapevents] game called path OnUnlocked x106, node OnLocationUnlocked x53". The last group on a
-- slow start should be the late set-up that hides the routes. Log only; grouped so 100+ calls make one line.
Diag.map_event_fns = {
  "/Script/Lava.LavaOverlandMapPath:OnUnlocked", "/Script/Lava.LavaOverlandMapLocation:OnLocationUnlocked",
  "/Script/Lava.LavaOverlandMapLocation:OnLocationComplete", "/Script/Lava.LavaOverlandMapLocation:OnLocationArrive",
}
function Diag.hook_map_events_research(AP)
  if Diag.map_events_hooked then return end
  Diag.map_events_hooked = true
  local counts, pending = {}, false
  local res = {}
  for _, path in ipairs(Diag.map_event_fns) do
    local short = path:match("%.([%w_]+:[%w_]+)$"):gsub("LavaOverlandMap", "")
    local ok = pcall(RegisterHook, path, function()
      if Diag.our_map_calls then return end
      counts[short] = (counts[short] or 0) + 1
      if not pending then
        pending = true
        ExecuteWithDelay(300, function()
          pending = false
          local parts = {}
          for k, v in pairs(counts) do parts[#parts + 1] = k .. " x" .. v end
          table.sort(parts)
          counts = {}
          AP.log("[mapevents] the game called " .. table.concat(parts, ", "))
        end)
      end
    end)
    res[#res + 1] = short .. "=" .. tostring(ok)
  end
  AP.log("[mapevents] research hooks: " .. table.concat(res, " "))
end

-- NEW SAVE: unlock every level in the save, then ask the intro level's game flow (by name) for the world map.
function Diag.newsave_to_map(AP, flow_path, sm)
  Diag.skip_gen = (Diag.skip_gen or 0) + 1
  local g = Diag.skip_gen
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
  -- (owner's tests 14:54 / 15:02: the game ignores LoadLevel while the intro movie plays (13-14 s), and the movie
  -- had not started yet 1 s in. So the mod watches for the movie every 0.5 s (found once by a search, then by name)
  -- and skips it as soon as it plays (its own BP_SkipCinematic); the moment it has ended (Diag.cinematic_ended) the
  -- map is asked for at once. Tries every 5 s are the fallback; requests made while the movie played do not count.)
  local last_ok, t_start, movie_path, movie_done, skip_logged = nil, Diag.now_ms(), nil, false, false
  local function request(why, force)
    if Diag.skip_gen ~= g or Diag.on_map() then return false end -- map reached (or a newer attempt)
    local flow = flow_path and U.find(flow_path)
    if not flow then return false end -- the level is gone: the map is loading
    if not force and last_ok and Diag.now_ms() - last_ok < 6000 then return true end -- one is loading: never two
    local ok, err = pcall(function() flow:LoadLevel(FName("L111_MASTER")) end)
    if ok and (movie_done or not movie_path) then last_ok = Diag.now_ms() end
    AP.log(string.format("[newsave] %s (%.0f ms in): LoadLevel('L111_MASTER') ok=%s %s", why, Diag.now_ms() - t_start,
      tostring(ok), tostring(err)))
    return true
  end
  -- (owner's test 15:08: a request the moment the movie ended was ignored too; one 6 s later worked. So after the
  -- movie: a request 1.5 s later, then every 2.5 s until the level is gone, i.e. the map is loading)
  local function after_movie(i)
    if i > 6 or not request("after the intro movie, try " .. i, true) then return end
    ExecuteWithDelay(2500, function() ExecuteInGameThread(function() after_movie(i + 1) end) end)
  end
  Diag.newsave_request = function()
    if movie_done then return end
    movie_done = true
    ExecuteWithDelay(1500, function() ExecuteInGameThread(function() after_movie(1) end) end)
  end
  local function try_map(i)
    if i > 8 then AP.log("[newsave] gave up asking for the map"); Diag.newsave_request = nil; return end
    if not request("try " .. i) then Diag.newsave_request = nil; return end
    ExecuteWithDelay(5000, function() ExecuteInGameThread(function() try_map(i + 1) end) end)
  end
  local function watch_movie(i)
    if movie_done or i > 30 or Diag.skip_gen ~= g or Diag.on_map() then return end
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

function Diag.install(AP)
  Diag.AP = AP
  pcall(Diag.feed_install, AP) -- in-game message feed (ui_feed.lua)
  pcall(Diag.ui_watch_level_screen, AP) -- new level screens (restart!): forget the old one's widgets (ui_common.lua)
  pcall(Diag.cbox_install, AP) -- connect box, F1 (ui_connectbox.lua)
  pcall(Diag.chat_install, AP) -- chat box, F2 (ui_chat.lua)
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
    Diag.leaving_map = nil -- a new map: we are on it again
    Diag.gameflow = obj
    local map_t = Diag.now_ms()
    -- Back on the map (bug: after a Time Trial the panel still listed the relics just earned until you
    -- walked off the node). The panel text from BEFORE the level was kept and written onto the new map's panel.
    -- Forget it, and redraw the panel of the node you stand on from the current check state (2 s watcher below).
    Diag.top_text, Diag.top_last, Diag.overlay_done_key, Diag.ov_cache = nil, nil, nil, nil
    Diag.top_empty = false
    Diag.redraw_after_map = 5 -- tries, one per 2 s watcher round
    pcall(Diag.feed_new_screen) -- the message feed moves to the new map screen
    pcall(Diag.items_new_screen) -- and the collected-items panel is drawn again
    -- (the "Crash 4 AP: message feed ready" line at the first map was removed, owner: the status line
    -- already shows the mod is there)
    -- Which level's panel to redraw: back from a level you stand on the node you entered, so the level you PLAYED
    -- (Diag.entered_level). Not Diag.overlay_key: after a shuffled level that held the node's real level (17:34 test:
    -- back from Rude Awakening on node 2-3B it showed Truck Stopped's checks, so the relics looked not counted).
    Diag.redraw_key = Diag.came_from_level and Diag.entered_level or nil
    Diag.came_from_level = false
    ExecuteWithDelay(500, function() ExecuteInGameThread(function()
      pcall(Diag.hook_camera, AP)
      if not Diag.panel_hooked then pcall(Diag.hook_panel, AP) end
      if Diag.auto_shuffle then pcall(Diag.hook_auto_shuffle, AP) end
    end) end)
    -- once the player has been placed on the map: open everything and load every island
    ExecuteWithDelay(Diag.map_ready_ms or 1500, function() ExecuteInGameThread(function() pcall(Diag.map_ready, AP) end) end)
    -- When the map is loaded straight from a save (not after a level), the game finishes setting the map up
    -- later, which undid the island loading and left paths undrawn. Run the camera trick and path drawing again.
    -- These passes redraw every path with the game's own "path unlocked" event, which also moves the map camera.
    -- Run while you were walking, that made the camera jump (Stage Dive -> Blast to the Past, at map
    -- load and after a level). So each pass waits until you are STANDING on a node (arrived at least 1 s ago),
    -- checking again every 0.5 s.
    local map_gen = (Diag.map_gen or 0) + 1
    Diag.map_gen = map_gen
    local function repeat_pass(ms, tries)
      if Diag.leaving_map then AP.log("[mapready] pass at " .. ms .. " ms skipped: entering a level"); return end
      if Diag.map_gen ~= map_gen or not Diag.on_map() then return end -- a newer map load took over
      local now = Diag.now_ms()
      local walking = Diag.t_left ~= nil and (Diag.t_arrive == nil or Diag.t_left > Diag.t_arrive)
      local just_arrived = Diag.t_arrive ~= nil and now - Diag.t_arrive < 1000
      if (walking or just_arrived) and tries < 60 then
        if tries == 0 then AP.log("[mapready] pass at " .. ms .. " ms waits until you stand still on a node") end
        ExecuteWithDelay(500, function() ExecuteInGameThread(function() repeat_pass(ms, tries + 1) end) end)
        return
      end
      -- (not before the game has opened the map itself: Diag.open_when_game_ready)
      if Diag.map_game_ready_gen == map_gen then pcall(Diag.open_everything, AP, true) end
      -- the paths' own Unlock() also moves the camera: only if you have not walked anywhere since the map loaded
      local moved = Diag.t_left ~= nil and Diag.t_left > map_t
      if ms == 8000 and Diag.paths_unlock_call and moved then
        AP.log("[mapready] skipped the path Unlock() call: you already walked on the map")
      elseif ms == 8000 and Diag.paths_unlock_call then
        pcall(Diag.unlock_paths, AP, "8 s pass")
      end
      if Diag.camera_world_trick and not Diag.auto_shuffle then pcall(Diag.load_worlds_via_camera, AP) end
      AP.log("[mapready] repeat pass at " .. ms .. " ms done" .. (tries > 0 and (" (waited " .. tries * 500 .. " ms for you to stand still)") or ""))
    end
    for _, ms in ipairs({ 4000, 8000 }) do
      ExecuteWithDelay(ms, function() ExecuteInGameThread(function() repeat_pass(ms, 0) end) end)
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
    Diag.level_end_path = Diag.obj_path(obj) -- its name only, looked up for each read (level_results.lua)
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
    -- at once: the old level screen is gone or going (a restart too): the UI forgets it (ui_common.lua)
    pcall(Diag.ui_game_flow_created, obj)
    -- a level or a menu: the map's objects are gone or going; drop them untouched (the crash rule, map_shuffle.lua)
    if not tostring(Diag.ui_flow_class):find("MapCrash", 1, true) then pcall(Diag.forget_map_objects) end
    -- the main menu: another save may be loaded from here, so it must be re-synced again (variables only)
    if Diag.ui_flow_class == "LavaMenuGameFlow" then pcall(Diag.save_may_change, AP) end
    ExecuteWithDelay(300, function() ExecuteInGameThread(function()
      local name = "?"
      pcall(function() name = obj:GetFullName() end)
      local st = {}
      pcall(function()
        local sm = Diag.save_manager()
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
        Diag.leaving_map = nil -- the level has loaded
        Diag.eol_fresh, Diag.eol_rules, Diag.eol_called = false, nil, {}
        -- a new level visit: delayed work started for the level before is now stale (see Diag.level_later)
        Diag.level_gen = (Diag.level_gen or 0) + 1
        pcall(Diag.feed_new_screen) -- the message feed moves to the level HUD
        Diag.came_from_level = true -- the next map load comes back from this level
        -- (no results reset: writing the results values never works (UpdateData fails); the
        --  end-of-level hooks tell when the results are this level's instead. reset_result_gems is kept, unused.)
        Diag.results_reset_ok = false
        Diag.tt_reported, Diag.tt_active, Diag.tt_completed = false, false, false
      end
      pcall(Diag.relic_hooks, AP)
      pcall(Diag.eol_hooks, AP)
      pcall(Diag.cinematic_hooks, AP) -- Polish item 3: when the map cinematic ends
      -- the save re-sync calls this first, so a clear made during the level visit is seen before it is compared
      AP.before_resync = function() pcall(Diag.watch_level_poll, AP, "before the save re-sync") end
      pcall(Diag.death_hooks, AP) -- death detection (DeathLink) is always on; its extra logging only with the probe
      if name:find("LavaSPGameFlow", 1, true) then
        pcall(Diag.watch_level_start, AP)
        pcall(Diag.reset_effect_queue) -- a new level: a stuck or leftover effect run is dropped (code review A 1.1)
        ExecuteWithDelay(4000, function() ExecuteInGameThread(function() pcall(Diag.reset_lives_once, AP) end) end)
        -- the effects' lookups, done now so the first extra or trap of the level does not stall play (Polish item 1)
        ExecuteWithDelay(4500, function() ExecuteInGameThread(function() pcall(Diag.warm_level_lookups, AP) end) end)
        ExecuteWithDelay(6000, function() ExecuteInGameThread(function() pcall(Diag.flush_effects, AP) end) end)
      end
      -- AUTO SKIP: with an Archipelago seed active, a brand-new save does not play the intro levels. The mod marks
      -- Rude Awakening and N. Sanity Peak as COMPLETED (that is how the game knows the intro is done, so it does
      -- not send you back into Rude Awakening next time), then sends the game to the world map. The game is
      -- still loading at first, so the map request is repeated (see below) until the map appears.
      if Diag.auto_skip_intro and AP.slot and name:find("/L134/", 1, true) then
        local sm, fresh = Diag.save_manager(), false
        pcall(function()
          fresh = not sm:GetLevelCompletionData("1-1").bCompleted or not sm:GetLevelCompletionData("1-2").bCompleted
        end)
        if fresh then
          pcall(function() sm:SetLevelComplete("1-1", true) end)
          pcall(function() sm:SetLevelComplete("1-2", true) end)
          Diag.new_save_spawn = true -- first map load: start on node 1-1 (see shuffle_apply)
          AP.log("[newsave] intro levels marked completed; going to the world map")
          -- 2026-12-12 (owner: shorten the intro cutscene and the 5 s wait; a crash at the map start after a new
          -- save): (1) every level is unlocked in the save BEFORE the map loads, so the game draws the first map
          -- with every level open (green); it used to happen at the map's start-up, too late for the first map.
          -- (2) The first map request goes out right after that (about 1 s in, not 5 s). (3) Another request only
          -- if the level is still there 6 s after a request that worked, so two loads never overlap. (4) The level's
          -- game flow is kept by name, not as an object (the crash rule).
          pcall(Diag.newsave_to_map, AP, U.path_of(obj), sm)
        end
      end
    end) end)
  end)
  AP.log("[diag] map notification: " .. tostring(okn) .. (okn and "" or (" " .. tostring(errn))))
  local oks, sync = pcall(require, "sync")
  if oks then Diag.sync = sync else AP.log("[sync] module not loaded: " .. tostring(sync)) end
  local ok, err = pcall(Diag.test_key, Key.F9, function()
    ExecuteInGameThread(function()
      Diag.dump(AP, "F9")
    end)
  end)
  -- Ctrl+O: object scan (a finished research probe). Was F1 (now the connect box), then F11 (F11 also leaves
  -- fullscreen; moved in Branch 3, owner). Developer mode only, like every test key.
  pcall(Diag.test_key, Key.O, function() ExecuteInGameThread(function() pcall(Diag.obj_scan, AP) end) end,
    { ModifierKey.CONTROL })
  -- (the F2 intro-levels test was removed: F2 is the chat box, and the automatic intro skip it tested
  --  works; it is in the git history)
  -- Developer mode only (Diag.test_key registers nothing otherwise):
  -- F7: switch ALL locks off/on (test the shuffle on its own). Takes effect from the next node you walk onto.
  pcall(Diag.test_key, Key.F7, function() ExecuteInGameThread(function()
    Diag.locks_off = not Diag.locks_off
    AP.log("[keys] F7: locks " .. (Diag.locks_off and "OFF (nothing is locked)" or "ON"))
  end) end)
  pcall(Diag.hook_map_events, AP)
  pcall(Diag.hook_map_events_research, AP)
  pcall(Diag.hook_save_writes, AP)
  -- game update safety: a few seconds in (the feed is ready to say it), once
  ExecuteWithDelay(3000, function() ExecuteInGameThread(function() pcall(Diag.game_check, AP) end) end)
  -- F4: toggle the FULL node shuffle (all nodes rotated across dimensions, applied at map start-up).
  pcall(Diag.test_key, Key.F4, function() ExecuteInGameThread(function()
    pcall(function()
      Diag.hook_auto_shuffle(AP)
      Diag.auto_shuffle = not Diag.auto_shuffle
      AP.log("[keys] F4: full shuffle " .. (Diag.auto_shuffle and "ON" or "OFF"))
      if Diag.auto_shuffle then Diag.shuffle_apply(AP) else Diag.shuffle_undo(AP) end
    end)
  end) end)
  -- F5: REPLAY the "first arrival" cutscenes (e.g. entering Eggipus / Sn@xx for the first time) for testing.
  -- Marks every map node's first-arrival cinematic as NOT seen, in the game's memory (saved when the game saves).
  pcall(Diag.test_key, Key.F5, function() ExecuteInGameThread(function() pcall(Diag.reset_arrival_cutscenes, AP) end) end)
  pcall(Diag.test_key, Key.F6, function() ExecuteInGameThread(function() pcall(Diag.map_open_paths, AP) end) end)
  -- (only in developer mode: otherwise nothing was bound, and "F9 keybind: true" in the log was misleading)
  if Diag.dev_mode then AP.log("[diag] F9 keybind: " .. tostring(ok) .. (ok and "" or (" " .. tostring(err)))) end

  -- Every 2 s: retry the level-end hooks until the class has loaded, and watch deaths.
  local ok2, err2 = pcall(LoopAsync, 2000, function()
    ExecuteInGameThread(function()
      local t0 = Diag.now_ms()
      Diag.tick = (Diag.tick or 0) + 1
      -- (Polish item 2) where the time goes: each part taking 2 ms or more is named in the "[time] background
      -- check took" line, e.g. "[save scan 31, panel 74]"
      local laps, last = {}, t0
      local function lap(name)
        local now = Diag.now_ms()
        if now - last >= 2 then laps[#laps + 1] = string.format("%s %.0f", name, now - last) end
        last = now
      end
      -- Hook set-up retries (each failed try looks the game function up, which costs time): only on the
      -- map, or every 10 s as a fallback. The map notification also triggers them at once.
      -- (only on the map: retrying while in a menu or a level cost ~37 ms every 10 s = a stutter in levels;
      --  the map notification sets the hooks up as soon as the map exists)
      if Diag.on_map() or (not Diag.map_notify_ok and Diag.tick % 5 == 0) then
        if Diag.auto_shuffle then pcall(Diag.hook_auto_shuffle, AP) end
        pcall(Diag.hook_camera, AP) -- the map-node hook is needed for the level overlay even with the shuffle off
        if not Diag.panel_hooked then pcall(Diag.hook_panel, AP) end
      end
      lap("hooks")
      if Diag.dev_mode then pcall(Diag.load_debug_state, AP) end -- the debug panel: developer mode only
      pcall(Diag.poll_level_end, AP)
      lap("level end")
      -- (text_test removed: finished experiment that read a file every 2 s)
      -- PERFORMANCE: everything below that searches for game objects only runs on the world map.
      -- Inside a level these searches (FindAllOf / FindFirstOf over every object) cost frame time for nothing.
      local on_map = Diag.on_map()
      if on_map and Diag.tick % 3 == 0 then Diag.top_last = nil; pcall(Diag.apply_top_text, AP) end -- safety net only
      lap("top line")
      -- Redraw the open level's outlines / "Left:" if its check state changed (save scan, new seed settings).
      -- Cheap: apply_level_overlay returns at once when nothing changed.
      -- Only while the cached panel is alive (inside a level there is no panel: no widget search every 2 s).
      -- just back on the map: redraw the panel of the node you stand on once the new panel exists
      if on_map and Diag.redraw_after_map and (Diag.redraw_key or Diag.overlay_key) and not Diag.lock_pending then
        Diag.redraw_after_map = Diag.redraw_after_map > 1 and Diag.redraw_after_map - 1 or nil
        local live = Diag.live_panel()
        if live then
          Diag.redraw_after_map = nil
          local key = Diag.redraw_key or Diag.overlay_key
          Diag.overlay_key = key
          pcall(Diag.apply_level_overlay, AP, key, true)
          AP.log("[mapready] level panel redrawn after coming back: " .. tostring(key) ..
            " -> " .. tostring(Diag.top_text))
        end
      end
      if on_map and Diag.overlay_key and not Diag.lock_pending then
        local pc, alive = Diag.panel_cache, false
        if pc then pcall(function() alive = pc:IsValid() end) end
        if alive then pcall(Diag.apply_level_overlay, AP, Diag.overlay_key) end
      end
      lap("panel")
      pcall(Diag.apply_nverted_block, AP) -- cheap: only writes when the value is wrong
      pcall(Diag.apply_triple_spin, AP)   -- once per level and value (Branch 1 step 5)
      pcall(Diag.log_progress, AP)        -- Branch 2: logs passes / keys / open dimensions when they change
      lap("unlocks")
      if on_map and Diag.sync then pcall(Diag.sync.tick, AP) end -- save re-sync after a (re)connect
      lap("re-sync")
      pcall(Diag.poll_bz, AP)
      lap("N. Verted")

      -- Save scan (43 save reads): on the map only. Level results are picked up as soon as you are back on the map.
      if on_map and (Diag.tick % 5 == 0 or Diag.scan_on_map_return) and AP.scan then
        Diag.scan_on_map_return = false
        pcall(AP.scan)
        lap("save scan")
        -- gems / relics / tapes in the save follow RECEIVED items (after the scan has sent any new checks).
        -- Only when something can have changed: back from a level, or new items received (it costs ~25 ms).
        local nrec = 0
        for _ in pairs((AP.received and AP.received.collect) or {}) do nrec = nrec + 1 end
        if Diag.sync and Diag.sync.enforce and (Diag.after_level or nrec ~= Diag.enforced_count) then
          pcall(Diag.sync.enforce, AP)
          Diag.enforced_count = nrec
          Diag.after_level = false
        end
        lap("save items")
      end
      if not on_map then Diag.scan_on_map_return = true; Diag.after_level = true end
      if not on_map then pcall(Diag.watch_level_poll, AP, "in the level") end
      lap("level watch")
      local dt = Diag.now_ms() - t0
      if Diag.timing_on and dt >= 4 then
        AP.log(string.format("[time] background check took %.1f ms (%s)%s", dt, on_map and "on map" or "in a level",
          #laps > 0 and (" [" .. table.concat(laps, ", ") .. "]") or ""))
      end
    end)
    return false
  end)
  AP.log("[diag] watcher loop: " .. tostring(ok2) .. (ok2 and "" or (" " .. tostring(err2))))
end

return Diag
