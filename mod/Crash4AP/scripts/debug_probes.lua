-- DEVELOPER TOOLS (developer mode only, nothing here is needed to play): the debug panel file (debug_state.lua, from
-- debug_panel.py), its save-sync button, and the test keys' work: F9 snapshot, Ctrl+O object scan, F5 replay of
-- the first-arrival cutscenes. The finished research probes that used to live here (results, time trial, deaths,
-- panel, icons, islands, input, culling...) were removed in the clean-up (Branch 3 item 10). What they found is in
-- docs/FINDING_HOOKS.md and the branch notes; their code is in the git history. diagnostics.lua loads this file.
local D = require("generated_data")
local Diag = require("diag")
-- (Branch 3 item 12: this file's own names live in its own table, Probes; only the names other files use stay on the
-- shared Diag table: Diag.dump, Diag.fake_counts, Diag.load_debug_state, Diag.obj_scan, Diag.reset_arrival_cutscenes.
-- Tests reach the rest through require("debug_probes").)
local Probes = {}
local U = require("util")
local try, text_of, node_name = U.try, U.text_of, U.node_name
local Req = require("requirements") -- the debug panel's test requirements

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

-- F9 (developer mode): a snapshot of the world, the save manager and a few game objects in the log.
function Diag.dump(AP, label)
  AP.log("[diag] ===== snapshot " .. (label or "") .. " =====")
  AP.log("[diag] world: " .. try(function() return FindFirstOf("World"):GetFullName() end))
  AP.log("[diag] save manager: " .. tostring(Diag.save_mgr_path or (Diag.save_manager() and Diag.save_mgr_path)))
  describe_class(AP, "LavaPlayerState", { "CollectedWumpa", "TotalWumpa", "LivesWumpaKey" })
  describe_class(AP, "LD_LevelEnd_C", { "CurrentLevel", "LevelEnded", "Int_ClearGem", "Int_VHS" })
  describe_class(AP, "LavaCollectibleGem", { "GemType" })
  AP.log("[diag] ===== end snapshot =====")
end

-- DEBUG PANEL: debug_panel.py writes %LOCALAPPDATA%\Crash4AP\debug_state.lua. We re-read it every 2 s and,
-- when its text changed, replace the test values (owned items, locked dimensions, fake counts, requirements).
Probes.debug_last_text = nil
function Diag.load_debug_state(AP)
  local f = io.open(AP.root .. "debug_state.lua", "r")
  if not f then return end
  local text = f:read("*a")
  f:close()
  if not text or text == "" or text == Probes.debug_last_text then return end
  local chunk, err = load(text, "debug_state", "t", {})
  if not chunk then AP.log("[debug] debug_state.lua does not parse: " .. tostring(err)); return end
  local ok, st = pcall(chunk)
  if not ok or type(st) ~= "table" then AP.log("[debug] debug_state.lua did not return a table"); return end
  Probes.debug_last_text = text
  -- A sync request is carried out only when its id CHANGES while the game runs (never from an old file at start-up).
  local sid = st.sync and st.sync.id
  if Probes.debug_loaded_once and sid and sid ~= Probes.sync_done_id then
    Probes.sync_done_id = sid
    local n = tonumber(st.sync.gems) or 0
    AP.log("[sync] request: " .. n .. " gems")
    Probes.sync_gems(AP, n)
  else
    Probes.sync_done_id = sid or Probes.sync_done_id
  end
  Probes.debug_loaded_once = true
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
function Probes.sync_gems(AP, n)
  -- never with a seed: it pauses check sending for the whole game session
  if AP.slot ~= nil then AP.log("[sync] sync gems refused: a seed is loaded (it would stop checks being sent)"); return end
  local sm = Diag.save_manager()
  if not sm then AP.log("[sync] no LavaSaveManager"); return end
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


-- Ctrl+O (developer mode): one-off read-only scan of all UObjects; writes names that look related to level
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

function Diag.reset_arrival_cutscenes(AP)
  local sm = Diag.save_manager()
  if not sm then AP.log("[keys] F5: no save manager (load a save first)"); return end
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

return Probes
