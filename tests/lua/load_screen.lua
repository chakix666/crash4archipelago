-- The mod on stand-ins for UE4SS (see standins.lua): drawing: the message feed, widgets kept with a guard, the level panel, map cinematics.
dofile(arg[2] .. "/standins.lua")
local Diag = require("diag")
local Chat = require("ui_chat")
local Box = require("ui_connectbox")
local Core = require("core").core
local Map, Setup = require("map_shuffle"), require("map_setup")
local Panel = require("level_panel")
local Locks = require("locks")
local Results = require("level_results")
local Feed = require("ui_feed")
local Status = require("ui_status")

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
local tmp = temp_name()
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
  local Map = require("map_shuffle")
  Setup.arrival_marked, Map.unlocked_rows = { ["Arrive5-1"] = true }, { ["5-1"] = true }
  Diag.core.save_may_change(ap)
  check(next(Setup.arrival_marked) == nil and next(Map.unlocked_rows) == nil,
    "...what was written into the last save (levels unlocked, cinematics seen) is written into the next one too")
  check(ap.synced_session == nil and Diag.sync.dry_done == nil,
    "back at the main menu: the save re-sync runs again for the next save loaded")
end
-- a named table: a game object put where a plain value was is kept by name too
do
  local U = require("util")
  local c = U.named({ box = false, n = 1 })
  c.box = test_object("/Test/Later", { IsValid = function() return true end })
  check(c.n == 1 and c.box == test_objects["/Test/Later"] and rawget(c, "box") == nil, "a named table: plain, then an object")
  delete_object("/Test/Later")
  check(c.box == nil and #touched == 0, "...the game deletes it: nothing, and it is not asked anything")
  c.box = "plain again"
  check(c.box == "plain again", "...and a plain value again")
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
  check(Diag.on_map() == true and Map.map_flow() ~= nil, "map flow by name: on the map while it is found")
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
  Setup.arrival_marked = {}
  local lines = {}
  local ap = { log = function(m) lines[#lines + 1] = m end }
  local nodes = { node("Arrive5-1"), node("None"), node(""), node("Arrive1-1"), node("Arrive5-1") }
  Setup.mark_arrival_cinematics_seen(ap, nodes)
  check(#set == 1 and set[1] == "Arrive5-1=true" and lines[1]:find("marked as seen (1): Arrive5-1", 1, true),
    "arrival cinematics: not yet seen ones marked as seen (empty names and seen ones left alone)")
  Setup.mark_arrival_cinematics_seen(ap, nodes)
  check(#set == 1, "...once per game session: the next map load calls nothing")
  Diag.save_manager, Diag.seed_mode, FName = o_sm, o_seed, o_fname
  Setup.arrival_marked = {}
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

finish()
