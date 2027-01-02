-- The mod on stand-ins for UE4SS (see standins.lua): walking the map: lookups at a level's start, cutscenes, Enter on a locked spot.
dofile(arg[2] .. "/standins.lua")
local Diag = require("diag")
local Core = require("core").core
local Map = require("map_shuffle")
local Effects = require("effects")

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

finish()
