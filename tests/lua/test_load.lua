-- Run by tools/lua_check.py with texlua: loads the whole mod (main.lua -> hooks.lua -> core.lua and the rest)
-- with stand-ins for the UE4SS API, then runs its set-up, the 2 s loops, the "game flow created" events of a level and
-- of the map, and the delayed callbacks they start. The game objects do not exist here (every search finds nothing),
-- so this cannot test what the mod does in game; it catches errors in the code paths themselves: a call to a missing
-- function, arithmetic on nil, a module that does not load. arg[1] = the scripts folder.
local scripts = arg[1]
package.path = scripts .. "/?.lua;" .. package.path

-- make a folder (never with "2>nul": on Linux that writes a real file named nul, which Windows cannot check out)
local function make_dir(path)
  if package.config:sub(1, 1) == "\\" then os.execute('mkdir "' .. path .. '"') else os.execute('mkdir -p "' .. path .. '"') end
end
local fails = 0
local function check(cond, msg) print((cond and "ok  : " or "FAIL: ") .. msg); if not cond then fails = fails + 1 end end

-- ---------------------------------------------------------------- UE4SS stand-ins
local loops, delayed, notify, hooks, keys = {}, {}, {}, {}, {}
local errors = {}
local function guard(where, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then errors[#errors + 1] = where .. ": " .. tostring(err) end
end
LoopAsync = function(ms, fn) loops[#loops + 1] = fn end
ExecuteInGameThread = function(fn) guard("game thread", fn) end
ExecuteWithDelay = function(ms, fn) delayed[#delayed + 1] = fn end
ExecuteAsync = function(fn) delayed[#delayed + 1] = fn end
NotifyOnNewObject = function(cls, fn) notify[cls] = fn end
RegisterHook = function(path, fn) hooks[path] = fn; return 1, 2 end
RegisterKeyBind = function(...) keys[#keys + 1] = { ... } end
FindFirstOf = function() return nil end
FindAllOf = function() return nil end
FindObject = function() return nil end
-- objects found by name (StaticFindObject): stand-ins put themselves here with test_object(path, obj)
test_objects = {}
StaticFindObject = function(path) return test_objects[path] end
function test_object(path, o)
  o.GetFullName = function() return "TestClass " .. path end
  test_objects[path] = o
  return o
end
StaticConstructObject = function() return nil end
ForEachUObject = function() end
FName = function(s) return s end
FText = function(s) return s end
local enum = { __index = function(_, k) return k end }
Key = setmetatable({}, enum)
ModifierKey = setmetatable({}, enum)

-- a game object stand-in: any field is another stand-in, any method call returns nil
local function fake(name)
  local o = {}
  return setmetatable(o, { __index = function(_, k)
    if k == "GetFullName" then return function() return name end end
    if k == "IsValid" then return function() return true end end
    return function() return nil end
  end })
end

local function run_delayed(rounds)
  for _ = 1, rounds do
    local now = delayed
    delayed = {}
    for _, fn in ipairs(now) do guard("delayed callback", fn) end
    if #delayed == 0 then return end
  end
end

-- ---------------------------------------------------------------- load
local ok, err = pcall(require, "main")
check(ok, "main.lua loads (and with it hooks.lua, core.lua, sync.lua, generated_data.lua)" ..
  (ok and "" or (": " .. tostring(err))))
check(#loops >= 2, "the 2 s loops are started (bridge poll and the game-side watcher): " .. #loops)
check(next(hooks) ~= nil, "hooks are registered")
-- developer mode is off by default (no dev_mode.txt): only F1 (connect) and F2 (chat) are bound, no test keys
do
  local bound_keys = {}
  for _, k in ipairs(keys) do bound_keys[#bound_keys + 1] = tostring(k[1]) end
  local list = " " .. table.concat(bound_keys, " ") .. " "
  local test_keys = false
  for _, k in ipairs({ "F4", "F5", "F6", "F7", "F8", "F9", "F11", "O" }) do
    if list:find(" " .. k .. " ", 1, true) then test_keys = true end
  end
  check(not test_keys, "player mode: no test keys bound (bound:" .. list .. ")")
  check(list:find(" F1 ", 1, true) and list:find(" F2 ", 1, true) and list:find(" F3 ", 1, true),
    "player mode: F1, F2 and F3 (bug report) are bound")
end
local D = require("generated_data")
check(type(D.items) == "table" and type(D.levels) == "table", "generated_data.lua loads")

-- ---------------------------------------------------------------- run the moving parts once
-- the mod's bridge folder: a temporary one (on Linux there is no LOCALAPPDATA, and the loops write files such as the
-- game's heartbeat game.txt; it must never land in the repository)
do
  local Dg = require("diag")
  local root = os.tmpname()
  os.remove(root)
  root = root .. "_root/"
  -- (never "2>nul" here: on Linux that makes a real file named nul, which is how one ended up in the repo)
  if package.config:sub(1, 1) == "\\" then os.execute('mkdir "' .. root .. '"') else os.execute('mkdir -p "' .. root .. '"') end
  if Dg.AP then Dg.AP.root = root end
end
for i = 1, 3 do for _, fn in ipairs(loops) do guard("loop", fn) end end
for cls, fn in pairs(notify) do
  guard("notify " .. cls, fn, fake("LavaSPGameFlow /L057/Maps/L057_MASTER.L057_MASTER:PersistentLevel.LavaSPGameFlow_1"))
end
run_delayed(6)
for _, fn in ipairs(loops) do guard("loop", fn) end
for cls, fn in pairs(notify) do
  guard("notify " .. cls, fn, fake("BP_GameFlow_MapCrash_C /L111/Maps/L111_MASTER.L111_MASTER:PersistentLevel.Map_1"))
end
run_delayed(6)
for _, fn in ipairs(loops) do guard("loop", fn) end
for path, fn in pairs(hooks) do guard("hook " .. path, fn, fake("self")) end
run_delayed(6)

-- ---------------------------------------------------------------- level generation
local Diag = require("diag")
local Chat = require("ui_chat") -- (the chat box's own names, ui_chat.lua)
local Box = require("ui_connectbox") -- (the connect box's own names, ui_connectbox.lua)
local Core = require("core").core -- (core.lua's own names)
-- the core file is core.lua (it was diagnostics.lua; hooks.lua must load it by its new name)
check(type(Core) == "table" and package.loaded["diagnostics"] == nil and
  not io.open(arg and arg[1] and (arg[1] .. "/diagnostics.lua") or "diagnostics.lua", "r"),
  "the core file is core.lua: loaded under that name, and no diagnostics.lua left beside it")
local Map = require("map_shuffle") -- (map_shuffle.lua's own names)
local Panel = require("level_panel") -- (level_panel.lua's own names)
local Locks = require("locks") -- (locks.lua's own names)
local Common = require("ui_common") -- (ui_common.lua's own names)
local Results = require("level_results") -- (level_results.lua's own names)
local Effects = require("effects") -- (effects.lua's own names)
local Probes = require("debug_probes") -- (debug_probes.lua's own names)
local Feed = require("ui_feed") -- (ui_feed.lua's own names)
local Status = require("ui_status") -- (ui_status.lua's own names)
local Items = require("ui_items") -- (ui_items.lua's own names)
-- the chat box's own names moved off the shared Diag table into ui_chat.lua's own table
do
  local left = {}
  for _, name in ipairs({ "chat_close", "chat_open", "chat_send", "chat_line", "chat_route", "chat_history",
      "chat_hist_step", "chat_remember", "chat_hint", "chat_help", "report_key" }) do
    if Diag[name] ~= nil then left[#left + 1] = name end
  end
  check(#left == 0 and Chat.close and Chat.route and Diag.chat_key and Diag.chat_write and Diag.chat_install,
    "item 12: the chat's own names are in its file (" .. table.concat(left, " ") .. "), the shared ones on Diag")
end
do
  local left = {}
  for _, name in ipairs({ "cbox_open", "cbox_close", "cbox_key", "cbox_submit", "cbox_tick", "cbox_parse",
      "cbox_request", "cbox_is_click", "cbox_should_auto_open", "cbox_write_request", "cbox_saved" }) do
    if Diag[name] ~= nil then left[#left + 1] = name end
  end
  check(#left == 0 and Box.open and Box.key and Diag.cbox_install and Diag.cbox_auto_open,
    "item 12: the connect box's own names are in its file (" .. table.concat(left, " ") .. "), the shared on Diag")
end
-- the tracker panel, the status line, the feed and the developer probes keep their own names
do
  local left = {}
  for _, name in ipairs({ "items_draw", "items_current_rows", "client_autostart", "client_command", "feed_add",
      "feed_expire", "sync_gems" }) do
    if Diag[name] ~= nil then left[#left + 1] = name end
  end
  check(#left == 0 and Items.current_rows and Status.client_command and Feed.add and Probes.sync_gems
    and Diag.items_tick and Diag.status_tick and Diag.feed_install and Diag.load_debug_state,
    "item 12 round 3: own names in their files (" .. table.concat(left, " ") .. "), the shared ones on Diag")
end
-- the effects, the level results and the shared UI helpers keep their own names
do
  local left = {}
  for _, name in ipairs({ "lives_rules", "level_rules", "level_nsane", "time_trial_result", "ui_level_screen_ready" }) do
    if Diag[name] ~= nil then left[#left + 1] = name end
  end
  check(#left == 0 and Effects.lives_rules and Results.level_nsane and Common.level_screen_ready
    and Diag.apply_effect and Diag.level_results and Diag.ui_boxes_forget,
    "item 12 round 4: own names in their files (" .. table.concat(left, " ") .. "), the shared ones on Diag")
end
-- the locks and the level panel keep their own names
do
  local left = {}
  for _, name in ipairs({ "final_boss_missing", "dim_rank", "items_summary", "level_has_nverted_todo" }) do
    if Diag[name] ~= nil then left[#left + 1] = name end
  end
  check(#left == 0 and Locks.final_boss_missing and Locks.dim_rank and Panel.items_summary
    and Panel.level_has_nverted_todo and Diag.is_node_locked and Diag.lock_message and Diag.apply_level_overlay,
    "item 12 round 5: own names in their files (" .. table.concat(left, " ") .. "), the shared ones on Diag")
end
-- the map shuffle and the core file keep their own names; hooks.lua's shared ones stay on Diag
do
  local left = {}
  for _, name in ipairs({ "load_all_islands", "check_return", "count_closed_nodes", "cinematic_ended",
      "newsave_to_map" }) do
    if Diag[name] ~= nil then left[#left + 1] = name end
  end
  check(#left == 0 and Map.load_all_islands and Map.check_return and Core.cinematic_ended and Core.newsave_to_map
    and Diag.install and Diag.level_gen and Diag.on_map and Diag.map_ready and Diag.apply_effect,
    "item 12 round 6: own names in their files (" .. table.concat(left, " ") .. "), the shared ones on Diag")
end
-- the finished research code is gone and stays gone
do
  local gone = {}
  for _, name in ipairs({ "skip_at_start", "log_map_location", "hook_level_end", "map_load", "disable_culling",
      "reload_islands_spread", "island_probe", "outline_probe", "panel_probe", "icon_probe", "tt_probe",
      "results_probe", "death_setup", "try_kill", "try_load_map", "check_deaths" }) do
    if Diag[name] ~= nil then gone[#gone + 1] = name end
  end
  for _, name in ipairs({ "probe_results", "probe_timetrial", "death_probe", "no_culling", "lazy", "strategy",
      "level_end_hooks", "log_signal_hook", "unlock_node", "arrive_node", "items_centre_labels" }) do
    if Diag[name] ~= nil then gone[#gone + 1] = name end
  end
  check(#gone == 0, "clean-up: no research probe or experiment switch is left (" .. table.concat(gone, ", ") .. ")")
  check(type(Diag.dump) == "function" and type(Diag.obj_scan) == "function"
    and type(Diag.reset_arrival_cutscenes) == "function" and type(Diag.load_debug_state) == "function",
    "...the developer tools that help find problems are kept (F9 snapshot, Ctrl+O scan, F5, debug panel)")
end
-- the 8 s pass makes no path Unlock() call (the game draws the routes itself)
check(Core.unlock_paths == nil and Core.paths_unlock_call == nil, "routes: no path Unlock() call of the mod's own")
do
  local o_all = FindAllOf
  Diag.map_gen = 7
  -- slow starts: the mod waits until the game has opened the map itself before it opens the rest
  local o_delay, o_on = ExecuteWithDelay, Diag.on_map
  local queued = {}
  ExecuteWithDelay = function(_, fn) queued[#queued + 1] = fn end
  Diag.on_map, Diag.leaving_map = function() return true end, nil
  local nodes = {}
  for i = 1, 20 do nodes[i] = { IsValid = function() return true end, bUnlocked = false,
    GetFullName = function() return "n" .. i end } end
  FindAllOf = function(cls) if cls == "LavaOverlandMapLocation" then return nodes end return {} end
  lines = {}
  Diag.map_gen, Diag.map_game_ready_gen, Diag.slow_start_gen = 30, nil, nil
  Diag.open_when_game_ready({ log = function(m) lines[#lines + 1] = m end })
  check(Diag.map_game_ready_gen == nil and Diag.slow_start_gen == 30 and #queued == 1 and nodes[1].bUnlocked == false
    and lines[1]:find("waiting for the game to open the map itself (20 nodes closed)", 1, true),
    "slow start: the mod does not open the map before the game has (it waits, and says so)")
  for i = 1, 15 do nodes[i].bUnlocked = true end -- the game opens the map
  local fn = table.remove(queued, 1)
  fn()
  check(Diag.map_game_ready_gen == 30 and nodes[20].bUnlocked == true
    and lines[2]:find("the game opened the map after 250 more ms (5 nodes still closed)", 1, true),
    "...once the game has opened it, the mod opens what is left")
  ExecuteWithDelay, Diag.on_map = o_delay, o_on
  -- a slow map start (every node closed when the map is ready) is remembered, so the 4 s pass draws the routes again
  local function closed() return { IsValid = function() return true end, bUnlocked = false,
    GetFullName = function() return tostring(math.random()) end } end
  FindAllOf = function(cls)
    if cls == "LavaOverlandMapLocation" then local t = {} for i = 1, 12 do t[i] = closed() end return t end
    return {}
  end
  Diag.map_gen, Diag.slow_start_gen = 7, nil
  Diag.open_everything({ log = function() end })
  check(Diag.slow_start_gen == 7, "routes: a map that starts with every node closed is noted as a slow start")
  FindAllOf = function() return { { IsValid = function() return true end, bUnlocked = true } } end
  Diag.map_gen, Diag.slow_start_gen = 8, nil
  Diag.open_everything({ log = function() end })
  check(Diag.slow_start_gen == nil, "...a normal return (nodes already open) is not")
  FindAllOf = o_all
end
-- slow starts, test 1: the unlock cinematics not seen yet are logged with the kind of map start, then marked seen
do
  local o_sm, o_seed, o_fname = Diag.save_manager, Diag.seed_mode, FName
  local marked = {}
  local sm = { GetHasSeenUnlockCinematic = function(_, n) return n.k ~= "2-1" and n.k ~= "5-3B" end,
    SetHasSeenUnlockCinematic = function(_, n, v) marked[#marked + 1] = n.k .. "=" .. tostring(v) end }
  Diag.save_manager, Diag.seed_mode = function() return sm end, function() return true end
  FName = function(k) return { k = k } end
  local lines = {}
  Diag.map_gen, Diag.slow_start_gen, Map.visit = 11, 11, nil
  local slow, unseen = Map.unlock_cinematics_check({ log = function(m) lines[#lines + 1] = m end })
  check(slow == true and #unseen == 2
    and lines[1]:find("SLOW start", 1, true) and not lines[1]:find("save writes", 1, true)
    and lines[1]:find("levels whose unlock cinematic is not seen: 2", 1, true)
    and #marked == 2 and lines[2]:find("marked 2 unlock cinematics as seen", 1, true),
    "slow starts: the unseen unlock cinematics are logged with the kind of start, then marked seen")
  Diag.save_manager, Diag.seed_mode, FName = o_sm, o_seed, o_fname
end
-- the return spot: one line says where the player came back after a level, and whether it is the node entered from
do
  local o_cur, o_keys, o_on = Diag.current_node, Diag.node_keys, Diag.on_map
  local lines = {}
  local ap = { log = function(m) lines[#lines + 1] = m end }
  local stood = "1-2"
  Diag.on_map = function() return true end
  Diag.current_node = function() return { TargetLevel = { RowName = { ToString = function() return "2-3B" end } } } end
  Diag.node_keys = function() return stood end
  Map.return_expected = { node = "1-2", level = "2-3B" }
  check(Map.check_return(ap) == true and lines[1]:find("back on node 1-2 (it holds 2-3B) after 2-3B (entered from "
    .. "node 1-2): OK", 1, true) and Map.return_expected == nil,
    "return spot: back on the node entered from: OK, once")
  stood = "2-3"
  Map.return_expected = { node = "1-2", level = "2-3B" }
  check(Map.check_return(ap) == false and lines[2]:find("back on node 2-3", 1, true)
    and lines[2]:find("WRONG NODE", 1, true), "...another node: WRONG NODE in the log")
  check(Map.check_return(ap) == nil and #lines == 2, "...nothing more until the next level")
  Diag.current_node, Diag.node_keys, Diag.on_map = o_cur, o_keys, o_on
end
local ran = 0
delayed = {}
Diag.level_later({ log = function() end }, 1000, "test", function() ran = ran + 1 end)
run_delayed(1)
check(ran == 1, "delayed level work runs when no new level started")
Diag.level_later({ log = function() end }, 1000, "test", function() ran = ran + 1 end)
local stale = delayed -- hold the old level's delayed work back until the next level has started
delayed = {}
local gen = Diag.level_gen
for cls, fn in pairs(notify) do
  if cls:find("GameFlow", 1, true) then
    guard("notify " .. cls, fn, fake("LavaSPGameFlow /L058/Maps/L058_MASTER.L058_MASTER:PersistentLevel.LavaSPGameFlow_1"))
  end
end
run_delayed(1) -- the game flow's 300 ms step: a level started
check(Diag.level_gen == gen + 1, "entering a level counts up the level number")
for _, fn in ipairs(stale) do guard("delayed callback", fn) end
check(ran == 1, "delayed work from the level before is skipped once a new level started")
delayed = {}
local AP_main = Diag.AP -- main.lua's AP table (core.lua keeps it)
check(AP_main ~= nil, "AP.on_level_end exists")
if AP_main then
  AP_main.on_level_end(); AP_main.on_level_end(); AP_main.on_level_end()
  check(#delayed == 3, "a level end starts ONE batch of 3 save scans, however often the game calls it (" .. #delayed .. ")")
end
run_delayed(2)

-- the save is looked at every 10 s (every fifth 2 s step), and at once when a new clear or item arrives
do
  local o_sig, o_enforce, o_hidden = Diag.sync.state_sig, Diag.sync.enforce, Diag.tape_hidden_for
  local sig, did = "0/0", {}
  Diag.sync.state_sig = function() return sig end
  local failing
  Diag.sync.enforce = function() did[#did + 1] = "save"; return failing or {} end
  local ap = { log = function() end, scan = function() did[#did + 1] = "scan" end }
  local function step(tick) did = {}; Diag.save_check(ap, tick, function() end); return table.concat(did, " ") end
  step(1)
  check(step(2) == "" and step(5) == "scan", "nothing new: the save is scanned every fifth step only")
  sig = "0/1"
  check(step(6) == "scan save", "a clear arrives: scanned and put into the save in the next step, not up to 10 s later")
  check(step(7) == "", "...once")
  sig, Diag.tape_hidden_for = "1/1", "3-2"
  step(8)
  check(Diag.tape_hidden_for == "3-2", "...an item arrives on the level preview: the tape hidden for the run stays hidden")
  Diag.tape_hidden_for = o_hidden
  -- a save write that fails is tried again in the next steps, but not for ever
  sig, failing = "2/1", { "Booty Calls (gem bHasCratesGem: no)" }
  check(step(11) == "scan save" and step(12) == "scan save", "a received item that could not be written is tried again")
  failing = nil
  check(step(13) == "scan save" and step(14) == "", "...until it works")
  sig, failing = "3/1", { "Booty Calls (not read)" }
  local tries = 0
  for i = 1, 12 do if step(i * 5 + 1) ~= "" then tries = tries + 1 end end
  check(tries == Diag.core.ENFORCE_TRIES + 1, "...one that never works is given up after a few tries (" .. tries .. ")")
  sig, failing = "4/1", nil
  Diag.sync.enforce = function() did[#did + 1] = "save"; return nil end
  check(step(21) == "scan save" and step(22) == "scan save", "...not possible yet (the re-sync comes first): looked at again")
  Diag.sync.state_sig, Diag.sync.enforce = o_sig, o_enforce
end

-- the line of a level: "All checks done" only when every check of the seed there is done, gems included
do
  local Panel = require("level_panel")
  local o_state, o_req, o_items = Diag.check_state, Panel.level_requires, Panel.items_summary
  local state = {}
  Diag.check_state = function(_, ck) return state[ck[1]] or "off" end
  Panel.level_requires, Panel.items_summary = function() end, function() end
  state = { clear = "done", g1 = "done", g2 = "done" }
  check(Panel.level_line("3-2") == "All checks done", "a level with every check done says so")
  state.g2 = "todo"
  check(Panel.level_line("3-2") == nil, "...not while a gem is left (the line does not name gems, the outlines show them)")
  state = {}
  check(Panel.level_line("3-2") == nil, "...nor for a level without any check")
  Panel.level_requires = function() return "N. Brio's Potion" end
  state = { clear = "done" }
  check(Panel.level_line("3-2") == "Requires: N. Brio's Potion", "...nor while something is still needed there")
  -- the screens with a picture of the tape and the N. Sane Relic do not name them in the line; the map does
  Panel.level_requires = function() end
  local o_icons = Diag.use_text_icons
  Diag.use_text_icons = false
  state = { clear = "todo", nsane = "todo", r1 = "todo", tape = "todo" }
  local map, screen = Panel.level_line("1-2"), Panel.level_line("1-2", true)
  check(map:find("N. Sane Relic", 1, true) and not screen:find("N. Sane", 1, true) and not screen:find("Tape", 1, true)
    and screen == "Checks: Level Clear, Sapphire Relic", "...Tracker and preview: no tape and N. Sane Relic (" .. screen .. ")")
  state = { nsane = "todo" }
  check(Panel.level_line("1-2", true) == nil, "...only the N. Sane Relic left: nothing to say there, and not \"all done\"")
  Diag.use_text_icons = o_icons
  Panel.level_requires = function() return "N. Brio's Potion" end
  local o_ap = Diag.AP
  state = { clear = "done", g1 = "todo", r1 = "todo", n1 = "off" }
  Diag.AP = { server = { missing = {}, checked = {} } }
  check(Panel.checks_left("3-2") == nil, "checks left in a level: not known before the server's lists are here")
  Diag.AP = { server = { missing = { [1] = true }, checked = {} } }
  check(Panel.checks_left("3-2") == 2, "...then the ones that can be done now")
  Diag.AP = o_ap
  Diag.check_state, Panel.level_requires, Panel.items_summary = o_state, o_req, o_items
end

-- ---------------------------------------------------------------- shared UI helpers (ui_common.lua)
local w, k = Diag.ui_linear("FFFFFF"), Diag.ui_linear("000000")
local m = Diag.ui_linear("EE00EE")
check(w.R == 1 and k.G == 0 and m.R > 0.8 and m.G == 0 and m.R < 0.94,
  "hex colours become Unreal's linear colours (white 1, black 0, magenta EE ~0.85)")

-- ---------------------------------------------------------------- message feed (ui_feed.lua)
local num, segs = Feed.parse("17\tmagenta\tChaki\t\t sent \tplum\tGem")
check(num == 17 and #segs == 3 and segs[1][1] == "magenta" and segs[2][1] == "" and segs[3][2] == "Gem",
  "a feed.txt line reads as number + coloured pieces (empty colour = plain)")
check(Feed.parse("x\ty\tz") == nil and Feed.parse("5\tonly") == nil, "broken feed lines are skipped")
local tmp = os.tmpname()
os.remove(tmp)
local dir = tmp .. "_feed/"
make_dir(dir)
local function write_feed(text) local f = assert(io.open(dir .. "feed.txt", "w")); f:write(text); f:close() end
write_feed("5\t\told message\n")
local fake_ap = { dir = dir }
Feed.last, Diag.feed_msgs = nil, {}
Feed.read(fake_ap, 0)
check(#Diag.feed_msgs == 0 and Feed.last == 5, "at start-up the feed skips the messages already in the file")
write_feed("5\t\told message\n6\tyellow\tChaki2\t\t sent you\n7\t\tsecond\n")
check(Feed.read(fake_ap, 0) and #Diag.feed_msgs == 2 and Feed.last == 7, "new lines are added once")
check(not Feed.read(fake_ap, 0) and #Diag.feed_msgs == 2, "...and not again")
write_feed("8\t\tafter the client cut the file\n")
Feed.read(fake_ap, 0)
check(#Diag.feed_msgs == 3, "after the file was cut back, a newer number is still shown")
for i = 1, 10 do Feed.add({ { "", "m" .. i } }, 0) end
check(#Diag.feed_msgs == Feed.max, "at most " .. Feed.max .. " lines are kept")
os.remove(dir .. "feed.txt")

local kept_host = { overlay = {}, kind = "map" }
Diag.feed_host, Diag.feed_dirty = kept_host, false
Diag.feed_local({ { "white", "hello" } })
check(Diag.feed_host == kept_host and Diag.feed_dirty == true,
  "a line from the mod keeps the feed's place and only asks for a redraw (no slow search: the click hitch)")
Diag.feed_host, Diag.feed_dirty, Diag.feed_msgs = nil, false, {}
-- back at the main menu another save can be loaded: the re-sync is due again
do
  local ap = { synced_session = "123", log = function() end }
  Diag.sync = Diag.sync or {}
  Diag.sync.dry_done = "123"
  Diag.save_may_change(ap)
  check(ap.synced_session == nil and Diag.sync.dry_done == nil,
    "back at the main menu: the save re-sync runs again for the next save loaded")
end
-- (crashes quitting a level, UE4SS+87a0d4): a drawing place keeps only NAMES; its overlay is looked up on
-- every read and is nil once the game deleted the screen, so a deleted widget is never read
do
  local U = require("util")
  local read_dead = false
  local ov = test_object("/Test/HUD.WidgetTree.Overlay_1", { IsValid = function() return true end })
  local tr = test_object("/Test/HUD.WidgetTree", { IsValid = function() return true end })
  local h = U.host(ov, tr, "level", 7)
  check(rawget(h, "overlay") == nil and h.overlay_path == "/Test/HUD.WidgetTree.Overlay_1" and h.overlay == ov
    and h.tree == tr and h.kind == "level" and h.gen == 7, "drawing place: only names kept, widgets looked up")
  test_objects["/Test/HUD.WidgetTree.Overlay_1"] = nil -- the game deleted the level screen
  ov.IsValid = function() read_dead = true; return false end
  check(h.overlay == nil and not read_dead, "...screen deleted: the overlay is nil and the old widget is never read")
  -- the tree comes from the overlay itself: no lookup of its name (each first one costs ~0.1 s)
  local o_find, asked = StaticFindObject, {}
  StaticFindObject = function(p) asked[#asked + 1] = p; return test_objects[p] end
  ov = test_object("/Test/HUD.WidgetTree.Overlay_1", { IsValid = function() return true end, GetOuter = function() return tr end })
  h = U.host(ov, tr, "map")
  check(h.tree == tr and table.concat(asked, " ") == "/Test/HUD.WidgetTree.Overlay_1",
    "...the widget tree: from the overlay, not by its own name")
  ov.GetOuter = function() return ov end
  check(h.tree == tr, "...an answer that is not the tree: by its name after all")
  test_objects["/Test/HUD.WidgetTree"], test_objects["/Test/HUD.WidgetTree.Overlay_1"] = nil, nil
  -- the level screen: one name for all
  tr.RootWidget, ov.IsValid = ov, function() return true end
  test_object("/Test/HUD", { IsValid = function() return true end, WidgetTree = tr })
  h, asked = U.host_of_screen(test_objects["/Test/HUD"], "level", 8), {}
  check(h.overlay == ov and h.tree == tr and h.overlay_path == "/Test/HUD" and h.gen == 8
    and table.concat(asked, " ") == "/Test/HUD /Test/HUD", "level screen: its overlay and tree with the screen's name only")
  test_objects["/Test/HUD"] = nil
  check(h.overlay == nil and h.tree == nil, "...deleted: nil")
  -- a slow miss is not asked for again at once
  local o_clock, now = os.clock, 100
  os.clock = function() return now end
  StaticFindObject = function(p) asked[#asked + 1] = p; now = now + 0.04; return test_objects[p] end
  asked = {}
  check(U.find("/Test/Gone") == nil and U.find("/Test/Gone") == nil and #asked == 1, "a name not found: a slow miss is asked for once")
  local back = test_object("/Test/Gone", { IsValid = function() return true end })
  U.path_of(back)
  check(U.find("/Test/Gone") == back, "...an object of that name was handed to the mod: found at once")
  test_objects["/Test/Gone"] = nil
  check(U.find("/Test/Gone") == nil, "...gone again")
  test_objects["/Test/Gone"] = back
  U.forget_gone()
  check(U.find("/Test/Gone") == back, "...a new game flow: asked for again")
  test_objects["/Test/Gone"] = nil
  check(U.find("/Test/Gone") == nil, "...gone once more")
  test_objects["/Test/Gone"], now = back, now + 6
  check(U.find("/Test/Gone") == back, "...5 s later: asked for again")
  test_objects["/Test/Gone"], os.clock, StaticFindObject = nil, o_clock, o_find
end
-- new save: every level unlocked in the save first, then the map asked for at once, not again while it loads
do
  local unlocked, loads = {}, 0
  local sm = { SetLevelUnocked = function(_, k, v) unlocked[#unlocked + 1] = k end }
  test_object("/Game/L134.Flow", { IsValid = function() return true end, LoadLevel = function() loads = loads + 1 end })
  local o_delay, o_on = ExecuteWithDelay, Diag.on_map
  local queued = {}
  ExecuteWithDelay = function(_, fn) queued[#queued + 1] = fn end
  Diag.on_map = function() return false end
  local lines = {}
  Core.newsave_to_map({ log = function(m) lines[#lines + 1] = m end }, "/Game/L134.Flow", sm)
  check(#unlocked >= 40 and lines[1]:find("unlocked " .. #unlocked .. " levels in the save before the first map", 1,
    true) and loads == 0 and #queued == 2,
    "new save: every level unlocked in the save before the map; the movie watch and the tries are set up")
  -- the intro movie: found, playing, skipped
  local skips, playing = 0, true
  test_object("/Game/L134.Movie", { IsValid = function() return true end,
    IsInCinematic = function() return playing end, BP_SkipCinematic = function() skips = skips + 1 end })
  local o_all = FindAllOf
  FindAllOf = function(cls)
    if cls == "LevelIntroCinematicMovieController_C" then return { test_objects["/Game/L134.Movie"] } end
    return {}
  end
  local watch, tries = queued[1], queued[2]
  queued = {}
  watch()
  check(skips == 1 and loads == 0 and lines[2]:find("intro movie playing", 1, true),
    "...the intro movie is skipped as soon as it plays (no map request while it plays)")
  tries()
  check(loads == 1, "...a fallback try while it plays")
  playing = false
  queued = {}
  Core.cinematic_ended({ log = function() end }, "LevelIntroCinematicMovieController_C_0")
  check(loads == 1 and #queued == 1, "...the movie has ended: a request 1.5 s later is set up")
  table.remove(queued, 1)()
  check(loads == 2, "...then the map is asked for (the try during the movie does not count)")
  table.remove(queued, 1)()
  check(loads == 3, "...and again 2.5 s later while the level is still there (the game ignored early requests)")
  queued = {}
  tries() -- (the next fallback try: inside the 6 s of the last request)
  check(loads == 3, "...the 5 s fallback tries never add a request inside 6 s")
  test_objects["/Game/L134.Flow"] = nil -- the level is gone: the map is loading
  for _, fn in ipairs(queued) do fn() end
  check(loads == 3, "...once the level is gone, no more requests")
  FindAllOf = o_all
  ExecuteWithDelay, Diag.on_map = o_delay, o_on
end
-- the level panel: kept by name; no widget search unless asked; the gem outlines drawn through names
do
  local o_all, searches = FindAllOf, 0
  FindAllOf = function() searches = searches + 1; return {} end
  local drawn, fills, backs, seen = 0, {}, 0, {}
  local function gem(path)
    local mid = { SetScalarParameterValue = function() end, SetVectorParameterValue = function() drawn = drawn + 1 end }
    return test_object(path, { IsValid = function() return true end,
      SetVisibility = function(_, v) seen[path] = v end,
      SetValue = function() error("an animation was started") end,
      Overlay_Icon = { SetVisibility = function(_, v) fills["normal"] = v end },
      Base = { SetRenderScale = function(_, v) backs = backs + (v.X > Panel.outline_scale and 1 or 0) end,
        SetOpacity = function(_, v) backs = backs + (v > 0.5 and 1 or 0) end },
      Icon = { SetVisibility = function(_, v) fills["nverted"] = v end }, OutlineColor = { SetRenderScale = function() end, SetVisibility = function() end,
      GetDynamicMaterial = function() return mid end } })
  end
  local panel = { IsValid = function() return true end }
  for n = 1, 6 do
    panel["Normal_Gem_00" .. n] = gem("/Map/Panel.Normal_Gem_00" .. n)
    panel["Nverted_Gem_00" .. n] = gem("/Map/Panel.Nverted_Gem_00" .. n)
  end
  test_object("/Map/Panel", panel)
  Diag.panel_path, Diag.ov_cache, Diag.map_gen = nil, nil, 50
  check(Diag.live_panel() == nil and searches == 0, "level panel: none handed over yet: no widget search")
  Diag.panel_path = "/Map/Panel"
  check(Diag.live_panel() == panel and searches == 0, "...handed over (DataUpdate): found by its name")
  Diag.apply_level_overlay({ log = function() end }, "1-1", true)
  check(drawn == 12 and type(Diag.ov_cache.gems[1]) == "string",
    "...the 12 gem outlines are drawn through names (no widget object kept)")
  check(backs == 24, "...each on a dark shape larger than the outline (so the colours show on a bright map)")
  check(fills.normal == nil and fills.nverted == 4, "...an open level: how full the gems are is left to the game")
  Diag.apply_level_overlay({ log = function() end }, "Locked", true, "off")
  check(fills.normal == 1 and fills.nverted == 1, "...a locked one: all empty, without starting the game's animation")
  -- a boss has no gems
  local function all_seen(v)
    local n = 0
    for _, x in pairs(seen) do if x == v then n = n + 1 end end
    return n == 12
  end
  local quiet, before = { log = function() end }, drawn
  check(all_seen(4), "...the gems of a level are shown")
  Diag.apply_level_overlay(quiet, "4-BOSS", true)
  check(all_seen(1) and drawn == before, "...an open boss: no gems")
  Diag.apply_level_overlay(quiet, "1-1", true)
  check(all_seen(4), "...the next level: shown again")
  local o_lock, o_live2 = Diag.lock_message, Diag.lock_pending
  Diag.lock_message = function() end
  Diag.show_lock(quiet, "10-BOSS", "10-BOSS")
  check(all_seen(1), "...a locked boss: no gems")
  Diag.show_lock(quiet, "5-1", "3-2")
  check(all_seen(4), "...a locked level: shown again")
  do
    local Details, Locks = require("details"), require("locks")
    local o_has, o_dim = Details.has_gem, Locks.node_dim_locked
    Details.has_gem = function(row, _, nverted) return row == "3-2" and not nverted end
    Diag.show_lock(quiet, "5-1", "3-2")
    check(fills.normal == 4 and fills.nverted == 1, "...its received gems are filled, the others empty")
    Locks.node_dim_locked = function() return true end
    Diag.show_lock(quiet, "5-1", "3-2")
    check(fills.normal == 1, "...in a locked dimension: all empty (nothing tells which level it is)")
    Details.has_gem, Locks.node_dim_locked = o_has, o_dim
  end
  -- the level's name after a walk: the game does not write it when it was at that level already
  do
    local title, wrote, row = "HOOK, LINE, AND SINKER", nil, "1-2"
    local function text(t) return { ToString = function() return t end } end
    panel.levelName = { GetText = function() return text(title) end }
    panel.LevelRowName = { ToString = function() return row end }
    panel.SetRichTextNames = function(_, key) wrote = tostring(key); title = "N. SANITY PEAK" end
    Panel.kept = nil
    Panel.fix_kept_title(quiet, "1-2")
    check(wrote == nil, "arriving: no old name was put back: the name is left to the game")
    Panel.kept = { title = "HOOK, LINE, AND SINKER", key = "3-2" }
    Panel.fix_kept_title(quiet, "3-2")
    check(wrote == nil, "...back on the same spot: its name is right")
    row = "5-1"
    Panel.fix_kept_title(quiet, "1-2")
    check(wrote == nil and Panel.kept, "...the panel is still at another level: the game is going to fill it")
    row = "1-2"
    Panel.fix_kept_title(quiet, "1-2")
    check(wrote == "1-2", "...the panel is at this level already, but says the one before: the name is written")
    wrote = nil
    Panel.fix_kept_title(quiet, "1-2", true)
    check(wrote == nil, "...once")
    Panel.kept, row, title = { title = "HOOK, LINE, AND SINKER", key = "3-2" }, "5-1", "HOOK, LINE, AND SINKER"
    Panel.fix_kept_title(quiet, "1-2", true)
    check(wrote == "1-2", "...still wrong at the last look: written whatever level the panel is at")
  end
  Diag.lock_message, Diag.lock_pending = o_lock, o_live2
  drawn = 12
  test_objects["/Map/Panel"] = nil
  check(Diag.live_panel() == nil and Diag.panel_path == nil, "...gone (map left): nil, nothing read")
  check(Diag.live_panel(true) == nil and searches == 1 and Diag.live_panel(true) == nil and searches == 1,
    "...the 2 s loop's late redraw may search, once per map load")
  FindAllOf, Diag.ov_cache = o_all, nil
end
-- U.named keeps game objects by name (the connect / chat boxes); plain values stay as they are
do
  local U = require("util")
  local box = test_object("/UI/ChatBox", { IsValid = function() return true end })
  local c = U.named({ widget = box, where = "map", fields = U.named() })
  c.fields[1] = box
  c.focus = 2
  check(c.widget == box and c.fields[1] == box and c.where == "map" and c.focus == 2
    and rawget(c, "widget") == nil and c._names.widget == "/UI/ChatBox",
    "U.named: a game object is kept as its name and found again; plain values unchanged")
  test_objects["/UI/ChatBox"] = nil -- the game deleted the screen
  check(c.widget == nil and c.fields[1] == nil, "...once the game has deleted it: nil, nothing read")
end
-- F1 slowdown fix: widgets kept WITH A GUARD (the screen part they live in) are handed out without a lookup of
-- their own name while the guard is found; never once the guard is gone or the mod took them off itself
do
  local U = require("util")
  local alive = function() return true end
  test_object("/UI/Overlay", { IsValid = alive })
  local lookups, o_sfo = {}, StaticFindObject
  StaticFindObject = function(p) lookups[p] = (lookups[p] or 0) + 1; return test_objects[p] end
  local touched = false
  local box = test_object("/UI/Overlay.Box", { IsValid = function() touched = true; return true end })
  local c = U.named({ root = box, fields = U.named(nil, "/UI/Overlay") }, "/UI/Overlay")
  c.fields[1] = box
  check(c.root == box and c.fields[1] == box and lookups["/UI/Overlay.Box"] == nil and not touched,
    "kept widgets: handed out while their screen part is found, no lookup of their own (slow) name")
  U.drop_named(c)
  check(c.root == box and lookups["/UI/Overlay.Box"] == 1, "...taken off by the mod: forgotten, looked up again")
  local p = U.keep(box, "/UI/Overlay")
  test_objects["/UI/Overlay"] = nil -- the game deleted the screen
  touched = false
  check(U.find(p) == nil and not touched, "...the screen gone: nil, the kept widget is never touched")
  test_objects["/UI/Overlay"] = { IsValid = alive }
  p = U.keep(box, "/UI/Overlay")
  U.drop_all() -- (Diag.forget_map_objects: the game flow changed)
  lookups = {}
  U.find(p)
  check(lookups["/UI/Overlay.Box"] == 1, "...all forgotten when the game flow changes")
  StaticFindObject, test_objects["/UI/Overlay"], test_objects["/UI/Overlay.Box"] = o_sfo, nil, nil
end
-- the lock switches are real features, named as such (the old "_test" names are gone)
check(Diag.lock_nodes == true and Diag.lock_text == true and Diag.lock_invalid_test == nil
  and Diag.lock_text_test == nil, "locked nodes and their lock text are on, under their feature names")
-- one lookup by name for the whole mod (util.lua's)
check(Diag.by_path == require("util").find and Diag.obj_path == require("util").path_of,
  "one way to look a game object up by name: Diag.by_path / obj_path are util.lua's find / path_of")
-- the level watch keeps no save manager; every poll looks it up by name
do
  local o_sm, o_entered, o_names = Diag.save_manager, Diag.entered_level, Diag.key_to_name
  local done = false
  local function manager() return { IsValid = function() return true end,
    GetLevelCompletionData = function() return { bCompleted = done, bBizarroCompleted = false } end } end
  local looked = 0
  Diag.save_manager = function() looked = looked + 1; return manager() end
  Diag.entered_level, Diag.key_to_name = "4-BOSS", { ["4-BOSS"] = "Stage Dive" }
  local lines, cleared = {}, {}
  local ap = { log = function(m) lines[#lines + 1] = m end, check_clear = function(n) cleared[#cleared + 1] = n end }
  Diag.watch_level_start(ap)
  local kept = false
  for _, v in pairs(Diag.level_watch or {}) do if type(v) == "table" then kept = true end end
  check(Diag.level_watch and not kept, "level watch: only the level's key, name and flags are kept, no game object")
  done = true
  Diag.watch_level_poll(ap, "test")
  check(looked == 2 and cleared[1] == "Stage Dive" and lines[1]:find("looked up by name", 1, true),
    "...each poll looks the save manager up by name (logged once) and a boss beaten now is sent")
  Diag.save_manager = function() return nil end -- leaving the level: the save manager not found
  Diag.watch_level_poll(ap, "leaving")
  check(#cleared == 1, "...no save manager found: nothing read, nothing sent")
  Diag.save_manager, Diag.entered_level, Diag.key_to_name = o_sm, o_entered, o_names
  Diag.level_watch = nil
end
-- the map's game flow is kept by name; once the game deleted it, it is never touched
do
  local touched = false
  test_object("/Map/Flow2", { IsValid = function() touched = true; return true end })
  local o_path, o_leave, o_ok = Diag.gameflow_path, Diag.leaving_map, Diag.map_notify_ok
  Diag.gameflow_path, Diag.leaving_map, Diag.map_notify_ok = "/Map/Flow2", nil, true
  check(Diag.on_map() == true and Diag.map_flow() ~= nil, "map flow by name: on the map while it is found")
  test_objects["/Map/Flow2"] = nil -- the game deleted it
  touched = false
  check(Diag.on_map() == false and not touched and Diag.gameflow_path == nil,
    "...deleted: off the map, the old object never touched, its name forgotten")
  Diag.gameflow_path, Diag.leaving_map, Diag.map_notify_ok = o_path, o_leave, o_ok
end
-- the level panel is kept with a guard from the SAME map screen (a part the feed looks up)
do
  local o_feed, o_items = Diag.feed_host, Diag.items_host
  Diag.feed_host = { overlay_path = "/T.Engine:GI.Screen_7.WidgetTree_0.Overlay_Bottom_Left" }
  Diag.items_host = nil
  check(Panel.guard("/T.Engine:GI.Screen_7.WidgetTree_0.Level_Info") == Diag.feed_host.overlay_path
    and Panel.guard("/T.Engine:GI.Screen_8.WidgetTree_0.Level_Info") == nil and Panel.guard(nil) == nil,
    "level panel guard: a part of the same map screen; another screen or none: no guard (plain name)")
  Diag.feed_host, Diag.items_host = o_feed, o_items
end
-- the crash rule for the map: leaving it drops every kept map object without touching it
do
  local touched = false
  local dead = setmetatable({}, { __index = function() touched = true; error("deleted object read") end })
  Map.held, Diag.gameflow_path, Diag.panel_path = { node = dead }, "/Old/Flow", "/Old/Panel"
  Diag.ov_cache, Diag.blanked_now = { panel = dead }, { node = dead }
  Diag.forget_map_objects()
  check(not touched and Map.held == nil and Diag.gameflow_path == nil and Diag.panel_path == nil and Diag.ov_cache == nil
    and Diag.blanked_now == nil and Diag.on_map() == false,
    "map crash rule: a level or menu starting drops the kept map objects untouched (held node, flow, panel)")
  -- a level started from Level Stats while standing on a locked spot: back on the map the old lock text was written
  -- on the panel of the level just played
  local o_ap, o_gen, said = Diag.AP, Diag.node_gen, ""
  Diag.AP, Diag.node_gen = { log = function(s) said = s end }, 7
  Diag.lock_pending, Diag.cur_lock_top, Diag.cur_lock_name = true, "Requires: 12/20 Gem", "Locked: Truck Stopped"
  Diag.lock_title, Diag.top_text, Diag.overlay_key = "Locked: Truck Stopped", "Requires: 12/20 Gem", "2-3B"
  Diag.forget_map_objects()
  check(Diag.lock_pending == false and not (Diag.cur_lock_top or Diag.cur_lock_name or Diag.lock_title or Diag.top_text
    or Diag.overlay_key) and Diag.node_gen == 8 and said:find("Truck Stopped", 1, true) ~= nil,
    "...and the panel text of the spot you left (a locked one, when the level was started from Level Stats)")
  Diag.AP, Diag.node_gen = o_ap, o_gen
end
-- performance: the map's Start_ / Enter_ cinematics are indexed once per map load; picking a level then only looks
-- up the wanted names by path (no search), and the skip tries run only when one exists and the rename did not work
do
  local function cine(path, name)
    return test_object(path, { IsValid = function() return true end,
      FriendlyName = { ToString = function() return name end } })
  end
  local a = cine("/Map/Start_9-3", "Start_9-3")
  local b = cine("/Map/Enter_3-2", "Enter_3-2")
  local o_all, searches = FindAllOf, 0
  FindAllOf = function() searches = searches + 1; return { a, b, cine("/Map/Generic", "Generic_LevelStart") } end
  Diag.map_gen = 40
  local n = Diag.index_map_cinematics({ log = function() end })
  local before = searches
  local got = Core.map_cinematics(Core.map_cinematic_names("9-3B"))
  check(n == 2 and #got == 1 and got[1].name == "Start_9-3" and got[1].c == a and searches == before,
    "cinematic index: Start_/Enter_ ones indexed once; picking a level finds the wanted one by path (no search)")
  local o_delay, delays = ExecuteWithDelay, 0
  ExecuteWithDelay = function() delays = delays + 1 end
  Core.map_cinematic_found, Core.map_cinematic_renamed = false, nil
  Diag.skip_map_cinematic_soon({ log = function() end })
  check(delays == 0, "...a level without a map cinematic: no skip tries at all")
  Core.map_cinematic_found, Core.map_cinematic_renamed = true, "Start_9-3_skip"
  Diag.skip_map_cinematic_soon({ log = function() end })
  check(delays == 0, "...renamed already: no skip tries either")
  ExecuteWithDelay, FindAllOf, Core.cine_index = o_delay, o_all, nil
end
-- a character level's running map cinematic is skipped once
do
  local skipped = {}
  Core.cine_index = nil -- (no index: the search path; the index has its own test below)
  local function ctrl(name, running)
    return { IsValid = function() return true end, IsInCinematic = function() return running end,
      FriendlyName = { ToString = function() return name end },
      BP_SkipCinematic = function(_, why) skipped[#skipped + 1] = name .. ":" .. why end }
  end
  local o_all, o_on = FindAllOf, Core.skip_map_cinematic_on
  local asked
  FindAllOf = function(cls) asked = cls; return { ctrl("Start_9-2", false), ctrl("Start_9-3", true) } end
  local lines = {}
  local ap = { log = function(m) lines[#lines + 1] = m end }
  local o_entered = Diag.entered_level
  Diag.entered_level = "9-3B" -- The Crate Escape
  Core.skip_map_cinematic_on, Core.map_cinematic_skipped = true, false
  FindAllOf = function(cls) asked = cls
    return { ctrl("Start_5-3B", true), ctrl("Start_9-2", true), ctrl("Start_9-3", true) } end
  Core.skip_map_cinematic(ap)
  check(asked == "LavaCinematicController" and #skipped == 1 and skipped[1]:find("^Start_9%-3:")
    and lines[1]:find("skipped the map cinematic Start_9-3 (9-3B)", 1, true),
    "map cinematic: the entered level's one (9-3B -> Start_9-3) is skipped, not the first running one")
  Core.skip_map_cinematic(ap)
  check(#skipped == 2, "...tried again at the next look (a skip sent too early does nothing)")
  Core.map_cinematic_skipped = true -- the game said it ended (BP_EndCinematic)
  Core.skip_map_cinematic(ap)
  check(#skipped == 2, "...once it has ended: no more tries")
  check(table.concat(Core.map_cinematic_names("5-3B"), ",") == "Start_5-3B,Start_5-3,Enter_5-3B"
    and table.concat(Core.map_cinematic_names("3-2"), ",") == "Start_3-2,Enter_3-2",
    "...names: exact key first, then without B, then the story one (Enter_3-2: Hook, Line, and Sinker)")
  skipped = {}
  Core.map_cinematic_skipped = false
  FindAllOf = function() return { ctrl("Start_9-3", false) } end
  Core.skip_map_cinematic(ap)
  check(#skipped == 0, "...none running (a Crash level, or already over): nothing is touched")
  -- the entered level's controller is renamed before the game handles the pick
  local c93 = ctrl("Start_9-3", false)
  c93.FriendlyName = { ToString = function() return "Start_9-3" end }
  local o_fname = FName
  FName = function(x) return { ToString = function() return x end } end
  FindAllOf = function() return { ctrl("Start_9-2", false), c93 } end
  lines = {}
  Core.rename_map_cinematic_on = true
  Diag.rename_map_cinematic(ap, "9-3B")
  check(c93.FriendlyName:ToString() == "Start_9-3_skip" and Core.map_cinematic_renamed == "Start_9-3_skip"
    and lines[1]:find("renamed Start_9-3 -> Start_9-3_skip", 1, true),
    "map cinematic: the entered level's one is renamed so the game does not start it (logged)")
  FName = o_fname
  -- the game's "cinematic ended": only a map cinematic ("Start_...") stops the skip tries
  lines = {}
  Core.map_cinematic_skipped = false
  Core.cinematic_ended(ap, "Generic_LevelStart")
  check(Core.map_cinematic_skipped == false and lines[1]:find("ended: Generic_LevelStart", 1, true),
    "cinematic ended: another cinematic is logged and does not stop the skip tries")
  Core.cinematic_ended(ap, "Start_9-3_skip")
  check(Core.map_cinematic_skipped == true, "...the entered level's map cinematic ending stops them")
  FindAllOf, Core.skip_map_cinematic_on, Core.map_cinematic_skipped, Diag.entered_level = o_all, o_on, nil, o_entered
  Core.map_cinematic_renamed = nil
end
-- with a seed, every node's first-arrival cinematic is marked as seen (once per session)
do
  local set = {}
  local sm = { IsValid = function() return true end,
    GetHasSeenCinematic = function(_, n) return n:ToString() == "Arrive1-1" end,
    SetHasSeenCinematic = function(_, n, v) set[#set + 1] = n:ToString() .. "=" .. tostring(v) end }
  local function node(c) return { IsValid = function() return true end,
    PlayerFirstArrivesCutscene = { ToString = function() return c end } } end
  local o_sm, o_seed, o_fname = Diag.save_manager, Diag.seed_mode, FName
  Diag.save_manager, Diag.seed_mode = function() return sm end, function() return true end
  FName = function(x) return { ToString = function() return x end } end
  Map.arrival_marked = {}
  local lines = {}
  local ap = { log = function(m) lines[#lines + 1] = m end }
  local nodes = { node("Arrive5-1"), node("None"), node(""), node("Arrive1-1"), node("Arrive5-1") }
  Map.mark_arrival_cinematics_seen(ap, nodes)
  check(#set == 1 and set[1] == "Arrive5-1=true" and lines[1]:find("marked as seen (1): Arrive5-1", 1, true),
    "arrival cinematics: not yet seen ones marked as seen (empty names and seen ones left alone)")
  Map.mark_arrival_cinematics_seen(ap, nodes)
  check(#set == 1, "...once per game session: the next map load calls nothing")
  Diag.save_manager, Diag.seed_mode, FName = o_sm, o_seed, o_fname
  Map.arrival_marked = {}
end
-- F3 asks the client for a bug report, as if "/report" were typed; never while typing in a box
do
  local written, fed = {}, {}
  local o_write, o_local = Diag.chat_write, Diag.feed_local
  Diag.chat_write = function(_, line) written[#written + 1] = line; return true end
  Diag.feed_local = function(segs) fed[#fed + 1] = segs[1][2] end
  local ap = { log = function() end }
  Diag.typing = true
  check(Chat.report_key(ap) == false and #written == 0, "F3 while typing in a box: nothing (no report)")
  Diag.typing = false
  check(Chat.report_key(ap) == true and written[1]:find("^/report") and fed[1]:find("bug report", 1, true),
    "F3: '/report' goes to the client (chat.txt) and the feed says a report is being made")
  Diag.chat_write, Diag.feed_local = o_write, o_local
end
-- a time trial that ties a goal time counts it as earned (<=) and says so in the log
do
  local GD = require("generated_data")
  local goals = GD.relic_times["A Real Grind"]
  local o_run, o_key, o_enabled = Results.tt_run_time, Results.tt_level_key, Diag.relic_enabled
  local sent, lines = {}, {}
  local ap = { log = function(m) lines[#lines + 1] = m end, check_relic = function(_, tier) sent[#sent + 1] = tier end }
  Results.tt_level_key = function() return GD.game_keys["A Real Grind"] end
  Diag.relic_enabled = { true, true, true, true }
  Results.tt_run_time = function() return goals[2] end -- exactly the Gold time
  Diag.tt_reported = false
  Results.time_trial_result(ap, "test")
  local tie = false
  for _, l in ipairs(lines) do if l:find("tied the Gold time", 1, true) then tie = true end end
  check(tie and #sent == 2 and sent[2] == 2, "time trial: a time equal to the Gold time earns Gold, logged as a tie")
  sent, lines = {}, {}
  Results.tt_run_time = function() return goals[2] + 0.01 end -- a hundredth slower
  Diag.tt_reported = false
  Results.time_trial_result(ap, "test")
  tie = false
  for _, l in ipairs(lines) do if l:find("tied", 1, true) then tie = true end end
  check(not tie and #sent == 1, "...a hundredth slower: Sapphire only, no tie line")
  Results.tt_run_time, Results.tt_level_key, Diag.relic_enabled, Diag.tt_reported = o_run, o_key, o_enabled, false
end
-- game update safety (the game's own functions the mod needs, and the exe's size)
do
  local o_sfo, o_size, o_local = StaticFindObject, Core.file_size, Diag.feed_local
  local fed, lines = {}, {}
  local ap = { log = function(m) lines[#lines + 1] = m end, game_dir = "C:/Game/Win64/" }
  Diag.feed_local = function(segs) fed[#fed + 1] = segs[1][2] end
  local alive = { IsValid = function() return true end }
  StaticFindObject = function() return alive end
  Core.file_size = function(p) return p == "C:/Game/Win64/CrashBandicoot4.exe" and Core.game_exe_bytes or nil end
  local missing = Core.game_check(ap)
  local n = #Core.game_needs
  check(#missing == 0 and #fed == 0 and lines[1]:find("game check: " .. n .. " of " .. n, 1, true)
    and lines[1]:find("the build the mod was made for", 1, true),
    "game check: all found, same build: log only, nothing shown")
  fed, lines = {}, {}
  Core.file_size = function() return 73000000 end
  Core.game_check(ap)
  check(#fed == 1 and fed[1]:find("the game was updated", 1, true), "...another exe size: a note in the feed")
  fed, lines = {}, {}
  StaticFindObject = function(p) if p:find("SetHasGem", 1, true) then return nil end return alive end
  missing = Core.game_check(ap)
  check(#missing == 1 and missing[1] == "Lava.LavaSaveManager:SetHasGem"
    and fed[1]:find("may not match the mod", 1, true)
    and lines[1]:find("MISSING: Lava.LavaSaveManager:SetHasGem", 1, true),
    "...a game function missing: named in the log, a warning in the feed")
  StaticFindObject, Core.file_size, Diag.feed_local = o_sfo, o_size, o_local
end
-- a line's 10 s only start once the player can see it (a finish-line check arrives during the
-- results / loading screen and would otherwise time out before the map appears)
do
  local alive = { IsValid = function() return true end }
  Feed.add({ { "", "check sent at the finish line" } }, 1000)
  Feed.expire(60000)
  check(#Diag.feed_msgs == 1 and Diag.feed_msgs[1].born == nil, "an unseen line never times out (no screen yet)")
  test_object("/Test/FeedLine_1", alive) -- (the feed keeps the line's NAME and looks it up: util.lua)
  Diag.feed_msgs[1].widget_path = "/Test/FeedLine_1"
  Diag.feed_host, Diag.feed_level_over = { overlay = alive, kind = "level" }, true
  Feed.mark_seen(60000)
  check(Diag.feed_msgs[1].born == nil, "drawn on a finished level's screen (results / loading): still unseen")
  Diag.feed_host, Diag.feed_level_over = { overlay = alive, kind = "map" }, false
  Feed.mark_seen(70000)
  check(Diag.feed_msgs[1].born == 70000, "drawn on the map: its 10 s start now")
  Feed.expire(70000 + Feed.show_ms)
  check(#Diag.feed_msgs == 1, "...so it is still shown 10 s after the map appeared")
  Feed.expire(70000 + Feed.show_ms + Feed.fade_ms + 1)
  check(#Diag.feed_msgs == 0, "...and goes once it has been seen and faded")
  Diag.feed_host, Diag.feed_msgs, Diag.feed_level_over = nil, {}, false
end
-- after the finish line nothing of ours touches the level's screen (it is taken down soon)
do
  local touched = 0
  local hud = { IsValid = function() return true end, AddChildToOverlay = function() touched = touched + 1 end }
  local line_widget = { IsValid = function() return true end,
    SetRenderOpacity = function() touched = touched + 1 end, RemoveFromParent = function() touched = touched + 1 end }
  local o_onmap, o_gen, o_inlvl, o_hud = Diag.on_map, Diag.ui_level_gen, Diag.ui_in_level, Diag.ui_hud_host
  Diag.on_map = function() return false end
  Diag.ui_in_level = true
  Diag.ui_hud_host = { overlay = hud, tree = {}, kind = "level", gen = Diag.ui_level_gen }
  Diag.feed_level_over = true
  check(Diag.feed_find_host(Diag.AP) == nil and Diag.ui_level_host(Diag.AP) == nil,
    "a finished level: no screen to draw on (feed, F1 / F2 boxes)")
  Diag.feed_host = { overlay = hud, tree = {}, kind = "level" }
  Diag.feed_widgets = { line_widget }
  Diag.feed_msgs = { { segs = { { "", "old" } }, born = 0, widget = line_widget } }
  Feed.add({ { "", "received after the finish line" } }, 1)
  Feed.tick(Diag.AP)
  check(touched == 0 and Diag.feed_host == nil and Diag.feed_msgs[2] and Diag.feed_msgs[2].born == nil,
    "...the feed lets go of that screen without touching it, and the new line waits (unseen) for the map")
  Diag.status_level = { sig = "x", gen = Diag.ui_level_gen }
  Status.level_tick(Diag.AP)
  check(Diag.status_level == nil and touched == 0, "...the level status marker is forgotten, not touched")
  Diag.on_map, Diag.ui_level_gen, Diag.ui_in_level, Diag.ui_hud_host = o_onmap, o_gen, o_inlvl, o_hud
  Diag.feed_host, Diag.feed_msgs, Diag.feed_widgets, Diag.feed_level_over, Diag.status_level = nil, {}, {}, false, nil
end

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

-- an effect whose game objects are not loaded yet waits on the list
do
  local o_in, o_delay, o_run, o_save = Effects.in_level, ExecuteWithDelay, Effects.run_effect, nil
  local later, ran_fx = {}, {}
  Effects.in_level = function() return true end
  ExecuteWithDelay = function(ms, fn) later[#later + 1] = fn end
  Effects.run_effect = function(_, name) ran_fx[#ran_fx + 1] = name end
  local eap = { pending_effects = { "Extra Life" }, log = function() end }
  Effects.flushing, Effects.effect_waits = false, 0
  check(not Effects.effect_ready("Extra Life"), "effects: no lives rules loaded = not ready")
  Diag.flush_effects(eap)
  check(#eap.pending_effects == 1 and #ran_fx == 0, "effects: not ready = kept on the list, not run (not lost)")
  for _ = 1, Effects.effect_max_waits + 1 do
    local fn = table.remove(later, 1)
    if fn then fn() end
  end
  check(#eap.pending_effects == 0 and ran_fx[1] == "Extra Life", "effects: after " .. Effects.effect_max_waits ..
    " tries it runs anyway (never stuck on the list)")
  Effects.in_level, ExecuteWithDelay, Effects.run_effect = o_in, o_delay, o_run
  Effects.flushing, Effects.effect_waits = false, 0
end

-- an error inside the effect queue never leaves "flushing" on until the game restarts
do
  local o_in, o_delay, o_run, o_ready = Effects.in_level, ExecuteWithDelay, Effects.run_effect, Effects.effect_ready
  local later, ran_fx, logs = {}, {}, {}
  Effects.in_level = function() return true end
  ExecuteWithDelay = function(ms, fn) later[#later + 1] = fn end
  Effects.run_effect = function(_, name) ran_fx[#ran_fx + 1] = name end
  Effects.effect_ready = function() error("boom") end
  local eap = { pending_effects = { "Extra Life" }, log = function(m) logs[#logs + 1] = m end }
  Diag.reset_effect_queue()
  Diag.flush_effects(eap)
  check(Effects.flushing == false and #eap.pending_effects == 1 and logs[#logs]:find("queue error, reset", 1, true),
    "effects: an error resets the queue (logged) and the effect stays on the list")
  Effects.effect_ready = o_ready
  Effects.effect_ready = function() return true end
  Diag.flush_effects(eap)
  check(ran_fx[1] == "Extra Life" and #eap.pending_effects == 0, "...so the next try runs it")
  table.remove(later, 1)() -- the run's next step: the list is empty, so it stops
  check(Effects.flushing == false, "...and the run ends once the list is empty")
  -- a run left over from the last level stops when a new level starts (no two runs at once)
  eap.pending_effects = { "A", "B" }
  ran_fx, later = {}, {}
  Diag.flush_effects(eap)
  check(#ran_fx == 1 and #later == 1, "...a run: the first effect now, the next one 4 s later")
  Diag.reset_effect_queue()
  check(Effects.flushing == false, "...a new level resets the queue")
  Diag.flush_effects(eap)
  check(#ran_fx == 2 and ran_fx[2] == "B", "...the new level's run applies the effect left")
  eap.pending_effects = { "C" }
  table.remove(later, 1)() -- the OLD level's delayed step
  check(#ran_fx == 2, "...the old level's delayed step does nothing (no second run at once)")
  table.remove(later, 1)() -- the new run's step
  check(#ran_fx == 3 and ran_fx[3] == "C", "...the new run carries on")
  Effects.in_level, ExecuteWithDelay, Effects.run_effect, Effects.effect_ready = o_in, o_delay, o_run, o_ready
  Diag.reset_effect_queue()
end

-- issue #1: the lives / Wumpa counters belong to the LEVEL's own rules, not a leftover copy
do
  local function obj(full) return { GetFullName = function() return full end } end
  local pawn = obj("BP_Crash_C /L077/Maps/L077_MASTER.L077_MASTER:PersistentLevel.BP_Crash_C_1")
  check(Effects.level_path(pawn) == "/L077/Maps/L077_MASTER.L077_MASTER:PersistentLevel", "the level path from Crash's name")
  local leftover = obj("ObjectRules_SPPlayerLives_C /Engine/Transient.ObjectRules_SPPlayerLives_C_1")
  local template = obj("ObjectRules_PlayerLives /Script/Lava.Default__ObjectRules_PlayerLives")
  local twin = obj("ObjectRules_BonusPathLives /L077/Maps/L077_MASTER.L077_MASTER:PersistentLevel.BP_GameState_Crash_C_1.ObjectRules_BonusPathLives_2")
  local real = obj("ObjectRules_SPPlayerLives_C /L077/Maps/L077_MASTER.L077_MASTER:PersistentLevel.BP_GameState_Crash_C_1.ObjectRules_SPPlayerLives_C_3")
  local old_level = obj("ObjectRules_SPPlayerLives_C /L062/Maps/L062_MASTER.L062_MASTER:PersistentLevel.BP_GameState_Crash_C_9.ObjectRules_SPPlayerLives_C_4")
  local all = function() return { template, leftover, old_level, twin, real } end
  check(Effects.level_rules(pawn, "ObjectRules_PlayerLives", "SPPlayerLives", all) == real,
    "lives: the level's own SPPlayerLives rules, not a leftover, the template or another level's")
  check(Effects.level_rules(pawn, "ObjectRules_PlayerLives", nil, function() return { leftover, twin } end) == twin,
    "...and with no preference, the first one in this level")
  check(Effects.level_rules(obj("nothing"), "ObjectRules_PlayerLives", nil, all) == nil, "no level: nothing")
end

-- the rules come from the level's own rules list (no search over every object)
do
  local function obj(full, isa)
    return { IsValid = function() return true end, GetFullName = function() return full end,
      IsA = function(_, cls) return cls == isa end }
  end
  local lives_cls = test_object("/Script/Lava.ObjectRules_PlayerLives", { IsValid = function() return true end })
  local wumpa_cls = test_object("/Script/Lava.ObjectRules_Wumpa", { IsValid = function() return true end })
  local twin = obj("ObjectRules_BonusPathLives /L077/x.ObjectRules_BonusPathLives_2", lives_cls)
  local real = obj("ObjectRules_SPPlayerLives_C /L077/x.ObjectRules_SPPlayerLives_C_3", lives_cls)
  local input = obj("TfbCoreObjectRules_Input /L077/x.TfbCoreObjectRules_Input_1", nil)
  local list = { input, twin, real }
  local gs = { IsValid = function() return true end, ActiveObjectRules = {
    ForEach = function(_, fn) for i, r in ipairs(list) do fn(i, { get = function() return r end }) end end } }
  test_object("/Script/Engine.Default__GameplayStatics", { IsValid = function() return true end,
    GetGameState = function() return gs end })
  local searched = 0
  local o_all = FindAllOf
  FindAllOf = function() searched = searched + 1; return {} end
  local pawn = obj("BP_Crash_C /L077/Maps/L077_MASTER.L077_MASTER:PersistentLevel.BP_Crash_C_1")
  check(Effects.level_rules(pawn, "ObjectRules_PlayerLives", "SPPlayerLives") == real and searched == 0,
    "rules: the lives rules come from the level's rules list, nothing searched")
  check(Effects.rules_from_state(pawn, "ObjectRules_PlayerLives") == twin, "...with no preference, the first match")
  check(Effects.level_rules(pawn, "ObjectRules_Wumpa") == nil and searched == 1,
    "...not in the list: the old search is still the fallback")
  -- the player's state comes from the controller, not a search (the Wumpa Bundle's ~60 ms)
  local ps = { IsValid = function() return true end }
  local pc = { IsValid = function() return true end, PlayerState = ps, K2_GetPawn = function() return pawn end }
  local o_first, o_cache, o_gen = FindFirstOf, Effects.level_cache, Diag.ui_level_gen
  local first_calls = 0
  FindFirstOf = function(cls) first_calls = first_calls + 1; if cls == "LavaPlayerController" then return pc end end
  Diag.ui_level_gen = 4242
  Effects.level_cache = { gen = 4242, pc = nil }
  local o_cached = Effects.cached
  Effects.cached = function(_, find, ask) return ask and ask() or find() end -- (no object paths in the test)
  check(Effects.player_state() == ps and first_calls == 1, "player state: from the controller (only the controller found)")
  Effects.cached, FindFirstOf, Effects.level_cache, Diag.ui_level_gen = o_cached, o_first, o_cache, o_gen
  -- the player's controller comes from the game (GetPlayerController with the level's game flow), not a search
  local flow = test_object("/Test/L077.LavaSPGameFlow_1", { IsValid = function() return true end })
  local asked_with
  test_objects["/Script/Engine.Default__GameplayStatics"].GetPlayerController = function(_, ctx, i)
    asked_with = ctx; return i == 0 and pc or nil end
  local o_path = Diag.ui_flow_path
  Diag.ui_flow_path = "/Test/L077.LavaSPGameFlow_1"
  first_calls = 0
  FindFirstOf = function() first_calls = first_calls + 1 end
  check(Diag.find_player_controller() == pc and asked_with == flow and first_calls == 0,
    "player controller: asked from the game with the level's game flow, nothing searched")
  Diag.ui_flow_path = nil
  Diag.find_player_controller()
  check(first_calls == 1, "...no game flow known: the old search is the fallback")
  Diag.ui_flow_path, FindFirstOf = o_path, o_first
  -- level start warm-up: every lookup the effects need is done once, then the effects find them ready
  local o_in, o_pp, o_ps, o_lr, o_c = Effects.in_level, Effects.player_pawn, Effects.player_state, Effects.lives_rules, Effects.cached
  local done = {}
  Effects.in_level = function() return true end
  Effects.player_pawn = function() done.pawn = true; return pawn, pc end
  Effects.player_state = function() done.ps = true end
  Effects.lives_rules = function() done.lives = true end
  Effects.cached = function(key) done[key] = true end
  local wlog
  Diag.warm_level_lookups({ log = function(m) wlog = m end })
  check(done.pawn and done.ps and done.lives and done.wumpa and wlog and wlog:find("level start: lookups", 1, true),
    "level start: the controller, player state, lives and Wumpa rules are looked up once (logged)")
  Effects.in_level, Effects.player_pawn, Effects.player_state, Effects.lives_rules, Effects.cached = o_in, o_pp, o_ps, o_lr, o_c
  FindAllOf = o_all
  test_objects["/Script/Engine.Default__GameplayStatics"] = nil
  test_objects["/Script/Lava.ObjectRules_PlayerLives"], test_objects["/Script/Lava.ObjectRules_Wumpa"] = nil, nil
end

-- what the game hands out itself is asked for on every use: no name is looked up, no object kept
do
  local o_cache, o_gen = Effects.level_cache, Diag.ui_level_gen
  Diag.ui_level_gen, Effects.level_cache = 43, { gen = 43 }
  local thing, searched = { IsValid = function() return true end }, 0
  local function search() searched = searched + 1 end
  check(Effects.cached("y", search, function() return thing end) == thing and searched == 0
    and Effects.level_cache.y == nil, "handed out by the game: nothing searched, no name kept")
  Effects.cached("y", search, function() return nil end)
  check(searched == 1, "...the game has none: searched as before")
  Effects.level_cache, Diag.ui_level_gen = o_cache, o_gen
end

-- objects are found once per level and remembered until the next game flow
do
  local found = 0
  local thing = test_object("/Test/Thing.Thing_1", { IsValid = function() return true end })
  local o_gen = Diag.ui_level_gen
  Diag.ui_level_gen = 41
  Effects.level_cache = { gen = -1 }
  local function find() found = found + 1; return thing end
  Effects.cached("x", find); Effects.cached("x", find); Effects.cached("x", find)
  check(found == 1, "level cache: three uses, one search")
  Diag.ui_level_gen = 42
  Effects.cached("x", find)
  check(found == 2, "...a new level (game flow): searched again")
  thing.IsValid = function() return false end
  local fresh = test_object("/Test/Thing.Thing_2", { IsValid = function() return true end })
  check(Effects.cached("x", function() found = found + 1; return fresh end) == fresh and found == 3,
    "...an object that is no longer valid is searched again")
  check(type(Effects.level_cache.x) == "string", "...only its name is kept, never the object (crash reports 2026-12-01)")
  test_objects["/Test/Thing.Thing_2"] = nil -- the game deleted it: the name finds nothing
  check(Effects.cached("x", function() found = found + 1; return nil end) == nil and found == 4,
    "...a deleted object is simply not found (nothing of it is read)")
  Diag.ui_level_gen = o_gen
  Effects.level_cache = { gen = -1 }
end

-- the new extras and traps (on stand-ins for Crash, his movement, the masks and the lives)
do
  local logs = {}
  local ap = { log = function(t) logs[#logs + 1] = t end }
  local function fake_pawn(addr)
    local p = { scale = { X = 1, Y = 1, Z = 1 } }
    p.CharacterMovement = { MaxWalkSpeed = 250, GravityScale = 1, IsValid = function() return true end }
    p.IsValid = function() return true end
    p.GetAddress = function() return addr end
    p.GetActorScale3D = function(self) return { X = self.scale.X, Y = self.scale.Y, Z = self.scale.Z } end
    p.SetActorScale3D = function(self, v) self.scale = { X = v.X, Y = v.Y, Z = v.Z } end
    return p
  end
  local pawn = fake_pawn(1)
  local pc = { IsValid = function() return true end }
  local later = {}
  local o_pp, o_delay, o_game, o_lib, o_lives = Effects.player_pawn, ExecuteWithDelay, ExecuteInGameThread, Effects.mask_lib, Effects.lives_rules
  Effects.player_pawn = function() return pawn, pc end
  ExecuteWithDelay = function(ms, fn) later[#later + 1] = fn end
  ExecuteInGameThread = function(fn) fn() end
  Effects.timed = {}
  Effects.run_effect(ap, "Shrink")
  check(math.abs(pawn.scale.X - 0.6) < 1e-6 and math.abs(pawn.CharacterMovement.MaxWalkSpeed - 287.5) < 1e-6,
    "Shrink: smaller (0.6) and a little faster (287.5)")
  Effects.run_effect(ap, "Grow Trap")
  check(math.abs(pawn.scale.X - 1.5) < 1e-6 and math.abs(pawn.CharacterMovement.MaxWalkSpeed - 212.5) < 1e-6,
    "Grow during Shrink: from Crash's normal size (1.5, 212.5), not from the small one")
  do
    local kept = false
    for _, v in pairs(Effects.timed.size) do if v == pawn or v == pawn.CharacterMovement then kept = true end end
    check(not kept and type(Effects.timed.size.who) == "string", "...who was changed is kept as a text, not as an object")
  end
  later[1]()
  check(math.abs(pawn.scale.X - 1.5) < 1e-6, "...the first timer ends: nothing changes (the newer one is running)")
  later[2]()
  check(pawn.scale.X == 1 and pawn.CharacterMovement.MaxWalkSpeed == 250, "...the last timer ends: Crash is normal again")
  later = {}
  Effects.run_effect(ap, "Low Gravity Trap")
  check(math.abs(pawn.CharacterMovement.GravityScale - Effects.LOW_GRAVITY) < 1e-6, "Low Gravity: gravity x" .. Effects.LOW_GRAVITY)
  pawn = fake_pawn(2) -- a new level: a new Crash before the 10 s are over
  later[1]()
  check(pawn.CharacterMovement.GravityScale == 1, "...a new level: the new Crash is not touched, nothing undone")
  do -- the old Crash was deleted and the new one lives at the same place in memory: the name tells them apart
    local old, new = fake_pawn(9), fake_pawn(9)
    old.GetFullName = function() return "BP_Crash_C /L1/A.A:PersistentLevel.BP_Crash_C_1" end
    new.GetFullName = function() return "BP_Crash_C /L2/B.B:PersistentLevel.BP_Crash_C_2" end
    check(Effects.is_who(old, Effects.who(old)) and not Effects.is_who(new, Effects.who(old))
      and not Effects.is_who(nil, Effects.who(old)) and not Effects.is_who(old, nil), "...who the player is: place and name")
  end
  -- masks
  local level = 0
  Effects.mask_lib = function() return {
    GetAkuMaskPowerLevel = function() return level end,
    GrantAkuAkuMask = function(_, _, l) level = l end,
    RemoveAllAkuMasks = function() level = 0 end } end
  Effects.run_effect(ap, "Aku Aku"); Effects.run_effect(ap, "Aku Aku")
  check(level == 2, "Aku Aku twice: two masks (one level each, like a mask crate)")
  Effects.run_effect(ap, "Aku Aku"); Effects.run_effect(ap, "Aku Aku")
  check(level == 3, "...never above 3 (invincible)")
  Effects.run_effect(ap, "Lose Aku Aku Trap")
  check(level == 0, "Lose Aku Aku: all masks gone")
  Effects.run_effect(ap, "Invincibility")
  check(level == 3, "Invincibility: straight to the third mask")
  -- issue #18: the game says yes but gives no mask (in a vehicle): kept on the list and tried again
  local o_now, o_gen, o_flush, o_save = Diag.now_ms, Diag.ui_level_gen, Diag.flush_effects, ap.save_state
  local clock = 1000
  Diag.now_ms = function() return clock end
  Diag.ui_level_gen = 501
  local flushes = 0
  Diag.flush_effects = function() flushes = flushes + 1 end
  local refuse = true
  level = 0
  Effects.mask_lib = function() return {
    GetAkuMaskPowerLevel = function() return level end,
    GrantAkuAkuMask = function(_, _, l) if not refuse then level = l end end,
    RemoveAllAkuMasks = function() level = 0 end } end
  ap.pending_effects, later = {}, {}
  local mlogs = {}
  local o_log = ap.log
  ap.log = function(m) mlogs[#mlogs + 1] = m end
  Effects.crash_wait = nil
  Effects.run_effect(ap, "Aku Aku")
  check(ap.pending_effects[1] == "Aku Aku" and level == 0, "Aku Aku refused by the game: back on the waiting list")
  check(Effects.effect_deferred("Aku Aku") and not Effects.effect_deferred("Wumpa Bundle"),
    "...skipped until its retry time (the other waiting effects are not held up)")
  check(mlogs[#mlogs]:find("did not give the mask", 1, true) ~= nil, "...with a log line")
  later[#later]()
  check(flushes == 1, "...the waiting list is run again after " .. Effects.CRASH_RETRY_MS / 1000 .. " s")
  clock = clock + Effects.CRASH_RETRY_MS + 1
  check(not Effects.effect_deferred("Aku Aku"), "...its time has come: tried again")
  refuse = false
  table.remove(ap.pending_effects, 1)
  Effects.run_effect(ap, "Aku Aku")
  check(level == 1 and #ap.pending_effects == 0 and Effects.crash_wait == nil, "...the next try gives the mask")
  check(mlogs[#mlogs]:find("done after 2 tries", 1, true) ~= nil, "...logged with the number of tries")
  -- refused every time: after CRASH_TRIES_PER_LEVEL tries it waits for the next level
  refuse, level, later = true, 0, {}
  for _ = 1, Effects.CRASH_TRIES_PER_LEVEL do
    ap.pending_effects = {}
    Effects.run_effect(ap, "Aku Aku")
  end
  check(Effects.effect_deferred("Aku Aku") and mlogs[#mlogs]:find("waits for the next level", 1, true) ~= nil,
    "...refused " .. Effects.CRASH_TRIES_PER_LEVEL .. " times: waits for the next level")
  Diag.ui_level_gen = 502
  check(not Effects.effect_deferred("Aku Aku"), "...and is tried at the next level")
  -- already at full power: nothing to wait for
  refuse, level, ap.pending_effects = true, 3, {}
  Effects.crash_wait = nil
  Effects.run_effect(ap, "Aku Aku")
  check(#ap.pending_effects == 0, "...Aku Aku at full power: not kept waiting")
  -- Invincibility refused: kept too
  level = 0
  Effects.run_effect(ap, "Invincibility")
  check(ap.pending_effects[1] == "Invincibility", "...Invincibility refused: kept on the list too")
  -- riding a vehicle: the effects on Crash wait until he is the player again; the others run
  pawn = fake_pawn(3)
  pawn.GetClass = function() return { GetFName = function() return { ToString = function() return "BP_Crash_C" end } end } end
  local crash = pawn
  local mount = fake_pawn(4)
  mount.GetClass = function() return { GetFName = function() return { ToString = function() return "BP_BallMount_C" end } end } end
  pawn = mount
  Effects.crash_wait, ap.pending_effects, later = nil, {}, {}
  Effects.run_effect(ap, "Shrink")
  check(mount.scale.X == 1 and ap.pending_effects[1] == "Shrink" and Effects.effect_deferred("Shrink"),
    "riding a vehicle: Shrink does not touch the vehicle, it waits on the list")
  check(mlogs[#mlogs]:find("Crash is not the player right now", 1, true) ~= nil and
    mlogs[#mlogs]:find("BP_BallMount_C", 1, true) ~= nil, "...with a log line naming what the player is")
  check(Effects.effect_deferred("Low Gravity Trap") and not Effects.effect_deferred("Extra Life") and
    not Effects.effect_deferred("Wumpa Bundle"), "...the other effects on Crash wait too; lives and Wumpa do not")
  ap.pending_effects = {}
  level = 2
  Effects.run_effect(ap, "Lose Aku Aku Trap")
  check(level == 2 and ap.pending_effects[1] == "Lose Aku Aku Trap", "...Lose Aku Aku waits too (masks kept)")
  pawn, clock, ap.pending_effects = crash, clock + Effects.CRASH_RETRY_MS + 1, {}
  check(not Effects.effect_deferred("Shrink"), "...its time comes again")
  Effects.run_effect(ap, "Shrink")
  check(crash.scale.X < 1, "...back on Crash: Shrink shrinks Crash")
  local done = false
  for _, m in ipairs(mlogs) do if m:find("Shrink: done after 3 tries", 1, true) then done = true end end
  check(done and Effects.crash_wait == nil, "...logged with the number of tries")
  check(Effects.on_crash(crash) and Effects.on_crash(fake_pawn(5)), "...Crash, or a pawn whose class is unknown: not blocked")
  -- the 10 s are over while he rides: undone once he is off, not forgotten (he stayed small for good)
  later = { later[#later] }
  pawn = mount
  table.remove(later, 1)()
  check(crash.scale.X < 1 and mount.scale.X == 1 and #later == 1 and Effects.timed.size ~= nil,
    "...Shrink ends while he rides: not undone yet, looked at again")
  table.remove(later, 1)()
  pawn = crash
  table.remove(later, 1)()
  check(crash.scale.X == 1 and #later == 0 and Effects.timed.size == nil, "...undone once he is off")
  Effects.run_effect(ap, "Shrink")
  pawn, later = mount, { later[#later] }
  table.remove(later, 1)()
  Diag.ui_level_gen = Diag.ui_level_gen + 1
  table.remove(later, 1)()
  check(#later == 0 and Effects.timed.size == nil and mount.scale.X == 1, "...another level meanwhile: nothing to undo")
  Effects.timed = {}
  Effects.crash_wait, ap.pending_effects, ap.log = nil, {}, o_log
  Diag.now_ms, Diag.ui_level_gen, Diag.flush_effects, ap.save_state = o_now, o_gen, o_flush, o_save
  -- lives
  local lives = 1
  local rules = { IsValid = function() return true end, GetPlayerLives = function() return lives end,
    UpdatePlayerLives = function(_, _, n) lives = lives + n end, UpdateUI = function() end }
  Effects.lives_rules = function() return rules end
  Effects.run_effect(ap, "Lose a Life Trap")
  check(lives == 1, "Lose a Life with 1 life left: skipped (never a game over)")
  lives = 3
  Effects.run_effect(ap, "Lose a Life Trap")
  check(lives == 2, "Lose a Life with 3: 2")
  check(Effects.effect_ready("Shrink") and Effects.effect_ready("Aku Aku") and Effects.effect_ready("Lose a Life Trap"),
    "the new effects are ready when Crash, the masks and the lives are there")
  Effects.player_pawn, ExecuteWithDelay, ExecuteInGameThread, Effects.mask_lib, Effects.lives_rules = o_pp, o_delay, o_game, o_lib, o_lives
  Effects.timed = {}
end

-- the Nitro Countdown (stand-ins for Crash, the crate count and the timers)
do
  local ap = { log = function() end }
  local pawn = { IsValid = function() return true end, GetAddress = function() return 7 end }
  local pc = { IsValid = function() return true end }
  local scored, total = 5, 100
  local gs = { IsValid = function() return true end, GetScoredCrateCount = function() return scored end,
    GetTotalCrateCount = function() return total end }
  local later, kills = {}, 0
  local o = { Effects.player_pawn, ExecuteWithDelay, ExecuteInGameThread, Effects.kill_player, Diag.ap_say, Diag.ui_level_gen }
  Effects.player_pawn = function() return pawn, pc end
  ExecuteWithDelay = function(ms, fn) later[#later + 1] = fn end
  ExecuteInGameThread = function(fn) fn() end
  Effects.kill_player = function() kills = kills + 1; return true end
  Diag.ap_say = function() end
  Diag.ui_level_gen, Diag.feed_level_over, Effects.nitro = 300, false, nil
  test_object("/Test/Level.GameState_1", gs)
  local function fresh() Effects.level_cache = { gen = 300, gamestate = "/Test/Level.GameState_1" } end
  local function tick() local fn = table.remove(later, 1); if fn then fn() end end
  fresh()
  Effects.run_effect(ap, "Nitro Countdown Trap")
  check(Effects.nitro and Effects.nitro.need == 10 and Effects.nitro.left == 30, "Nitro Countdown: break 10 crates in 30 s")
  check(type(Effects.nitro.who) == "string" and Effects.nitro.pawn == nil, "...Crash is not kept as an object")
  scored = 9; tick()
  check(Effects.nitro and Effects.nitro.broken == 4 and Effects.nitro.left == 29, "...4 crates broken, 29 s left")
  Effects.run_effect(ap, "Nitro Countdown Trap")
  check(Effects.nitro.need == 20 and Effects.nitro.left == 30, "...a second one: back to 30 s, 20 crates in all")
  scored = 25; tick()
  check(Effects.nitro == nil and kills == 0, "...20 crates broken in time: defused, no boom")
  -- Crash on a vehicle: the countdown waits, and goes on when he is off it
  do
    local function named(class, address)
      return { IsValid = function() return true end, GetAddress = function() return address end,
        GetClass = function() return { GetFName = function() return { ToString = function() return class end } end } end }
    end
    local shown, o_pawn = {}, pawn
    test_object("/Script/Lava.Default__LavaUIFunctionLibrary", { IsValid = function() return true end,
      HudTimerShow = function(_, _, t) shown[#shown + 1] = "show " .. t end,
      HudTimerHide = function() shown[#shown + 1] = "hide" end, HudTimerUpdateTime = function() end })
    scored, later = 5, {}
    Effects.run_effect(ap, "Nitro Countdown Trap")
    tick()
    pawn = named("BP_CL13389_BallMount_C", 8)
    tick(); tick(); tick()
    check(Effects.nitro and Effects.nitro.left == 29 and kills == 0 and table.concat(shown, ", ") == "show 30.0, hide",
      "Nitro while riding: the time stands still, the timer is hidden once (" .. table.concat(shown, ", ") .. ")")
    scored = 9; tick()
    check(Effects.nitro.broken == 4, "...crates broken meanwhile count")
    pawn = named("BP_Crash_C", 9)
    tick()
    check(Effects.nitro and Effects.nitro.left == 28 and shown[#shown] == "show 29.0", "...off it: it goes on, shown again")
    pawn = named("BP_Crash_C", 10)
    tick()
    check(Effects.nitro == nil and kills == 0, "...another Crash without a ride (a new screen): stopped, as before")
    pawn, later = o_pawn, {}
    test_objects["/Script/Lava.Default__LavaUIFunctionLibrary"] = nil
  end
  -- a second one never asks for more crates than the level still has
  scored, total = 85, 100; later = {}
  Effects.run_effect(ap, "Nitro Countdown Trap")
  Effects.run_effect(ap, "Nitro Countdown Trap")
  check(Effects.nitro.need == 15, "a second one with 15 crates left: 15 in all, not 20")
  later = {}; ap.pending_effects = nil; Effects.nitro = nil
  scored, total = 90, 100
  Effects.run_effect(ap, "Nitro Countdown Trap")
  Effects.nitro.left = 12
  Effects.run_effect(ap, "Nitro Countdown Trap")
  check(Effects.nitro.need == 10 and Effects.nitro.left == 12 and ap.pending_effects and ap.pending_effects[1] == "Nitro Countdown Trap",
    "...none to spare: the running one carries on as it was, the new one waits for the next level")
  ap.pending_effects, Effects.nitro_defer_gen, Effects.nitro = nil, nil, nil
  scored, total = 25, 100; later = {}
  -- readiness: Nitro waits for the crate count, Low Gravity for the movement part
  do
    local o_cache = Effects.level_cache
    Effects.level_cache = { gen = 300 }
    local o_ffo = FindFirstOf
    FindFirstOf = function(c) if c == "LavaGameState" then return nil end return o_ffo(c) end
    check(not Effects.effect_ready("Nitro Countdown Trap"), "Nitro Countdown waits while there is no crate count (not skipped)")
    FindFirstOf = o_ffo
    Effects.level_cache = o_cache
    local mv = pawn.CharacterMovement
    pawn.CharacterMovement = nil
    check(not Effects.effect_ready("Low Gravity Trap"), "Low Gravity waits while Crash has no movement part")
    pawn.CharacterMovement = mv
  end
  -- time runs out
  later = {}
  Effects.run_effect(ap, "Nitro Countdown Trap")
  for _ = 1, 30 do tick() end
  check(Effects.nitro == nil and kills == 1, "time is up: boom (Nitro)")
  -- the level changes while it runs
  later = {}
  Effects.run_effect(ap, "Nitro Countdown Trap")
  Diag.ui_level_gen = 301; fresh(); Effects.level_cache.gen = 301
  tick()
  check(Effects.nitro == nil and kills == 1, "a new level while it runs: stopped, no boom")
  -- Crash dies anyway (the game's death hook): stopped at once, and the feed says so
  Diag.ui_level_gen = 300; fresh(); later = {}
  local said = {}
  Diag.ap_say = function(text) said[#said + 1] = text end
  Effects.run_effect(ap, "Nitro Countdown Trap")
  Diag.tt_active = true
  local death = hooks["/Script/Lava.ObjectRules_PlayerDeaths:OnPlayerDied"]
  if death then death({}) end
  check(death ~= nil and Effects.nitro == nil and kills == 1, "Crash dies anyway: stopped at once")
  check(said[#said] == "Nitro stopped: Crash died", "...the feed says it was stopped")
  check(Diag.tt_active == false, "dying cancels a time trial: the next Nitro Countdown uses the timer again")
  Diag.ap_say = function() end
  -- (the backup: a death the hook missed is still seen on the next second)
  later = {}
  Effects.run_effect(ap, "Nitro Countdown Trap")
  Diag.death_count = (Diag.death_count or 0) + 1
  tick()
  check(Effects.nitro == nil and kills == 1, "a death seen on the next second: stopped too")
  -- a time trial: the countdown is text in the feed, the game's clock is never touched
  do
    local says, timer_calls = {}, 0
    local o_tt, o_sfo, o_rules = Effects.in_time_trial, StaticFindObject, Effects.level_rules
    Effects.in_time_trial = function() return true end
    -- the time trial rules: their frozen time grows as crates are broken
    local frozen, rule_lookups = 0, 0
    local ta = test_object("/Test/Level.TimeAttack_1",
      { IsValid = function() return true end, GetTotalTimeTrialPauseTime = function() return frozen end })
    Effects.level_rules = function(_, class)
      if class == "ObjectRules_TimeAttack" then rule_lookups = rule_lookups + 1; return ta end
      return o_rules(_, class)
    end
    StaticFindObject = function(path)
      if path:find("LavaUIFunctionLibrary", 1, true) then
        timer_calls = timer_calls + 1
        return { IsValid = function() return true end }
      end
      return o_sfo(path)
    end
    Diag.ap_say = function(text) says[#says + 1] = text end
    later = {}; Effects.nitro = nil
    Effects.run_effect(ap, "Nitro Countdown Trap")
    check(Effects.nitro and Effects.nitro.time_trial == true, "time trial: the countdown knows it is in a time trial")
    for _ = 1, 5 do tick() end
    check(timer_calls == 0, "...the game's timer (the time trial clock) is never touched")
    check(says[#says] == "Nitro! 25 s, 10 s of freeze to go", "...every 5 s a feed line says the time and freeze left")
    for _ = 1, 25 do tick() end
    check(Effects.nitro == nil and kills == 2 and timer_calls == 0, "...time up: boom, still without touching the clock")
    check(rule_lookups == 1, "...the time trial rules are found once, not every second (no lag)")
    -- the time trial rules not found when it starts, 7 s already frozen: the
    -- first read is the start, so those 7 s do not count
    do
      local o_lr = Effects.level_rules
      Effects.level_rules = function() return nil end
      later = {}; frozen = 7
      Effects.run_effect(ap, "Nitro Countdown Trap")
      check(Effects.nitro.freeze_start == nil, "time trial rules not found yet: no start value")
      Effects.level_rules = o_lr
      for _ = 1, 5 do tick() end
      check(Effects.nitro and Effects.nitro.freeze_start == 7 and Effects.nitro.frozen == 0,
        "...the first read (7 s) is the start, the time frozen before the trap does not count")
      Effects.nitro = nil; later = {}; frozen = 0
    end
    -- crates freeze the clock: 10 s of freeze defuses it
    later = {}; says = {}
    Effects.run_effect(ap, "Nitro Countdown Trap")
    frozen = 3; tick()
    check(Effects.nitro and Effects.nitro.frozen == 3, "time trial: 3 s frozen by crates counts")
    Effects.run_effect(ap, "Nitro Countdown Trap")
    check(Effects.nitro.freeze_need == 20 and says[#says] == "Another Nitro! 17 s of freeze to go, 30 seconds",
      "...a second one: 10 s more freeze needed")
    frozen = 23; tick()
    check(Effects.nitro == nil and kills == 2 and says[#says] == "Nitro defused!", "...20 s frozen: defused, no boom")
    -- the clock picked up while a countdown runs on the timer: it moves to the feed at once
    Effects.in_time_trial = o_tt
    Diag.tt_active = false; later = {}; says = {}
    Effects.run_effect(ap, "Nitro Countdown Trap")
    check(Effects.nitro and not Effects.nitro.time_trial and timer_calls > 0, "a normal run: the countdown uses the timer")
    tick()
    local calls_before = timer_calls
    Diag.tt_active = true
    tick()
    check(Effects.nitro.time_trial == true and timer_calls == calls_before,
      "...the time trial clock picked up: it moves to the feed and stops touching the timer")
    check(says[#says] == "Nitro! 29 s, 10 s of freeze to go", "...and the feed says the time left at once")
    for _ = 1, 30 do tick() end
    check(Effects.nitro == nil and kills == 3 and timer_calls == calls_before, "...time up: boom, the clock left alone")
    Diag.tt_active = false
    StaticFindObject, Effects.level_rules = o_sfo, o_rules
    Diag.ap_say = function() end
  end
  -- no crates left
  scored, total = 100, 100; later = {}
  Effects.run_effect(ap, "Nitro Countdown Trap")
  check(Effects.nitro == nil and #later == 0, "no crates left in the level: no countdown here")
  check(ap.pending_effects and ap.pending_effects[1] == "Nitro Countdown Trap" and Effects.effect_deferred("Nitro Countdown Trap"),
    "...it goes back on the list and waits for another level (polish: not wasted)")
  -- the list runs the effects behind it now and keeps the Nitro for the next level
  do
    local ran = {}
    local o_in, o_ready, o_run = Effects.in_level, Effects.effect_ready, Effects.run_effect
    Effects.in_level = function() return true end
    Effects.effect_ready = function() return true end
    Effects.run_effect = function(_, name) ran[#ran + 1] = name end
    ap.pending_effects = { "Nitro Countdown Trap", "Wumpa Bundle" }
    later = {}; Effects.flushing = false
    Diag.flush_effects(ap)
    while #later > 0 do tick() end
    check(ran[1] == "Wumpa Bundle" and #ran == 1 and ap.pending_effects[1] == "Nitro Countdown Trap",
      "...the effects behind it still run in this level; the Nitro stays on the list")
    Diag.ui_level_gen = 302
    check(not Effects.effect_deferred("Nitro Countdown Trap"), "...and runs again at the next level")
    Diag.ui_level_gen = 300
    Effects.in_level, Effects.effect_ready, Effects.run_effect = o_in, o_ready, o_run
    ap.pending_effects, Effects.nitro_defer_gen, Effects.flushing = nil, nil, false
  end
  -- feed lines when an effect does nothing, ends, or waits
  do
    local said = {}
    Diag.ap_say = function(text) said[#said + 1] = text end
    check(Effects.effect_label("Low Gravity Trap") == "Low Gravity" and Effects.effect_label("Shrink") == "Shrink",
      "feed names drop ' Trap'")
    Effects.effect_say("Low Gravity wore off")
    check(said[#said] == "Low Gravity wore off", "effect_say writes to the feed")
    Diag.ap_say = function() end
  end
  Effects.player_pawn, ExecuteWithDelay, ExecuteInGameThread, Effects.kill_player, Diag.ap_say, Diag.ui_level_gen = o[1], o[2], o[3], o[4], o[5], o[6]
  Effects.level_cache, Effects.nitro = { gen = -1 }, nil
end

-- N. Sane Relics as a lock kind: the map counts and shows them
do
  local ap = Diag.AP
  local o_slot, o_rec = ap.slot, ap.received
  ap.slot = { locks = { ["2-1"] = { nsane = 2 } }, shuffle_masks = false, shuffle_characters = false,
    dimension_passes = 0 }
  ap.received = { pass = {}, mask = {}, character = {}, counts = { nsane = 1 } }
  check(Diag.is_node_locked("2-1", "2-1"), "an N. Sane Relic lock: 1 of 2 received = locked")
  Diag.lock_message("2-1", "2-1")
  check(Diag.cur_lock_top:find('1/2 <img id="Nsane"/>', 1, true) ~= nil, "...the panel says 1/2 with the N. Sane icon")
  ap.received.counts.nsane = 2
  check(not Diag.is_node_locked("2-1", "2-1"), "...and 2 of 2 opens it")
  ap.slot, ap.received = o_slot, o_rec
end
-- progressive passes open dimensions in the seed's order; the final boss opens with keys alone
do
  local ap = Diag.AP
  local o_slot, o_rec, o_log = ap.slot, ap.received, ap.log
  local names = Diag.dim_names
  -- the seed's order: Cortex Island (10) first, then The Hazardous Wastes (2), then the rest
  local order = { names[10], names[2] }
  for d = 3, 9 do order[#order + 1] = names[d] end
  ap.slot = { dimension_order = order, dimension_passes = 1, final_boss_keys = { in_seed = 8, needed = 4 },
    locks = { ["2-1"] = { nvgems = 3 }, ["2-2"] = { anygems = 2 }, ["2-3"] = { sapphire = 1 }, ["2-3B"] = { gold = 2 } },
    shuffle_masks = false, shuffle_characters = false }
  ap.received = { pass = {}, mask = {}, character = {}, progpass = 0, bosskeys = 0, counts = {} }
  check(not Diag.dim_locked(1) and Diag.dim_locked(10) and Diag.dim_locked(2), "0 passes: only N. Sanity Island is open")
  Diag.lock_message("10-1", "10-1")
  check(Diag.cur_lock_top == "Requires: 0/1 Dimension Passes", "...Cortex Island's node says 0/1 Dimension Passes")
  Diag.lock_message("2-1", "2-1")
  check(Diag.cur_lock_top == "Requires: 0/2 Dimension Passes", "...The Hazardous Wastes' node says 0/2 (it is 2nd)")
  ap.received.progpass = 1
  check(not Diag.dim_locked(10) and Diag.dim_locked(2), "1 pass: the seed's 1st dimension opens (Cortex Island), not the 2nd")
  ap.received.progpass = 2
  check(not Diag.dim_locked(2) and Diag.dim_locked(3), "2 passes: the 2nd opens too, the 3rd stays locked")
  ap.slot.dimension_passes = 0
  check(not Diag.dim_locked(9), "dimensions 'open': no dimension is locked")
  ap.slot.dimension_passes = 1
  ap.received.progpass = 0
  -- the final boss: never dimension locked, only keys
  check(Diag.is_node_locked("10-BOSS", "10-BOSS"), "final boss with 0 keys: locked")
  Diag.lock_message("10-BOSS", "10-BOSS")
  check(Diag.cur_lock_top == "Requires: 0/4 Final Boss Keys",
    "...says 0/4 Final Boss Keys (not the dimension pass: " .. tostring(Diag.cur_lock_top) .. ")")
  ap.received.bosskeys = 4
  check(not Diag.is_node_locked("10-BOSS", "10-BOSS") and Diag.dim_locked(10),
    "4 keys: the final boss opens even with its dimension still locked")
  local said
  ap.log = function(t) said = t end
  Locks.progress_logged = nil
  Diag.log_progress(ap)
  check(said and said:find("passes 0 (open: " .. names[1] .. ")", 1, true) and said:find("keys 4/4 (final boss OPEN)", 1, true),
    "the [progress] log line says the passes, open dimensions and keys: " .. tostring(said))
  said = nil
  Diag.log_progress(ap)
  check(said == nil, "...and is not repeated while nothing changed")
  -- the new lock kinds count and show
  ap.received.progpass = 9
  ap.received.counts = { nvgems = 2, anygems = 1, sapphire = 0, gold = 2 }
  check(Diag.is_node_locked("2-1", "2-1") and Diag.is_node_locked("2-2", "2-2") and Diag.is_node_locked("2-3", "2-3")
    and not Diag.is_node_locked("2-3B", "2-3B"), "N. Verted gem / any gem / Sapphire / Gold locks count their own kind")
  Diag.lock_message("2-1", "2-1")
  check(Diag.cur_lock_top:find('2/3 <img id="GemNverted"/>', 1, true) ~= nil, "...N. Verted gems: 2/3 with the N. Verted gem icon")
  Diag.lock_message("2-2", "2-2")
  check(Diag.cur_lock_top:find('1/2 <img id="Gem"/>/<img id="GemNverted"/>', 1, true) ~= nil, "...any gem: both gem icons")
  Diag.lock_message("2-3", "2-3")
  check(Diag.cur_lock_top:find('0/1 <img id="RelicT1"/>', 1, true) ~= nil, "...Sapphire: the Sapphire relic icon")
  -- the tracker's Passes row keeps STORY order; a portrait is white once its dimension is open
  ap.received.progpass = 2  -- opens the seed's 1st and 2nd: Cortex Island and The Hazardous Wastes
  local rows = Items.current_rows(ap)
  local seen, white = {}, {}
  for _, r in ipairs(rows) do
    for _, seg in ipairs(r) do
      if seg.pic and seg.pic:match("^pass:") then
        seen[#seen + 1] = seg.pic:sub(6)
        if seg.owned then white[#white + 1] = seg.pic:sub(6) end
      end
    end
  end
  check(#seen == 9 and seen[1] == names[2] and seen[9] == names[10],
    "tracker: the 9 passes in story order, no Final Boss portrait (" .. table.concat(seen, ", ") .. ")")
  check(#white == 2 and white[1] == names[2] and white[2] == names[10],
    "...only the open dimensions are white: " .. table.concat(white, ", "))
  check(Items.summary_text(ap) == "Progression: Triple Spin no, keys 4/4; Passes: 2 of 9 open",
    "the [items] log line: " .. tostring(Items.summary_text(ap)))
  ap.slot.dimension_passes = 0
  rows = Items.current_rows(ap)
  local any = false
  for _, r in ipairs(rows) do
    for _, seg in ipairs(r) do if seg.pic and seg.pic:match("^pass:") then any = true end end
  end
  check(not any, "...no passes row when every dimension is open")
  ap.received.counts = { gems = 1, nvgems = 2, anygems = 3 }
  check(Locks.counts_now().gems == 1, "gem locks count normal gems only (N. Verted gems are their own kind)")
  ap.slot, ap.received, ap.log = o_slot, o_rec, o_log
end
-- N. Verted and the triple spin follow their items
do
  local ap = Diag.AP
  local o_slot, o_rec = ap.slot, ap.received
  ap.slot = nil
  check(Locks.nverted_wanted_row() == nil and Locks.triple_spin_wanted() == nil, "no seed: the game's own N. Verted and triple spin")
  ap.slot = { include_nverted = false }
  ap.received = { pass = {}, mask = {}, character = {}, counts = {} }
  Locks.nverted_enabled = false
  check(Locks.nverted_wanted_row() == "AP_NVerted_Off", "N. Verted checks off: N. Verted blocked")
  Locks.nverted_enabled = true
  check(Locks.nverted_wanted_row() == "AP_NVerted_Off", "N. Verted on, no N. Brio's Potion yet: still blocked")
  ap.received.nvunlock = true
  check(Locks.nverted_wanted_row() == "1-1", "...N. Brio's Potion opens it")
  check(Locks.triple_spin_wanted() == false, "Triple Spin not received: the triple spin is taken out")
  ap.received.triplespin = true
  check(Locks.triple_spin_wanted() == true, "...received: it is turned on")
  -- the items panel's Unlocks row, and the level panel's N. Verted requirement
  do
    local slot = { include_nverted = true }
    local row = Items.unlock_row(slot, { triplespin = true })
    check(row and row[1][2] == "Progression: " and row[2][2] == "Triple Spin" and row[2][1] == "white"
      and row[2].pic == "unlock:Triple Spin", "items panel: Progression row with the Triple Spin (Aku Aku picture)")
    check(row[4][2] == "N. Brio's Potion" and row[4].owned == false and row[4].pic == "unlock:N. Brio's Potion",
      "...and N. Brio's Potion (Wumpa Berry picture; owner moved it back from the passes)")
    check(#Items.unlock_row({}, {}) == 2, "...N. Brio's Potion only with N. Verted checks on")
    -- "Progression" with the keys as a picture and a count
    local b2 = { include_nverted = true, final_boss_keys = { in_seed = 8, needed = 4 } }
    row = Items.unlock_row(b2, { triplespin = true, bosskeys = 2 })
    check(row[1][2] == "Progression: " and row[6][2] == "2/4 " and row[6][1] == "grey"
      and row[7].pic == "key:Final Boss Key" and row[7].owned == false,
      "items panel: Progression row ends with the keys: 2/4 then the key picture (owner: count first)")
    row = Items.unlock_row(b2, { bosskeys = 5 })
    check(row[7].owned == true and row[6][2] == "5/4 " and row[6][1] == "white", "...white once there are enough keys")
    row = Items.unlock_row({ final_boss_keys = { needed = 3 } }, {})
    check(row and row[1][2] == "Progression: " and row[2][2] == "Triple Spin" and row[4][2] == "0/3 ",
      "...without N. Verted: Triple Spin, then the keys")
    check(Items.key_tex["Final Boss Key"]:find("UI_Map_Icon_Boss_Neo2", 1, true) ~= nil,
      "...the key picture is the final boss's map icon (owner's pick A)")
    ap.slot = {}
    ap.received = { pass = {}, mask = {}, character = {}, counts = {} }
    Locks.nverted_enabled = true
    check(Diag.nverted_needs_unlock() == true, "level panel: N. Verted closed without its item")
    ap.received.nvunlock = true
    check(Diag.nverted_needs_unlock() == false, "...and not once received")
    local o_state = Diag.check_state
    Diag.check_state = function(_, ck) return ck[1] == "n3" and "todo" or "done" end
    check(Panel.level_has_nverted_todo("1-1"), "...a level with an N. Verted gem to do shows the requirement")
    Diag.check_state = function(_, ck) return ck[1] == "g3" and "todo" or "done" end
    check(not Panel.level_has_nverted_todo("1-1"), "...a level with only normal checks left does not")
    Diag.check_state = o_state
    -- (N. Verted closed = its checks show "off", so the requirement must look past that)
    local o_unl = Locks.nverted_unlocked
    Locks.nverted_unlocked = function() return false end
    check(Diag.check_state("1-1", Diag.check_kind.nvclear) == "off" and Diag.check_state("1-1", Diag.check_kind.nvclear, true) == "todo",
      "...N. Verted closed: its checks show off, but the requirement still sees the one to do")
    check(Panel.level_has_nverted_todo("1-1"), "...so Rude Awakening says Requires: N. Verted Pass")
    Locks.nverted_unlocked = o_unl
  end
  -- Platinum / Developer are not checks until the Triple Spin arrives ("Requires: Triple Spin")
  do
    local o_enabled, o_nv = Diag.relic_enabled, Locks.nverted_enabled
    Diag.relic_enabled = { true, true, true, true }
    Locks.nverted_enabled = false
    ap.slot = {}
    ap.received = { pass = {}, mask = {}, character = {}, counts = {} }
    local r3, r4, r2 = Diag.check_kind.r3, Diag.check_kind.r4, Diag.check_kind.r2
    check(Diag.check_state("1-1", r3) == "off" and Diag.check_state("1-1", r4) == "off",
      "triple spin: no Triple Spin yet, Platinum and Developer are not shown as checks")
    check(Diag.check_state("1-1", r2) == "todo", "...Gold still is")
    check(Diag.check_state("1-1", r3, true) == "todo", "...but the requirement looks past it")
    check(Panel.level_requires("1-1") == "Triple Spin", "...so the level panel says Requires: Triple Spin")
    check(Panel.level_requires("2-BOSS") == nil, "...not on a boss (no time trial there)")
    Locks.nverted_enabled = true
    local o_unl = Locks.nverted_unlocked
    Locks.nverted_unlocked = function() return false end
    check(Panel.level_requires("1-1") == "N. Brio's Potion, Triple Spin", "...both missing items in one line")
    Locks.nverted_unlocked = o_unl
    ap.received.triplespin = true
    ap.received.nvunlock = true
    check(Diag.check_state("1-1", r3) == "todo" and Diag.check_state("1-1", r4) == "todo",
      "...once the Triple Spin arrives they are checks again")
    check(Panel.level_requires("1-1") == nil, "...and nothing is required")
    Diag.relic_enabled, Locks.nverted_enabled = o_enabled, o_nv
  end
  -- a triple spin change that did not happen is tried again
  do
    local status, fail_next = false, true
    local sm = { IsValid = function() return true end,
      GetTripleSpinUnlockStatus = function() return status end,
      SetTripleSpinUnlockStatus = function(_, v) if fail_next then fail_next = false; error("busy") end status = v end }
    -- (in the game the value reads back unchanged right after a change that worked: the check must not depend on it)
    local o_cache, o_gen, o_log = Effects.level_cache, Diag.ui_level_gen, ap.log
    Diag.ui_level_gen = 900
    local o_sm = Diag.save_manager
    Diag.save_manager = function() return sm end
    ap.log = function() end
    ap.slot = {}
    ap.received = { pass = {}, mask = {}, character = {}, counts = {}, triplespin = true }
    Locks.triple_spin_done = nil
    Diag.apply_triple_spin(ap)
    check(status == false and Locks.triple_spin_done == nil, "triple spin: the change failed, so it is not marked done")
    Diag.apply_triple_spin(ap)
    check(status == true and Locks.triple_spin_done ~= nil, "...the next check tries again and it works")
    Effects.level_cache, Diag.ui_level_gen, ap.log, Locks.triple_spin_done = o_cache, o_gen, o_log, nil
    Diag.save_manager = o_sm
  end
  -- the save manager is found by a search once, then looked up by its NAME (never kept itself:
  -- keeping it crashed the game when leaving a level); forgotten at the main menu
  do
    local o_first, o_path = FindFirstOf, Diag.save_mgr_path
    local searches = 0
    local sm1 = test_object("/Game/Save.LavaSaveManager_1", { IsValid = function() return true end })
    FindFirstOf = function(cls) if cls == "LavaSaveManager" then searches = searches + 1; return sm1 end end
    Diag.save_mgr_path = nil
    check(Diag.save_manager() == sm1 and Diag.save_manager() == sm1 and searches == 1,
      "save manager: one search, then looked up by name (no second search)")
    check(Diag.save_mgr_path == "/Game/Save.LavaSaveManager_1" and Diag.save_mgr == nil,
      "...only its name is kept, never the object")
    Diag.save_may_change({ log = function() end })
    check(Diag.save_manager() == sm1 and searches == 2, "...the main menu (another save may load): searched again")
    -- the game deletes it: the name finds nothing, the old object is never touched
    test_objects["/Game/Save.LavaSaveManager_1"] = nil
    sm1.IsValid = function() error("a deleted object was read") end
    FindFirstOf = function() searches = searches + 1; return nil end
    local ok, r = pcall(Diag.save_manager)
    check(ok and r == nil and searches == 3 and Diag.save_mgr_path == nil,
      "...deleted by the game: the name finds nothing, the old object is never read")
    FindFirstOf, Diag.save_mgr_path = o_first, o_path
  end
  -- the level panel's "Items:" line names the unlock items
  do
    local o_server, o_state = ap.server, Diag.check_state
    Diag.check_state = function() return "todo" end
    local idx = Diag.level_index_by_norm[require("util").norm_name(Diag.key_to_name["1-1"])]
    local base = require("generated_data").location_base
    ap.server = { scouts = { [base + idx * 100 + 0] = { own = true, item = 4940061 },
                             [base + idx * 100 + 30] = { own = true, item = 4940060 } } }
    local txt = Panel.items_summary("1-1") or ""
    check(txt:find('<img id="BERRY"/>', 1, true) and txt:find("Triple Spin", 1, true) and not txt:find("Item", 1, true),
      "level panel Items: the N. Verted Pass (Wumpa Berry) and the Triple Spin, not 'Item' (" .. txt .. ")")
    ap.server, Diag.check_state = o_server, o_state
  end
  -- a feed line when the item arrives while playing, not at every game start
  local said = {}
  local o_say = Diag.ap_say
  Diag.ap_say = function(text) said[#said + 1] = text end
  Locks.items_seen = nil
  check(not Locks.item_arrival_say("triplespin", true, "Triple Spin unlocked!"), "an item already there at the start: no message")
  Locks.items_seen = nil
  Locks.item_arrival_say("triplespin", false, "Triple Spin unlocked!")
  check(Locks.item_arrival_say("triplespin", true, "Triple Spin unlocked!") and said[#said] == "Triple Spin unlocked!",
    "...received while playing: 'Triple Spin unlocked!'")
  check(not Locks.item_arrival_say("triplespin", true, "Triple Spin unlocked!"), "...said only once")
  Diag.ap_say, Locks.items_seen = o_say, nil
  ap.slot, ap.received = o_slot, o_rec
end
-- the finish line is kept by name; once the game deletes it, nothing of it is read
do
  local lap = { log = function() end }
  test_object("/Test/Level.LevelEnd_1", { IsValid = function() return true end, LevelEnded = false })
  do -- the level's tape: noted by name when the game makes it, never searched for
    local R, made = require("level_results"), notify["/Script/Lava.LavaFlashbackCollectible"]
    local state, sent, o_all, searched, o_tapes = 0, {}, FindAllOf, false, Diag.tapes
    FindAllOf = function() searched = true; return {} end
    local ap = { slot = {}, log = function() end, check_tape = function(n) sent[#sent + 1] = n end }
    Diag.tapes = {}
    local tape = { IsValid = function() return true end, GetCurrentFlashbackCollectibleState = function() return state end }
    test_object("/L1/Maps/L1.L1:PersistentLevel.Tape_1", tape)
    made({ GetFullName = function() return "BP_Tape_C /Game/Tape.Default__BP_Tape_C" end })
    check(next(Diag.tapes) == nil, "tape: the class's own template is not a tape")
    made(tape)
    table.remove(delayed)()
    R.level_tape(ap, "Booty Calls")
    check(#sent == 0, "...not collected: nothing sent")
    state = 2
    R.level_tape(ap, "Booty Calls")
    check(sent[1] == "Booty Calls" and not searched, "...collected in this run: sent, without a search")
    made(tape) -- (played again, collected before)
    table.remove(delayed)()
    R.level_tape(ap, "Booty Calls")
    check(#sent == 1, "...already collected at the level start: not sent")
    made(tape)
    test_objects["/L1/Maps/L1.L1:PersistentLevel.Tape_1"] = nil
    tape.IsValid = function() error("a deleted tape was asked something") end
    check(pcall(table.remove(delayed)) and pcall(R.level_tape, ap, "Booty Calls") and #sent == 1,
      "...deleted before the 4 s are over: not touched")
    Diag.ui_game_flow_created({ GetClass = function() return { GetFName = function() return
      { ToString = function() return "BP_GameFlow_MapCrash_C" end } end } end })
    check(next(Diag.tapes) == nil, "...the map forgets the old level's tapes")
    FindAllOf, Diag.tapes = o_all, o_tapes
  end
  Diag.level_end_path, Diag.level_end_reported = "/Test/Level.LevelEnd_1", false
  check(pcall(Diag.poll_level_end, lap) and Diag.level_end_path ~= nil, "finish line: read by its name while it exists")
  test_objects["/Test/Level.LevelEnd_1"] = nil -- Quit to Map: the game deletes it
  check(pcall(Diag.poll_level_end, lap) and Diag.level_end_path == nil, "...deleted: not found, nothing read, forgotten")
  Diag.level_end_path = "/Test/Level.LevelEnd_1"
  Diag.ui_game_flow_created({ GetClass = function() return { GetFName = function() return { ToString = function() return "BP_GameFlow_MapCrash_C" end } end } end })
  check(Diag.level_end_path == nil, "...and the map forgets the old level's finish line")
end
-- from Enter on an open level the mod leaves the map alone
do
  local logs, later2 = {}, {}
  local o_delay, o_gt, o_gf = ExecuteWithDelay, ExecuteInGameThread, Diag.gameflow_path
  ExecuteWithDelay = function(ms, fn) later2[#later2 + 1] = fn end
  ExecuteInGameThread = function(fn) fn() end
  test_object("/Map/Flow", { IsValid = function() return true end })
  Diag.gameflow_path = "/Map/Flow" -- (the map's game flow, by name)
  local ap2 = { log = function(t) logs[#logs + 1] = t end }
  check(Diag.on_map(), "leaving the map: on the map before Enter")
  Diag.feed_host = { kind = "map", overlay = { IsValid = function() return true end } }
  Map.leaving_map_start(ap2)
  check(not Diag.on_map() and logs[#logs]:find("leaves the map alone", 1, true), "...after Enter: not on the map any more")
  Feed.on = true
  Diag.feed_msgs = Diag.feed_msgs or {}
  pcall(Feed.tick, ap2)
  check(Diag.feed_host == nil, "...the feed lets go of the map screen without touching it")
  Diag.map_ready(ap2)
  check(logs[#logs]:find("map set-up skipped", 1, true), "...the map set-up is skipped")
  local o_now = Diag.now_ms
  local t = Diag.leaving_map
  Diag.now_ms = function() return t + Map.LEAVING_MAP_MS end
  later2[1]()
  check(Diag.leaving_map == nil and Diag.on_map(), "...no level loaded within 10 s: back on the map")
  Diag.now_ms = o_now
  ExecuteWithDelay, ExecuteInGameThread, Diag.gameflow_path = o_delay, o_gt, o_gf
  test_objects["/Map/Flow"] = nil
  Diag.feed_host, Feed.on, Diag.leaving_map = nil, nil, nil
end
check(Diag.dim_names[3] == "Salty Wharf" and #Diag.dim_names == 10, "dimension names come from generated_data.lua")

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

-- ---------------------------------------------------------------- collected-items panel (ui_items.lua)
local have = { mask = { Akano = true }, character = {}, pass = { ["Salty Wharf"] = true } }
local rows = Items.rows(function(k, n) return have[k][n] == true end, function(k) return k ~= "character" end)
local function row_text(r) local t = {} for _, s in ipairs(r) do t[#t + 1] = s[1] .. ":" .. s[2] end return table.concat(t, "|") end
check(row_text(rows[1]):find("white:Akano", 1, true) and row_text(rows[1]):find("grey:Lani-Loli", 1, true),
  "items panel: masks you have are white, missing ones grey")
check(not row_text(rows[2]):find("Tawna", 1, true), "items panel: a kind that is not shuffled is not listed")
local all = ""
for i = 2, #rows do all = all .. row_text(rows[i]) .. "\n" end
check(all:find("white:Salty Wharf", 1, true) and all:find("grey:Cortex Island", 1, true)
  and not all:find("Final Boss", 1, true) and #rows == 6,
  "items panel: 9 passes in rows of 2 (white = have), no Final Boss portrait, " .. #rows .. " rows in all")
local saved_tex = Items.tex
Items.tex = { Akano = {} } -- pretend the Akano picture was found
local pic_h, text_h = Items.row_height(rows[1]), Items.row_height(rows[2])
Items.tex = saved_tex
check(pic_h == Items.icon_size + Items.row_gap and text_h == Items.line_h,
  "items panel: a row of pictures is taller than a text row (" .. pic_h .. " vs " .. text_h .. ")")
local prow = Items.rows(function(k, n) return have[k][n] == true end, function(k) return k == "pass" end, 5)
check(#prow == 2 and prow[1][2].pic == "pass:The Hazardous Wastes" and prow[2][#prow[2]].pic == "pass:Cortex Island",
  "items panel: pass pictures go 5 per row (" .. #prow .. " rows), story order, Cortex Island last")
for _, row in ipairs(prow) do for _, seg in ipairs(row) do
  if seg.pic then check(Items.pass_tex[seg.pic:sub(6)] ~= nil, "items panel: a picture for pass " .. seg.pic:sub(6)) end
end end
Items.tex = { Akano = {} }
Diag.items_new_screen()
check(Items.tex == nil, "items panel: a new map screen forgets the pictures (they may be freed after a level)")
local old_on_map = Diag.on_map
Diag.on_map = function() return false end
Items.tex = { Akano = {} }
Diag.items_tick({ slot = {}, received = {} }, 0)
check(Items.tex == nil, "items panel: off the map the pictures are forgotten too")
Diag.on_map = old_on_map
-- the map-return freeze: pictures are loaded a few per step, and the panel is drawn a few rows
-- per step, never all in one frame
do
  local o_load, loads = LoadAsset, 0
  LoadAsset = function(path) loads = loads + 1; return { IsValid = function() return true end } end
  local lines = {}
  local ap = { log = function(m) lines[#lines + 1] = m end }
  Items.tex, Items.tex_job = nil, nil
  local steps, per_step_max = 0, 0
  repeat
    local before = loads
    local done = Items.load_textures_step(ap, 2)
    steps = steps + 1
    per_step_max = math.max(per_step_max, loads - before)
  until done or steps > 50
  check(per_step_max == 2 and steps > 1 and Items.tex and Items.tex.Akano ~= nil
    and lines[#lines]:find("in " .. steps .. " steps", 1, true),
    "items panel: pictures loaded 2 per step (" .. steps .. " steps), all found in the end")
  LoadAsset = o_load
  -- drawing: two rows per step
  local o_host = Diag.items_host
  local drawn = 0
  local fake = { IsValid = function() return true end, AddChildToOverlay = function() drawn = drawn + 1
    return { IsValid = function() return true end, SetHorizontalAlignment = function() end,
      SetVerticalAlignment = function() end, SetPadding = function() end } end }
  Diag.items_host = { overlay = fake, tree = fake }
  Items.render(ap, { {}, {}, {}, {}, {} })
  local first = drawn
  local guard = 0
  while Items.draw and guard < 10 do Items.draw_step(ap); guard = guard + 1 end
  check(Items.draw == nil and lines[#lines - 1]:find("panel drawn: 5 rows", 1, true) or
    lines[#lines]:find("panel drawn: 5 rows", 1, true),
    "items panel: drawn over steps (" .. (guard + 1) .. " steps for 5 rows), then logged")
  Diag.items_host, Items.tex = o_host, nil
end
-- a status change redraws only the status lines, a change in what you own the whole panel
do
  local full, status_only = 0, 0
  local o_render, o_srender, o_rows, o_onmap = Items.render, Items.status_render, Items.current_rows, Diag.on_map
  local o_host, o_srow, o_hrow = Diag.items_host, Diag.status_row, Diag.status_hint_row
  Items.render = function() full = full + 1 end
  Items.status_render = function() status_only = status_only + 1; Items.status_sig = "drawn" end
  Diag.on_map = function() return true end
  local owned = { { { "white", "Akano" } } }
  Items.current_rows = function() return owned end
  Diag.items_host = { overlay = { IsValid = function() return true end } }
  Items.sig, Items.status_sig = nil, nil
  Diag.status_row = { { "orange", "Archipelago: " }, { "green", "Connected" } }
  Diag.items_tick({}, 0)
  check(full == 1, "items panel: first tick draws the whole panel")
  Items.status_sig = "drawn"
  Diag.status_row = { { "orange", "Archipelago: " }, { "red", "Offline" } }
  Diag.items_tick({}, 0)
  check(full == 1 and status_only == 1, "items panel: a status change redraws only the status lines")
  owned = { { { "white", "Akano" }, { "white", "Ika-Ika" } } }
  Diag.items_tick({}, 0)
  check(full == 2, "items panel: a new item redraws the whole panel")
  Items.render, Items.status_render, Items.current_rows, Diag.on_map = o_render, o_srender, o_rows, o_onmap
  Diag.items_host, Diag.status_row, Diag.status_hint_row = o_host, o_srow, o_hrow
  Items.sig, Items.status_sig = nil, nil
end
local mt = Items.mask_tex["Ika-Ika"]
check(mt == "/UserInterfaceArtProduction/Textures/ICONS/UI_OptionsMasks_004.UI_OptionsMasks_004",
  "items panel: mask pictures are loaded from the ICONS folder")

-- level gems: when the results screen cannot be read, the end-of-level object's answers are used (seen in a
-- playthrough: Thar He Blows!, Ship Happens and Run It Bayou sent only their Clear)
do
  local o_all, o_later, o_nsane = FindAllOf, Diag.level_later, Results.level_nsane
  local o_fresh, o_rules, o_tt = Diag.eol_fresh, Diag.eol_rules, Diag.tt_completed
  local later, sent, logs = {}, {}, {}
  FindAllOf = function() return {} end -- no results blackboard
  Diag.level_later = function(_, _, _, fn) later[#later + 1] = fn end
  Results.level_nsane = function() end
  local answers = { GetHasWumpaLowPctGem = true, GetHasWumpaMediumPctGem = true, GetHasWumpaHighPctGem = false,
    GetHasCratesGem = false, GetHasLowDeathsGem = true, GetHasCollectiblesGem = true }
  local eol = {}
  for fn, v in pairs(answers) do eol[fn] = function() return v end end
  eol.IsValid = function() return true end
  test_object("/Test/EndOfLevel.Rules", eol)
  local gap = { slot = {}, log = function(m) logs[#logs + 1] = m end,
    check_gem = function(name, gem, bz) sent[#sent + 1] = name .. " - " .. gem .. (bz and " (NV)" or "") end }
  Diag.eol_fresh, Diag.eol_rules, Diag.tt_completed = true, "/Test/EndOfLevel.Rules", false
  Diag.level_results(gap, "Thar He Blows!", false, 1)
  table.sort(sent)
  check(table.concat(sent, ", ") == "Thar He Blows! - 40% Fruit, Thar He Blows! - 60% Fruit, " ..
    "Thar He Blows! - Deaths 3 or Fewer, Thar He Blows! - Hidden Gem",
    "level gems: no results screen -> the end-of-level object's gems are sent (" .. table.concat(sent, ", ") .. ")")
  local said = false
  for _, m in ipairs(logs) do if m:find("gems read from the end-of-level object", 1, true) then said = true end end
  check(said and #later == 0, "...with a log line saying so, and no waiting")
  local cmp
  for _, m in ipairs(logs) do if m:find("compare", 1, true) then cmp = m end end
  check(cmp and cmp:find("results screen not readable", 1, true) and not cmp:find("DIFFERENT", 1, true),
    "...the compare line says the results screen was not readable, not DIFFERENT (" .. tostring(cmp) .. ")")
  -- a Time Trial run hands out no gems: the end-of-level object is not used then
  sent, logs, later = {}, {}, {}
  Diag.tt_completed = true
  Diag.level_results(gap, "Thar He Blows!", false, 5)
  check(#sent == 0 and logs[#logs]:find("a Time Trial run", 1, true), "...but not after a Time Trial run")
  -- the object gone and no results screen: try again, then say so
  sent, logs, later = {}, {}, {}
  Diag.tt_completed = false
  test_objects["/Test/EndOfLevel.Rules"] = nil
  Diag.level_results(gap, "Thar He Blows!", false, 1)
  check(#sent == 0 and #later == 1, "...neither readable: nothing sent, tried again later")
  -- the developer test switch: the results screen is not read even when it could be
  test_object("/Test/EndOfLevel.Rules", eol)
  local o_dev = Diag.dev_mode
  local bb = { IsValid = function() return true end, GetFullName = function() return "X FrontendBlackboard" end,
    GetData = function() return true end }
  FindAllOf = function() return { bb } end
  FindAllOf = function() return { bb, bb } end -- two blackboards: the log says so
  sent, logs = {}, {}
  Diag.level_results(gap, "Thar He Blows!", false, 1)
  local two = false
  for _, m in ipairs(logs) do if m:find("2 results blackboards found", 1, true) then two = true end end
  check(two, "...more than one results blackboard: a log line says so")
  FindAllOf = function() return { bb } end
  local sw = dir .. Results.FALLBACK_TEST_FILE
  local fw = assert(io.open(sw, "w")); fw:close()
  sent, logs, later = {}, {}, {}
  Diag.dev_mode, gap.root = true, dir
  Diag.level_results(gap, "Thar He Blows!", false, 1)
  local via = false
  for _, m in ipairs(logs) do if m:find("test switch", 1, true) then via = true end end
  check(#sent == 4 and via, "...the developer test switch file: gems from the end-of-level object (logged)")
  -- the results screen with one answer not worked out (-1): the log names it
  local o_dev2 = Diag.dev_mode
  Diag.dev_mode = false
  local bb2 = { IsValid = function() return true end, GetFullName = function() return "X FrontendBlackboard" end,
    GetData = function(_, key, out) out._dataInt = (key == "hasCratesGem") and -1 or 1; return true end }
  FindAllOf = function() return { bb2 } end
  sent, logs = {}, {}
  Diag.level_results(gap, "Thar He Blows!", false, 1)
  local named = false
  for _, m in ipairs(logs) do
    if m:find("5 of 6 gem answers worked out; not worked out: All Crates = -1", 1, true) then named = true end
  end
  check(named, "...a gem answer the results screen did not work out is named in the log")
  FindAllOf = function() return { bb } end
  Diag.dev_mode = o_dev2
  Diag.dev_mode = false
  sent, logs = {}, {}
  Diag.level_results(gap, "Thar He Blows!", false, 1)
  via = false
  for _, m in ipairs(logs) do if m:find("test switch", 1, true) then via = true end end
  check(not via, "...but only in developer mode")
  os.remove(sw)
  Diag.dev_mode = o_dev
  test_objects["/Test/EndOfLevel.Rules"] = nil
  FindAllOf, Diag.level_later, Results.level_nsane = o_all, o_later, o_nsane
  Diag.eol_fresh, Diag.eol_rules, Diag.tt_completed = o_fresh, o_rules, o_tt
end

-- time trial: the time comes from the rules object the "completed" call ran on, not the biggest of all copies
-- (seen in a playthrough: Truck Stopped's Gold runs read as 268 s and 151 s, an older copy's times)
do
  local o_all, o_rules = FindAllOf, Diag.tt_rules
  local function ta(t) return { IsValid = function() return true end, GetTimeTrialSaveTime = function() return t end } end
  local own = ta(98.5)
  FindAllOf = function(cls) if cls == "ObjectRules_TimeAttack" then return { ta(268.06), own, ta(150.79) } end end
  test_object("/Test/TimeAttack.Own", own)
  Diag.tt_rules = "/Test/TimeAttack.Own"
  local searched = 0
  local o_find = FindAllOf
  FindAllOf = function(cls) searched = searched + 1; return o_find(cls) end
  local t, from = Results.tt_run_time()
  check(t == 98.5 and from:find("own rules object", 1, true) and searched == 0,
    "time trial: the finished run's own rules object gives the time, with no search of every object (" ..
    tostring(t) .. "; " .. tostring(from) .. "; searches " .. searched .. ")")
  FindAllOf = o_find
  Diag.tt_rules = nil
  t, from = Results.tt_run_time()
  check(t == 0 and from:find("not known", 1, true) and from:find("268.06", 1, true),
    "...not known and several copies have a time: no time is guessed, every time is in the note (" ..
    tostring(t) .. "; " .. tostring(from) .. ")")
  FindAllOf = function(cls) if cls == "ObjectRules_TimeAttack" then return { ta(0), ta(121.4) } end end
  t, from = Results.tt_run_time()
  check(t == 121.4 and from:find("only time", 1, true), "...not known and only one copy has a time: that time (" ..
    tostring(t) .. ")")
  -- the own object still has no time: none taken from another copy (it would be an older run's)
  local slow = ta(0)
  test_object("/Test/TimeAttack.Slow", slow)
  Diag.tt_rules = "/Test/TimeAttack.Slow"
  t, from = Results.tt_run_time()
  check(t == 0 and from:find("no time yet", 1, true), "...the own object has no time yet: 0, not another copy's time")
  -- the finish is tried again (3 tries), then a log line says no relic was sent
  local o_later, o_note = Diag.level_later, Results.tt_note
  local later, logs = {}, {}
  local ap = { log = function(m) logs[#logs + 1] = m end }
  Diag.level_later = function(_, _, _, f) later[#later + 1] = f end
  Diag.tt_reported, Diag.tt_attempt = false, 7
  Results.tt_finish(ap, 1, 7)
  check(#later == 1 and #logs == 0, "...a finish with no time yet is tried again")
  while #later > 0 do table.remove(later, 1)() end
  check(logs[#logs] and logs[#logs]:find("no usable time could be read after 3 tries", 1, true) ~= nil,
    "...after 3 tries a log line says no relic was sent (" .. tostring(logs[#logs]) .. ")")
  -- the time shows up on the second try: read then, once
  local reads = 0
  slow.GetTimeTrialSaveTime = function() reads = reads + 1; return reads >= 2 and 90.0 or 0 end
  local o_res = Results.time_trial_result
  local results = 0
  Results.time_trial_result = function(a, w)
    local r = o_res(a, w); if r then results = results + 1 end; return r
  end
  later, logs = {}, {}
  Diag.tt_reported = false
  Results.tt_finish(ap, 1, 7)
  while #later > 0 do table.remove(later, 1)() end
  check(results == 1 and Diag.tt_reported == true, "...a time that shows up on a later try is used, once")
  -- a new attempt started: the old finish's tries stop
  later, results = {}, 0
  Diag.tt_reported, reads = false, 0
  Results.tt_finish(ap, 1, 7)
  Diag.tt_attempt = 8
  while #later > 0 do table.remove(later, 1)() end
  check(results == 0 and Diag.tt_reported == false, "...a new attempt stops the old finish's tries")
  Results.time_trial_result, Diag.level_later, Results.tt_note = o_res, o_later, o_note
  test_objects["/Test/TimeAttack.Slow"] = nil
  FindAllOf = function(cls) if cls == "ObjectRules_TimeAttack" then return { ta(268.06), own, ta(150.79) } end end
  -- the "completed" hook keeps the object's NAME
  local fn = hooks["/Script/Lava.ObjectRules_TimeAttack:CompletedTimeAttack"]
  local o_delay = ExecuteWithDelay
  ExecuteWithDelay = function() end
  if fn then fn({ get = function() return own end }) end
  ExecuteWithDelay = o_delay
  check(Diag.tt_rules == "/Test/TimeAttack.Own", "...the Time Trial completed hook keeps the rules object's name (" ..
    tostring(Diag.tt_rules) .. ")")
  test_objects["/Test/TimeAttack.Own"] = nil
  FindAllOf, Diag.tt_rules, Diag.tt_completed = o_all, o_rules, false
end

-- level start: each kept name is looked up once more, one per step, so an arriving extra or trap does not pay the
-- slow first lookup in play (seen: Wumpa Drain Trap 352 ms, Extra Life 182 ms)
do
  local o_in, o_pp, o_ps, o_lr, o_c, o_delay = Effects.in_level, Effects.player_pawn, Effects.player_state,
    Effects.lives_rules, Effects.cached, ExecuteWithDelay
  local o_cache, o_bypath = Effects.level_cache, Diag.by_path
  local p = { IsValid = function() return true end }
  Effects.in_level = function() return true end
  Effects.player_pawn = function() return p, p end
  Effects.player_state = function() end
  Effects.lives_rules = function() end
  Effects.cached = function() end
  Effects.level_cache = { gen = 77, pc = "/T/PC", ps = "/T/PS", lives = "/T/Lives", wumpa = "/T/Wumpa" }
  local later, looked, logs = {}, {}, {}
  ExecuteWithDelay = function(_, fn) later[#later + 1] = fn end
  Diag.by_path = function(path) looked[#looked + 1] = path end
  Diag.warm_level_lookups({ log = function(m) logs[#logs + 1] = m end })
  check(#looked == 0 and #later == 1, "level start names: none looked up straight away (one step queued)")
  table.remove(later, 1)()
  check(#looked == 1 and looked[1] == "/T/PC" and #later == 1, "...one name per step (the controller first)")
  while #later > 0 do table.remove(later, 1)() end
  check(table.concat(looked, " ") == "/T/PC /T/PS /T/Lives /T/Wumpa" and logs[#logs]:find("names looked up once", 1, true),
    "...then the player state, lives and Wumpa rules, and a log line with the times")
  -- a new level before the steps are done: the old level's steps stop
  looked, later = {}, {}
  Diag.warm_level_lookups({ log = function() end })
  Effects.level_cache = { gen = 78 }
  while #later > 0 do table.remove(later, 1)() end
  check(#looked == 0, "...a new level started: the old level's names are not looked up")
  -- the items that came while loading are applied by the last step, after every name is looked up
  local o_flush = Diag.flush_effects
  local order = {}
  Diag.flush_effects = function() order[#order + 1] = "flush" end
  Diag.by_path = function(path) order[#order + 1] = path end
  Effects.level_cache = { gen = 79, pc = "/T/PC", ps = "/T/PS", lives = "/T/Lives", wumpa = "/T/Wumpa" }
  later = {}
  Diag.warm_level_lookups({ log = function() end, pending_effects = { "Wumpa Drain Trap" } })
  while #later > 0 do table.remove(later, 1)() end
  check(table.concat(order, " ") == "/T/PC /T/PS /T/Lives /T/Wumpa flush",
    "...the items that came while loading are applied after the last name is looked up (" ..
    table.concat(order, " ") .. ")")
  Diag.flush_effects = o_flush
  Effects.in_level, Effects.player_pawn, Effects.player_state, Effects.lives_rules, Effects.cached = o_in, o_pp, o_ps,
    o_lr, o_c
  ExecuteWithDelay, Effects.level_cache, Diag.by_path = o_delay, o_cache, o_bypath
end

-- after a map cutscene ("Forward_6B"), the node the player stands on holds its shuffled level (issue #16)
do
  local o_cur, o_entry, o_onmap, o_locked, o_auto, o_held = Diag.current_node, Diag.entry_for, Diag.on_map,
    Diag.is_node_locked, Diag.auto_shuffle, Map.held
  local hovered = 0
  local node = test_object("/Test/Map.MapLocation6-1", { IsValid = function() return true end,
    TargetLevel = { RowName = "6-1" }, OnLocationHovered = function() hovered = hovered + 1 end })
  local entry = { node = node, orig = "6-1", new = "3-2" }
  local logs = {}
  local ap = { log = function(m) logs[#logs + 1] = m end }
  Diag.current_node = function() return node end
  Diag.entry_for = function(n) return n == node and entry or nil end
  Diag.on_map = function() return true end
  Diag.is_node_locked = function() return false end
  Diag.auto_shuffle = true
  Core.cinematic_ended(ap, "Forward_6B (OLMap_CinematicController_C)")
  check(node.TargetLevel.RowName == "3-2" and hovered == 1 and Map.held and Map.held.new == "3-2" and
    Map.held.path == "/Test/Map.MapLocation6-1",
    "map cutscene: the node holds its shuffled level, by name, and the panel is filled again")
  check(logs[#logs]:find("holds its shuffled level 3-2", 1, true) ~= nil, "...with a log line")
  -- the arrival's short window ends after the cutscene held the node: the held node keeps its shuffled level
  Map.after_arrival_wait(ap, entry, "6-1", false)
  check(node.TargetLevel.RowName == "3-2" and logs[#logs]:find("is held", 1, true) ~= nil,
    "...the arrival's 'put the real level back' step leaves the held node alone (no #16 again)")
  -- a node not held is put back as before
  local other = test_object("/Test/Map.MapLocation7-1", { IsValid = function() return true end,
    TargetLevel = { RowName = "2-3" }, OnLocationHovered = function() end })
  Map.after_arrival_wait(ap, { node = other, orig = "7-1", new = "2-3" }, "7-1", false)
  check(other.TargetLevel.RowName == "7-1", "...a node that is not held goes back to its real level as before")
  -- holding another node puts the node held before back on its real level
  Map.hold(ap, "/Test/Map.MapLocation7-1", "7-1", "2-3", "test")
  check(node.TargetLevel.RowName == "6-1" and other.TargetLevel.RowName == "2-3" and Map.held.orig == "7-1",
    "...holding another node puts the one held before back on its real level")
  test_objects["/Test/Map.MapLocation7-1"] = nil
  -- a locked node keeps its own (blank) row
  node.TargetLevel.RowName, hovered, Map.held = "Locked", 0, nil
  Diag.is_node_locked = function() return true end
  Core.cinematic_ended(ap, "Forward_6B (OLMap_CinematicController_C)")
  check(node.TargetLevel.RowName == "Locked" and hovered == 0 and Map.held == nil, "...a locked node is left alone")
  -- leaving the map (a level's start cutscene): nothing changes
  Diag.is_node_locked = function() return false end
  Diag.on_map = function() return false end
  node.TargetLevel.RowName = "6-1"
  Core.cinematic_ended(ap, "Generic_LevelStart (OLMap_LevelStartCinematic_C)")
  check(node.TargetLevel.RowName == "6-1" and hovered == 0, "...not when a level is starting (off the map)")
  -- the spot you stand on opens: the same hold, without walking off and back
  do
    local o_pending, o_ap, o_msg, o_write, o_showing = Diag.lock_pending, Diag.AP, Diag.lock_message, Diag.write_lock_text,
      Diag.journal_showing
    local o_keys, o_saves, o_blank, o_top = Diag.node_keys, Diag.save_manager, Diag.blanked_now, Diag.cur_lock_top
    local o_live, o_over, o_later, o_game = Diag.live_panel, Diag.apply_level_overlay, ExecuteWithDelay, ExecuteInGameThread
    local calls, drawn, later = {}, {}, {}
    local panel = { SetRichTextNames = function(_, k) calls[#calls + 1] = "name " .. tostring(k) end,
      FillGemInfo = function() calls[#calls + 1] = "gems" end }
    Diag.live_panel = function() return panel end
    Diag.apply_level_overlay = function(_, k) drawn[#drawn + 1] = k end
    ExecuteWithDelay = function(_, f) later[#later + 1] = f end
    ExecuteInGameThread = function(f) f() end
    local still, text, wrote, unlocked, over = true, "Requires: 1/3 Dimension Passes", 0, nil, false
    Diag.AP = { slot = {} }
    Diag.node_keys = function() return "5-1", "3-2" end
    Diag.is_node_locked = function() return still end
    Diag.lock_message = function() Diag.cur_lock_top = text end
    Diag.write_lock_text = function() wrote = wrote + 1 end
    Diag.journal_showing = function() return over end
    Diag.save_manager = function() return { SetLevelUnocked = function(_, k) unlocked = k end } end
    Map.held, Map.unlocked_rows = nil, {}
    Diag.lock_pending, Diag.cur_lock_top = true, text
    Diag.lock_refresh(ap)
    check(wrote == 0 and Map.held == nil, "standing on a locked spot: nothing new, nothing written")
    text = "Requires: 2/3 Dimension Passes"
    Diag.lock_refresh(ap)
    check(wrote == 1 and Map.held == nil and Diag.lock_pending, "...a count went up: the line is written again")
    still, over = false, true
    Diag.lock_refresh(ap)
    check(Map.held == nil, "...it opens while Level Stats is over the map: not yet")
    over = false
    Diag.lock_refresh(ap)
    check(Map.held and Map.held.orig == "5-1" and Map.held.new == "3-2" and unlocked == "3-2" and not Diag.lock_pending,
      "...it opens: the spot gets its level at once")
    check(table.concat(calls, ", ") == "name 3-2, gems" and tostring(panel.LevelRowName) == "3-2" and #drawn == 1,
      "...the open panel shows it: the game's own steps for name and gems, once each, then our outlines and line")
    check(Diag.step_off_key == "3-2", "...and it says to step off and back on (Enter only works after an arrival)")
    later[1]()
    check(#drawn == 2, "...drawn once more when the game's animation is over")
    Diag.node_gen = (Diag.node_gen or 0) + 1
    later[2]()
    check(#drawn == 2, "...not when you have walked on")
    Map.held = nil
    Diag.lock_refresh(ap)
    check(Map.held == nil and #calls == 2, "...once")
    Diag.live_panel, Diag.apply_level_overlay, ExecuteWithDelay, ExecuteInGameThread = o_live, o_over, o_later, o_game
    Map.forget_panel_text()
    check(Diag.step_off_key == nil, "...not any more once the player is somewhere else")
    Diag.lock_pending, Diag.AP, Diag.lock_message, Diag.write_lock_text, Diag.journal_showing = o_pending, o_ap, o_msg,
      o_write, o_showing
    Diag.node_keys, Diag.save_manager, Diag.blanked_now, Diag.cur_lock_top = o_keys, o_saves, o_blank, o_top
  end
  Diag.current_node, Diag.entry_for, Diag.on_map, Diag.is_node_locked, Diag.auto_shuffle, Map.held = o_cur, o_entry,
    o_onmap, o_locked, o_auto, o_held
  test_objects["/Test/Map.MapLocation6-1"] = nil
end

-- Enter on a locked spot that the arrival missed: blocked, and nothing else happens (its tape stays in the save)
do
  local o_reg, o_keys, o_locked, o_blank, o_show = RegisterHook, Diag.node_keys, Diag.is_node_locked, Diag.blank_node,
    Diag.show_lock
  local o_tape, o_nsane, o_level, o_sm = Diag.prepare_level_tape, Diag.prepare_level_nsane, Diag.entered_level,
    Diag.save_manager
  local hook, did, locked = nil, {}, true
  RegisterHook = function(_, f) hook = f end
  Diag.node_keys = function() return "5-1", "3-2" end
  Diag.is_node_locked = function() return locked end
  Diag.blank_node = function() did[#did + 1] = "blank" end
  Diag.show_lock = function() did[#did + 1] = "message" end
  Diag.prepare_level_tape = function(_, key) did[#did + 1] = "tape " .. key end
  Diag.prepare_level_nsane = function() end
  Diag.save_manager = function() return nil end
  Diag.entered_level = "7-1"
  Diag.hook_map_events({ log = function() end })
  local node = { TargetLevel = { RowName = { ToString = function() return "3-2" end } } }
  local flow = { get = function() return { GetCurrentLocation = function() return node end } end }
  hook(flow, nil)
  check(table.concat(did, ", ") == "blank, message" and Diag.entered_level == "7-1",
    "Enter on a locked spot: blocked, no tape hidden, not taken for the level played (" .. table.concat(did, ", ") .. ")")
  locked, did = false, {}
  hook(flow, nil)
  check(did[1] == "tape 3-2" and Diag.entered_level == "3-2", "...an open one is got ready as before")
  RegisterHook, Diag.node_keys, Diag.is_node_locked, Diag.blank_node, Diag.show_lock = o_reg, o_keys, o_locked, o_blank,
    o_show
  Diag.prepare_level_tape, Diag.prepare_level_nsane, Diag.entered_level, Diag.save_manager = o_tape, o_nsane, o_level, o_sm
end

-- the number of a level's check (row = its save key, kind = "g1", "n6", "tape" ...)
local function check_id(row, kind)
  local D = require("generated_data")
  for _, lv in ipairs(D.levels) do
    if D.game_keys[lv.name] == row then return D.location_base + lv.index * 100 + Diag.check_kind[kind][2] end
  end
end

-- The level preview (Play Level / N. Verted): the map's checks on its gems, tape, relic, stars and top line
do
  local V, U, Panel = require("preview"), require("util"), require("level_panel")
  local o_ap, o_locked, o_state, o_line, o_draw = Diag.AP, Diag.is_node_locked, Diag.check_state, Panel.level_line,
    Panel.draw_outline
  local o_sm, o_find, o_reg, o_delay, o_game = Diag.save_manager, U.find, RegisterHook, ExecuteWithDelay, ExecuteInGameThread
  Diag.AP = { slot = {}, received = { collect = { [check_id("3-1", "g4")] = true } } }
  Diag.is_node_locked = function() return false end
  local done = { g1 = true, clear = true, r1 = true, r2 = true }
  Diag.check_state = function(_, ck)
    return done[ck[1]] and "done" or ck[1] == "nsane" and "off" or "todo" -- (N. Sane Relics: not in this seed)
  end
  Panel.level_line = function(row) return "Checks: of " .. row end
  local drawn = {}
  Panel.draw_outline = function(w, state) drawn[w.name] = state end
  Diag.save_manager = function() return { GetLevelCompletionData = function() return { bHasWumpaLowPctGem = true } end } end
  local function part(name) return { name = name, SetVisibility = function(self, v) self.vis = v end,
    SetRenderOpacity = function() end } end
  local function gem(name) local g = part(name); g.Overlay_Icon, g.Icon = part("fill"), part("fill"); return g end
  local function button(n)
    local b = { IsValid = function() return true end, UI_SP_Level_Image = { UI_SP_Star = part("star") } }
    b.UI_SP_Level_Image.UI_SP_Star.Star = part("gold")
    for k = 1, 6 do b["Normal_00" .. k], b["Nverted_00" .. k] = gem(n .. "g" .. k), gem(n .. "n" .. k) end
    return b
  end
  local buttons, row = { button(1), button(2) }, "3-1"
  local function text(t) return { ToString = function() return t end } end
  local line = { now = "SALTY WHARF, 1717", GetText = function(self) return text(self.now) end,
    SetFontSizeOverride = function(self, v) self.font = v end, SetTextAndRebuild = function(self, v) self.now = tostring(v) end }
  local screen = { LevelRowName = { ToString = function() return row end }, IslandNameDate = line,
    UI_SP_Journal_VHS = gem("tape"), UI_SP_Journal_TimeTrial_Hint2 = { UI_SP_Journal_Relic = part("relic") },
    TfbUIListEx_62 = { GetItemCount = function() return 2 end,
      GetUIListItemFromIndex = function(_, i) return buttons[i + 1] end },
    GetFullName = function() return "Screen /Test/Entry_1" end,
    GetClass = function() return { GetFullName = function() return "WidgetBlueprintGeneratedClass /UI/Entry.Entry_C" end } end }
  local logs, hooks, delayed = {}, {}, {}
  local ap = { log = function(s) logs[#logs + 1] = s end }
  U.find = function(path) return path == "/Test/Entry_1" and screen or nil end
  RegisterHook = function(path, f) hooks[path] = f end
  ExecuteInGameThread = function(f) f() end
  ExecuteWithDelay = function(ms, f) if ms == 200 then f() else delayed[#delayed + 1] = f end end
  V.hooked = false
  V.opened(ap, screen)
  check(hooks["/UI/Entry.Entry_C:Activate"] and hooks["/UI/Entry.Entry_C:List Item Selected"]
    and line.now == "Checks: of 3-1", "level preview: hooked, and the first one is drawn by hand")
  check(drawn["1g1"] == "done" and drawn["1g4"] == "todo" and drawn["2n6"] == "todo" and drawn.tape == "todo"
    and drawn.relic == "todo" and buttons[1].Normal_004.Overlay_Icon.vis == 4
    and buttons[1].Normal_001.Overlay_Icon.vis == 1, "...its gems, tape and relic as on the map's panel; filled is what was received, not what the save has")
  check(buttons[1].UI_SP_Level_Image.UI_SP_Star.Star.vis == 4 and buttons[2].UI_SP_Level_Image.UI_SP_Star.Star.vis == 1,
    "...the stars: the level clear, and the N. Verted clear")
  line.now = "SALTY WHARF, 1717" -- (the game's intro wrote its own again)
  check(screen.UI_SP_Journal_VHS.Icon.vis == 1, "...a tape not received: empty")
  local D = require("generated_data")
  for _, lv in ipairs(D.levels) do
    if D.game_keys[lv.name] == "3-1" then
      Diag.AP.received.collect = { [D.location_base + lv.index * 100 + D.kind.tape] = true }
    end
  end
  delayed[1]()
  check(line.now == "Checks: of 3-1", "...drawn again when the intro is over")
  check(screen.UI_SP_Journal_VHS.Icon.vis == 4, "...a received tape: filled, whatever the save says for this run")
  -- a check is done while the preview is open: drawn again, once
  local asked = #logs
  V.refresh(ap)
  check(#logs == asked, "...nothing new while it is open: not drawn again")
  done.g4, line.now = true, "old"
  V.refresh(ap)
  check(drawn["1g4"] == "done" and line.now == "Checks: of 3-1", "...a check done while it is open: drawn again")
  asked = #logs
  V.refresh(ap)
  check(#logs == asked, "...once")
  -- a gem item arrives
  Diag.AP.received.collect[check_id("3-1", "n2")] = true
  V.refresh(ap)
  check(buttons[2].Nverted_002.Icon.vis == 4, "...a gem that arrives while it is open is filled")
  done.g4 = nil
  logs = { logs[1], logs[2], logs[3], logs[4] }
  hooks["/UI/Entry.Entry_C:Deactivate"]()
  line.now = "left alone"
  V.refresh(ap)
  check(line.now == "left alone", "...closed: not touched any more")
  delayed[2]()
  check(line.now == "left alone", "...not after it was closed")
  row = "FB-1"
  hooks["/UI/Entry.Entry_C:Activate"]({ get = function() return screen end })
  check(line.now == "left alone", "...a flashback level: left alone")
  row, Diag.AP = "3-1", nil
  hooks["/UI/Entry.Entry_C:Activate"]({ get = function() return screen end })
  check(line.now == "left alone", "...no seed: left alone")
  check(V.font("Checks: none") == 30 and V.font(("x"):rep(120)) == 24 and V.font(("x"):rep(400)) == 18,
    "...a long line gets a smaller font")
  check(#logs == 4 and logs[4] == "[preview] 3-1: 2 button(s), 24 gems", "...one log line per level (" .. tostring(logs[4]) .. ")")
  -- the N. Sane Relic, in a seed where it is a check
  do
    local Details, D = require("details"), require("generated_data")
    local o_find2, mid, outlined, pictures, colour = StaticFindObject, {}, {}, {}, nil
    local function material(path)
      return { IsValid = function() return true end, GetFullName = function() return "MaterialInstanceConstant " .. path end }
    end
    mid.IsValid = function() return true end
    local function image(name, resource)
      pictures[name] = { name = name, ColorAndOpacity = { R = 0, G = 0, B = 0 },
        Brush = { ResourceObject = { GetFullName = function() return resource end } },
        SetOpacity = function(self, v) self.A = v end,
        SetRenderTranslation = function(self, v) self.at = v end,
        SetBrushFromMaterial = function(self, m)
          self.brushes = (self.brushes or 0) + 1
          if m ~= mid then mid.Parent = m end
          self.painted = true
          self.Brush.ResourceObject = { GetFullName = function() return "MaterialInstanceDynamic /Engine/Transient.M_1" end }
        end,
        GetDynamicMaterial = function(self) return self.painted and mid or nil end }
      return pictures[name]
    end
    mid.SetTextureParameterValue = function(_, k, v) mid.shape = v end
    local o_construct, order = StaticConstructObject, { "shadow", "icon" }
    StaticFindObject = function(p)
      return (p == Details.OUTLINE or p == "/Script/UMG.Image") and material(p) or nil
    end
    StaticConstructObject = function(_, _, name)
      local new = image(tostring(name), "None")
      new.Brush.ImageSize, new.IsValid = {}, function() return true end
      return new
    end
    local overlay = { GetChildrenCount = function() return #order end,
      GetChildAt = function(_, i) return pictures[order[i + 1]] end, AddChildToOverlay = function(_, c)
        order[#order + 1] = c.name
        return { SetHorizontalAlignment = function() end, SetVerticalAlignment = function() end }
      end,
      RemoveChild = function(_, c)
        for i, n in ipairs(order) do if n == c.name then return table.remove(order, i) end end
      end }
    Panel.draw_outline = function(w, state, _, colors)
      outlined[#outlined + 1], colour = w.OutlineColor.name .. " " .. state, colors[state]
    end
    local shown
    local box = { IsValid = function() return true end, SetVisibility = function(_, v) shown = v end,
      GetFullName = function() return "Border /Test/Entry_1.WidgetTree_0.Border_NSane_Hint2" end }
    local scale = { IsValid = function() return true end, GetParent = function() return box end,
      GetFullName = function() return "ScaleBox /Test/Entry_1.WidgetTree_0.ScaleBox_0" end }
    local skull = { Icon = image("icon", "Texture2D /Test/Skull"), Shadow = image("shadow", "Texture2D /Test/Skull"),
      GetParent = function() return scale end, Loop = { IsValid = function() return true end }, bobs = true,
      IsAnimationPlaying = function(self) return self.bobs end,
      StopAnimation = function(self, which) self.bobs = which ~= self.Loop end }
    skull.Icon.GetParent = function() return overlay end
    local texture = skull.Icon.Brush.ResourceObject
    Diag.AP = { slot = {}, received = { collect = {} }, log = function() end }
    Details.nsane(skull, "3-1", true)
    check(shown == nil and #outlined == 0, "N. Sane Relic: not a check in this seed: the game's own look")
    Diag.check_state = function() return "todo" end
    Details.nsane(skull, "3-1", true)
    check(shown == 4 and outlined[1] == "shadow todo" and mid.shape == texture and skull.Icon.ColorAndOpacity.R == 0
      and skull.Icon.A == 1,
      "...a check, not received: its dark shape with an outline, also where the game hides it")
    check(skull.bobs == false, "...it stands still")
    check(mid.Parent:GetFullName():find(Details.OUTLINE, 1, true) and colour == Details.colors.todo,
      "...red and green with the material and the colours of the game's outlines")
    local all = true
    for i = 1, 8 do if not pictures[order[i]].painted then all = false end end
    check(all, "...all eight pictures have it")
    check(#order == 9 and order[1] == "shadow" and order[9] == "icon",
      "...the outline is eight pictures behind the skull (" .. #order .. " parts, last " .. order[#order] .. ")")
    for _, lv in ipairs(D.levels) do
      if D.game_keys[lv.name] == "3-1" then
        Diag.AP.received.collect[D.location_base + lv.index * 100 + D.kind.nsane] = true
      end
    end
    Details.nsane(skull, "3-1", true)
    check(skull.Icon.ColorAndOpacity.R == 1 and pictures[order[2]].brushes == 1 and #order == 9,
      "...received: in its colours (the outline is made once)")
    -- the preview's own animation that hides the skull is stopped, once; the skull waits for the rest of its row
    local playing, stopped = true, 0
    local entry = { NsaneOFF = { IsValid = function() return true end }, UI_SP_Journal_Nsane = skull,
      IsAnimationPlaying = function(_, a) return a.time ~= nil or playing end,
      StopAnimation = function() playing, stopped = false, stopped + 1 end,
      GetAnimationCurrentTime = function(_, a) return a.time end }
    Details.nsane(skull, "3-1", true, { screen = entry, wait = true })
    check(stopped == 1 and shown == 2, "...the preview's animation that hides it is stopped; not seen yet, its place is kept")
    Details.nsane(skull, "3-1", true, { screen = entry, wait = false })
    check(stopped == 1 and shown == 4, "...seen once the row has faded in")
    Details.hide_nsane(entry, "3-1")
    check(shown == 2, "...and gone at once when the preview closes")
    local o_now, now = Diag.now_ms, 5000
    Diag.now_ms, V.opened_ms = function() return now end, 4900
    check(V.waiting(entry), "...waits for the row: just opened")
    now = 5300
    check(not V.waiting(entry), "...opened a while ago: no")
    entry.Intro = { time = 0.1 }
    check(V.waiting(entry), "...the intro started late: yes")
    entry.Intro.time = 0.35
    check(not V.waiting(entry), "...the row has faded in: no")
    Diag.now_ms, V.opened_ms = o_now, nil
    Details.nsane(skull, "3-1", false)
    check(outlined[#outlined] == "shadow off" and skull.Icon.ColorAndOpacity.R == 1,
      "...a locked level: purple, and still in its colours when it was received")
    -- gems: a seed without them shows the save's
    Diag.check_state = function() return "off" end
    check(Details.has_gem("3-1", 1, false, { bHasWumpaLowPctGem = true }) and not Details.has_gem("3-1", 2, false, {})
      and not Details.has_gem("3-1", 1, false, nil), "a gem that is no check in the seed: as in the save")
    Diag.check_state = function() return "todo" end
    check(colour[3] > 100 and colour[1] > 0 and colour[1] < 1, "...its purple: a full blue with a little red")
    StaticFindObject, StaticConstructObject = o_find2, o_construct
  end
  V.hooked, V.logged = false, nil
  Diag.AP, Diag.is_node_locked, Diag.check_state, Panel.level_line, Panel.draw_outline = o_ap, o_locked, o_state, o_line,
    o_draw
  Diag.save_manager, U.find, RegisterHook, ExecuteWithDelay, ExecuteInGameThread = o_sm, o_find, o_reg, o_delay, o_game
end

-- "Level Stats" says "Tracker" in a seed: on the button of the two menus, and on the map's prompt
do
  local J, U = require("journal"), require("util")
  local o_ap, o_find, o_reg, o_delay, o_game = Diag.AP, U.find, RegisterHook, ExecuteWithDelay, ExecuteInGameThread
  local function text(t) return { ToString = function() return t end } end
  local function label(t, count)
    return { now = t, GetText = function(self) return text(self.now) end,
      SetTextAndRebuild = function(self, v) self.now = tostring(v); count.writes = count.writes + 1 end }
  end
  local function entry(name)
    local data = { set = {}, IsValid = function() return true end }
    data.GetStringValue = function() return text("garbage") end -- (as in the game)
    data.SetStringValue = function(self, k, v) self.set[tostring(k)] = v end
    local button = { IsValid = function() return true end, writes = 0 }
    button.LabelBase, button.LabelHL = label(name, button), label(name, button)
    return { data = data, button = button }
  end
  local list = { entry("CONTINUE"), entry("LEVEL STATS") }
  local widget = { GetItemCount = function() return #list end, GetItemFromIndex = function(_, i) return list[i + 1].data end,
    GetUIListItemFromIndex = function(_, i) return list[i + 1].button end }
  local function of_class(t, path)
    t.GetClass = function() return { GetFullName = function() return "WidgetBlueprintGeneratedClass " .. path end } end
    return t
  end
  local screen = of_class({ UI_SP_CompactMenu = { PauseList = widget }, UI_SP_Pause_ButtonList = { buttonList = widget },
    GetFullName = function() return "Screen /Test/Menu_1" end }, "/UI/Menu.Menu_C")
  local logs, hooks = {}, {}
  local ap = { log = function(m) logs[#logs + 1] = m end }
  U.find = function(path) return path == "/Test/Menu_1" and screen or nil end
  RegisterHook = function(path, f) hooks[path] = f end
  ExecuteWithDelay, ExecuteInGameThread = function(_, f) f() end, function(f) f() end
  J.classes_hooked = {}
  Diag.AP = nil
  Diag.journal_names.UI_SP_Map_Menu_Screen_C(ap, screen, "UI_SP_Map_Menu_Screen_C")
  check(list[2].button.writes == 0, "Tracker's name: no seed: the game's own text")
  Diag.AP = { slot = {}, received = {} }
  hooks["/UI/Menu.Menu_C:Activate"]({ get = function() return screen end })
  check(list[2].button.LabelBase.now == "TRACKER" and list[2].button.LabelHL.now == "TRACKER" and list[2].button.writes == 2
    and list[2].data.set.label == "TRACKER" and list[2].data.set["label string"] == "",
    "...in a seed the map menu's button says Tracker, written once")
  check(list[1].button.writes == 0 and next(list[1].data.set) == nil, "...the other buttons are left alone")
  list[2] = entry("LEVEL STATS")
  Diag.journal_names.UI_SP_Pause_Screen_C(ap, screen, "UI_SP_Pause_Screen_C")
  check(list[2].button.LabelBase.now == "TRACKER", "...the same in the pause menu")
  for _, m in ipairs(logs) do
    check(not m:find("FAILED", 1, true) and not m:find("no Level Stats", 1, true), "...no error (" .. m .. ")")
  end
  list[2] = entry("NIVEAUX")
  Diag.journal_names.UI_SP_Pause_Screen_C(ap, screen, "UI_SP_Pause_Screen_C")
  check(logs[#logs]:find("no Level Stats button: CONTINUE, NIVEAUX", 1, true) and list[2].button.writes == 0,
    "...not found: the log says what the buttons say")
  -- the map's prompt
  local block = { now = "SKINS", GetText = function(self) return text(self.now) end,
    SetText = function(self, v) self.now = tostring(v) end }
  local prompt = of_class({ TextBlock = block }, "/UI/Item.Item_C")
  Diag.journal_names.UI_SP_Footer_Item_C(ap, prompt, "UI_SP_Footer_Item_C")
  local updated = hooks["/UI/Item.Item_C:LabelUpdated"]
  updated({ get = function() return prompt end })
  check(block.now == "SKINS", "...another prompt keeps its text")
  block.now = "LEVEL STATS"
  updated({ get = function() return prompt end })
  check(block.now == "TRACKER", "...the map's prompt says Tracker")
  J.classes_hooked, J.menu_note, J.prompt_logged = {}, nil, nil
  Diag.AP, U.find, RegisterHook, ExecuteWithDelay, ExecuteInGameThread = o_ap, o_find, o_reg, o_delay, o_game
end

-- The Journal (the Level Stats screen, #20): the button of a level locked in the seed does nothing when pressed; a level
-- started from it is the level being played, once it has loaded
do
  local J, U = require("journal"), require("util")
  local o_ap, o_locked, o_msg, o_entered, o_say = Diag.AP, Diag.is_node_locked, Diag.lock_message, Diag.entered_level,
    Diag.ap_say
  -- the seed: spot 5-1 holds level 3-2; the final boss sits on its own spot
  Diag.AP = { slot = { shuffle = { ["5-1"] = "3-2", ["3-2"] = "5-1" } }, received = {} }
  local asked, locked = {}, { ["10-BOSS"] = true, ["1-1"] = true }
  Diag.is_node_locked = function(node, level) asked[#asked + 1] = node .. ">" .. level; return locked[level] == true end
  Diag.lock_message = function(_, level)
    Diag.cur_lock_top = 'Requires: 17/20 <img id="Gem"/> Final Boss Keys'
    Diag.cur_lock_name = "Locked: " .. Diag.key_to_name[level]
  end
  local said
  Diag.ap_say = function(t) said = t end
  check(Locks.node_of("3-2") == "5-1" and Locks.node_of("10-BOSS") == "10-BOSS",
    "journal: finds the spot a level sits on")
  check(Locks.level_at("5-1") == "3-2" and Locks.level_at("10-BOSS") == "10-BOSS", "...and the level on a spot")
  check(Diag.level_locked("10-BOSS") and not Diag.level_locked("3-2") and not Diag.level_locked(nil),
    "...and whether it is locked in the seed")
  Diag.cur_lock_top, Diag.cur_lock_name = "the map's own line", nil
  local open, why, title = J.level_open("10-BOSS")
  check(not open and why == "Requires: 17/20 Gem Final Boss Keys" and title == "Locked: The Past Unmasked"
    and Diag.cur_lock_top == "the map's own line" and Diag.cur_lock_name == nil,
    "...a locked level: says what it needs, and the map panel's lock line is left as it was (" .. tostring(why) .. ")")
  local every = true
  for _, key in pairs(require("generated_data").game_keys) do if not J.FOLDER[key] then every = false end end
  check(every, "...every level's map folder is known")

  local logs = {}
  local ap = { log = function(m) logs[#logs + 1] = m end }
  local function logged(text)
    for _, m in ipairs(logs) do if m:find(text, 1, true) then return true end end
    return false
  end
  local function text(t) return { ToString = function() return t end } end
  -- a list of 3 buttons: Rude Awakening (locked), N. Sanity Peak (open), a spare one
  local function make_button(i, spare)
    local data = { sets = {}, IsValid = function() return true end,
      GetFullName = function() return "TfbListItemData /Test/List.Item_" .. i end }
    data.SetStringValue = function(self, k, v) self.sets[#self.sets + 1] = tostring(k) .. "=" .. tostring(v) end
    local button = { IsValid = function() return true end, IsDisabled = function() return spare == true end,
      GetData = function() return data end }
    button.GetFullName = function() return "LevelSelectButton /Test/List.Button_" .. i end
    for _, part in ipairs({ "RichText", "RichText_HL" }) do -- (the name as the game drew it)
      button[part] = { now = "GAME NAME " .. i, GetText = function(self) return text(self.now) end,
        SetTextAndRebuild = function(self, v) self.now = tostring(v); self.writes = (self.writes or 0) + 1 end }
    end
    return { button = button, data = data }
  end
  local btn = { make_button(0), make_button(1), make_button(2, true) }
  local widget = { levelList = { IsValid = function() return true end, GetItemCount = function() return #btn end,
    GetUIListItemFromIndex = function(_, i) return btn[i + 1].button end,
    GetItemFromIndex = function(_, i) return btn[i + 1].data end } }
  local function sets(i) return table.concat(btn[i].data.sets, " ") end
  local function clear() for _, b in ipairs(btn) do b.data.sets = {} end end
  J.world = "1"
  J.list_filled(ap, widget)
  check(sets(1) == "label=LOCKED: RUDE AWAKENING buttonAction=" .. J.DEAD_ACTION
    and btn[1].button.RichText.now == "LOCKED: RUDE AWAKENING" and btn[1].button.RichText_HL.now == "LOCKED: RUDE AWAKENING",
    "...a locked level is named as on the map, and its button gets an action nobody listens to (" .. sets(1) .. ")")
  check(sets(2) == "label=N. SANITY PEAK buttonAction=" .. J.LAUNCH_ACTION and #btn[3].data.sets == 0
    and btn[2].button.RichText.now == "N. SANITY PEAK" and btn[3].button.RichText.now == "GAME NAME 2",
    "...an open level on its own spot keeps its level; a spare button is left alone")
  check(logged("dimension 1: 1-1 locked, 1-2 open"), "...one log line says what each button is")
  -- pressing a locked level's button is logged, with what it needs (the line under the details tells the player)
  J.is_open, said, logs = true, nil, {}
  J.pressed(ap, btn[1].button)
  check(logged("pressed Rude Awakening (1-1): locked in the seed (Requires: 17/20 Gem") and said == nil,
    "...pressing a locked level is logged; nothing goes to the chat")
  logs = {}
  J.pressed(ap, btn[2].button)
  J.is_open = false
  J.pressed(ap, btn[1].button)
  check(#logs == 0, "...pressing an open one is not, nor the same kind of button outside the Journal")
  -- the seed's order: the two spots of dimension 1 hold other levels
  clear()
  local o_shuffle = Diag.AP.slot.shuffle
  Diag.AP.slot.shuffle = { ["1-1"] = "3-2", ["1-2"] = "2-3B", ["3-2"] = "1-1", ["2-3B"] = "1-2" }
  locked["2-3B"], logs = true, {}
  J.list_filled(ap, widget)
  check(sets(1) == "levelRowName=3-2 label=HOOK, LINE, AND SINKER {Tawna} buttonAction="
    .. J.LAUNCH_ACTION and btn[1].button.RichText.now == "HOOK, LINE, AND SINKER {Tawna}",
    "...a button stands for the level on its spot in this seed, named as the game does (" .. sets(1) .. ")")
  check(sets(2) == "levelRowName=2-3B label=LOCKED: TRUCK STOPPED buttonAction=" .. J.DEAD_ACTION,
    "...a locked one too (" .. sets(2) .. ")")
  check(logged("dimension 1: 1-1 holds 3-2 open, 1-2 holds 2-3B locked"), "...the log says which spot holds what")
  J.is_open = true
  J.pressed(ap, btn[2].button)
  check(logged("pressed Truck Stopped (2-3B)"), "...pressing it is about the level it stands for")
  -- highlighting a button: the details of the level it stands for, with the map's gem outlines
  do
    local o_sm, o_state, o_delay, o_game = Diag.save_manager, Diag.check_state, ExecuteWithDelay, ExecuteInGameThread
    local o_find = U.find
    Diag.save_manager = function() return { GetLevelCompletionData = function(_, row)
      return { bHasWumpaLowPctGem = row == "3-2", bHasBZHiddenGem = false } end } end
    Diag.AP.received.collect = { [check_id("3-2", "g4")] = true, [check_id("2-3B", "g4")] = true }
    Diag.check_state = function(row, ck) return (row == "3-2" and ck[1] == "g1") and "done" or "todo" end
    local Panel = require("level_panel")
    local o_draw, drawn = Panel.draw_outline, {}
    Panel.draw_outline = function(w, state) drawn[w.name] = state end
    local function part(name) return { name = name, SetVisibility = function(self, v) self.vis = v end,
      SetRenderOpacity = function(self, v) self.opacity = v end } end
    local forbidden = function() error("an animation was started") end
    local function gem(name) -- (the filling: Overlay_Icon, of an N. Verted gem Icon)
      return { name = name, SetValue = forbidden, Overlay_Icon = part("fill"), Icon = part("fill") }
    end
    local inv, shown, star = {}, {}, nil
    -- the panel's other parts, and the text line the mod makes
    inv.UI_SP_Journal_VHS, inv.UI_SP_Journal_Skin_Hint_002 = part("tape"), part("skin")
    inv.UI_SP_Journal_TimeTrial_Hint2 = part("time")
    inv.UI_SP_Journal_TimeTrial_Hint2.UI_SP_Journal_Relic = part("relic")
    inv.GetFullName = function() return "Panel /Test/Journal.Inv" end
    local made, added = 0, {}
    local hint = part("hint")
    hint.Normal, hint.nverted = part("hint gem"), part("hint gem 2")
    hint.IsValid = function() return true end
    hint.GetFullName = function() return "Hint /Test/Hint_1" end
    hint.SetRenderTranslation = function(self, v) self.at = v end
    hint.HintText = { now = "{Wumpa} 300", GetText = function(self) return text(self.now) end,
      SetTextAndRebuild = function(self, v) self.now = tostring(v) end, SetFontSizeOverride = function() end }
    local slot = { SetHorizontalAlignment = function() end, SetVerticalAlignment = function() end }
    -- the skin part sits in a box, in the panel's Overlay (its name is written in capitals in the boss panel)
    local function panel_of(name)
      local over = { IsValid = function() return true end, AddChildToOverlay = function(_, w) added[#added + 1] = w; return slot end,
        GetFullName = function() return "Overlay /Test/Journal." .. name end }
      local box = { IsValid = function() return true end, GetParent = function() return over end,
        GetFullName = function() return "Box /Test/Journal.Box" end }
      return function() return box end
    end
    inv.UI_SP_Journal_Skin_Hint_002.GetParent = panel_of("Inv.Overlay_Master")
    local boss = { GetFullName = function() return "Panel /Test/Journal.Boss" end,
      UI_SP_Journal_Skin_Hint_002 = { GetParent = panel_of("Boss.Overlay_MASTER") } }
    local o_lib, o_line = Diag.ui_input_lib, require("level_panel").level_line
    Diag.ui_input_lib = function() return { Create = function() made = made + 1; return hint end } end
    require("level_panel").level_line = function(row) return "Checks: of " .. row end
    J.lines, J.line_failed = {}, {}
    star = part("star")
    star.Star = part("gold")
    widget.UI_SP_Level_Image = { setStar = forbidden, UI_SP_Star = star }
    for _, g in ipairs(J.GEMS) do inv[g] = { Normal = gem(g), nverted = gem(g .. "_nv") } end
    inv.GemCrate.GetClass = function() return "the gem hint class" end
    local journal = { UI_SP_Journal_LevelList = widget, UI_SP_Journal_LevelInventory_002 = inv, UI_SP_Journal_Boss = boss,
      GetFullName = function() return "Screen /Test/Journal.Journal_1" end, GetOwningPlayer = function() return {} end,
      ["Update Level Inventory Widget"] = function(_, row) shown[#shown + 1] = row end }
    local delayed = {}
    ExecuteWithDelay = function(ms, f) delayed[#delayed + 1] = { ms, f } end
    ExecuteInGameThread = function(f) f() end
    U.find = function(path)
      return ({ ["/Test/Journal.Journal_1"] = journal, 
        ["/Test/Hint_1"] = made > 0 and hint or nil })[path or ""]
    end
    J.is_open = true
    btn[1].button.RichText.now = "GAME NAME 0" -- (the game drew its own name again)
    J.highlighted(ap, journal, 0)
    check(shown[1] == "3-2" and btn[1].button.RichText.now == "HOOK, LINE, AND SINKER {Tawna}",
      "...highlighted: the details of the level the button stands for, and its name is put back")
    check(drawn.GemWumpaMin == "done" and drawn.GemCrate == "todo" and drawn.GemHidden_nv == "todo"
      and inv.GemCrate.Normal.Overlay_Icon.vis == 4 and inv.GemWumpaMin.Normal.Overlay_Icon.vis == 1
      and inv.GemHidden.nverted.Icon.vis == 1,
      "...gems as on the map: the outline is the check, filled is what was received (not the save)")
    check(made == 1 and added[1] == hint and hint.HintText.now == "Checks: of 3-2" and hint.Normal.vis == 1,
      "...the map's line of text is made once and filled (" .. hint.HintText.now .. ")")
    check(star.Star.vis == 1 and star.opacity == 1 and drawn.tape == "todo" and drawn.relic == "todo"
      and inv.UI_SP_Journal_Skin_Hint_002.opacity == 1,
      "...the star is the level clear check; the tape and the relic are outlined too")
    drawn = {}
    delayed[1][2]()
    check(drawn.GemCrate == "todo" and #delayed == 2, "...drawn once more when the details' animation is over")
    J.highlighted(ap, journal, 1)
    check(shown[2] == "2-3B" and drawn.GemCrate == "off" and inv.GemCrate.Normal.Overlay_Icon.vis == 4
      and inv.GemWumpaMin.Normal.Overlay_Icon.vis == 1, "...a locked level: purple, its received gems filled, as on the map")
    check(hint.HintText.now:find("Requires: 17/20 <img id=", 1, true) == 1 and drawn.tape == "off" and made == 1,
      "...and the line says what it needs, with the game's icons")
    drawn = {}
    delayed[2][2]()
    check(next(drawn) == nil, "...an older delayed drawing does nothing once another level is highlighted")
    J.is_open = false
    delayed[#delayed][2]()
    check(next(drawn) == nil, "...nor after the Journal was closed")
    -- something arrives while it is open
    do
      local steps, had = {}, #shown
      J.path, J.is_open, logs = "/Test/Journal.Journal_1", true, {}
      journal.SetLevelListToWorld = function(_, i)
        steps[#steps + 1] = "list " .. i
        J.list_filled(ap, widget)
        J.highlighted(ap, journal, 0)
      end
      journal.ActivateLevelListAndSelectCurrentLevel = function(_, i)
        steps[#steps + 1] = "select " .. i
        J.highlighted(ap, journal, i)
      end
      J.refresh(ap)
      check(#steps == 0 and next(drawn) == nil and #logs == 0, "...open, nothing new: nothing is drawn again")
      Diag.lock_message = function(_, level)
        Diag.cur_lock_top, Diag.cur_lock_name = "Requires: 18/20 Final Boss Keys", "Locked: " .. Diag.key_to_name[level]
      end
      J.refresh(ap)
      check(#steps == 0 and hint.HintText.now == "Requires: 18/20 Final Boss Keys" and drawn.GemCrate == "off",
        "...a count went up: only the line and the outlines are drawn again")
      locked["2-3B"] = nil
      J.refresh(ap)
      check(table.concat(steps, ", ") == "list 0, select 1" and J.highlighted_now == 1 and drawn.GemCrate == "todo"
        and btn[2].button.RichText.now:find("TRUCK STOPPED", 1, true) and not btn[2].button.RichText.now:find("LOCKED"),
        "...the level opens: the list is filled again, on the same button (" .. btn[2].button.RichText.now .. ")")
      steps = {}
      J.refresh(ap)
      check(#steps == 0, "...once")
      -- the number of checks left
      local P = require("level_panel")
      local o_left, left = P.checks_left, 9
      P.checks_left = function(row) return row == "3-2" and left or nil end
      J.refresh(ap)
      check(btn[1].button.RichText.now == "HOOK, LINE, AND SINKER (9) {Tawna}" and #steps == 0,
        "...the number of checks left stands after the name (" .. btn[1].button.RichText.now .. ")")
      left = 8
      J.refresh(ap)
      check(btn[1].button.RichText_HL.now == "HOOK, LINE, AND SINKER (8) {Tawna}", "...and follows the checks")
      left = 0
      J.refresh(ap)
      check(btn[1].button.RichText.now == "HOOK, LINE, AND SINKER {Tawna}", "...nothing left: no number")
      P.checks_left = o_left
      locked["2-3B"], J.is_open = true, false
      J.refresh(ap)
      check(#steps == 0, "...not while it is closed")
      Diag.lock_message = function(_, level)
        Diag.cur_lock_top = 'Requires: 17/20 <img id="Gem"/> Final Boss Keys'
        Diag.cur_lock_name = "Locked: " .. Diag.key_to_name[level]
      end
      while #shown > had do shown[#shown] = nil end
      J.path, drawn = nil, {}
    end
    -- a level of a locked dimension: its picture and details do not tell which one it is
    local o_dim, o_msg2 = Locks.node_dim_locked, Diag.lock_message
    Locks.node_dim_locked = function(node) return node == "1-2" end
    Diag.lock_message = function() Diag.cur_lock_top = "Requires: 0/2 Dimension Passes"; Diag.cur_lock_name = "Dimension Locked" end
    clear()
    J.list_filled(ap, widget)
    check(sets(2) == "levelRowName=2-3B label=DIMENSION LOCKED buttonAction=" .. J.DEAD_ACTION .. " levelRowName=RandomLevel"
      and logged("1-2 holds 2-3B hidden"), "...a locked dimension: the button gets the 'random level' picture (" .. sets(2) .. ")")
    J.is_open = true
    J.highlighted(ap, journal, 1)
    check(#shown == 2 and drawn.GemCrate == "off", "...the details are not asked for (its parts are not shown)")
    check(inv.GemCrate.Normal.Overlay_Icon.vis == 1, "...a received gem is not filled: that would tell which level it is")
    for _, g in ipairs(J.GEMS) do inv[g].SetRenderOpacity = function(self, v) self.opacity = v end end
    J.at[1].spot, J.at[1].row = "2-BOSS", "2-BOSS"
    J.highlighted(ap, journal, 1)
    check(shown[3] == "RandomLevel", "...but a hidden boss needs them: the game shows its boss panel")
    check(inv.GemCrate.opacity == 0 and inv.GemHidden.opacity == 0, "...and it has no gems")
    J.at[1].spot, J.at[1].row = "1-2", "2-3B"
    J.highlighted(ap, journal, 1)
    check(inv.GemCrate.opacity == 1 and inv.GemHidden.opacity == 1, "...the next level has them again")
    shown[4] = nil
    check(hint.HintText.now == "Requires: 0/2 Dimension Passes" and star.opacity == 0
      and inv.UI_SP_Journal_Skin_Hint_002.opacity == 0 and inv.UI_SP_Journal_TimeTrial_Hint2.opacity == 0, "...its line says what it needs; no star, skin or time trial")
    J.is_open = false
    Locks.node_dim_locked, Diag.lock_message = o_dim, o_msg2
    shown[3] = nil
    J.highlighted(ap, journal, 6)
    check(#shown == 2, "...a button the mod knows nothing about: the game's own details stay")
    local icon = '<img id="Gem"/>'
    local long = "Checks: " .. (icon .. ", "):rep(6) .. "  Requires: N. Brio's Potion   Items: " .. ("4 " .. icon .. ", "):rep(7)
    local font, aside = J.line_fit("Requires: 1/7 Dimension Passes")
    check(font == 26 and aside == 0 and J.line_fit("") == 26, "...a short line: normal size, in the middle")
    font, aside = J.line_fit(long)
    check(font < 26 and aside > 0 and J.line_fit(("x"):rep(500)) == 14, "...a long one: smaller, and to the right of the list")
    local fits = "Checks: " .. icon .. ", " .. icon .. ", " .. icon .. "   Requires: N. Brio's Potion   Items: 4 " .. icon
      .. ", 3 " .. icon .. ", " .. icon .. ", " .. icon
    font, aside = J.line_fit(fits)
    check(font == 22 and aside > 0, "...the one that overlapped the sixth button (75 letters, seen in the game) too")
    font, aside = J.line_fit(fits, 6)
    check(font == 22 and aside > 0, "...also when the list is known to have six levels")
    font, aside = J.line_fit(fits, 5)
    check(font == 26 and aside < 0, "...five levels or fewer: full size, in the middle of the screen")
    -- a boss: its own panel, its own line
    made, added = 0, {}
    hint.HintText.now = "{Wumpa} 300"
    J.at[2] = { row = "10-BOSS", spot = "10-BOSS", show = "10-BOSS" }
    J.is_open = true
    J.highlighted(ap, journal, 2)
    check(made == 1 and added[1] == hint and hint.HintText.now:find("Requires: 17/20", 1, true) == 1 and hint.at.X == 30 + J.LINE_MIDDLE,
      "...a boss has its own panel and its own line (" .. hint.HintText.now .. ")")
    J.at[2] = nil
    -- the line cannot be made: everything else still works, and it is not tried again
    J.lines, made = {}, 0
    Diag.ui_input_lib = function() made = made + 1; return { Create = function() return nil end } end
    J.is_open, drawn = true, {}
    J.highlighted(ap, journal, 0)
    J.highlighted(ap, journal, 0)
    check(made == 1 and logged("the text line could not be made") and drawn.GemCrate ~= nil,
      "...no line possible: logged once, the gems are drawn all the same")
    check(next(J.line_failed) ~= nil and not J.line_failed[U.path_of(boss)],
      "...only for this panel: the boss's line is still tried")
    -- delayed drawing of the level before stops when another button is highlighted, also one the mod does not know
    local turn = J.turn
    J.highlighted(ap, journal, 99)
    check(J.turn ~= turn, "...an unknown button is highlighted: the level before is not drawn again")
    J.is_open, J.lines, J.line_failed = false, {}, {}
    Diag.ui_input_lib, require("level_panel").level_line = o_lib, o_line
    Panel.draw_outline, U.find = o_draw, o_find
    Diag.save_manager, Diag.check_state, ExecuteWithDelay, ExecuteInGameThread = o_sm, o_state, o_delay, o_game
  end
  -- the level cannot be written: the button still starts the game's level, so it keeps that level's name and lock
  clear()
  local real_set = btn[1].data.SetStringValue
  btn[1].data.SetStringValue = function(self, k, v)
    if tostring(k) == "levelRowName" then error("no") end
    return real_set(self, k, v)
  end
  logs = {}
  J.list_filled(ap, widget)
  check(sets(1) == "label=LOCKED: RUDE AWAKENING buttonAction=" .. J.DEAD_ACTION and logged("LEVEL NOT SET"),
    "...a level that could not be written: the button keeps the name and the lock of the one it starts")
  btn[1].data.SetStringValue = real_set
  Diag.AP.slot.shuffle, locked["2-3B"], J.is_open = o_shuffle, nil, false
  clear()
  -- a button in the middle is not in use: the places are not the spots any more, so nothing is touched
  do
    local o_disabled = btn[1].button.IsDisabled
    local o_last = btn[3].button.IsDisabled
    btn[1].button.IsDisabled, btn[3].button.IsDisabled = o_last, o_disabled
    J.world, logs = "1", {}
    J.list_filled(ap, widget)
    check(sets(2) == "" and sets(3) == "" and logged("left alone"), "...a gap in the list: nothing is touched")
    btn[1].button.IsDisabled, btn[3].button.IsDisabled = o_disabled, o_last
    clear()
  end
  -- the buttons in use are not the dimension's levels: nothing is touched
  J.world, logs = "2", {}
  J.list_filled(ap, widget)
  check(#btn[1].data.sets == 0 and logged("2 buttons in use, 5 levels known: left alone"),
    "...not the number of levels the dimension has: not touched, logged")
  J.world = "FB"
  J.list_filled(ap, widget)
  check(#btn[1].data.sets == 0 and next(J.rows) == nil, "...the flashback levels: not touched")
  local listed, twice = {}, false
  for _, rows in pairs(J.WORLD) do for _, r in ipairs(rows) do twice = twice or listed[r] ~= nil; listed[r] = true end end
  local all = not twice
  for _, key in pairs(require("generated_data").game_keys) do all = all and listed[key] == true end
  check(all, "...every level is in exactly one dimension's list")

  -- choosing a level is not playing it yet
  local function event(row) return { get = function() return { _data = { _dataString = text(row) } } end } end
  local tapes, o_tape, o_nsane, o_sm = {}, Diag.prepare_level_tape, Diag.prepare_level_nsane, Diag.save_manager
  local nsane
  Diag.prepare_level_tape = function(_, key) tapes[#tapes + 1] = key; return true end -- (a received tape was hidden)
  Diag.prepare_level_nsane = function(_, key) nsane = key end
  Diag.save_manager = function() return { SetHasVHSFlashbackCollectible = function(_, k, v)
    tapes[#tapes + 1] = k .. "=" .. tostring(v) end } end
  Diag.entered_level = "7-1"
  J.on_launch(ap, event("3-2"))
  check(Diag.entered_level == "7-1" and J.chosen == "3-2", "...choosing a level: not the level played yet (one can back out)")
  J.level_loaded(ap, "LavaSPGameFlow /L059/Maps/L059_MASTER.L059_MASTER:PersistentLevel.LavaSPGameFlow_1")
  check(Diag.entered_level == "7-1" and J.chosen == nil, "...another level loads (a restart): the level played stays")
  J.on_launch(ap, event("5-3"))
  Diag.journal_forget() -- (a level is started from the map: map_shuffle.lua, LevelSelect)
  Diag.entered_level = "5-3B"
  J.level_loaded(ap, "LavaSPGameFlow /L082/Maps/L082_MASTER.L082_MASTER:PersistentLevel.LavaSPGameFlow_1")
  check(Diag.entered_level == "5-3B",
    "...chosen, never started, then its twin (same map folder) is started from the map: the twin is the level played")
  Diag.entered_level = "7-1"
  J.on_launch(ap, event("3-2"))
  tapes, nsane = {}, nil
  J.backed_out(ap)
  check(J.chosen == nil and table.concat(tapes, " ") == "3-2=true" and nsane == nil,
    "...backing out: nothing is chosen any more, and its received tape is shown again")
  tapes = {}
  J.backed_out(ap)
  check(#tapes == 0, "...opening the Journal without a choice before: nothing to put back")
  J.on_launch(ap, event("3-2"))
  J.level_loaded(ap, "LavaSPGameFlow /L074/Maps/L074_MASTER.L074_MASTER:PersistentLevel.LavaSPGameFlow_1")
  check(Diag.entered_level == "3-2" and tapes[1] == "3-2" and nsane == "3-2",
    "...the chosen level loads: now it is the level played (its tape and N. Sane Relic made ready as on the map)")
  J.level_loaded(ap, "LavaSPGameFlow /L074/Maps/L074_MASTER.L074_MASTER:PersistentLevel.LavaSPGameFlow_2")
  check(Diag.entered_level == "3-2", "...restarted: still that level")
  do -- played again from the results screen: the finish used up the note of the N. Sane Relic, so it is made again
    local R = require("level_results")
    local o_start = R.nsane_start
    R.nsane_start, nsane = { key = "3-2" }, nil
    J.level_loaded(ap, "LavaSPGameFlow /L074/Maps/L074_MASTER.L074_MASTER:PersistentLevel.LavaSPGameFlow_3")
    check(nsane == nil, "...restarted before the finish: the note of the N. Sane Relic stays")
    R.nsane_start = nil
    J.level_loaded(ap, "LavaSPGameFlow /L074/Maps/L074_MASTER.L074_MASTER:PersistentLevel.LavaSPGameFlow_4")
    check(nsane == "3-2", "...played again after the finish: noted again, so the relic can be earned in this run")
    R.nsane_start = o_start
  end
  logs = {}
  J.level_loaded(ap, "LavaSPGameFlow /L096/Maps/L096_MASTER.L096_MASTER:PersistentLevel.LavaSPGameFlow_3")
  check(Diag.entered_level == nil and logged("nothing goes to a wrong one"),
    "...a level started in a way the mod does not know: no level is played, so nothing goes to a wrong one")
  Diag.entered_level = "3-2"
  J.level_loaded(ap, "LavaSPGameFlow /Game/Other/New.New:PersistentLevel.LavaSPGameFlow_4")
  check(Diag.entered_level == nil, "...the same when the level's folder cannot be read from its name")
  Diag.prepare_level_tape, Diag.prepare_level_nsane, Diag.save_manager = o_tape, o_nsane, o_sm
  logs = {}
  J.on_launch(ap, event("10-BOSS"))
  check(logged("NOT BLOCKED although locked"), "...a locked level that gets through is logged")
  J.chosen = nil

  -- the hooks: set once; opening the Journal again (backing out of the Play choice) forgets the chosen level
  local hooks, n = {}, 0
  local o_reg, o_delay = RegisterHook, ExecuteWithDelay
  RegisterHook = function(path, f) hooks[path:match("([^:]+)$")] = f; n = n + 1 end
  ExecuteWithDelay = function(_, f) f() end
  local w = { GetClass = function() return { GetFullName = function()
    return "WidgetBlueprintGeneratedClass /UI/Screens/UI_SP_Journal_Screen.UI_SP_Journal_Screen_C" end } end }
  J.hooked = false
  J.opened(ap, w)
  J.opened(ap, w)
  check(n == 6 and hooks["PopulateLevelList"] and hooks["on launch level"] and hooks["Send Activated Signal"],
    "...hooks the Journal, its list and its buttons once")
  J.world = "2"
  clear()
  local read_again = 0
  hooks["PopulateLevelList"]({ get = function() return { UI_SP_Journal_LevelList = widget,
      GetAllLevelProgression = function() read_again = read_again + 1 end } end },
    { get = function() return text("1") end })
  check(J.world == "1" and #btn[1].data.sets == 2 and read_again == 1,
    "...a dimension's list is filled: written for that dimension, and the save is read again")
  J.chosen = "3-2"
  hooks["Activate"]()
  check(J.chosen == nil and J.is_open, "...opened again after backing out: no level is chosen any more")
  hooks["Deactivate"]()
  check(not J.is_open, "...closed")
  -- where it opens: the spot you stand on, not the dimension in the level's own key
  do
    local o_on, o_node, o_keys, o_list = Diag.on_map, Diag.current_node, Diag.node_keys, J.highlighted
    local calls, standing = {}, "1-2"
    Diag.on_map, Diag.current_node = function() return true end, function() return {} end
    Diag.node_keys = function() return standing, "3-2" end
    J.highlighted = function(_, _, i) J.highlighted_now = i end
    local journal = { UI_SP_Journal_LevelList = widget, GetAllLevelProgression = function() end,
      UI_SP_Journal_WorldLine = { selectWorld = function(_, i) calls[#calls + 1] = "dot " .. i end } }
    local function param(v) return { get = function() return v end } end
    journal.SetWorldSelectorToWorld = function(_, i) calls[#calls + 1] = "title " .. i end
    journal.SetLevelListToWorld = function(_, i)
      calls[#calls + 1] = "list " .. i
      hooks["PopulateLevelList"](param(journal), param(text(tostring(i + 1))))
      J.highlighted_now = 0
    end
    journal.ActivateLevelListAndSelectCurrentLevel = function(_, i) calls[#calls + 1] = "select " .. i; J.highlighted_now = i end
    J.world, J.chosen = "3", nil
    hooks["Activate"](param(journal), param(true))
    check(table.concat(calls, ", ") == "title 0, list 0, dot 0, select 1" and J.world == "1" and journal.worldSelectedIndex == 0,
      "...it opens at the dimension and the spot you stand on, its dot lit (" .. table.concat(calls, ", ") .. ")")
    calls = {}
    hooks["Activate"](param(journal), param(true))
    check(#calls == 0, "...already there: nothing to do")
    J.world, J.chosen = "3", "3-2"
    hooks["Activate"](param(journal), param(true))
    check(#calls == 0 and J.world == "3", "...back from the Play choice: it stays where it was")
    standing = "FBNode_02"
    hooks["Activate"](param(journal), param(true))
    check(#calls == 0, "...a flashback tape's spot: the game's own choice")
    Diag.on_map, Diag.entered_level = function() return false end, "3-2"
    check(J.spot_now() == "5-1", "...in a level: the spot of the level being played")
    Diag.on_map, Diag.current_node, Diag.node_keys, J.highlighted = o_on, o_node, o_keys, o_list
    J.highlighted_now, J.is_open, J.chosen = nil, false, nil
  end
  -- no seed: nothing is locked, nothing is touched
  Diag.AP = nil
  btn[2].data.sets = {}
  J.world = "1"
  J.list_filled(ap, widget)
  check(#btn[2].data.sets == 0 and J.level_open("10-BOSS"), "...no seed: nothing is locked")
  RegisterHook, ExecuteWithDelay = o_reg, o_delay
  J.rows, J.at, J.world = {}, {}, nil
  Diag.AP, Diag.is_node_locked, Diag.lock_message, Diag.entered_level, Diag.ap_say = o_ap, o_locked, o_msg, o_entered,
    o_say
end

check(#errors == 0, "no errors outside the mod's own error handling (" .. #errors .. ")")
for i = 1, math.min(#errors, 15) do print("      " .. errors[i]) end

os.exit(fails == 0 and 0 or 1)
