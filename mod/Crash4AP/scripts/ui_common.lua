-- SHARED UI HELPERS for the in-game UI files (ui_feed, ui_items, ui_status, ui_connectbox, ui_chat).
--
-- How the game draws our widgets:
--   * Widgets we add are only drawn inside an Overlay panel: on the map the map screen's Overlay_Button_Bottom_Left
--     (feed, chat) and Overlay_Button_Bottom_Right (items panel, status, connect box); in levels the HUD's root
--     Overlay. Widgets added to a CanvasPanel never show, nor does a screen of our own.
--   * Colours: write the numbers into the widget's own colour struct (a new table arrives as zeros), in Unreal's
--     "linear" colour numbers (Diag.ui_linear). Font: the game's UI_Body_Font via the widget's Font struct.
-- More in docs/FINDING_HOOKS.md ("Drawing on screen").
local Diag = require("diag")
-- (This file's own names live in its own table, Common; only the names other files use stay on the
-- shared Diag table: Diag.ui_boxes_forget, Diag.ui_colours, Diag.ui_flow_class, Diag.ui_flow_path,
-- Diag.ui_game_flow_created, Diag.ui_hud_host, Diag.ui_in_level, Diag.ui_level_forget, Diag.ui_level_gen,
-- Diag.ui_level_host, Diag.ui_linear, Diag.ui_watch_level_screen, Diag.ui_watching. Tests reach the rest through
-- require("ui_common").)
local Common = {}
local U = require("util")

-- A new widget of the mod (`outer`: the widget tree of the screen it goes into), nil when the game cannot make it.
-- `part` names it, e.g. Crash4AP_Feed_12: two widgets with one name would be the same object.
local made = 0
function Common.new_widget(class_path, outer, part)
  local cls = StaticFindObject(class_path)
  if not U.valid(cls) then return nil end
  made = made + 1
  local ok, w = pcall(StaticConstructObject, cls, outer, FName("Crash4AP_" .. part .. "_" .. made))
  return ok and U.valid(w) and w or nil
end

-- One of the map screen's overlays by the end of its name; returns it and the screen, nil when it is not there.
function Common.map_overlay(name)
  local screen = FindFirstOf("UI_SP_Map_Screen_C")
  if not U.valid(screen) then return nil end
  local of_screen, last = U.path_of(screen) or "", "." .. name
  for _, o in ipairs(FindAllOf("Overlay") or {}) do
    local path = U.path_of(o)
    if path and path:find(of_screen, 1, true) and path:sub(-#last) == last then return o, screen end
  end
end

-- Archipelago's colours (worlds/crash4/feed.py COLOURS), as hex, plus our own (grey for missing items and hints,
-- amber for "in progress" / "needs you").
Diag.ui_colours = {
  magenta = "EE00EE", yellow = "FAFAD2", plum = "AF99EF", slateblue = "6D8BE8", cyan = "00EEEE",
  salmon = "FA8072", green = "00FF7F", blue = "6495ED", red = "EE0000", orange = "FF7700", white = "FFFFFF",
  grey = "6E6E6E", amber = "FFD24D",
}

-- Unreal wants "linear" colour numbers; a hex colour is sRGB, so convert (else the colours look washed out).
function Diag.ui_linear(hex)
  local function ch(i)
    local v = tonumber(hex:sub(i, i + 1), 16) / 255
    if v <= 0.04045 then return v / 12.92 end
    return ((v + 0.055) / 1.055) ^ 2.4
  end
  return { R = ch(1), G = ch(3), B = ch(5), A = 1.0 }
end

