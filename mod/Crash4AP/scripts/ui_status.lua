-- CONNECTION STATUS (docs/DESIGN.md, section 5): is the Python client running, and is it
-- connected to the Archipelago server?
--
-- The client rewrites <bridge root>\status.txt every 2 s (worlds/crash4/status.py):
--   STATE <connected / connecting / waiting / reconnecting / refused / not_connected / closed>
--   SERVER <address>   SLOT <name>   REASON <plain words>   TIME <Unix seconds>
-- A TIME older than Status.stale_s means the client stopped (crashed, or closed without saying so); no file
-- means it never ran. Shown two ways:
--   * on the world map: a short line under the collected-items panel ("Archipelago: Connected"), then the key hints
--     "[F1] Connect  [F2] Chat" (ui_items.lua adds Diag.status_row and Diag.status_hint_row);
--   * on the map and in levels: a fuller message-feed line whenever the status changes (e.g. "Refused: wrong slot
--     name. Press F1 to change it."): short on the map, the wordy part in the feed;
--   * in levels: the same short line, with the F1 / F2 hints, at the bottom right of the level screen at all times,
--     so a lost connection is not missed once its feed line faded.
--
-- STARTING THE CLIENT (the Python client keeps the networking, the game starts it):
--   * once, at game start, if no client is running: run ArchipelagoLauncher.exe "Crash Bandicoot 4 Client"
--     -- --from-game. The launcher path comes from the client's own LAUNCHER line in status.txt (so any install
--     works once the client ran once), else Status.client_launcher_default.
--   * every 5 s the game writes <bridge root>\game.txt ("TIME <seconds>"); a client the game started closes itself
--     when that stops (worlds/crash4/status.py game_gone): closing the game closes its client.
local D = require("generated_data")
local Diag = require("diag")
-- (This file's own names live in its own table, Status; only the names other files use stay on the
-- shared Diag table: Diag.ap_say, Diag.client_autostart_once, Diag.client_restart, Diag.client_running, Diag.status,
-- Diag.status_hint_row, Diag.status_row, Diag.status_tick. Tests reach the rest through require("ui_status").)
local Status = {}
local U = require("util")

Status.on = true
Status.stale_s = 10   -- no new TIME for this long = the client is not running
Status.reason_max = 48 -- longer reasons are cut (the line sits in a narrow corner)
Diag.status = nil          -- what status.txt said last: { state, server, slot, reason, time }
Status.key = nil      -- the status shown last (state + reason), to notice changes
Diag.status_row = nil      -- the map line: { {colour, text}, ... }
Diag.status_hint_row = nil -- the key hints under it ([F1] Connect [F2] Chat)

Status.client_autostart = true
Status.client_launcher_default = "C:\\ProgramData\\Archipelago\\ArchipelagoLauncher.exe"
Status.client_component = "Crash Bandicoot 4 Client"
Diag.client_start_tried = false -- only one try per game session
Status.started_at = nil          -- when the game started a client that has not reported yet (see Status.starting)
Status.START_S = 45              -- the launcher takes about 12 s, a slow PC or a virus scanner longer
Status.game_beat_s = 5           -- how often game.txt is written
Status.game_beat_last = 0

-- status.txt lines -> table (nil when there is no usable STATE line). Pure, so it can be tested.
function Status.parse(lines)
  local st = {}
  for _, line in ipairs(lines or {}) do
    local key, value = line:match("^(%u+) ?(.-)%s*$")
    if key == "STATE" then st.state = value
    elseif key == "SERVER" then st.server = value
    elseif key == "SLOT" then st.slot = value
    elseif key == "REASON" then st.reason = value
    elseif key == "TIME" then st.time = tonumber(value)
    elseif key == "LAUNCHER" then st.launcher = value
    elseif key == "VERSION" then st.version = value end
  end
  if not st.state or st.state == "" then return nil end
  return st
end

local function cut(text)
  text = text or ""
  if #text > Status.reason_max then text = text:sub(1, Status.reason_max - 3) .. "..." end
  return text
end

-- The mod and the client come from one release. What to tell the player when they do not (nil: nothing).
function Status.version_line(mod, client)
  if client == mod then return nil end
  return "The mod is version " .. mod .. " and the client is " .. (client or "older than 1.0.4") ..
    ": install both from the same release"
end

-- What to show for a status at time now_s (seconds). Pure, so it can be tested. A short line on the map ("Archipelago:"
-- in orange, then one or two words in the status colour) and the wordy part in the feed, once per change (orange
-- "Archipelago:", then white words). Returns key, map segments, feed segments (nil: no feed line, e.g. for
-- "Connecting..." which is usually followed by "Connected" a moment later).
local function server_name(s) return ((s or ""):gsub("^%a+://", "")) end

