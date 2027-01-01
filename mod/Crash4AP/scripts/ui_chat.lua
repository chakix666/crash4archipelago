-- CHAT BOX: F2 opens a one-line box at the bottom left: on the world map just above the game's
-- "Enter PLAY LEVEL" prompt, in a level where the feed's newest line would be (the feed moves up a line meanwhile).
-- On the map and in levels (for a lost connection mid-level; the level keeps running, as a freeze cannot stop the
-- relic timer).
-- * Commands: chat and "!" commands need the server; "/" commands are the client's own and only need it running
--   (their answers come back into the feed); "/restart" is the game's own: it starts a fresh client (a closed client
--   cannot answer). Players learn them from the box's grey hint and a feed line the first time F2 is opened.
--
-- * Enter sends and closes; Esc or F2 closes without sending. The game gets no input meanwhile ("UI only" input,
--   as in the connect box) and the mod's test keys pause.
-- * Sending appends the line to <bridge root>\chat.txt; the client handles it exactly like a line typed into its
--   own window (worlds/crash4/chat.py): text is chat for the server, "!hint ..." and other "!" commands go to the
--   server, "/" commands run in the client. The server sends chat back, so the message shows in the feed.
-- * Not connected: the box says so in the feed and keeps the text (nothing is lost).
-- * History : Up / Down bring back the messages sent before (newest first); going
--   down past the newest brings back what was being typed. Kept for the game session (Chat.history_max).
local Diag = require("diag")
local U = require("util")
local valid = U.valid
-- (The chat box's own names live in this file's table, Chat; only what other files use stays on
-- the shared Diag table: Diag.chat (the open box), Diag.typing, Diag.chat_install, Diag.chat_key, Diag.chat_tick,
-- Diag.chat_write. Tests reach the rest through require("ui_chat").)
local Chat = {}

Chat.on = true
Chat.width = 640
Chat.height = 42           -- room the box takes above the prompt (the feed moves up by this much)
Diag.chat = nil            -- the open box: { widget, pc, hist_pos, draft }
Chat.history = {}     -- messages sent this session, oldest first
Chat.history_max = 20
-- Telling players what they can type: the box's own grey hint, and once per session a feed line.
Chat.hint = "Chat, !hint <item> or /help. Enter to send, Esc to close"
-- (/report: a bug report zip; F3 does the same)
Chat.help = "Commands: !hint <item>, !help (server) / /report <what happened> (or F3), /show, /hide, " ..
  "/restart (client)"

local made = 0
local function new_widget(class_path, outer)
  local cls = StaticFindObject(class_path)
  if not valid(cls) then return nil end
  made = made + 1
  local ok, w = pcall(StaticConstructObject, cls, outer, FName("Crash4AP_Chat_" .. made))
  if ok and valid(w) then return w end
  return nil
end

