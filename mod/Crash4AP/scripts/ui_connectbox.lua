-- CONNECT BOX, EXPERIMENT 1 (in-game UI step 4b, 2026-11-29): can the player type into a text box we add?
--
-- The finished feature (owner's design): a box for server / slot / password that opens on a hotkey, to switch to
-- another server; the mod writes connect.txt and the client connects. Before building it we must know:
--   1. does a text box we add (UMG EditableTextBox, in a map Overlay like the items panel) receive key presses?
--   2. can the game be kept from ALSO using those keys (Crash walking, menus opening, Enter starting a level)?
--
-- Test (map only): F1 opens the box at the right, under the items panel, and
--   * gives it keyboard focus (SetKeyboardFocus, then SetUserFocus with the player controller), and
--   * when Diag.cbox_ui_only is on, switches the game to "UI only" input (WidgetBlueprintLibrary
--     SetInputMode_UIOnlyEx) so the game itself should not see the keys; F1 again closes the box and switches back
--     to normal game input (SetInputMode_GameOnly).
-- (Key: F11 at first; F1 since 2026-11-29, as F11 also takes the game out of fullscreen.)
-- RESULT of experiment 1 (2026-11-29, owner + log): every step worked. The box appeared, had keyboard focus at once,
-- got all typing (letters, w a s d, Backspace) while Crash and the map menus ignored the keys; F11 closed it and game
-- input came back. Enter did NOT start a level: the box kept its text and gave up keyboard focus (so "text kept and
-- focus lost" can serve as "Enter pressed"). Typing in game works: the real connect box can be built.
-- Every step logs "[cbox] ..." with whether it worked; while open, the box's text is logged once a second when it
-- changes, with whether the box has keyboard focus. Nothing is sent anywhere yet: this round only watches.
local Diag = require("diag")
local U = require("util")
local valid = U.valid

Diag.cbox_on = true          -- experiment switch
Diag.cbox_ui_only = true     -- switch the game to "UI only" input while the box is open
Diag.cbox_top = -330         -- position: relative to the top of the bottom-right prompt overlay (under the panel)
Diag.cbox_width = 520
Diag.cbox = nil              -- the open box: { widget, pc, last_text, ui_only }

local made = 0
local function new_widget(class_path, outer)
  local cls = StaticFindObject(class_path)
  if not valid(cls) then return nil end
  made = made + 1
  local ok, w = pcall(StaticConstructObject, cls, outer, FName("Crash4AP_ConnectBox_" .. made))
  if ok and valid(w) then return w end
  return nil
end

local function step(AP, what, fn)
  local ok, err = pcall(fn)
  AP.log("[cbox] " .. what .. ": " .. (ok and "ok" or ("FAILED " .. tostring(err))))
  return ok
end

local function input_lib()
  return StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
end

local function box_text(box)
  local t
  pcall(function() t = box:GetText():ToString() end)
  return t
end

local function has_focus(box)
  local f
  pcall(function() f = box:HasKeyboardFocus() end)
  return f
end

function Diag.cbox_open(AP)
  if not Diag.on_map() then AP.log("[cbox] F1: only on the world map"); return end
  local host = Diag.items_find_host and Diag.items_find_host()
  if not (host and valid(host.overlay)) then AP.log("[cbox] F1: no map overlay found"); return end
  local box = new_widget("/Script/UMG.EditableTextBox", host.tree)
  if not box then AP.log("[cbox] could not make an EditableTextBox"); return end
  -- look: the game's font, white text on a dark box (our own colours, in case the engine's default style is missing)
  step(AP, "style (font, colours, width)", function()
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
  step(AP, "hint text", function() box:SetHintText(FText("Test: type here, then press F1")) end)
  local slot
  if not step(AP, "add to the map overlay", function() slot = host.overlay:AddChildToOverlay(box) end) then return end
  pcall(function()
    slot:SetHorizontalAlignment(3) -- right
    slot:SetVerticalAlignment(1)   -- top
    slot:SetPadding({ Left = 0, Top = Diag.cbox_top, Right = 0, Bottom = 0 })
  end)
  local pc = FindFirstOf("LavaPlayerController") or FindFirstOf("PlayerController")
  Diag.cbox = { widget = box, pc = pc, last_text = "", ui_only = false }
  step(AP, "SetKeyboardFocus", function() box:SetKeyboardFocus() end)
  if valid(pc) then step(AP, "SetUserFocus(player controller)", function() box:SetUserFocus(pc) end) end
  if Diag.cbox_ui_only and valid(pc) then
    local lib = input_lib()
    Diag.cbox.ui_only = step(AP, "input mode UI only", function() lib:SetInputMode_UIOnlyEx(pc, box, 0) end)
  end
  if Diag.feed_local then
    pcall(Diag.feed_local, { { "orange", "Connect box test: " }, { "white", "type something, then press F1" } })
  end
  ExecuteWithDelay(500, function() ExecuteInGameThread(function()
    if Diag.cbox and Diag.cbox.widget == box then
      AP.log("[cbox] 0.5 s after opening: keyboard focus = " .. tostring(has_focus(box)))
    end
  end) end)
end

function Diag.cbox_close(AP)
  local c = Diag.cbox
  if not c then return end
  Diag.cbox = nil
  AP.log("[cbox] closed. Final text: '" .. tostring(box_text(c.widget)) .. "' (keyboard focus was "
    .. tostring(has_focus(c.widget)) .. ")")
  if c.ui_only and valid(c.pc) then
    local lib = input_lib()
    step(AP, "input mode back to game", function() lib:SetInputMode_GameOnly(c.pc) end)
  end
  pcall(function() c.widget:RemoveFromParent() end)
end

-- Once a second from the feed loop: log the text whenever it changed. Closes the box when leaving the map.
function Diag.cbox_tick(AP)
  local c = Diag.cbox
  if not c then return end
  if not Diag.on_map() or not valid(c.widget) then Diag.cbox_close(AP); return end
  local t = box_text(c.widget)
  if t ~= c.last_text then
    c.last_text = t
    AP.log("[cbox] text now: '" .. tostring(t) .. "' (keyboard focus " .. tostring(has_focus(c.widget)) .. ")")
  end
end

function Diag.cbox_install(AP)
  if not Diag.cbox_on or Diag.cbox_installed then return end
  Diag.cbox_installed = true
  local ok = pcall(RegisterKeyBind, Key.F1, function() ExecuteInGameThread(function()
    if Diag.cbox then pcall(Diag.cbox_close, AP) else pcall(Diag.cbox_open, AP) end
  end) end)
  AP.log("[cbox] connect box experiment: F1 on the map " .. (ok and "ready" or "could NOT be bound"))
end

return Diag
