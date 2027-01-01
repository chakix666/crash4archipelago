-- CONNECT BOX: F1 on the world map opens a small form to connect to another Archipelago server, without the client
-- window. It is for switching servers; day to day the client connects by itself with the remembered details.
--
--   Connect to Archipelago
--   Server   [archipelago.gg:38281        ]
--   Slot     [Chaki                       ]
--   Password [*****                       ]
--                          [ Connect ]
--
-- * Filled in with the last details that worked (<bridge root>\last_connect.txt, written by the client).
-- * Enter or Tab moves to the next field (Enter on the password connects); the mouse pointer is shown while the form
--   is open, so a click also picks a field; the text boxes' own shortcuts work (Ctrl+V paste, Ctrl+A, Ctrl+Z ...).
-- * The Connect button does what Enter on the password does: connect with what is in the form. Lua cannot receive
--   the button's own "clicked" event, so the form watches it 20 times a second: a click is the button being pressed
--   then let go, or the button taking the keyboard focus (a click gives it the focus). Tab reaches the button too, and Enter on it works like a click.
-- * Connect: the mod writes <bridge root>\connect.txt (same lines as last_connect.txt); the client reads it, deletes
--   it and connects (worlds/crash4/client.py). No client running: the mod starts one, and it uses connect.txt.
-- * While the form is open the game gets no input ("UI only" input mode) and the mod's own test keys pause
--   (Diag.typing).
-- * In levels too (for a lost connection mid-level): at the right of the level screen, and the level keeps running
--   (a freeze cannot stop the relic timer). A screen change forgets the form (Diag.ui_boxes_forget).
--
-- How typing works: a UMG EditableTextBox added to a map Overlay gets keyboard focus at once and all typing
-- (letters, w a s d, Backspace) while "UI only" input keeps Crash and the menus still; closing gives game input back.
-- Enter does NOT start a level: the box keeps its text and gives up keyboard focus.
local Diag = require("diag")
local U = require("util")
-- (The connect box's own names live in this file's table, Box; only what other files use stays on
-- the shared Diag table: Diag.cbox (the open box), Diag.cbox_install, Diag.cbox_auto_open, and the shared helpers
-- defined here (Diag.ui_input_lib, Diag.ui_text_box). Tests reach the rest through require("ui_connectbox").)
local Box = {}
local valid = U.valid

Box.on = true
Box.top = -350       -- position when the items panel's end is not known (relative to the top of the
                           -- bottom-right prompt overlay); normally just below the panel (Diag.items_bottom)
Box.gap = 10
Box.level_right = 80 -- in levels: distance from the right edge
-- size: the same text size as the items panel above (Diag.items_size, 22) and narrower
Box.width = 360
Box.label_size = 22
Box.text_size = 22
Diag.cbox = nil            -- the open form: { root, fields = {server, slot, password}, button,
                           --   focus (1-3 fields, 4 button), pc, cursor_was, was_pressed, clicked_at, ticks }
Box.click_gap_ms = 500 -- one click is never counted twice (press and focus both see it)

local made = 0
local function new_widget(class_path, outer)
  local cls = StaticFindObject(class_path)
  if not valid(cls) then return nil end
  made = made + 1
  local ok, w = pcall(StaticConstructObject, cls, outer, FName("Crash4AP_ConnectBox_" .. made))
  if ok and valid(w) then return w end
  return nil
end

local function input_lib()
  return StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
end
Diag.ui_input_lib = input_lib -- (shared with the chat box, ui_chat.lua)

