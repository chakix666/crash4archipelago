-- CONNECT BOX (in-game UI step 4b): F1 on the world map opens a small form to connect to another Archipelago
-- server, without the client window. The owner's design (2026-11-29): on a hotkey, for switching servers; day to
-- day the client connects by itself with the remembered details (step 4a).
--
--   Connect to Archipelago
--   Server   [archipelago.gg:38281        ]
--   Slot     [Chaki                       ]
--   Password [*****                       ]
--   Enter: next / connect   Tab: next   Esc or F1: close
--
-- * Filled in with the last details that worked (<bridge root>\last_connect.txt, written by the client).
-- * Enter or Tab moves to the next field (Enter on the password connects); the mouse pointer is shown while the form
--   is open, so a click also picks a field; the text boxes' own shortcuts work (Ctrl+V paste, Ctrl+A, Ctrl+Z ...).
-- * Connect: the mod writes <bridge root>\connect.txt (same lines as last_connect.txt); the client reads it, deletes
--   it and connects (worlds/crash4/client.py). No client running: the mod starts one, and it uses connect.txt.
-- * While the form is open the game gets no input ("UI only" input mode) and the mod's own test keys pause
--   (Diag.typing). Leaving the map closes the form.
--
-- EXPERIMENT 1 (2026-11-29, F11, then moved to F1 as F11 also leaves fullscreen): every step worked. A UMG
-- EditableTextBox added to a map Overlay got keyboard focus at once and all typing (letters, w a s d, Backspace)
-- while "UI only" input kept Crash and the menus still; closing gave game input back. Enter did NOT start a level:
-- the box kept its text and gave up keyboard focus.
local Diag = require("diag")
local U = require("util")
local valid = U.valid

Diag.cbox_on = true
Diag.cbox_top = -400       -- position: relative to the top of the bottom-right prompt overlay
Diag.cbox_width = 520
Diag.cbox_label_size = 24
Diag.cbox = nil            -- the open form: { root, fields = {server, slot, password}, focus, pc, cursor_was }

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

