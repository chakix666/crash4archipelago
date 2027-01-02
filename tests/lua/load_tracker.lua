-- The mod on stand-ins for UE4SS (see standins.lua): the level preview and the Tracker.
dofile(arg[2] .. "/standins.lua")
local Diag = require("diag")
local Box = require("ui_connectbox")
local Panel = require("level_panel")
local Locks = require("locks")
local Items = require("ui_items")
local D = require("generated_data")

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

finish()