-- A server address without a login: a slot link of the website (archipelago://slot:password@host:port?game=...) can be
-- typed or pasted there. The client takes the login from it; the log and the feed never show it. (report.py's twin)
function Box.without_login(address)
  local scheme, rest = tostring(address or ""):match("^(%a[%w+.-]*://)(.*)$")
  rest = rest or tostring(address or "")
  return (scheme or "") .. rest:gsub("^.*@", ""):gsub("%?.*$", "")
end

local function trim(s) return ((s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function one_line(s) return ((s or ""):gsub("[\r\n]", "")) end

-- ------------------------------------------------------------------ files (pure parts, tested)
-- last_connect.txt / connect.txt lines -> { server, slot, password } (empty strings when missing).
function Box.parse(lines)
  local d = { server = "", slot = "", password = "" }
  for _, line in ipairs(lines or {}) do
    local key, value = line:match("^(%u+) ?(.*)$")
    value = one_line(value)
    if key == "SERVER" then d.server = trim(value)
    elseif key == "SLOT" then d.slot = value
    elseif key == "PASSWORD" then d.password = value end
  end
  return d
end

-- What to write to connect.txt, or nil + the number of the field that is missing (1 server, 2 slot).
function Box.request(server, slot, password)
  server, slot = trim(server), one_line(slot)
  if server == "" then return nil, 1 end
  if trim(slot) == "" then return nil, 2 end
  return "SERVER " .. one_line(server) .. "\nSLOT " .. slot .. "\nPASSWORD " .. one_line(password) .. "\n"
end

local function read_lines(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local lines = {}
  for line in f:lines() do lines[#lines + 1] = line end
  f:close()
  return lines
end

-- The last details that worked (last_connect.txt), or empty fields.
function Box.saved(AP)
  return Box.parse(read_lines(AP.root .. "last_connect.txt"))
end

-- Should the form open by itself? (pure, tested) Once per game session, for a new player: on the map with the items
-- panel drawn, not connected, and no saved details to connect with.
function Box.should_auto_open(saved, st, on_map, panel_drawn, already)
  if already or not on_map or not panel_drawn then return false end
  if st and st.state == "connected" then return false end
  return saved.server == "" or trim(saved.slot) == ""
end

function Diag.cbox_auto_open(AP)
  if Box.auto_done or Diag.cbox or Diag.chat then return end
  if Diag.status and Diag.status.state == "connected" then Box.auto_done = true; return end -- not needed
  local saved = Box.saved(AP)
  if not Box.should_auto_open(saved, Diag.status, Diag.on_map(), Diag.items_bottom ~= nil, false) then
    if saved.server ~= "" and trim(saved.slot) ~= "" then Box.auto_done = true end -- details saved: never
    return
  end
  Box.auto_done = true
  AP.log("[cbox] no saved details: opening the connect box for a new player")
  Box.open(AP)
  if Diag.cbox and Diag.ap_say then Diag.ap_say("Enter your server and slot name to connect") end
end

-- Written whole, then renamed into place, so the client never reads half a file.
-- (safefile.lua: every write and the close checked; no backup kept, the file holds the password)
function Box.write_request(AP, text)
  return (require("safefile").write_whole(AP.root .. "connect.txt", text, false))
end

-- ------------------------------------------------------------------ the form
local function label(tree, text, colour, size)
  local old = Diag.feed_size
  Diag.feed_size = size or Box.label_size
  local tb = Diag.feed_text(tree, text, colour)
  Diag.feed_size = old
  return tb
end

local function text_box(tree, value, password)
  local box = new_widget("/Script/UMG.EditableTextBox", tree)
  if not box then return nil end
  pcall(function()
    local st = box.WidgetStyle
    local font = StaticFindObject("/UserInterfaceArtProduction/Fonts/UI_Body_Font.UI_Body_Font")
    if valid(font) then st.Font.FontObject = font end
    st.Font.Size = Box.text_size or 22
    local w, k = Diag.ui_linear("FFFFFF"), Diag.ui_linear("202030")
    local fc = st.ForegroundColor.SpecifiedColor
    fc.R, fc.G, fc.B, fc.A = w.R, w.G, w.B, 1
    local bc = st.BackgroundColor.SpecifiedColor
    bc.R, bc.G, bc.B, bc.A = k.R, k.G, k.B, 1
    box.MinimumDesiredWidth = Box.width
  end)
  if password then pcall(function() box:SetIsPassword(true) end) end
  if value ~= "" then pcall(function() box:SetText(FText(value)) end) end
  return box
end

local function add(vbox, w, bottom)
  if not w then return end
  local slot
  pcall(function() slot = vbox:AddChildToVerticalBox(w) end)
  if slot then pcall(function() slot:SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = bottom or 0 }) end) end
end

local function focus_field(i)
  local c = Diag.cbox
  if not c then return end
  local w = (i == 4) and c.button or c.fields[i]
  if not w then return end
  pcall(function() w:SetKeyboardFocus() end)
  c.focus = i
end

-- Was this a click? (pure, tested) was_pressed / pressed: the button's IsPressed at the last and this check;
-- got_focus: the button has the keyboard but the form did not move it there (a mouse click).
function Box.is_click(was_pressed, pressed, got_focus, now_ms, clicked_at)
  if clicked_at and now_ms - clicked_at < Box.click_gap_ms then return false end
  return (was_pressed and not pressed) or got_focus
end

local function make_button(tree, word)
  local btn = new_widget("/Script/UMG.Button", tree)
  if not btn then return nil end
  -- our own colours (a plain coloured box), in case the engine's default button look is missing in the game
  pcall(function()
    local looks = { Normal = "B85A00", Hovered = "FF7700", Pressed = "7A3C00" }
    for part, hex in pairs(looks) do
      local brush = btn.WidgetStyle[part]
      local col = Diag.ui_linear(hex)
      local t = brush.TintColor.SpecifiedColor
      t.R, t.G, t.B, t.A = col.R, col.G, col.B, 1
      brush.DrawAs = 3 -- a plain image (no texture = a filled box)
    end
  end)
  local old = Diag.feed_size
  Diag.feed_size = Box.text_size or 22
  local text = Diag.feed_text(tree, word, "white")
  Diag.feed_size = old
  if text then
    pcall(function()
      local slot = btn:SetContent(text)
      slot:SetPadding({ Left = 16, Top = 2, Right = 16, Bottom = 2 })
      slot:SetHorizontalAlignment(2) -- centre
    end)
  end
  return btn, text
end

local function field_text(i)
  local t = ""
  pcall(function() t = Diag.cbox.fields[i]:GetText():ToString() end)
  return t
end

Diag.ui_text_box = text_box -- (shared with the chat box, ui_chat.lua)

function Box.open(AP)
  if Diag.cbox then return end
  local where = Diag.on_map() and "map" or "level"
  local host
  if where == "map" then
    -- the items panel's place on this map screen (already found: searching again costs a hitch), else look for it
    host = Diag.items_host
    if not (host and valid(host.overlay)) then host = Diag.items_find_host and Diag.items_find_host() end
  else
    host = Diag.ui_level_host and Diag.ui_level_host(AP)
  end
  if not (host and valid(host.overlay)) then AP.log("[cbox] F1: no place on the " .. where .. " screen found"); return end
  local tree = host.tree
  local root = new_widget("/Script/UMG.VerticalBox", tree)
  if not root then AP.log("[cbox] could not make the form"); return end
  local last = Box.saved(AP)
  local values = { last.server, last.slot, last.password }
  local names = { "Server", "Slot name", "Password" }
  -- grey hints in empty fields. No port: Archipelago itself uses 38281.
  local hints = { "archipelago.gg:38281", "your slot name", "only if the room has one" }
  -- (the form's widgets and the controller are kept by name, U.named)
  local c = U.named({ root = root, fields = U.named(nil, host.overlay_path), focus = 1, where = where },
    host.overlay_path) -- (kept with the screen part as guard: U.named in util.lua)
  add(root, label(tree, "Connect to Archipelago", "orange", Box.label_size), 6)
  for i = 1, 3 do
    add(root, label(tree, names[i], "white"), 2)
    c.fields[i] = text_box(tree, values[i], i == 3)
    if not c.fields[i] then AP.log("[cbox] could not make the text boxes"); return end
    pcall(function() c.fields[i]:SetHintText(FText(hints[i])) end)
    add(root, c.fields[i], 6)
  end
  c.button = make_button(tree, "Connect")
  if c.button then
    local bslot
    pcall(function() bslot = root:AddChildToVerticalBox(c.button) end)
    if bslot then pcall(function() bslot:SetHorizontalAlignment(3); bslot:SetPadding({ Left = 0, Top = 4, Right = 0, Bottom = 0 }) end) end
  end
  local slot
  local ok = pcall(function() slot = host.overlay:AddChildToOverlay(root) end)
  if not (ok and slot) then AP.log("[cbox] could not add the form to the map"); return end
  pcall(function()
    slot:SetHorizontalAlignment(3) -- right
    if where == "map" then
      slot:SetVerticalAlignment(1) -- top: just below the items panel
      slot:SetPadding({ Left = 0, Top = Diag.items_bottom and (Diag.items_bottom + Box.gap) or Box.top,
        Right = 0, Bottom = 0 })
    else
      slot:SetVerticalAlignment(2) -- centre of the level screen, at the right
      slot:SetPadding({ Left = 0, Top = 0, Right = Box.level_right, Bottom = 0 })
    end
  end)
  Diag.cbox = c
  Diag.typing = true
  -- (the controller from the game flow by name, no object search; the search only as a fallback)
  c.pc = (Diag.find_player_controller and Diag.find_player_controller()) or FindFirstOf("PlayerController")
  local mouse = false
  if valid(c.pc) then
    mouse = pcall(function() c.cursor_was = c.pc.bShowMouseCursor; c.pc.bShowMouseCursor = true end)
    pcall(function() input_lib():SetInputMode_UIOnlyEx(c.pc, c.fields[1], 0) end)
    pcall(function() c.fields[1]:SetUserFocus(c.pc) end)
  end
  focus_field((last.server ~= "" and last.slot == "") and 2 or 1)
  AP.log("[cbox] opened (filled in from last_connect.txt: " .. (last.server ~= "" and "yes" or "no")
    .. "; mouse pointer on: " .. tostring(mouse) .. ")")
end

function Box.close(AP, why)
  local c = Diag.cbox
  if not c then return end
  Diag.cbox = nil
  Diag.typing = false
  if valid(c.pc) then
    pcall(function() input_lib():SetInputMode_GameOnly(c.pc) end)
    pcall(function() c.pc.bShowMouseCursor = c.cursor_was and true or false end)
  end
  pcall(function() c.root:RemoveFromParent() end)
  U.drop_named(c)
  AP.log("[cbox] closed (" .. tostring(why) .. ")")
end

-- The Connect button: like Enter on the password.
function Box.press(AP)
  local c = Diag.cbox
  if not c then return end
  c.clicked_at = Diag.now_ms() -- (Enter on the button also makes the button itself react: count it once)
  local t0 = Diag.now_ms()
  Box.submit(AP)
  local ms = Diag.now_ms() - t0
  if ms >= (Diag.ui_slow_ms or 15) then AP.log(string.format("[time] connect button took %.0f ms", ms)) end
end

function Box.submit(AP)
  local c = Diag.cbox
  if not c then return end
  local server, slot, password = field_text(1), field_text(2), field_text(3)
  local text, missing = Box.request(server, slot, password)
  if not text then
    if Diag.ap_say then Diag.ap_say(missing == 1 and "Enter the server first" or "Enter the slot name first") end
    focus_field(missing)
    return
  end
  local ok = Box.write_request(AP, text)
  AP.log("[cbox] connect request for " .. trim(slot) .. " at " .. Box.without_login(trim(server)) ..
    (ok and " written" or " NOT written"))
  if not ok then
    -- keep the form and everything typed in it: Connect again to retry
    if Diag.ap_say then Diag.ap_say("Could not pass the details to the client. Press Connect to try again") end
    focus_field(3)
    return
  end
  Box.close(AP, "connect")
  if Diag.ap_say then Diag.ap_say("Connecting to " .. Box.without_login(trim(server)) .. " as " .. trim(slot) .. "...") end
  -- no client running: start one (it takes connect.txt at start)
  if ok and Diag.client_running and not Diag.client_running(Diag.status, os.time()) and Diag.client_autostart_once then
    Diag.client_start_tried = false
    pcall(Diag.client_autostart_once, AP, Diag.status, os.time())
  end
end

-- Keys while the form is open (UE4SS key binds fire whatever has the keyboard; the game itself gets no input).
function Box.key(AP, key)
  local c = Diag.cbox
  if not c then return end
  if key == "escape" then Box.close(AP, "Esc"); return end
  if key == "enter" then
    if c.focus == 4 then Box.press(AP)
    elseif c.focus == 3 then Box.submit(AP)
    else focus_field(c.focus + 1) end
  elseif key == "tab" then
    focus_field(c.focus % (c.button and 4 or 3) + 1)
  end
end

-- Every 0.05 s while open: watch the button for a click; every 0.2 s also remember which field has the keyboard (a
-- mouse click can move it) and close the form when the map is gone. Slow ticks are logged.
function Box.tick(AP)
  local c = Diag.cbox
  if not c then return end
  local t0 = Diag.now_ms()
  -- (the parts are timed, so a slow one shows in the log)
  local laps, last = {}, t0
  local function lap(name)
    local now = Diag.now_ms()
    if now - last >= 2 then laps[#laps + 1] = string.format("%s %.0f", name, now - last) end
    last = now
  end
  c.ticks = (c.ticks or 0) + 1
  if c.ticks % 4 == 0 then
    -- the screen changed under the form: forget it, never touch it (Diag.ui_boxes_forget)
    if (Diag.on_map() and "map" or "level") ~= c.where then pcall(Diag.ui_boxes_forget); return end
    lap("where")
    if not c.root then Box.close(AP, "form gone"); return end
    lap("form")
    for i = 1, 3 do
      local f = c.fields[i]
      local has = false
      if f then pcall(function() has = f:HasKeyboardFocus() end) end
      if has then c.focus = i; break end
    end
    lap("fields")
  end
  if c.button then Box.watch_button(AP) end
  lap("button")
  local ms = Diag.now_ms() - t0
  if ms >= (Diag.ui_slow_ms or 15) then
    AP.log(string.format("[time] connect box check took %.0f ms [%s]", ms, table.concat(laps, ", ")))
  end
end

function Box.watch_button(AP)
  local c = Diag.cbox
  local pressed, focused = false, false
  local b = c.button -- (one lookup by name)
  if b then
    pcall(function() pressed = b:IsPressed() end)
    pcall(function() focused = b:HasKeyboardFocus() end)
  end
  local now = Diag.now_ms()
  local got_focus = focused and c.focus ~= 4
  if Box.is_click(c.was_pressed, pressed, got_focus, now, c.clicked_at) then
    c.clicked_at = now
    AP.log("[cbox] button clicked (" .. (got_focus and "focus" or "press") .. ")")
    c.focus = 4
    Box.press(AP)
    if not Diag.cbox then return end
  elseif focused then
    c.focus = 4
  end
  c.was_pressed = pressed
end

function Diag.cbox_install(AP)
  if not Box.on or Box.installed then return end
  Box.installed = true
  local function bind(key, fn)
    return pcall(RegisterKeyBind, key, function() ExecuteInGameThread(function()
      local ok, err = pcall(fn)
      if not ok then AP.log("[cbox] error: " .. tostring(err)) end
    end) end)
  end
  local ok = bind(Key.F1, function()
    if Diag.chat then return end -- one box at a time
    local t0 = Diag.now_ms()
    if Diag.cbox then Box.close(AP, "F1") else Box.open(AP) end
    AP.log(string.format("[time] F1 connect box: our code took %.0f ms", Diag.now_ms() - t0))
  end)
  -- Enter / Tab / Esc go to whichever box is open (the chat box, ui_chat.lua, or this one)
  local function key(k)
    if Diag.chat and Diag.chat_key then Diag.chat_key(AP, k) else Box.key(AP, k) end
  end
  bind(Key.RETURN, function() key("enter") end)
  bind(Key.TAB, function() key("tab") end)
  bind(Key.ESCAPE, function() key("escape") end)
  -- Up / Down: the chat box's history (only while the chat box is open; the connect box ignores them)
  bind(Key.UP_ARROW, function() if Diag.chat and Diag.chat_key then Diag.chat_key(AP, "up") end end)
  bind(Key.DOWN_ARROW, function() if Diag.chat and Diag.chat_key then Diag.chat_key(AP, "down") end end)
  pcall(LoopAsync, 50, function()
    if Diag.cbox then ExecuteInGameThread(function() pcall(Box.tick, AP) end) end
    return false
  end)
  AP.log("[cbox] connect box: F1 on the map " .. (ok and "ready" or "could NOT be bound"))
end

return Box
