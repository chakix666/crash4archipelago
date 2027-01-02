-- The mod on stand-ins for UE4SS (see standins.lua): the connect box, the chat box, the keys.
dofile(arg[2] .. "/standins.lua")
local Diag = require("diag")
local Chat = require("ui_chat")
local Box = require("ui_connectbox")
local Locks = require("locks")
local Probes = require("debug_probes")
local Status = require("ui_status")

local tmp = temp_name()
-- ---------------------------------------------------------------- connect box (ui_connectbox.lua)
local d = Box.parse({ "SERVER  archipelago.gg:38281 ", "SLOT Crash Fan", "PASSWORD my pw\r" })
check(d.server == "archipelago.gg:38281" and d.slot == "Crash Fan" and d.password == "my pw",
  "connect box: last_connect.txt read (server trimmed, slot and password kept with spaces)")
check(Box.parse(nil).server == "", "connect box: no file = empty fields")
check(Box.request("  host:1 ", "Chaki", "") == "SERVER host:1\nSLOT Chaki\nPASSWORD \n",
  "connect box: the request has the same lines as last_connect.txt")
local _, miss1 = Box.request(" ", "Chaki", "")
local _, miss2 = Box.request("host:1", "  ", "")
check(miss1 == 1 and miss2 == 2, "connect box: a missing server or slot name is reported (field 1 / 2)")
local cdir = tmp .. "_cbox/"
make_dir(cdir)
check(Box.write_request({ root = cdir }, "SERVER a\n"), "connect box: connect.txt written")
local cf = io.open(cdir .. "connect.txt", "r")
check(cf and cf:read("*a") == "SERVER a\n" and io.open(cdir .. "connect.txt.tmp", "r") == nil,
  "connect box: written whole, then renamed into place (no .tmp left)")