function Status.view(st, now_s, starting)
  local function out(key, colour, word, detail)
    local map = { { "orange", "Archipelago: " }, { colour, word } }
    local feed = detail and { { "orange", "Archipelago: " }, { "white", detail } } or nil
    return key, map, feed
  end
  if starting then return out("starting", "amber", "Starting...", nil) end -- (the feed said so when it was started)
  if not st or (st.state ~= "closed" and (not st.time or now_s - st.time > Status.stale_s)) then
    return out("no_client", "red", "Offline", "Offline: the client isn't running. Press F2 and type /restart")
  end
  local s, reason = st.state, cut(st.reason)
  local key = s .. "|" .. reason
  if s == "connected" then
    local who = (st.slot or "") ~= "" and (" as " .. st.slot) or ""
    local where = (st.server or "") ~= "" and (" (" .. server_name(st.server) .. ")") or ""
    return out(key, "green", "Connected", "Connected" .. who .. where)
  elseif s == "connecting" then
    return out(key, "amber", "Connecting...", nil)
  elseif s == "reconnecting" then
    return out(key, "amber", "Reconnecting...", "Reconnecting... " .. reason)
  elseif s == "waiting" then
    local in_game = reason:find("F1", 1, true) ~= nil
    local detail
    if reason:find("^wrong password") then
      detail = in_game and "Refused: wrong password. Press F1 to enter it." or "Refused: wrong password. Type it in the client window."
    elseif reason:find("^password needed") then
      detail = in_game and "This server needs a password. Press F1 to enter it." or "This server needs a password: type it in the client window."
    else
      detail = in_game and "Needs your slot name or password. Press F1 on the world map."
        or "Needs your slot name or password: type it in the client window."
    end
    return out(key, "amber", "Press F1", detail)
  elseif s == "refused" then
    local fix = reason == "wrong slot name" and "Press F1 to change it." or "Press F1 to change the details."
    return out(key, "red", "Refused", "Refused: " .. (reason ~= "" and reason or "by the server") .. ". " .. fix)
  elseif s == "closed" then
    return out(key, "red", "Offline", "Offline: the client was closed. Press F2 and type /restart")
  end
  local detail = reason == "no server chosen yet" and "Not connected: no server chosen yet. Press F1 to choose one."
    or ("Not connected" .. (reason ~= "" and (": " .. reason) or ""))
  return out(key, "red", "Not connected", detail)
end

-- The key hints under the status (map only, where both keys work): [F1] Connect turns amber while the connection
-- needs the player (red or "Press F1"), else grey like the rest.
function Status.hints(map_segs)
  local colour = map_segs and map_segs[2] and map_segs[2][1]
  local needs = colour == "red" or (map_segs and map_segs[2] and map_segs[2][2] == "Press F1")
  local f1 = needs and "amber" or "white"
  local word1 = needs and "amber" or "grey"
  return { { f1, "[F1]" }, { word1, " Connect   " }, { "white", "[F2]" }, { "grey", " Chat" } }
end

-- ------------------------------------------------------------------ the marker in levels
Status.level_on = true
Status.level_pad = { right = 60, bottom = 40 }
Status.level_retry_ms = 10000 -- looking for the level screen costs: at most this often, and only when needed
Diag.status_level = nil            -- { widget, sig, host }

-- Should the status line show? (pure, tested) In every level, connected or not. Not on the map, the title screen or the
-- menus.
function Status.level_wanted(on_map, map_segs, in_level)
  return in_level and not on_map and map_segs ~= nil and map_segs[2] ~= nil
end

