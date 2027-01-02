-- The mod on stand-ins for UE4SS (see standins.lua): loading the whole mod, its set-up, the levels' numbering, when the save is looked at.
dofile(arg[2] .. "/standins.lua")
local Diag = require("diag")
local Chat = require("ui_chat")
local Box = require("ui_connectbox")
local Core = require("core").core
local Map, Setup = require("map_shuffle"), require("map_setup")
local Panel = require("level_panel")
local Locks = require("locks")
local Common = require("ui_common")
local Results = require("level_results")
local Effects = require("effects")
local Probes = require("debug_probes")
local Feed = require("ui_feed")
local Status = require("ui_status")
local Items = require("ui_items")

-- ---------------------------------------------------------------- load
local ok, err = load_ok, load_error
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

-- the core file is core.lua (it was diagnostics.lua; hooks.lua must load it by its new name)
check(type(Core) == "table" and package.loaded["diagnostics"] == nil and
  not io.open(arg and arg[1] and (arg[1] .. "/diagnostics.lua") or "diagnostics.lua", "r"),
  "the core file is core.lua: loaded under that name, and no diagnostics.lua left beside it")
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
    "each file keeps its own names (" .. table.concat(left, " ") .. "), the shared ones on Diag")
end
-- the effects, the level results and the shared UI helpers keep their own names
do
  local left = {}
  for _, name in ipairs({ "lives_rules", "level_rules", "level_nsane", "time_trial_result", "ui_level_screen_ready" }) do
    if Diag[name] ~= nil then left[#left + 1] = name end
  end
  check(#left == 0 and Effects.lives_rules and Results.level_nsane and Common.level_screen_ready
    and Diag.apply_effect and Results.level_results and Diag.ui_boxes_forget,
    "each file keeps its own names (" .. table.concat(left, " ") .. "), the shared ones on Diag")
end
-- the locks and the level panel keep their own names
do
  local left = {}
  for _, name in ipairs({ "final_boss_missing", "dim_rank", "items_summary", "level_has_nverted_todo" }) do
    if Diag[name] ~= nil then left[#left + 1] = name end
  end
  check(#left == 0 and Locks.final_boss_missing and Locks.dim_rank and Panel.items_summary
    and Panel.level_has_nverted_todo and Diag.is_node_locked and Diag.lock_message and Diag.apply_level_overlay,
    "each file keeps its own names (" .. table.concat(left, " ") .. "), the shared ones on Diag")
end
-- the map shuffle and the core file keep their own names; hooks.lua's shared ones stay on Diag
do
  local left = {}
  for _, name in ipairs({ "load_all_islands", "check_return", "count_closed_nodes", "cinematic_ended",
      "newsave_to_map" }) do
    if Diag[name] ~= nil then left[#left + 1] = name end
  end
  check(#left == 0 and Setup.load_all_islands and Map.check_return and Core.cinematic_ended and Core.newsave_to_map
    and Diag.install and Diag.level_gen and Diag.on_map and Diag.map_ready and Diag.apply_effect,
    "each file keeps its own names (" .. table.concat(left, " ") .. "), the shared ones on Diag")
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
  Setup.open_when_game_ready({ log = function(m) lines[#lines + 1] = m end })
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
  local slow, unseen = Setup.unlock_cinematics_check({ log = function(m) lines[#lines + 1] = m end })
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
Results.level_later({ log = function() end }, 1000, "test", function() ran = ran + 1 end)
run_delayed(1)
check(ran == 1, "delayed level work runs when no new level started")
Results.level_later({ log = function() end }, 1000, "test", function() ran = ran + 1 end)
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
run_delayed(2)

-- the save is looked at every 10 s (every fifth 2 s step), and at once when a new clear or item arrives
do
  local o_sig, o_enforce, o_hidden = Diag.sync.state_sig, Diag.sync.enforce, Diag.tape_hidden_for
  local sig, did = "0/0", {}
  Diag.sync.state_sig = function() return sig end
  local failing
  Diag.sync.enforce = function() did[#did + 1] = "save"; return failing or {} end
  local ap = { log = function() end, scan = function() did[#did + 1] = "scan" end }
  local function step(tick) did = {}; Diag.core.save_check(ap, tick, function() end); return table.concat(did, " ") end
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

-- an error inside a step of the mod is logged once, and the steps after it go on
do
  local U = require("util")
  local function broken(x) error("no such widget " .. tostring(x)) end
  local function step(x) return U.guard(function() broken(x) end) end -- (a new function value each time, as in the mod)
  check(step(1) == false and #caught == 1 and caught[1]:find("load_setup.lua:%d+: no such widget 1"),
    "guard: an error is caught and reported with its place")
  step(1)
  check(#caught == 1, "...the same one again: not reported again")
  step(2); step(3); step(4)
  check(#caught == 3, "...at most three different ones for one function")
  U.guard(Diag.no_such_function, 1)
  check(#caught == 4 and caught[4]:find("load_setup.lua", 1, true), "...a function that does not exist: says who called it")
  local ok, a, b = U.guard(function(x) return x, nil end, "got")
  check(ok == true and a == "got" and b == nil and #caught == 4, "...no error: returns what the function returns")
  caught = {}
end

finish()
