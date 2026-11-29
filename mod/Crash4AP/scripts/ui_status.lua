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
local Diag = require("diag")

Diag.status_on = true
Diag.status_stale_s = 10   -- no new TIME for this long = the client is not running
Diag.status_reason_max = 48 -- longer reasons are cut (the line sits in a narrow corner)
Diag.status = nil          -- what status.txt said last: { state, server, slot, reason, time }
Diag.status_key = nil      -- the status shown last (state + reason), to notice changes
Diag.status_row = nil      -- the map line: { {colour, text}, ... }

-- status.txt lines -> table (nil when there is no usable STATE line). Pure, so it can be tested.
function Diag.status_parse(lines)
  local st = {}
  for _, line in ipairs(lines or {}) do
    local key, value = line:match("^(%u+) ?(.-)%s*$")
    if key == "STATE" then st.state = value
    elseif key == "SERVER" then st.server = value
    elseif key == "SLOT" then st.slot = value
    elseif key == "REASON" then st.reason = value
    elseif key == "TIME" then st.time = tonumber(value) end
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
  local key, segs = Diag.status_view(Diag.status, os.time())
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