-- One line for chat.txt (pure, tested): line breaks taken out, spaces at the ends trimmed; nil when empty.
function Chat.line(text)
  local line = ((text or ""):gsub("[\r\n]+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
  if line == "" then return nil end
  return line
end

-- What happens to a line (pure, tested): "restart" (the game itself starts a fresh client, as a closed client
-- cannot answer), "send" (to the client), "offline" (a /command but no client), "not_connected" (chat or a
-- !command, which need the server). "/" commands are the client's own: they only need it running.
function Chat.route(line, state, client_running)
  if line:lower() == "/restart" then return "restart" end
  if line:sub(1, 1) == "/" then return client_running and "send" or "offline" end
  if state ~= "connected" then return "not_connected" end
  return "send"
end

-- One step through the history (pure, tested). pos: the history entry shown now (nil = the line being typed);
-- dir -1 = Up (older), +1 = Down (newer). Returns the new pos and the text to show (nil = show the draft).
function Chat.hist_step(hist, pos, dir)
  local n = #hist
  if n == 0 then return nil, nil end
  if dir < 0 then
    pos = math.max(1, (pos or (n + 1)) - 1)
    return pos, hist[pos]
  end
  if not pos then return nil, nil end
  if pos >= n then return nil, nil end
  return pos + 1, hist[pos + 1]
end

function Chat.remember(line)
  local h = Chat.history
  if h[#h] ~= line then h[#h + 1] = line end
  while #h > Chat.history_max do table.remove(h, 1) end
end

-- Append one message to chat.txt (the client takes the whole file every 0.5 s).
-- true only when the line really reached chat.txt (safefile.lua checks the write and the close)
function Diag.chat_write(AP, line)
  return (require("safefile").append_line(AP.root .. "chat.txt", line))
end

function Chat.open(AP)
  if Diag.chat or Diag.cbox then return end
  local where = Diag.on_map() and "map" or "level"
  local host
  if where == "map" then
    -- the feed's place (bottom-left prompt area), found once per map screen; search only if it is not known yet
    host = Diag.feed_host
    if not (host and host.kind == "map" and valid(host.overlay)) then
      host = Diag.feed_find_host and Diag.feed_find_host(AP)
      if host then Diag.feed_host = host end
    end
  else
    host = Diag.ui_level_host and Diag.ui_level_host(AP)
  end
  if not (host and valid(host.overlay)) then AP.log("[chat] F2: no place on the " .. where .. " screen found"); return end
  local box = Diag.ui_text_box and Diag.ui_text_box(host.tree, "", false)
  if not box then AP.log("[chat] could not make the chat box"); return end
  pcall(function() box.MinimumDesiredWidth = Chat.width end)
  pcall(function() box:SetHintText(FText(Chat.hint)) end)
  local slot
  local ok = pcall(function() slot = host.overlay:AddChildToOverlay(box) end)
  if not (ok and slot) then AP.log("[chat] could not add the chat box to the map"); return end
  pcall(function()
    slot:SetHorizontalAlignment(1) -- left
    if where == "map" then
      slot:SetVerticalAlignment(1) -- top of the bottom-left prompt area: just above PLAY LEVEL
      slot:SetPadding({ Left = 0, Top = -Chat.height - (Diag.feed_map_gap or 6), Right = 0, Bottom = 0 })
    else
      slot:SetVerticalAlignment(3) -- bottom left of the level screen, where the feed's newest line would be
      local pad = Diag.feed_level_pad or { left = 70, bottom = 150 }
      slot:SetPadding({ Left = pad.left, Top = 0, Right = 0, Bottom = pad.bottom })
    end
  end)
  -- (the box and the controller kept by name, with the screen part as guard: util.lua)
  local c = U.named({ widget = box, where = where }, host.overlay_path)
  Diag.chat = c
  Diag.typing = true
  Diag.feed_lift, Diag.feed_dirty = Chat.height, true -- the feed moves up to make room
  -- (the controller from the game flow by name, no object search; the search only as a fallback)
  c.pc = (Diag.find_player_controller and Diag.find_player_controller()) or FindFirstOf("PlayerController")
  if valid(c.pc) then pcall(function() Diag.ui_input_lib():SetInputMode_UIOnlyEx(c.pc, box, 0) end) end
  pcall(function() box:SetKeyboardFocus() end)
  if valid(c.pc) then pcall(function() box:SetUserFocus(c.pc) end) end
  AP.log("[chat] opened (" .. where .. ")")
  -- the first time each session: what can be typed here
  if not Chat.help_shown and Diag.ap_say then
    Chat.help_shown = true
    Diag.ap_say(Chat.help)
  end
end

function Chat.close(AP, why)
  local c = Diag.chat
  if not c then return end
  Diag.chat = nil
  Diag.typing = false
  Diag.feed_lift, Diag.feed_dirty = 0, true
  if valid(c.pc) then pcall(function() Diag.ui_input_lib():SetInputMode_GameOnly(c.pc) end) end
  pcall(function() c.widget:RemoveFromParent() end)
  U.drop_named(c)
  AP.log("[chat] closed (" .. tostring(why) .. ")")
end

function Chat.send(AP)
  local c = Diag.chat
  if not c then return end
  local text = ""
  pcall(function() text = c.widget:GetText():ToString() end)
  local line = Chat.line(text)
  if not line then Chat.close(AP, "nothing to send"); return end
  local running = Diag.client_running and Diag.client_running(Diag.status, os.time())
  local how = Chat.route(line, Diag.status and Diag.status.state, running)
  if how == "restart" then
    Chat.remember(line)
    Chat.close(AP, "restart")
    if Diag.client_restart then Diag.client_restart(AP) end
    return
  elseif how == "offline" then
    local starting = require("ui_status").starting(Diag.status, os.time())
    if Diag.ap_say then Diag.ap_say(starting and "The client is still starting, one moment..."
      or "The client isn't running: type /restart to start it") end
    pcall(function() c.widget:SetKeyboardFocus() end)
    AP.log("[chat] not sent: no client")
    return
  elseif how == "not_connected" then
    -- keep the box and the text: nothing is lost
    if Diag.ap_say then Diag.ap_say("Message not sent: not connected") end
    pcall(function() c.widget:SetKeyboardFocus() end)
    AP.log("[chat] not sent: not connected")
    return
  end -- how == "send": chat.txt
  local ok = Diag.chat_write(AP, line)
  AP.log("[chat] " .. (ok and "sent" or "could NOT write chat.txt") .. " (" .. #line .. " characters)")
  if not ok then
    -- keep the box and the text: press Enter to try again
    if Diag.ap_say then Diag.ap_say("Message not sent: could not pass it to the client. Press Enter to try again") end
    pcall(function() c.widget:SetKeyboardFocus() end)
    return
  end
  Chat.remember(line)
  Chat.close(AP, "sent")
end

-- Enter / Esc / Up / Down while the box is open (routed here by the connect box's key binds).
function Diag.chat_key(AP, key)
  local c = Diag.chat
  if not c then return end
  if key == "enter" then Chat.send(AP)
  elseif key == "escape" then Chat.close(AP, "Esc")
  elseif key == "up" or key == "down" then
    if not c.hist_pos then pcall(function() c.draft = c.widget:GetText():ToString() end) end -- keep what was typed
    local pos, text = Chat.hist_step(Chat.history, c.hist_pos, key == "up" and -1 or 1)
    if pos == c.hist_pos and text == nil and pos == nil and key == "up" then return end -- no history
    c.hist_pos = pos
    local show = text or c.draft or ""
    pcall(function() c.widget:SetText(FText(show)) end)
  end
end

-- Once a second (from the feed's loop): close the box when the map is gone.
function Diag.chat_tick(AP)
  local c = Diag.chat
  if not c then return end
  -- the screen changed under the box: forget it, never touch it (Diag.ui_boxes_forget)
  if (Diag.on_map() and "map" or "level") ~= c.where then pcall(Diag.ui_boxes_forget); return end
  if not valid(c.widget) then Chat.close(AP, "box gone") end
end

function Diag.chat_install(AP)
  if not Chat.on or Chat.installed then return end
  Chat.installed = true
  local ok = pcall(RegisterKeyBind, Key.F2, function() ExecuteInGameThread(function()
    local okc, err = pcall(function()
      if Diag.cbox then return end -- one box at a time
      if Diag.chat then Chat.close(AP, "F2") else Chat.open(AP) end
    end)
    if not okc then AP.log("[chat] error: " .. tostring(err)) end
  end) end)
  AP.log("[chat] chat box: F2 on the map " .. (ok and "ready" or "could NOT be bound"))
  -- F3 (a key that works for every player): a bug report, as if "/report" were typed in
  -- the chat box. The client makes the zip and answers in the feed. Nothing while the player types in a box.
  local okr = pcall(RegisterKeyBind, Key.F3, function() ExecuteInGameThread(function()
    pcall(Chat.report_key, AP)
  end) end)
  AP.log("[report] bug report key: F3 " .. (okr and "ready" or "could NOT be bound"))
end

-- F3: ask the client for a bug report. Returns true when the request reached chat.txt.
function Chat.report_key(AP)
  if Diag.typing or Diag.cbox or Diag.chat then return false end -- (typing: F3 is a letter key's neighbour)
  local ok = Diag.chat_write(AP, "/report (F3 in the game)")
  AP.log("[report] F3: bug report asked" .. (ok and "" or " (could NOT write chat.txt)"))
  if Diag.feed_local then
    Diag.feed_local({ { "white", ok and "Making a bug report... (the Archipelago client saves it)"
      or "Could not ask for a bug report" } })
  end
  return ok
end

return Chat
