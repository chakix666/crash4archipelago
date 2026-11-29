-- CHAT BOX (in-game UI step 5): F2 on the world map opens a one-line box at the bottom left, just above the game's
-- "Enter PLAY LEVEL" prompt (the message feed moves up a line meanwhile). Owner's choices 2026-11-29: F2, map only.
--
-- * Enter sends and closes; Esc or F2 closes without sending. The game gets no input meanwhile ("UI only" input,
--   as in the connect box) and the mod's test keys pause.
-- * Sending appends the line to <bridge root>\chat.txt; the client handles it exactly like a line typed into its
--   own window (worlds/crash4/chat.py): text is chat for the server, "!hint ..." and other "!" commands go to the
--   server, "/" commands run in the client. The server sends chat back, so the message shows in the feed.
-- * Not connected: the box says so in the feed and keeps the text (nothing is lost).
-- * History (owner's polish list 2026-11-29): Up / Down bring back the messages sent before (newest first); going
--   down past the newest brings back what was being typed. Kept for the game session (Diag.chat_history_max).
local Diag = require("diag")
local U = require("util")
local valid = U.valid

Diag.chat_on = true
Diag.chat_width = 640
Diag.chat_h = 42           -- room the box takes above the prompt (the feed moves up by this much)
Diag.chat = nil            -- the open box: { widget, pc, hist_pos, draft }
Diag.chat_history = {}     -- messages sent this session, oldest first
Diag.chat_history_max = 20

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
function Diag.chat_line(text)
  local line = ((text or ""):gsub("[\r\n]+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
  if line == "" then return nil end
  return line
end

-- One step through the history (pure, tested). pos: the history entry shown now (nil = the line being typed);
-- dir -1 = Up (older), +1 = Down (newer). Returns the new pos and the text to show (nil = show the draft).
function Diag.chat_hist_step(hist, pos, dir)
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

function Diag.chat_remember(line)
  local h = Diag.chat_history
  if h[#h] ~= line then h[#h + 1] = line end
  while #h > Diag.chat_history_max do table.remove(h, 1) end
end

-- Append one message to chat.txt (the client takes the whole file every 0.5 s).
function Diag.chat_write(AP, line)
  local f = io.open(AP.root .. "chat.txt", "a")
  if not f then return false end
  f:write(line .. "\n")
  f:close()
  return true
end

function Diag.chat_open(AP)
  if Diag.chat or Diag.cbox then return end
  if not Diag.on_map() then AP.log("[chat] F2: the chat box opens on the world map"); return end
  -- the feed's place (bottom-left prompt area), found once per map screen; search only if it is not known yet
  local host = Diag.feed_host
  if not (host and host.kind == "map" and valid(host.overlay)) then
    host = Diag.feed_find_host and Diag.feed_find_host(AP)
    if host then Diag.feed_host = host end
  end
  if not (host and valid(host.overlay)) then AP.log("[chat] F2: no map overlay found"); return end
  local box = Diag.ui_text_box and Diag.ui_text_box(host.tree, "", false)
  if not box then AP.log("[chat] could not make the chat box"); return end
  pcall(function() box.MinimumDesiredWidth = Diag.chat_width end)
  pcall(function() box:SetHintText(FText("Chat or !command, Enter to send, Esc to close")) end)
  local slot
  local ok = pcall(function() slot = host.overlay:AddChildToOverlay(box) end)
  if not (ok and slot) then AP.log("[chat] could not add the chat box to the map"); return end
  pcall(function()
    slot:SetHorizontalAlignment(1) -- left
    slot:SetVerticalAlignment(1)   -- top
    slot:SetPadding({ Left = 0, Top = -Diag.chat_h - (Diag.feed_map_gap or 6), Right = 0, Bottom = 0 })
  end)
  local c = { widget = box }
  Diag.chat = c
  Diag.typing = true
  Diag.feed_lift, Diag.feed_dirty = Diag.chat_h, true -- the feed moves up to make room
  c.pc = FindFirstOf("LavaPlayerController") or FindFirstOf("PlayerController")
  if valid(c.pc) then pcall(function() Diag.ui_input_lib():SetInputMode_UIOnlyEx(c.pc, box, 0) end) end
  pcall(function() box:SetKeyboardFocus() end)
  if valid(c.pc) then pcall(function() box:SetUserFocus(c.pc) end) end
  AP.log("[chat] opened")
end

function Diag.chat_close(AP, why)
  local c = Diag.chat
  if not c then return end
  Diag.chat = nil
  Diag.typing = false
  Diag.feed_lift, Diag.feed_dirty = 0, true
  if valid(c.pc) then pcall(function() Diag.ui_input_lib():SetInputMode_GameOnly(c.pc) end) end
  pcall(function() c.widget:RemoveFromParent() end)
  AP.log("[chat] closed (" .. tostring(why) .. ")")
end

function Diag.chat_send(AP)
  local c = Diag.chat
  if not c then return end
  local text = ""
  pcall(function() text = c.widget:GetText():ToString() end)
  local line = Diag.chat_line(text)
  if not line then Diag.chat_close(AP, "nothing to send"); return end
  if not (Diag.status and Diag.status.state == "connected") then
    -- keep the box and the text: nothing is lost
    if Diag.ap_say then Diag.ap_say("Message not sent: not connected") end
    pcall(function() c.widget:SetKeyboardFocus() end)
    AP.log("[chat] not sent: not connected")
    return
  end
  local ok = Diag.chat_write(AP, line)
  if ok then Diag.chat_remember(line) end
  AP.log("[chat] " .. (ok and "sent" or "could NOT write chat.txt") .. " (" .. #line .. " characters)")
  Diag.chat_close(AP, "sent")
end

-- Enter / Esc / Up / Down while the box is open (routed here by the connect box's key binds).
function Diag.chat_key(AP, key)
  local c = Diag.chat
  if not c then return end
  if key == "enter" then Diag.chat_send(AP)
  elseif key == "escape" then Diag.chat_close(AP, "Esc")
  elseif key == "up" or key == "down" then
    if not c.hist_pos then pcall(function() c.draft = c.widget:GetText():ToString() end) end -- keep what was typed
    local pos, text = Diag.chat_hist_step(Diag.chat_history, c.hist_pos, key == "up" and -1 or 1)
    if pos == c.hist_pos and text == nil and pos == nil and key == "up" then return end -- no history
    c.hist_pos = pos
    local show = text or c.draft or ""
    pcall(function() c.widget:SetText(FText(show)) end)
  end
end

-- Once a second (from the feed's loop): close the box when the map is gone.
function Diag.chat_tick(AP)
  local c = Diag.chat
  if c and (not Diag.on_map() or not valid(c.widget)) then Diag.chat_close(AP, "left the map") end
end

function Diag.chat_install(AP)
  if not Diag.chat_on or Diag.chat_installed then return end
  Diag.chat_installed = true
  local ok = pcall(RegisterKeyBind, Key.F2, function() ExecuteInGameThread(function()
    local okc, err = pcall(function()
      if Diag.cbox then return end -- one box at a time
      if Diag.chat then Diag.chat_close(AP, "F2") else Diag.chat_open(AP) end
    end)
    if not okc then AP.log("[chat] error: " .. tostring(err)) end
  end) end)
  AP.log("[chat] chat box: F2 on the map " .. (ok and "ready" or "could NOT be bound"))
end

return Diag
