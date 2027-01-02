-- The mod on stand-ins for UE4SS (see standins.lua): the connection status, starting the client.
dofile(arg[2] .. "/standins.lua")
local Diag = require("diag")
local Chat = require("ui_chat")
local Common = require("ui_common")
local Status = require("ui_status")
local D = require("generated_data")

local tmp = temp_name()
-- ---------------------------------------------------------------- connection status (ui_status.lua)
local st = Status.parse({ "STATE connected", "SERVER archipelago.gg:38281", "SLOT Chaki", "REASON ", "TIME 1000" })
check(st and st.state == "connected" and st.slot == "Chaki" and st.reason == "" and st.time == 1000,
  "status.txt reads as state, server, slot, reason and time")
check(Status.parse({}) == nil and Status.parse({ "STATE ", "TIME 5" }) == nil, "no STATE = no status")
local function segs_text(sg) if not sg then return nil end local t = {} for _, x in ipairs(sg) do t[#t + 1] = x[1] .. ":" .. x[2] end return table.concat(t, "|") end
local function view(stt, now) local k, m, f = Status.view(stt, now) return k, segs_text(m), segs_text(f) end
local key, map, feed = view(st, 1005)
check(key == "connected|" and map == "orange:Archipelago: |green:Connected"
  and feed == "orange:Archipelago: |white:Connected as Chaki (archipelago.gg:38281)",
  "connected: short map line (orange label, green word), the feed says as whom and where")
key, map, feed = view({ state = "connected", slot = "Chaki", server = "ws://localhost", time = 1000 }, 1001)
check(feed:find("(localhost)", 1, true) ~= nil, "the server is shown without ws://")
key, map, feed = view(st, 1000 + Status.stale_s + 1)
check(key == "no_client" and map == "orange:Archipelago: |red:Offline" and feed:find("isn't running", 1, true),
  "an old TIME: Offline on the map, 'the client isn't running' in the feed")
key = view(nil, 0)
check(key == "no_client", "no status.txt means the client is not running")
key, map, feed = view({ state = "refused", reason = "wrong slot name", time = 1000 }, 1001)
check(map == "orange:Archipelago: |red:Refused" and feed == "orange:Archipelago: |white:Refused: wrong slot name. Press F1 to change it.",
  "refused: 'Refused' on the map, the reason and what to do in the feed")
key, map, feed = view({ state = "connecting", time = 1000 }, 1001)
check(map == "orange:Archipelago: |amber:Connecting..." and feed == nil, "connecting: amber on the map, no feed line")
key, map, feed = view({ state = "reconnecting", reason = string.rep("x", 80), time = 1000 }, 1001)
check(map == "orange:Archipelago: |amber:Reconnecting..." and feed:sub(-3) == "...", "reconnecting: amber, a long reason is cut")
key, map, feed = view({ state = "waiting", reason = "press F1 on the world map and enter the details", time = 1000 }, 1001)
check(map == "orange:Archipelago: |amber:Press F1" and feed:find("Press F1 on the world map", 1, true),
  "waiting (no client window): 'Press F1' on the map")
key, map, feed = view({ state = "waiting", reason = "wrong password: press F1 on the world map and enter the details", time = 1000 }, 1001)
check(feed:find("Refused: wrong password. Press F1 to enter it.", 1, true), "a wrong password: says so, F1 to enter it")
key, map, feed = view({ state = "waiting", reason = "password needed: press F1 on the world map and enter the details", time = 1000 }, 1001)
check(feed:find("needs a password. Press F1", 1, true), "a password asked for the first time: 'needs a password', not 'wrong'")
key, map, feed = view({ state = "not_connected", reason = "nothing answered at that address (is the server running?)", time = 1000 }, 1001)
check(map == "orange:Archipelago: |red:Not connected" and feed:find("Not connected: nothing answered", 1, true),
  "not connected: short on the map, the plain reason in the feed")
key, map = view({ state = "closed", time = 1 }, 99999)
check(key == "closed|" and map == "orange:Archipelago: |red:Offline", "closed: Offline however old (the feed says 'was closed')")
local _, red_map = Status.view({ state = "refused", reason = "x", time = 1 }, 2)
local _, ok_map = Status.view({ state = "connected", time = 1 }, 2)
check(segs_text(Status.hints(red_map)) == "amber:[F1]|amber: Connect   |white:[F2]|grey: Chat"
  and segs_text(Status.hints(ok_map)) == "white:[F1]|grey: Connect   |white:[F2]|grey: Chat",
  "key hints under the status: [F1] Connect stands out (amber) while the connection needs the player")
local logged, fed = {}, 0
Status.version_said = true -- (the versions have their own test, at the end)
local old_local = Diag.feed_local
Diag.feed_local = function() fed = fed + 1 end
local sdir = tmp .. "_status/"
make_dir(sdir)
local function write_status(text) local f = assert(io.open(sdir .. "status.txt", "w")); f:write(text); f:close() end
local sap = { root = sdir, log = function(m) logged[#logged + 1] = m end }
Status.key = nil
Diag.client_start_tried = true -- the status ticks below must never start a real client
write_status("STATE connected\nSLOT Chaki\nTIME " .. os.time() .. "\n")
Diag.status_tick(sap); Diag.status_tick(sap)
check(fed == 1 and #logged == 1 and logged[1]:find("Connected as Chaki", 1, true) and Diag.status_row[2][1] == "green"
  and Diag.status_hint_row ~= nil,
  "status tick: the map line is set, the feed and log get ONE line for the status")
write_status("STATE reconnecting\nREASON Lost connection\nTIME " .. os.time() .. "\n")
Diag.status_tick(sap)
check(fed == 2 and Diag.status_row[2][1] == "amber", "a change of status gives a new feed line")
os.remove(sdir .. "status.txt")
Diag.status_tick(sap)
check(fed == 3 and Status.key == "no_client", "status.txt gone: client not running")
local _, off_map = Status.view(nil, 0)
local _, on_map_ok = Status.view({ state = "connected", time = 1 }, 2)
check(Status.level_wanted(false, off_map, true) and Status.level_wanted(false, on_map_ok, true)
  and not Status.level_wanted(true, off_map, true) and not Status.level_wanted(false, on_map_ok, false),
  "level status line: in every level, connected or not; not on the map, the title screen or menus")
-- a level restart builds a new level screen: everything on the old one is forgotten, never touched
do
  local watch = notify["/Script/UMG.UserWidget"]
  check(watch ~= nil and Diag.ui_watching, "level screens: the mod watches new widgets for a new level screen")
  if watch then
    local touched = false
    local stale = setmetatable({}, { __index = function() touched = true; return function() return true end end })
    Diag.status_level = { widget = stale, sig = "x", host = { overlay = stale }, gen = Diag.ui_level_gen }
    Diag.feed_host = { overlay = stale, kind = "level" }
    Diag.feed_msgs = { { segs = {}, born = 0, widget_path = "/Test/StaleLine" } }
    local gen0 = Diag.ui_level_gen
    local function widget_of(class) return { GetClass = function() return { GetFName = function() return
      { ToString = function() return class end } end } end } end
    watch(widget_of("UI_SP_Something_Else_C"))
    check(Diag.ui_level_gen == gen0 and Diag.status_level ~= nil, "level screens: other new widgets change nothing")
    local d0 = #delayed
    watch(widget_of("UI_SP_HUD_Screen_PC_C"))
    check(Diag.ui_level_gen == gen0 + 1 and Diag.status_level == nil and Diag.feed_host == nil
      and Diag.feed_msgs[1].widget_path == nil and not touched,
      "level screens: a new level screen (e.g. a restart) forgets the old screen's status line and feed, untouched")
    check(#delayed == d0 + 1, "level screens: the new screen is taken a second later")
    do -- ...found again by its name; one that is gone by then is not touched
      local o_ready, o_gen, taken = Common.level_screen_ready, Diag.ui_level_gen, {}
      Common.level_screen_ready = function(_, hud) taken[#taken + 1] = hud end
      local hud = widget_of("UI_SP_HUD_Screen_PC_C")
      hud.IsValid = function() return true end
      test_object("/Test/Hud_1", hud)
      watch(hud)
      table.remove(delayed)()
      watch(hud)
      test_objects["/Test/Hud_1"] = nil
      hud.IsValid = function() error("a deleted screen was asked something") end
      table.remove(delayed)()
      Common.level_screen_ready = o_ready
      check(#taken == 1 and taken[1] == hud,
        "level screens: one still there is taken, one deleted within the second is not touched")
      Diag.ui_level_gen = o_gen
    end
    -- a restart: the game makes a new game flow first, the new level screen only later; the old screen must be
    -- forgotten at once
    local function flow(class) return { GetClass = function() return { GetFName = function() return
      { ToString = function() return class end } end } end } end
    local fake_root = { IsValid = function() return true end }
    local o_onmap = Diag.on_map
    Diag.on_map = function() return false end -- in a level
    Diag.ui_in_level = true
    Common.level_screen_ready({ log = function() end }, { WidgetTree = { RootWidget = fake_root } }, Diag.ui_level_gen)
    check(Diag.ui_hud_host ~= nil, "level screens: in a level, the new screen is taken")
    Diag.ui_game_flow_created(flow("LavaSPGameFlow"))
    check(Diag.ui_hud_host == nil and Diag.ui_in_level == true,
      "level screens: a new level game flow (a restart) forgets the old screen at once")
    Diag.ui_game_flow_created(flow("LavaMenuGameFlow"))
    local g = Diag.ui_level_gen
    Common.level_screen_ready({ log = function() end }, { WidgetTree = { RootWidget = fake_root } }, g)
    check(Diag.ui_in_level == false and Diag.ui_hud_host == nil,
      "level screens: on the title screen / menu the level-style screen is not taken")
    Diag.on_map = o_onmap
    Diag.feed_msgs = {}
  end
end
-- starting the client
local now_s = os.time()
check(Diag.client_running({ state = "connected", time = now_s }, now_s) and
  not Diag.client_running({ state = "closed", time = now_s }, now_s) and
  not Diag.client_running({ state = "connected", time = now_s - 60 }, now_s) and not Diag.client_running(nil, now_s),
  "client running = fresh status that is not 'closed'")
check(Status.client_command("C:\\AP\\ArchipelagoLauncher.exe") ==
  'start "" "C:\\AP\\ArchipelagoLauncher.exe" "Crash Bandicoot 4 Client" -- --from-game',
  "the start command: the launcher, our client, --from-game")
local ran = {}
local fake_run = function(cmd) ran[#ran + 1] = cmd; return true end
Diag.client_start_tried, Status.started_at = false, nil
check(Diag.client_autostart_once(sap, { state = "connected", time = now_s }, now_s, fake_run) == "running" and #ran == 0,
  "a running client: nothing started")
check(Diag.client_autostart_once(sap, nil, now_s, fake_run) == nil, "only one try per game session")
local fake_launcher = sdir .. "ArchipelagoLauncher.exe"
local fl = assert(io.open(fake_launcher, "w")); fl:write("x"); fl:close()
Diag.client_start_tried, Status.started_at = false, nil
check(Diag.client_autostart_once(sap, { state = "closed", time = now_s, launcher = fake_launcher }, now_s, fake_run)
  == "started" and #ran == 1 and ran[1]:find(fake_launcher, 1, true), "no client: started with the launcher from status.txt")
local gf = io.open(sdir .. "game.txt", "r")
check(gf and gf:read("*a"):match("^TIME %d+") ~= nil, "the game's heartbeat game.txt is written before starting")
if gf then gf:close() end
Diag.client_start_tried, Status.started_at = false, nil
check(Diag.client_autostart_once(sap, { state = "closed", time = now_s, launcher = sdir .. "gone/ArchipelagoLauncher.exe" },
  now_s, fake_run) == "no_launcher" and #ran == 1, "no launcher there: not started, the player is told")
-- a command that RAN but failed is reported as failed (not "Starting the client...")
local fl2 = assert(io.open(fake_launcher, "w")); fl2:write("x"); fl2:close()
Diag.client_start_tried, Status.started_at = false, nil
check(Diag.client_autostart_once(sap, { state = "closed", time = now_s, launcher = fake_launcher }, now_s,
  function() return nil, "exit", 1 end) == "failed", "the start command ran but failed (exit 1): reported as failed")
Diag.client_start_tried, Status.started_at = false, nil
check(Diag.client_autostart_once(sap, { state = "closed", time = now_s, launcher = fake_launcher }, now_s,
  function() return 0 end) == "started", "an older Lua's 0 means it worked")
Diag.client_start_tried, Status.started_at = false, nil
check(Diag.client_autostart_once(sap, { state = "closed", time = now_s, launcher = fake_launcher }, now_s,
  function() error("no shell") end) == "failed", "a start command that throws: failed")
-- the launcher path from status.txt goes into a Windows command: only a plain ArchipelagoLauncher.exe path is used
check(Status.launcher_ok("C:\\ProgramData\\Archipelago\\ArchipelagoLauncher.exe")
  and Status.launcher_ok("D:\\Games\\AP\\archipelagolauncher.EXE"), "launcher path: Archipelago's launcher is accepted")
check(not Status.launcher_ok('C:\\AP\\ArchipelagoLauncher.exe" & calc & "')
  and not Status.launcher_ok("C:\\AP\\evil.exe") and not Status.launcher_ok("C:\\%TEMP%\\ArchipelagoLauncher.exe")
  and not Status.launcher_ok("") and not Status.launcher_ok(nil), "launcher path: quotes, &, %, other programs are refused")
Diag.client_start_tried, Status.started_at = false, nil
local before_ran = #ran
check(Diag.client_autostart_once(sap, { state = "closed", time = now_s, launcher = 'x" & calc & "ArchipelagoLauncher.exe' },
  now_s, fake_run) == "no_launcher" and #ran == before_ran, "a strange launcher path: the default is used instead (missing here)")
os.remove(fake_launcher); os.remove(sdir .. "game.txt")
Diag.client_start_tried, Status.started_at = false, nil
Diag.feed_local = old_local

-- a client the game has just started: "Starting...", and no second one until it reports (or 45 s are over)
do
  local o = { Diag.status, Diag.feed_local, Diag.ap_say, Diag.chat_write, Status.key, Diag.client_start_tried }
  local started, says, logs = {}, {}, {}
  local a = { root = sdir, log = function(m) logs[#logs + 1] = m end }
  Diag.feed_local = function() end
  Diag.ap_say = function(t) says[#says + 1] = t end
  Diag.chat_write = function() return true end
  local launcher = sdir .. "ArchipelagoLauncher.exe"
  local f = assert(io.open(launcher, "w")); f:write("x"); f:close()
  local function run(cmd) started[#started + 1] = cmd; return true end
  local now, old = os.time(), { state = "closed", time = os.time(), launcher = launcher }
  Diag.client_start_tried, Status.started_at = false, nil
  Diag.client_autostart_once(a, old, now, run)
  check(Status.starting(old, now + 12) and #started == 1, "client started: on its way (the old one's 'closed' does not count)")
  local key, map = Status.view(old, now + 12, true)
  check(key == "starting" and map[2][2] == "Starting...", "...shown as Starting..., not Offline")
  Diag.client_start_tried = false
  check(Diag.client_autostart_once(a, old, now + 12, run) == "starting" and #started == 1, "...no second one (connect box)")
  Diag.status, says = old, {}
  Diag.client_restart(a)
  check(#started == 1 and says[1]:find("still starting", 1, true), "...nor with /restart")
  check(not Status.starting({ state = "connecting", time = now + 13 }, now + 13), "...it reports: not starting any more")
  check(not Status.starting({ state = "closed", time = now + 13 }, now + 14), "...it closed again: not starting any more")
  check(not Status.starting(old, now + Status.START_S + 1), "...not heard of for 45 s: given up, /restart works again")
  local sf = assert(io.open(sdir .. "status.txt", "w")); sf:write("STATE connected\nTIME " .. now .. "\n"); sf:close()
  Diag.status_tick(a)
  check(Status.started_at == nil and Diag.status_row[2][2] == "Connected", "...the status line follows it")
  os.remove(sdir .. "status.txt"); os.remove(launcher); os.remove(sdir .. "game.txt")
  Diag.status, Diag.feed_local, Diag.ap_say, Diag.chat_write, Status.key, Diag.client_start_tried = o[1], o[2], o[3],
    o[4], o[5], o[6]
end

-- the mod and the client from two different releases: said once
do
  local o_ap, o_read, o_status, o_auto = Diag.ap_say, Status.read, Diag.status, Diag.client_autostart_once
  local D, said, client = require("generated_data"), {}, nil
  check(D.version:match("^%d+%.%d+%.%d+$") ~= nil, "the mod knows its version (" .. tostring(D.version) .. ")")
  Diag.ap_say = function(t) said[#said + 1] = t end
  Diag.client_autostart_once = function() end
  Status.read = function() return Status.parse({ "STATE connected", "TIME " .. os.time(), client }) end
  local ap = { root = sdir, log = function() end }
  local function look(line) client, Status.version_said, said = line, nil, {}; Diag.status_tick(ap); Diag.status_tick(ap) end
  look("VERSION " .. D.version)
  check(#said == 0, "versions: the same one: nothing said")
  look("VERSION 0.9.0")
  check(#said == 1 and said[1]:find("client is 0.9.0", 1, true), "...another one: said once (" .. tostring(said[1]) .. ")")
  look(nil)
  check(#said == 1 and said[1]:find("older than 1.0.4", 1, true), "...a client that does not tell: an older one")
  Status.read = function() return Status.parse({ "STATE closed", "TIME " .. os.time() }) end
  look(nil)
  check(#said == 0, "...no client running: nothing to compare yet")
  Diag.ap_say, Status.read, Diag.status, Diag.client_autostart_once = o_ap, o_read, o_status, o_auto
end

finish()
