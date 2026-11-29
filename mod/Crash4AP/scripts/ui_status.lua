-- CONNECTION STATUS (in-game UI step 3, DESIGN.md "In-game client UI"): is the Python client running, and is it
-- connected to the Archipelago server?
--
-- The client rewrites <bridge root>\status.txt every 2 s (worlds/crash4/status.py):
--   STATE <connected / connecting / waiting / reconnecting / refused / not_connected / closed>
--   SERVER <address>   SLOT <name>   REASON <plain words>   TIME <Unix seconds>
-- A TIME older than Diag.status_stale_s means the client stopped (crashed, or closed without saying so); no file
-- means it never ran. Shown two ways:
--   * on the world map: a short line under the collected-items panel ("Archipelago: Connected"), then the key hints
--     "[F1] Connect  [F2] Chat" (ui_items.lua adds Diag.status_row and Diag.status_hint_row);
--   * on the map and in levels: a fuller message-feed line whenever the status changes (e.g. "Refused: wrong slot
--     name. Press F1 to change it."). Owner's design 2026-11-29: short on the map, the wordy part in the feed.
--
-- STARTING THE CLIENT (2026-11-29, "option 1": the Python client keeps the networking, the game starts it):
--   * once, at game start, if no client is running: run ArchipelagoLauncher.exe "Crash Bandicoot 4 Client"
--     -- --from-game. The launcher path comes from the client's own LAUNCHER line in status.txt (so any install
--     works once the client ran once), else Diag.client_launcher_default.
--   * every 5 s the game writes <bridge root>\game.txt ("TIME <seconds>"); a client the game started closes itself
--     when that stops (worlds/crash4/status.py game_gone): closing the game closes its client.
local Diag = require("diag")

Diag.status_on = true
Diag.status_stale_s = 10   -- no new TIME for this long = the client is not running
Diag.status_reason_max = 48 -- longer reasons are cut (the line sits in a narrow corner)
Diag.status = nil          -- what status.txt said last: { state, server, slot, reason, time }
Diag.status_key = nil      -- the status shown last (state + reason), to notice changes
Diag.status_row = nil      -- the map line: { {colour, text}, ... }
Diag.status_hint_row = nil -- the key hints under it ([F1] Connect [F2] Chat)
Diag.ui_colours.amber = Diag.ui_colours.amber or "FFD24D" -- "in progress" / "needs you" (owner 2026-11-29)

Diag.client_autostart = true
Diag.client_launcher_default = "C:\\ProgramData\\Archipelago\\ArchipelagoLauncher.exe"
Diag.client_component = "Crash Bandicoot 4 Client"
Diag.client_start_tried = false -- only one try per game session
Diag.game_beat_s = 5           -- how often game.txt is written
Diag.game_beat_last = 0

-- status.txt lines -> table (nil when there is no usable STATE line). Pure, so it can be tested.
function Diag.status_parse(lines)
  local st = {}
  for _, line in ipairs(lines or {}) do
    local key, value = line:match("^(%u+) ?(.-)%s*$")
    if key == "STATE" then st.state = value
    elseif key == "SERVER" then st.server = value
    elseif key == "SLOT" then st.slot = value
    elseif key == "REASON" then st.reason = value
    elseif key == "TIME" then st.time = tonumber(value)
    elseif key == "LAUNCHER" then st.launcher = value end
  end
  if not st.state or st.state == "" then return nil end
  return st
end

local function cut(text)
  text = text or ""
  if #text > Diag.status_reason_max then text = text:sub(1, Diag.status_reason_max - 3) .. "..." end
  return text
end

-- What to show for a status at time now_s (seconds). Pure, so it can be tested. Owner's design 2026-11-29: a short
-- line on the map ("Archipelago:" in orange, then one or two words in the status colour) and the wordy part in the
-- feed, once per change (orange "Archipelago:", then white words). Returns key, map segments, feed segments (nil:
-- no feed line, e.g. for "Connecting..." which is usually followed by "Connected" a moment later).
local function server_name(s) return ((s or ""):gsub("^%a+://", "")) end

local function sentence(text)
  text = text or ""
  return text:sub(1, 1):upper() .. text:sub(2)
end

function Diag.status_view(st, now_s)
  local function out(key, colour, word, detail)
    local map = { { "orange", "Archipelago: " }, { colour, word } }
    local feed = detail and { { "orange", "Archipelago: " }, { "white", detail } } or nil
    return key, map, feed
  end
  if not st or (st.state ~= "closed" and (not st.time or now_s - st.time > Diag.status_stale_s)) then
    return out("no_client", "red", "Offline", "Offline: the client isn't running")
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
    else
      detail = in_game and "Needs your slot name or password. Press F1 on the world map."
        or "Needs your slot name or password: type it in the client window."
    end
    return out(key, "amber", "Press F1", detail)
  elseif s == "refused" then
    local fix = reason == "wrong slot name" and "Press F1 to change it." or "Press F1 to change the details."
    return out(key, "red", "Refused", "Refused: " .. (reason ~= "" and reason or "by the server") .. ". " .. fix)
  elseif s == "closed" then
    return out(key, "red", "Offline", "Offline: the client was closed")
  end
  local detail = reason == "no server chosen yet" and "Not connected: no server chosen yet. Press F1 to choose one."
    or ("Not connected" .. (reason ~= "" and (": " .. reason) or ""))
  return out(key, "red", "Not connected", detail)