-- ------------------------------------------------------------------ boxes in levels (F1 / F2)
-- ------------------------------------------------------------------ the level screen (HUD), watched
-- Restarting a level builds a NEW level screen (UI_SP_HUD_Screen_PC_C) without any "game flow created" event, and
-- everything we drew on the old one is freed with it: touching it then crashes the game. So the mod watches every new widget the game creates (one class-name
-- check each) and, on a new level screen:
--   1. forgets everything on the old level screen without touching it (status line, feed lines, an open box);
--   2. a second later takes the new screen itself as the place to draw (no search, which would run at most every
--      10 s and show the status line late).
-- Also forgotten the moment the game makes any new game flow (a level, a RESTART, the map, the menu):
-- a restart makes a new game flow first and the new level screen a few seconds later; in between the
-- mod still drew on the freed old screen. Only in a level (Diag.ui_in_level, from the game flow's class) is a level
-- screen taken and the level status line drawn (the title screen has such a screen too).
Diag.ui_level_gen = 0          -- counts new level screens and new game flows
Diag.ui_hud_host = nil         -- { overlay, tree, kind = "level", gen } of the current level screen
Diag.ui_in_level = false       -- the last game flow was a level (LavaSPGameFlow)

-- Forget everything on the old level screen. Only the mod's own notes are changed (no game calls), so this is safe
-- inside the game's "new object" notifications; an open box is let go a moment later (Diag.ui_boxes_forget).
function Diag.ui_level_forget()
  Diag.status_level = nil
  Diag.ui_hud_host = nil
  if Diag.feed_host and Diag.feed_host.kind == "level" then
    Diag.feed_host = nil
    Diag.feed_widgets = {}
    for _, m in ipairs(Diag.feed_msgs or {}) do m.widget_path = nil end -- (faded lines point at the old screen)
  end
end

-- Called by core.lua the moment the game makes a new game flow.
-- A level started again makes new tapes: the ones of the try before are gone, and looking for something that is gone is
-- the slowest lookup there is (up to 0.3 s each, at the finish line). One made in the last seconds is the new level's own.
function Common.forget_old_tapes()
  for path, tape in pairs(Diag.tapes) do
    if Diag.now_ms() - (tape.made or 0) > 5000 then Diag.tapes[path] = nil end
  end
end
function Diag.ui_game_flow_created(obj)
  local cls
  pcall(function() cls = obj:GetClass():GetFName():ToString() end)
  U.forget_gone()
  Diag.ui_in_level = cls == "LavaSPGameFlow"
  Diag.ui_flow_class = cls
  -- its path: the effects ask the game for the player's controller with it (no search; effects.lua)
  Diag.ui_flow_path = U.path_of(obj)
  Diag.feed_level_over = false -- a new level / map / menu: the finished level's results screen is gone (ui_feed.lua)
  -- no level any more (map / menu): forget the old level's finish line and its tapes
  if cls ~= "LavaSPGameFlow" then Diag.level_end_path, Diag.tapes = nil, {} else Common.forget_old_tapes() end
  Diag.ui_level_gen = Diag.ui_level_gen + 1
  Diag.ui_level_forget()
end

function Common.level_screen_ready(AP, hud, gen)
  if gen ~= Diag.ui_level_gen or not Diag.ui_in_level or (Diag.on_map and Diag.on_map()) then return end
  if (Diag.cbox and Diag.cbox.where == "level") or (Diag.chat and Diag.chat.where == "level") then
    U.guard(Diag.ui_boxes_forget) -- a box on the old level screen: let it go (input back to the game)
  end
  local root, tree
  pcall(function() tree = hud.WidgetTree; root = tree.RootWidget end)
  if not (root and U.valid(root)) then return end
  Diag.ui_hud_host = U.host_of_screen(hud, "level", gen) -- (its name only: util.lua)
  Diag.feed_host = Diag.feed_host or Diag.ui_hud_host
  if AP then AP.log("[ui] new level screen #" .. gen .. ": drawing there") end
end

function Diag.ui_watch_level_screen(AP)
  if Diag.ui_watching then return end
  local ok = pcall(NotifyOnNewObject, "/Script/UMG.UserWidget", function(obj)
    local name
    pcall(function() name = obj:GetClass():GetFName():ToString() end)
    if name == "UI_SP_Journal_Screen_C" and Diag.journal_opened then
      U.guard(Diag.journal_opened, AP, obj)
      return
    end
    if name == "UI_SP_LevelEntry_Layout_002_C" and Diag.preview_opened then
      U.guard(Diag.preview_opened, AP, obj)
      return
    end
    if Diag.journal_names and Diag.journal_names[name] then
      U.guard(Diag.journal_names[name], AP, obj, name)
      return
    end
    if name ~= "UI_SP_HUD_Screen_PC_C" then return end
    Diag.ui_level_gen = Diag.ui_level_gen + 1
    local gen = Diag.ui_level_gen
    Diag.ui_level_forget()
    local path = U.path_of(obj) -- (its name only: a quick restart can delete it before the second is over)
    ExecuteWithDelay(1000, function() ExecuteInGameThread(function()
      if gen ~= Diag.ui_level_gen then return end
      local hud = U.find(path)
      if hud then U.guard(Common.level_screen_ready, AP, hud, gen)
      else AP.log("[ui] level screen #" .. gen .. " is gone before it was taken") end
    end) end)
  end)
  Diag.ui_watching = ok
  AP.log("[ui] watching for new level screens: " .. tostring(ok))
end

-- The level screen (the HUD's root Overlay): the one the game just made, else the feed's, else looked for once.
function Diag.ui_level_host(AP)
  if Diag.feed_level_over then return nil end -- a finished level's screen is on its way out: never draw there
  if Diag.ui_hud_host and Diag.ui_hud_host.gen == Diag.ui_level_gen then return Diag.ui_hud_host end
  local host = Diag.feed_host
  if host and host.kind == "level" and U.valid(host.overlay) then return host end
  host = Diag.feed_find_host and Diag.feed_find_host(AP)
  if host and host.kind == "level" then
    if not Diag.feed_host then Diag.feed_host = host end
    return host
  end
  return nil
end

-- (The level does not freeze while a box is open: slowing the game clock to 0.0001 stops enemies but not the relic
-- timer. Boxes in levels only keep the keys from the game.)

-- The screen changed (map <-> level, or a new level) while a box was open: the box and its screen are gone. Forget
-- it, never touch its widgets (a freed widget crashes the game); give the
-- game its input back with the player controller of the new screen.
function Diag.ui_boxes_forget()
  if not (Diag.cbox or Diag.chat) then return end
  local AP = Diag.AP
  Diag.cbox, Diag.chat = nil, nil
  Diag.typing = false
  Diag.feed_lift = 0
  pcall(function()
    local pc = FindFirstOf("LavaPlayerController") or FindFirstOf("PlayerController")
    Diag.ui_input_lib():SetInputMode_GameOnly(pc)
    pc.bShowMouseCursor = false
  end)
  if AP then AP.log("[ui] the screen changed with a box open: box forgotten, game input back") end
end

return Common