local function level_clear()
  local m = Diag.status_level
  local w = m and U.find(m.widget_path) -- (the marker's NAME, looked up: util.lua)
  if w then pcall(function() w:RemoveFromParent() end) end
  if m then U.drop(m.widget_path) end
  Diag.status_level = nil
end

function Status.level_tick(AP)
  if not Status.level_on then return end
  local on_map = Diag.on_map and Diag.on_map()
  -- back on the map: the level screen and our marker are gone with it; forget it, never touch it (a freed widget
  -- crashes the game)
  if on_map then Diag.status_level = nil; return end
  -- a finished level: its screen is on its way out; forget the marker, never touch it (crash)
  if Diag.feed_level_over then Diag.status_level = nil; return end
  if not Status.level_wanted(on_map, Diag.status_row, Diag.ui_in_level) then level_clear(); return end
  local m = Diag.status_level
  local sig = ""
  for _, seg in ipairs(Diag.status_row) do sig = sig .. seg[1] .. ":" .. seg[2] .. "|" end
  -- the marker belongs to one level screen; a new screen (restart, new level) makes the watcher forget it
  -- (Diag.ui_level_forget), so a marker still here is on the current screen
  if m and m.sig == sig and m.gen == Diag.ui_level_gen then return end
  level_clear()
  -- the level screen the game just made (Diag.ui_hud_host); without the watcher: the feed's place, else a search
  -- (not more often than every 10 s)
  local host = Diag.ui_hud_host
  if not (host and host.gen == Diag.ui_level_gen) then
    host = Diag.feed_host
    if not (host and host.kind == "level" and U.valid(host.overlay)) then
      if Diag.ui_watching then return end -- the watcher hands it over a second after the screen appears
      local now = Diag.now_ms()
      if now < (Status.level_next_search or 0) then return end
      Status.level_next_search = now + Status.level_retry_ms
      host = Diag.feed_find_host and Diag.feed_find_host(AP)
      if not (host and host.kind == "level") then return end
    end
  end
  local box
  pcall(function() box = StaticConstructObject(StaticFindObject("/Script/UMG.HorizontalBox"), host.tree,
    FName("Crash4AP_StatusLevel_" .. tostring(Diag.now_ms()))) end)
  if not (box and U.valid(box)) then return end
  local old = Diag.feed_size
  Diag.feed_size = Diag.items_size or 22
  local segs = {}
  for _, seg in ipairs(Diag.status_row) do segs[#segs + 1] = seg end
  segs[#segs + 1] = { "white", "    " }
  for _, seg in ipairs(Status.hints(Diag.status_row)) do segs[#segs + 1] = seg end -- F1 / F2 work here too
  for _, seg in ipairs(segs) do
    local tb = Diag.feed_text(host.tree, seg[2], seg[1])
    if tb then pcall(function() box:AddChildToHorizontalBox(tb) end) end
  end
  Diag.feed_size = old
  local slot
  pcall(function() slot = host.overlay:AddChildToOverlay(box) end)
  if not slot then return end
  pcall(function()
    slot:SetHorizontalAlignment(3) -- right
    slot:SetVerticalAlignment(3)   -- bottom
    slot:SetPadding({ Left = 0, Top = 0, Right = Status.level_pad.right, Bottom = Status.level_pad.bottom })
  end)
  -- (kept with its screen part as guard: the first lookup of a new widget's name is slow, util.lua)
  Diag.status_level = { widget_path = U.keep(box, host.overlay_path), sig = sig, host = host, gen = Diag.ui_level_gen }
  AP.log("[status] level marker shown: " .. sig)
end

-- /restart (typed in the F2 box, handled here as a closed client cannot answer): no client running = start one now;
-- a client running = ask it to close (chat.txt "/restart") and start a fresh one once it is gone (status_tick).
function Diag.client_restart(AP)
  if Status.starting(Diag.status, os.time()) then
    AP.log("[client] restart: a client is starting already")
    return Diag.ap_say("The client is still starting, one moment...")
  end
  if Diag.client_running(Diag.status, os.time()) then
    Status.client_restart_wanted = true
    local ok = Diag.chat_write and Diag.chat_write(AP, "/restart")
    AP.log("[client] restart: asked the running client to close" .. (ok and "" or " (could NOT write chat.txt)"))
    Diag.ap_say("Restarting the client...")
  else
    Diag.client_start_tried = false
    local how = Diag.client_autostart_once(AP, Diag.status, os.time())
    AP.log("[client] restart: no client was running, start: " .. tostring(how))
  end
end

-- A line from the mod in the feed, in the same style as the status lines ("Archipelago:" orange, words white).
function Diag.ap_say(text, colour)
  if Diag.feed_local then U.guard(Diag.feed_local, { { "orange", "Archipelago: " }, { colour or "white", text } }) end
end

-- Is a client running now (a fresh status.txt that does not say "closed")? Pure, so it can be tested.
function Diag.client_running(st, now_s)
  return st ~= nil and st.state ~= "closed" and st.time ~= nil and now_s - st.time <= Status.stale_s
end

-- Is a client on its way, started by the game less than START_S ago and not heard of yet? Without this, /restart or the
-- connect box in those seconds started a second one. Over as soon as a client reports, or closes again. (Pure.)
function Status.starting(st, now_s)
  local t = Status.started_at
  if not t or now_s - t > Status.START_S or Diag.client_running(st, now_s) then return false end
  return not (st and st.state == "closed" and st.time and st.time > t)
end

-- Only a launcher path that looks like Archipelago's own launcher is used: the path
-- comes from status.txt in a folder anyone can write to, and it goes into a Windows command. A path with a quote or
-- one of & | < > ^ % could break that command or run something else. Pure, so it can be tested.
function Status.launcher_ok(path)
  if type(path) ~= "string" or path == "" then return false end
  if path:find('["&|<>^%%]') then return false end
  return path:lower():sub(-#"archipelagolauncher.exe") == "archipelagolauncher.exe"
end

-- What os.execute's answer means: Lua 5.4 gives true / nil (+ "exit", code),
-- older Lua a number (0 = worked). Not just "did it throw an error": a command that ran and FAILED must not say
-- "Starting the client...". Pure, so it can be tested.
function Status.command_worked(a)
  return a == true or a == 0
end

-- The Windows command that starts the client through the Archipelago launcher (start: do not wait for it).
function Status.client_command(launcher)
  return 'start "" "' .. launcher .. '" "' .. Status.client_component .. '" -- --from-game'
end

local function file_exists(path)
  local f = io.open(path, "rb")
  if f then f:close(); return true end
  return false
end

-- The game's heartbeat for a client it started (see the top of this file).
function Status.game_beat(AP, now_s)
  if now_s - Status.game_beat_last < Status.game_beat_s then return end
  Status.game_beat_last = now_s
  local f = io.open(AP.root .. "game.txt", "w")
  if f then f:write("TIME " .. now_s .. "\n"); f:close() end
end

-- Once per game session: start the client if none is running. Returns what happened (for the log and tests).
function Diag.client_autostart_once(AP, st, now_s, run)
  if Diag.client_start_tried or not Status.client_autostart then return nil end
  Diag.client_start_tried = true
  if Diag.client_running(st, now_s) then
    AP.log("[client] already running, not starting another")
    return "running"
  end
  if Status.starting(st, now_s) then
    AP.log("[client] one is starting already, not starting another")
    return "starting"
  end
  local launcher = Status.client_launcher_default
  if st and st.launcher and st.launcher ~= "" then
    if Status.launcher_ok(st.launcher) then launcher = st.launcher
    else AP.log("[client] the launcher path in status.txt does not look like ArchipelagoLauncher.exe: using the default") end
  end
  if not file_exists(launcher) then
    AP.log("[client] not started: no Archipelago launcher at " .. launcher)
    Diag.ap_say("Offline: start the Crash 4 client yourself (Archipelago launcher not found)")
    return "no_launcher"
  end
  Status.game_beat_last = 0
  Status.game_beat(AP, now_s) -- the heartbeat first, so the new client sees a running game
  local called, a, why, code = pcall(run or os.execute, Status.client_command(launcher))
  local ok = called and Status.command_worked(a)
  AP.log("[client] " .. (ok and "started: " or ("start FAILED (" .. (called
    and ("the command answered " .. tostring(a) .. " " .. tostring(why) .. " " .. tostring(code)) or tostring(a))
    .. "): ")) .. Status.client_command(launcher))
  if ok then
    Status.started_at = now_s
    Diag.ap_say("Starting the client...")
  else
    -- no automatic retry (it failed for a reason); /restart tries again on purpose
    Diag.ap_say("Could not start the client. Press F2 and type /restart to try again, or start it from the launcher")
  end
  return ok and "started" or "failed"
end

function Status.read(AP)
  local f = io.open(AP.root .. "status.txt", "r")
  if not f then return nil end
  local lines = {}
  for line in f:lines() do lines[#lines + 1] = line end
  f:close()
  return Status.parse(lines)
end

-- Once a second (from the feed's loop): read status.txt, update the map line, and tell the feed when it changed.
function Diag.status_tick(AP)
  if not Status.on then return end
  Diag.status = Status.read(AP)
  local now_s = os.time()
  Status.game_beat(AP, now_s)
  Diag.client_autostart_once(AP, Diag.status, now_s)
  if Status.client_restart_wanted and not Diag.client_running(Diag.status, now_s) then -- /restart: the old one is gone
    Status.client_restart_wanted = false
    Diag.client_start_tried = false
    Diag.client_autostart_once(AP, Diag.status, now_s)
  end
  if Diag.cbox_auto_open then U.guard(Diag.cbox_auto_open, AP) end -- a new player: the connect box opens by itself
  if Status.started_at and not Status.starting(Diag.status, now_s) then Status.started_at = nil end
  local key, map, feed = Status.view(Diag.status, now_s, Status.started_at ~= nil)
  Diag.status_row = map
  Diag.status_hint_row = Status.hints(map)
  U.guard(Status.level_tick, AP) -- in levels: the marker while not connected
  if not Status.version_said and Diag.client_running(Diag.status, now_s) then
    Status.version_said = true -- (once: a client started later in the same game is most likely the same one)
    local line = Status.version_line(D.version, Diag.status.version)
    AP.log("[status] versions: mod " .. D.version .. ", client " .. (Diag.status.version or "older than 1.0.4"))
    if line then Diag.ap_say(line, "orange") end
  end
  if key ~= Status.key then
    local first = Status.key == nil
    Status.key = key
    local words = {}
    for _, seg in ipairs(feed or map) do words[#words + 1] = seg[2] end
    AP.log("[status] " .. table.concat(words) .. (first and " (at start)" or ""))
    if feed and Diag.feed_local then U.guard(Diag.feed_local, feed) end
  end
end

return Status