end

-- The key hints under the status (map only, where both keys work): [F1] Connect turns amber while the connection
-- needs the player (red or "Press F1"), else grey like the rest.
function Diag.status_hints(map_segs)
  local colour = map_segs and map_segs[2] and map_segs[2][1]
  local needs = colour == "red" or (map_segs and map_segs[2] and map_segs[2][2] == "Press F1")
  local f1 = needs and "amber" or "white"
  local word1 = needs and "amber" or "grey"
  return { { f1, "[F1]" }, { word1, " Connect   " }, { "white", "[F2]" }, { "grey", " Chat" } }
end

-- A line from the mod in the feed, in the same style as the status lines ("Archipelago:" orange, words white).
function Diag.ap_say(text, colour)
  if Diag.feed_local then pcall(Diag.feed_local, { { "orange", "Archipelago: " }, { colour or "white", text } }) end
end

-- Is a client running now (a fresh status.txt that does not say "closed")? Pure, so it can be tested.
function Diag.client_running(st, now_s)
  return st ~= nil and st.state ~= "closed" and st.time ~= nil and now_s - st.time <= Diag.status_stale_s
end

-- The Windows command that starts the client through the Archipelago launcher (start: do not wait for it).
function Diag.client_command(launcher)
  return 'start "" "' .. launcher .. '" "' .. Diag.client_component .. '" -- --from-game'
end

local function file_exists(path)
  local f = io.open(path, "rb")
  if f then f:close(); return true end
  return false
end

-- The game's heartbeat for a client it started (see the top of this file).
function Diag.game_beat(AP, now_s)
  if now_s - Diag.game_beat_last < Diag.game_beat_s then return end
  Diag.game_beat_last = now_s
  local f = io.open(AP.root .. "game.txt", "w")
  if f then f:write("TIME " .. now_s .. "\n"); f:close() end
end

-- Once per game session: start the client if none is running. Returns what happened (for the log and tests).
function Diag.client_autostart_once(AP, st, now_s, run)
  if Diag.client_start_tried or not Diag.client_autostart then return nil end
  Diag.client_start_tried = true
  if Diag.client_running(st, now_s) then
    AP.log("[client] already running, not starting another")
    return "running"
  end
  local launcher = (st and st.launcher and st.launcher ~= "" and st.launcher) or Diag.client_launcher_default
  if not file_exists(launcher) then
    AP.log("[client] not started: no Archipelago launcher at " .. launcher)
    Diag.ap_say("Offline: start the Crash 4 client yourself (Archipelago launcher not found)")
    return "no_launcher"
  end
  Diag.game_beat_last = 0
  Diag.game_beat(AP, now_s) -- the heartbeat first, so the new client sees a running game
  local ok, err = pcall(run or os.execute, Diag.client_command(launcher))
  AP.log("[client] " .. (ok and "started: " or "start FAILED (" .. tostring(err) .. "): ") .. Diag.client_command(launcher))
  if ok then Diag.ap_say("Starting the client...") end
  return ok and "started" or "failed"
end

function Diag.status_read(AP)
  local f = io.open(AP.root .. "status.txt", "r")
  if not f then return nil end
  local lines = {}
  for line in f:lines() do lines[#lines + 1] = line end
  f:close()
  return Diag.status_parse(lines)
end

-- Once a second (from the feed's loop): read status.txt, update the map line, and tell the feed when it changed.
function Diag.status_tick(AP)
  if not Diag.status_on then return end
  Diag.status = Diag.status_read(AP)
  local now_s = os.time()
  Diag.game_beat(AP, now_s)
  Diag.client_autostart_once(AP, Diag.status, now_s)
  local key, map, feed = Diag.status_view(Diag.status, now_s)
  Diag.status_row = map
  Diag.status_hint_row = Diag.status_hints(map)
  if key ~= Diag.status_key then
    local first = Diag.status_key == nil
    Diag.status_key = key
    local words = {}
    for _, seg in ipairs(feed or map) do words[#words + 1] = seg[2] end
    AP.log("[status] " .. table.concat(words) .. (first and " (at start)" or ""))
    if feed and Diag.feed_local then pcall(Diag.feed_local, feed) end
  end
end

return Diag