if cf then cf:close() end
os.remove(cdir .. "connect.txt")
-- keys while the form is open: Enter / Tab move on, Enter on the last field connects, Esc closes
local focused, submitted, closed = {}, 0, 0
local fake_field = function(i) return { SetKeyboardFocus = function() focused[#focused + 1] = i end } end
local old_submit, old_close = Box.submit, Box.close
Box.submit = function() submitted = submitted + 1 end
Box.close = function() closed = closed + 1; Diag.cbox = nil end
Diag.cbox = { fields = { fake_field(1), fake_field(2), fake_field(3) }, focus = 1 }
Box.key({}, "enter"); Box.key({}, "tab"); Box.key({}, "tab")
check(focused[1] == 2 and focused[2] == 3 and focused[3] == 1 and Diag.cbox.focus == 1,
  "connect box: Enter and Tab move to the next field, Tab wraps around")
Diag.cbox.focus = 3
Box.key({}, "enter")
check(submitted == 1, "connect box: Enter on the password field connects")
Box.key({}, "escape")
check(closed == 1 and Diag.cbox == nil, "connect box: Esc closes the form")
Box.key({}, "enter")
check(submitted == 1, "connect box: keys do nothing when the form is closed")
Box.submit, Box.close = old_submit, old_close
check(Box.without_login("archipelago://Chaki:hunter2@archipelago.gg:38281?game=Crash") == "archipelago://archipelago.gg:38281"
  and Box.without_login("S:p@ss@h:1") == "h:1" and Box.without_login("localhost:38281") == "localhost:38281"
  and Box.without_login("[::1]:38281") == "[::1]:38281" and Box.without_login("wss://h:1") == "wss://h:1",
  "connect box: a login in the address is never logged or shown")
-- the form opens by itself for a new player
local none, saved = { server = "", slot = "", password = "" }, { server = "localhost", slot = "Chaki", password = "" }
check(Box.should_auto_open(none, { state = "waiting" }, true, true, false), "connect box: opens by itself for a new player")
check(not Box.should_auto_open(saved, { state = "waiting" }, true, true, false), "connect box: not when details are saved")
check(not Box.should_auto_open(none, { state = "connected" }, true, true, false), "connect box: not when connected")
check(not Box.should_auto_open(none, nil, false, true, false) and not Box.should_auto_open(none, nil, true, false, false)
  and not Box.should_auto_open(none, nil, true, true, true), "connect box: only on the map, after the panel, once")
-- the Connect button
check(Box.is_click(true, false, false, 1000, nil) and Box.is_click(false, false, true, 1000, nil)
  and not Box.is_click(false, true, false, 1000, nil) and not Box.is_click(false, false, false, 1000, nil),
  "connect box: a click = pressed then let go, or the button taking the focus")
check(not Box.is_click(true, false, true, 1200, 1000), "connect box: one click is never counted twice")
focused = {}
Diag.cbox = { fields = { fake_field(1), fake_field(2), fake_field(3) }, button = fake_field(4), focus = 3 }
Box.key({}, "tab"); Box.key({}, "tab")
check(focused[1] == 4 and focused[2] == 1, "connect box: Tab goes through the button, then back to the server field")
local submitted2 = 0
local old_submit2 = Box.submit
Box.submit = function() submitted2 = submitted2 + 1 end
Diag.cbox.focus = 4
Box.key({ log = function() end }, "enter")
check(submitted2 == 1, "connect box: Enter on the Connect button connects (like Enter on the password)")
Box.submit = old_submit2
Diag.cbox = nil
-- developer mode: test keys only with dev_mode.txt, and they pause while typing
local fired = 0
local saved_rkb = RegisterKeyBind
local bound
RegisterKeyBind = function(key, fn) bound = fn end
Diag.dev_mode = false
check(Diag.test_key("F7", function() fired = fired + 1 end) == false and bound == nil,
  "player mode: a test key is not registered at all")
Diag.dev_mode = true
Diag.test_key("F7", function() fired = fired + 1 end)
RegisterKeyBind = saved_rkb
Diag.typing = true; bound(); Diag.typing = false; bound()
check(fired == 1, "developer mode: test keys work, and do nothing while the player types in the connect box")
-- the object scan moved from F11 (F11 also leaves fullscreen) to Ctrl+O: a key with a modifier
do
  local got = {}
  local o_rkb = RegisterKeyBind
  RegisterKeyBind = function(...) got = { ... } end
  Diag.dev_mode = true
  Diag.test_key("O", function() end, { "CONTROL" })
  RegisterKeyBind = o_rkb
  Diag.dev_mode = false
  check(got[1] == "O" and type(got[2]) == "table" and got[2][1] == "CONTROL" and type(got[3]) == "function",
    "developer mode: a test key with a modifier (Ctrl+O) is registered with it")
  local src = io.open(arg and arg[1] and (arg[1] .. "/core.lua") or "", "r")
  if src then
    local text = src:read("*a"); src:close()
    check(not text:find("Key.F11", 1, true), "no test key on F11 any more (it also leaves fullscreen)")
  end
end
do
  local root = Diag.AP.root
  check(Diag.dev_mode_load(root) == false, "no dev_mode.txt: developer mode off")
  local f = io.open(root .. "dev_mode.txt", "w"); f:write("on\n"); f:close()
  check(Diag.dev_mode_load(root) == true, "dev_mode.txt present: developer mode on")
  os.remove(root .. "dev_mode.txt")
  Diag.dev_mode_load(root)
end
-- no research keys (extras_probe.lua) are left in the mod
check(Diag.extras_probe == nil, "the Branch 1 research keys are gone")
-- the made-up test locks only show in developer mode; without a seed a player sees the plain game
do
  local slot = Diag.AP.slot
  Diag.AP.slot = nil
  Diag.dev_mode = false
  local masks = Locks.level_reqs("1-2")
  check(#masks == 0 and Locks.level_counts("1-2") == nil and Locks.has_mask("Ika-Ika") and Locks.has_char("Cortex")
    and not Diag.dim_locked(3), "player mode, no seed: no test locks (nothing needed, nothing locked)")
  Diag.dev_mode = true
  masks = Locks.level_reqs("1-2")
  check(#masks == 1 and Locks.level_counts("1-2") ~= nil and not Locks.has_mask("Ika-Ika"),
    "developer mode, no seed: the test locks from requirements.lua are back")
  Diag.dev_mode = false
  -- "sync gems" (debug panel) is refused with a seed: it would stop checks being sent for the whole session
  Diag.AP.slot = slot or {}
  Diag.AP.suppress_checks = nil
  Probes.sync_gems(Diag.AP, 3)
  check(Diag.AP.suppress_checks == nil, "sync gems is refused while a seed is loaded (checks keep being sent)")
  Diag.AP.slot = slot
end

-- ---------------------------------------------------------------- chat box (ui_chat.lua)
check(Chat.line("  hello there \n") == "hello there" and Chat.line("a\r\nb") == "a b"
  and Chat.line("   ") == nil and Chat.line(nil) == nil, "chat: one clean line per message, empty = nothing")
local chdir = tmp .. "_chat/"
make_dir(chdir)
Diag.chat_write({ root = chdir }, "hi"); Diag.chat_write({ root = chdir }, "!hint Akano")
local chf = io.open(chdir .. "chat.txt", "r")
check(chf and chf:read("*a") == "hi\n!hint Akano\n", "chat: messages are added to chat.txt, one per line")
if chf then chf:close() end
os.remove(chdir .. "chat.txt")
local chat_sent, chat_closed, chat_fed = nil, nil, 0
local old_write, old_close2, old_local2, old_status2 = Diag.chat_write, Chat.close, Diag.feed_local, Diag.status
Diag.chat_write = function(_, line) chat_sent = line; return true end
Chat.close = function(_, why) chat_closed = why; Diag.chat = nil end
Diag.feed_local = function() chat_fed = chat_fed + 1 end
local box_text = "  !hint Akano "
local fake_box = { GetText = function() return { ToString = function() return box_text end } end,
  SetKeyboardFocus = function() end }
Diag.status = { state = "refused" }
Diag.chat = { widget = fake_box }
Diag.chat_key({ log = function() end }, "enter")
check(chat_sent == nil and Diag.chat ~= nil and chat_fed == 1, "chat: not connected = not sent, the box and text stay")
Diag.status = { state = "connected" }
Diag.chat_key({ log = function() end }, "enter")
check(chat_sent == "!hint Akano" and chat_closed == "sent" and Diag.chat == nil, "chat: connected = sent, box closed")
Diag.chat = { widget = fake_box }
Diag.chat_key({ log = function() end }, "escape")
check(chat_closed == "Esc" and Diag.chat == nil, "chat: Esc closes without sending")
-- chat.txt could not be written: the box and the text stay
Diag.chat = { widget = fake_box }
chat_closed = nil
Diag.chat_write = function() return false end
Diag.chat_key({ log = function() end }, "enter")
check(chat_closed == nil and Diag.chat ~= nil, "chat: a message that could not be written keeps the box and the text")
Diag.chat = nil
Diag.chat_write, Chat.close, Diag.feed_local, Diag.status = old_write, old_close2, old_local2, old_status2
-- what happens to a typed line
check(Chat.route("/restart", "closed", false) == "restart" and Chat.route("/RESTART", "connected", true) == "restart",
  "chat: /restart is the game's own (works with or without a client)")
check(Chat.route("/show", "not_connected", true) == "send" and Chat.route("/show", nil, false) == "offline",
  "chat: /commands need only a running client, not the server")
check(Chat.route("hi", "refused", true) == "not_connected" and Chat.route("!hint x", "connected", true) == "send",
  "chat: chat and !commands need the server")
-- /restart: start now when no client runs; else ask it to close and start a fresh one once it is gone
do
  local o_status, o_run, o_auto, o_write, o_say = Diag.status, Diag.client_running, Diag.client_autostart_once, Diag.chat_write, Diag.ap_say
  local started, written = 0, {}
  Diag.client_autostart_once = function() started = started + 1; return "started" end
  Diag.chat_write = function(_, l) written[#written + 1] = l; return true end
  Diag.ap_say = function() end
  local running = false
  Diag.client_running = function() return running end
  Diag.client_restart({ log = function() end })
  check(started == 1 and #written == 0, "/restart with no client: starts one at once")
  running, started = true, 0
  Diag.client_restart({ log = function() end })
  check(started == 0 and written[1] == "/restart" and Status.client_restart_wanted, "/restart with a client: asks it to close first")
  Diag.status, Diag.client_running, Diag.client_autostart_once, Diag.chat_write, Diag.ap_say = o_status, o_run, o_auto, o_write, o_say
  Status.client_restart_wanted = false
end
-- a screen change with a box open: forgotten, never touched
do
  local touched = false
  local w = setmetatable({}, { __index = function() touched = true; return function() end end })
  Diag.chat = { widget = w, where = "level" }
  Diag.typing, Diag.feed_lift = true, 42
  Diag.ui_boxes_forget()
  check(Diag.chat == nil and Diag.typing == false and Diag.feed_lift == 0 and not touched,
    "boxes: a screen change forgets an open box without touching its widgets, typing and feed room reset")
  Diag.chat = { widget = w, where = "level" }
  Diag.feed_new_screen()
  check(Diag.chat == nil and not touched, "boxes: a new screen (map or level) forgets an open box")
end
-- chat history (Up / Down)
local hist = { "first", "second", "third" }
local p1, t1 = Chat.hist_step(hist, nil, -1)
local p2, t2 = Chat.hist_step(hist, p1, -1)
local p3, t3 = Chat.hist_step(hist, 1, -1)
check(t1 == "third" and t2 == "second" and p3 == 1 and t3 == "first", "chat history: Up goes back, newest first, stops at the oldest")
local p4, t4 = Chat.hist_step(hist, 2, 1)
local p5, t5 = Chat.hist_step(hist, 3, 1)
check(t4 == "third" and p5 == nil and t5 == nil, "chat history: Down goes forward; past the newest = the line being typed")
check(select(1, Chat.hist_step({}, nil, -1)) == nil, "chat history: empty = nothing happens")
Chat.history = {}
for i = 1, Chat.history_max + 5 do Chat.remember("m" .. i) end
Chat.remember("m" .. (Chat.history_max + 5))
check(#Chat.history == Chat.history_max and Chat.history[#Chat.history] == "m" .. (Chat.history_max + 5),
  "chat history: kept to the last " .. Chat.history_max .. ", a repeat is stored once")
Chat.history = {}
local shown = {}
local hbox = { GetText = function() return { ToString = function() return "half typed" end } end,
  SetText = function(_, t) shown[#shown + 1] = t end }
local o_ftext = FText
FText = function(s) return s end
Chat.history = { "one", "two" }
Diag.chat = { widget = hbox }
Diag.chat_key({}, "up"); Diag.chat_key({}, "up"); Diag.chat_key({}, "down"); Diag.chat_key({}, "down")
check(shown[1] == "two" and shown[2] == "one" and shown[3] == "two" and shown[4] == "half typed",
  "chat history: Up, Up, Down, Down shows two, one, two, then what was being typed")
FText, Diag.chat, Chat.history = o_ftext, nil, {}

finish()
