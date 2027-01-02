-- The mod on stand-ins for UE4SS (see standins.lua): locks, passes, N. Verted, the finish line by name, leaving the map.
dofile(arg[2] .. "/standins.lua")
local Diag = require("diag")
local Map = require("map_shuffle")
local Panel = require("level_panel")
local Locks = require("locks")
local Effects = require("effects")
local Feed = require("ui_feed")
local Items = require("ui_items")

-- N. Sane Relics as a lock kind: the map counts and shows them
do
  local ap = Diag.AP
  local o_slot, o_rec = ap.slot, ap.received
  ap.slot = { locks = { ["2-1"] = { nsane = 2 } }, shuffle_masks = false, shuffle_characters = false,
    dimension_passes = 0 }
  ap.received = { pass = {}, mask = {}, character = {}, counts = { nsane = 1 } }
  check(Diag.is_node_locked("2-1", "2-1"), "an N. Sane Relic lock: 1 of 2 received = locked")
  local top = Diag.lock_message("2-1", "2-1")
  check(top:find('1/2 <img id="Nsane"/>', 1, true) ~= nil, "...the panel says 1/2 with the N. Sane icon")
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
  local top = Diag.lock_message("10-1", "10-1")
  check(top == "Requires: 0/1 Dimension Passes", "...Cortex Island's node says 0/1 Dimension Passes")
  top = Diag.lock_message("2-1", "2-1")
  check(top == "Requires: 0/2 Dimension Passes", "...The Hazardous Wastes' node says 0/2 (it is 2nd)")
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
  top = Diag.lock_message("10-BOSS", "10-BOSS")
  check(top == "Requires: 0/4 Final Boss Keys",
    "...says 0/4 Final Boss Keys (not the dimension pass: " .. tostring(top) .. ")")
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
  top = Diag.lock_message("2-1", "2-1")
  check(top:find('2/3 <img id="GemNverted"/>', 1, true) ~= nil, "...N. Verted gems: 2/3 with the N. Verted gem icon")
  top = Diag.lock_message("2-2", "2-2")
  check(top:find('1/2 <img id="Gem"/>/<img id="GemNverted"/>', 1, true) ~= nil, "...any gem: both gem icons")
  top = Diag.lock_message("2-3", "2-3")
  check(top:find('0/1 <img id="RelicT1"/>', 1, true) ~= nil, "...Sapphire: the Sapphire relic icon")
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
    do -- a restart: the new level's tape may be made just before its game flow
      local o_now, now = Diag.now_ms, 100000
      Diag.now_ms = function() return now end
      Diag.tapes = { ["/Old.Tape"] = { made = 40000 }, ["/Over.Tape"] = { made = 94999 },
        ["/Under.Tape"] = { made = 95000 }, ["/New.Tape"] = { made = 100000 } }
      Diag.ui_game_flow_created({ GetClass = function() return { GetFName = function() return
        { ToString = function() return "LavaSPGameFlow" end } end } end })
      check(Diag.tapes["/New.Tape"] and not Diag.tapes["/Old.Tape"],
        "...a restart forgets the tape of the try before (looking for it at the finish line took 0.3 s)")
      check(Diag.tapes["/Under.Tape"] and not Diag.tapes["/Over.Tape"], "...made up to 5 s before the restart: kept")
      Diag.now_ms = o_now
    end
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

finish()
