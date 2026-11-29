-- CONNECTION STATUS (in-game UI step 3, DESIGN.md "In-game client UI"): is the Python client running, and is it
-- connected to the Archipelago server?
--
-- The client rewrites <bridge root>\status.txt every 2 s (worlds/crash4/status.py):
--   STATE <connected / connecting / waiting / reconnecting / refused / not_connected / closed>
--   SERVER <address>   SLOT <name>   REASON <plain words>   TIME <Unix seconds>
-- A TIME older than Diag.status_stale_s means the client stopped (crashed, or closed without saying so); no file
-- means it never ran. Shown two ways:
--   * on the world map: one line under the collected-items panel (ui_items.lua adds Diag.status_row);
--   * on the map and in levels: a message-feed line whenever the status changes (e.g. lost connection mid-level).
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

-- (key, segments) to show for a status at time now_s (seconds). Pure, so it can be tested.
function Diag.status_view(st, now_s)
  local head = "Archipelago: "
  if not st or (st.state ~= "closed" and (not st.time or now_s - st.time > Diag.status_stale_s)) then
    return "no_client", { { "red", head .. "client not running" } }
  end
  local s, reason = st.state, cut(st.reason)
  local function with_reason(colour, words)
    local segs = { { colour, head .. words } }
    if reason ~= "" then segs[2] = { "white", " - " .. reason } end
    return segs
  end
  local segs
  if s == "connected" then
    segs = { { "green", head .. "connected" } }
    if (st.slot or "") ~= "" then segs[2] = { "white", " as " .. st.slot } end
  elseif s == "connecting" then segs = with_reason("orange", "connecting...")
  elseif s == "waiting" then segs = with_reason("orange", "waiting")
  elseif s == "reconnecting" then segs = with_reason("orange", "reconnecting...")
  elseif s == "refused" then segs = with_reason("red", "refused")
  elseif s == "closed" then segs = { { "red", head .. "client closed" } }
  else segs = with_reason("red", "not connected") end
  return s .. "|" .. reason, segs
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
    if Diag.feed_local then
      pcall(Diag.feed_local, { { "red", "Archipelago: " }, { "white", "start the Crash 4 client yourself (launcher not found)" } })
    end
    return "no_launcher"
  end
  Diag.game_beat_last = 0
  Diag.game_beat(AP, now_s) -- the heartbeat first, so the new client sees a running game
  local ok, err = pcall(run or os.execute, Diag.client_command(launcher))
  AP.log("[client] " .. (ok and "started: " or "start FAILED (" .. tostring(err) .. "): ") .. Diag.client_command(launcher))
  if ok and Diag.feed_local then pcall(Diag.feed_local, { { "orange", "Archipelago: starting the client..." } }) end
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
  local key, segs = Diag.status_view(Diag.status, now_s)
  Diag.status_row = segs
  if key ~= Diag.status_key then
    local first = Diag.status_key == nil
    Diag.status_key = key
    local words = {}
    for _, seg in ipairs(segs) do words[#words + 1] = seg[2] end
    AP.log("[status] " .. table.concat(words) .. (first and " (at start)" or ""))
    if Diag.feed_local then pcall(Diag.feed_local, segs) end
  end
end

return Diag