local function trim(s) return ((s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function one_line(s) return ((s or ""):gsub("[\r\n]", "")) end

-- ------------------------------------------------------------------ files (pure parts, tested)
-- last_connect.txt / connect.txt lines -> { server, slot, password } (empty strings when missing).
function Diag.cbox_parse(lines)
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
function Diag.cbox_request(server, slot, password)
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

-- Written whole, then renamed into place, so the client never reads half a file.
function Diag.cbox_write_request(AP, text)
  local tmp, final = AP.root .. "connect.txt.tmp", AP.root .. "connect.txt"
  local f = io.open(tmp, "w")
  if not f then return false end
  f:write(text)
  f:close()
  os.remove(final)
  return os.rename(tmp, final) and true or false
end

-- ------------------------------------------------------------------ the form
local function label(tree, text, colour, size)
  local old = Diag.feed_size
  Diag.feed_size = size or Diag.cbox_label_size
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
    st.Font.Size = 26
    local w, k = Diag.ui_linear("FFFFFF"), Diag.ui_linear("202030")
    local fc = st.ForegroundColor.SpecifiedColor
    fc.R, fc.G, fc.B, fc.A = w.R, w.G, w.B, 1
    local bc = st.BackgroundColor.SpecifiedColor
    bc.R, bc.G, bc.B, bc.A = k.R, k.G, k.B, 1
    box.MinimumDesiredWidth = Diag.cbox_width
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
  if not c or not c.fields[i] then return end
  pcall(function() c.fields[i]:SetKeyboardFocus() end)
  c.focus = i
end

local function field_text(i)
  local t = ""
  pcall(function() t = Diag.cbox.fields[i]:GetText():ToString() end)
  return t
end

function Diag.cbox_open(AP)
  if Diag.cbox then return end
  if not Diag.on_map() then AP.log("[cbox] F1: the connect box opens on the world map"); return end
  local host = Diag.items_find_host and Diag.items_find_host()
  if not (host and valid(host.overlay)) then AP.log("[cbox] F1: no map overlay found"); return end
  local tree = host.tree
  local root = new_widget("/Script/UMG.VerticalBox", tree)
  if not root then AP.log("[cbox] could not make the form"); return end
  local last = Diag.cbox_parse(read_lines(AP.root .. "last_connect.txt"))
  local values = { last.server, last.slot, last.password }
  local names = { "Server", "Slot name", "Password" }
  local c = { root = root, fields = {}, focus = 1 }
  add(root, label(tree, "Connect to Archipelago", "orange", 28), 8)
  for i = 1, 3 do
    add(root, label(tree, names[i], "white"), 2)
    c.fields[i] = text_box(tree, values[i], i == 3)
    if not c.fields[i] then AP.log("[cbox] could not make the text boxes"); return end
    add(root, c.fields[i], 8)
  end
  add(root, label(tree, "Enter: next / connect    Tab: next    Esc or F1: close", "grey", 20), 0)
  local slot
  local ok = pcall(function() slot = host.overlay:AddChildToOverlay(root) end)
  if not (ok and slot) then AP.log("[cbox] could not add the form to the map"); return end
  pcall(function()
    slot:SetHorizontalAlignment(3) -- right
    slot:SetVerticalAlignment(1)   -- top
    slot:SetPadding({ Left = 0, Top = Diag.cbox_top, Right = 0, Bottom = 0 })
  end)
  Diag.cbox = c
  Diag.typing = true
  c.pc = FindFirstOf("LavaPlayerController") or FindFirstOf("PlayerController")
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

function Diag.cbox_close(AP, why)
  local c = Diag.cbox
  if not c then return end
  Diag.cbox = nil
  Diag.typing = false
  if valid(c.pc) then
    pcall(function() input_lib():SetInputMode_GameOnly(c.pc) end)
    pcall(function() c.pc.bShowMouseCursor = c.cursor_was and true or false end)
  end
  pcall(function() c.root:RemoveFromParent() end)
  AP.log("[cbox] closed (" .. tostring(why) .. ")")
end

function Diag.cbox_submit(AP)
  local c = Diag.cbox
  if not c then return end
  local server, slot, password = field_text(1), field_text(2), field_text(3)
  local text, missing = Diag.cbox_request(server, slot, password)
  if not text then
    if Diag.feed_local then
      pcall(Diag.feed_local, { { "red", "Archipelago: " },
        { "white", (missing == 1 and "the server" or "the slot name") .. " is needed" } })
    end
    focus_field(missing)
    return
  end
  local ok = Diag.cbox_write_request(AP, text)
  AP.log("[cbox] connect request for " .. trim(slot) .. " at " .. trim(server) .. (ok and " written" or " NOT written"))
  Diag.cbox_close(AP, "connect")
  if Diag.feed_local then
    pcall(Diag.feed_local, ok and { { "orange", "Archipelago: " },
      { "white", "connecting to " .. trim(server) .. " as " .. trim(slot) .. "..." } }
      or { { "red", "Archipelago: " }, { "white", "could not write connect.txt" } })
  end
  -- no client running: start one (it takes connect.txt at start)
  if ok and Diag.client_running and not Diag.client_running(Diag.status, os.time()) and Diag.client_autostart_once then
    Diag.client_start_tried = false
    pcall(Diag.client_autostart_once, AP, Diag.status, os.time())
  end
end

-- Keys while the form is open (UE4SS key binds fire whatever has the keyboard; the game itself gets no input).
function Diag.cbox_key(AP, key)
  local c = Diag.cbox
  if not c then return end
  if key == "escape" then Diag.cbox_close(AP, "Esc"); return end
  if key == "enter" then
    if c.focus >= 3 then Diag.cbox_submit(AP) else focus_field(c.focus + 1) end
  elseif key == "tab" then
    focus_field(c.focus % 3 + 1)
  end
end

-- Every 0.1 s while open: remember which field has the keyboard (a mouse click can move it), and close the form
-- when the map is gone.
function Diag.cbox_tick(AP)
  local c = Diag.cbox
  if not c then return end
  if not Diag.on_map() or not valid(c.root) then Diag.cbox_close(AP, "left the map"); return end
  for i, f in ipairs(c.fields) do
    local has = false
    pcall(function() has = f:HasKeyboardFocus() end)
    if has then c.focus = i; break end
  end
end

function Diag.cbox_install(AP)
  if not Diag.cbox_on or Diag.cbox_installed then return end
  Diag.cbox_installed = true
  local function bind(key, fn)
    return pcall(RegisterKeyBind, key, function() ExecuteInGameThread(function()
      local ok, err = pcall(fn)
      if not ok then AP.log("[cbox] error: " .. tostring(err)) end
    end) end)
  end
  local ok = bind(Key.F1, function()
    if Diag.cbox then Diag.cbox_close(AP, "F1") else Diag.cbox_open(AP) end
  end)
  bind(Key.RETURN, function() Diag.cbox_key(AP, "enter") end)
  bind(Key.TAB, function() Diag.cbox_key(AP, "tab") end)
  bind(Key.ESCAPE, function() Diag.cbox_key(AP, "escape") end)
  pcall(LoopAsync, 100, function()
    if Diag.cbox then ExecuteInGameThread(function() pcall(Diag.cbox_tick, AP) end) end
    return false
  end)
  AP.log("[cbox] connect box: F1 on the map " .. (ok and "ready" or "could NOT be bound"))
end

return Diag
