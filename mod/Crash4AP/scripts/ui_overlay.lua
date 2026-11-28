-- UI OVERLAY: our own text on screen (in-game message feed and collected-items panel, see DESIGN.md
-- "In-game client UI"). Part of the game-side mod; diagnostics.lua loads it.
--
-- EXPERIMENT 1 (2026-11-28): can we put our own coloured text on screen at all?
--   Result of try 1: making the text works (every step ok), but it went onto a HIDDEN screen: the game keeps all
--   its menus "in the viewport" and only hides them. Try 2 picks a screen that is shown (logs each one's visibility).
--   Result of try 2: the right screen (UI_SP_Map_Screen_C, the only one shown on the map), every step ok, still
--   nothing visible. Most likely the FONT: a new text block uses the engine's default font, which a finished game may
--   not ship, and without a font it draws nothing. Try 3 borrows the font of a text the screen already shows, logs
--   our text's measured size a moment later (0 x 0 = nothing to draw), and also supports Overlay screens (the HUD
--   in a level is one).
--   Step 1 (read only): log the game's screens (UserWidgets) that are shown right now, with the kind of panel each
--                       one is built on. Lines start with "[ui] screen".
--   Step 2: add a short line made of two text blocks (two colours, Archipelago's magenta and plum) to one of those
--           screens, bottom left. Each step logs "[ui] ..." with ok / failed, so a problem points at one call.
-- Runs once per map load (and once in a level, a few seconds after it starts) while Diag.ui_test is on.
local Diag = require("diag")
local U = require("util")
local valid = U.valid

Diag.ui_test = true

-- Archipelago's colours (worlds/crash4/feed.py COLOURS), as hex.
Diag.ui_colours = {
  magenta = "EE00EE", yellow = "FAFAD2", plum = "AF99EF", slateblue = "6D8BE8", cyan = "00EEEE",
  salmon = "FA8072", green = "00FF7F", blue = "6495ED", red = "EE0000", orange = "FF7700", white = "FFFFFF",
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

local function class_name(obj)
  local n = "?"
  pcall(function() n = obj:GetClass():GetFName():ToString() end)
  return n
end

-- Step 1: the screens shown right now. Returns a list of { widget, name, root, root_class }.
function Diag.ui_screens(AP, where)
  local out = {}
  for _, w in ipairs(FindAllOf("UserWidget") or {}) do
    pcall(function()
      if not w:IsValid() then return end
      local full = w:GetFullName()
      if full:find("Default__", 1, true) or full:find("WidgetArchetype", 1, true) then return end
      if not w:IsInViewport() then return end
      local root
      pcall(function() root = w.WidgetTree.RootWidget end)
      -- "in the viewport" is not "shown": the game keeps all its menus in the viewport and hides them
      -- (ESlateVisibility: 0 Visible, 1 Collapsed, 2 Hidden, 3 HitTestInvisible, 4 SelfHitTestInvisible)
      local vis = -1
      pcall(function() vis = tonumber(w:GetVisibility()) or -1 end)
      local e = { widget = w, name = class_name(w), root = root, root_class = root and class_name(root) or "none",
                  vis = vis, shown = vis ~= 1 and vis ~= 2 }
      out[#out + 1] = e
    end)
  end
  AP.log("[ui] screens shown " .. where .. ": " .. #out)
  for i, e in ipairs(out) do
    if i > 25 then AP.log("[ui]   ..."); break end
    AP.log("[ui] screen " .. e.name .. " (root: " .. e.root_class .. ", visibility " .. e.vis ..
      (e.shown and ", SHOWN" or ", hidden") .. ")")
  end
  return out
end

-- Pick the screen to host our text: one that is SHOWN and built on a CanvasPanel (free positioning). On the map
-- the map screen itself (UI_SP_Map_Screen_C: it has the Enter / PLAY LEVEL prompt; experiment 1 picked the hidden
-- map pause menu, UI_SP_Map_Menu_Screen_C), in a level the HUD.
function Diag.ui_pick_host(screens, where)
  local best, best_score
  for _, e in ipairs(screens) do
    if (e.root_class == "CanvasPanel" or e.root_class == "Overlay") and e.shown ~= false then
      local n = e.name:lower()
      local score = 1
      if where == "map" and (n:find("map") or n:find("overland")) then score = 3 end
      if where == "map" and n == "ui_sp_map_screen_c" then score = 5 end
      if n:find("menu") or n:find("options") or n:find("gallery") or n:find("journal") then score = 0 end
      if where == "level" and n:find("hud") then score = 3 end
      if e.root_class == "Overlay" and score > 0 then score = score - 0.5 end -- a canvas places text more freely
      if n:find("level_info") then score = 0 end -- the level panel moves and fades: not a good host
      if score > 0 and (not best_score or score > best_score) then best, best_score = e, score end
    end
  end
  return best
end

local made = 0
local function new_widget(AP, class_path, outer, what)
  local cls = StaticFindObject(class_path)
  if not valid(cls) then AP.log("[ui] " .. what .. ": class " .. class_path .. " not found"); return nil end
  made = made + 1
  local ok, w = pcall(StaticConstructObject, cls, outer, FName("Crash4AP_" .. what .. "_" .. made))
  if not (ok and valid(w)) then
    AP.log("[ui] " .. what .. ": StaticConstructObject failed: " .. tostring(w))
    return nil
  end
  return w
end

-- One text block with Archipelago's colour and a shadow (readable on any background).
function Diag.ui_text(AP, outer, text, colour)
  local tb = new_widget(AP, "/Script/UMG.TextBlock", outer, "Text")
  if not tb then return nil end
  local steps = {}
  steps[#steps + 1] = "text=" .. tostring(pcall(function() tb:SetText(FText(text)) end))
  steps[#steps + 1] = "colour=" .. tostring(pcall(function()
    tb:SetColorAndOpacity({ SpecifiedColor = Diag.ui_linear(Diag.ui_colours[colour] or "FFFFFF"), ColorUseRule = 0 })
  end))
  steps[#steps + 1] = "shadow=" .. tostring(pcall(function()
    tb:SetShadowOffset({ X = 2, Y = 2 })
    tb:SetShadowColorAndOpacity({ R = 0, G = 0, B = 0, A = 0.85 })
  end))
  AP.log("[ui] text block '" .. text .. "' (" .. colour .. "): " .. table.concat(steps, " "))
  return tb
end

-- The game's own font: from a text block that belongs to the host screen (its full name contains the screen's).
-- Logs the first few it finds, with font and size.
function Diag.ui_game_font(AP, host)
  local hpath = ""
  pcall(function() hpath = host.widget:GetFullName():match("^%S+%s+(.+)$") or "" end)
  local found, font = 0, nil
  for _, t in ipairs(FindAllOf("TextBlock") or {}) do
    pcall(function()
      if not t:IsValid() then return end
      local full = t:GetFullName()
      if hpath == "" or not full:find(hpath, 1, true) or full:find("Crash4AP_", 1, true) then return end
      found = found + 1
      local fam, size, txt = "?", "?", "?"
      pcall(function() fam = t.Font.FontObject:GetFullName() end)
      pcall(function() size = tostring(t.Font.Size) end)
      pcall(function() txt = t:GetText():ToString() end)
      if found <= 5 then AP.log("[ui] game text '" .. txt:sub(1, 30) .. "' font " .. fam .. " size " .. size) end
      if not font and fam ~= "?" then font = t.Font end
    end)
  end
  AP.log("[ui] text blocks on " .. host.name .. ": " .. found .. (font and " (borrowing the first one's font)" or " (no font found)"))
  return font
end

-- Step 2: a two-colour line, bottom left, on the host screen.
function Diag.ui_hello(AP, host, where)
  local tree, root = host.widget.WidgetTree, host.root
  if valid(Diag.ui_line) then pcall(function() Diag.ui_line:RemoveFromParent() end) end -- no doubles
  local box = new_widget(AP, "/Script/UMG.HorizontalBox", tree, "Line")
  if not box then return end
  local a = Diag.ui_text(AP, tree, "Archipelago", "magenta")
  local b = Diag.ui_text(AP, tree, " : hello from the Crash 4 mod (" .. where .. ")", "plum")
  if not (a and b) then return end
  local font = Diag.ui_game_font(AP, host)
  if font then
    for _, tb in ipairs({ a, b }) do
      local ok1 = pcall(function() tb:SetFont(font) end)
      local ok2 = ok1 or pcall(function() tb.Font = font end)
      AP.log("[ui] game font set on our text: " .. tostring(ok1 and "SetFont" or (ok2 and "property" or "FAILED")))
    end
  end
  local okc = pcall(function() box:AddChildToHorizontalBox(a); box:AddChildToHorizontalBox(b) end)
  AP.log("[ui] two text blocks into one line: " .. tostring(okc))
  local slot
  local canvas = host.root_class == "CanvasPanel"
  local oka, erra = pcall(function()
    if canvas then slot = root:AddChildToCanvas(box) else slot = root:AddChildToOverlay(box) end
  end)
  AP.log("[ui] line added to " .. host.name .. " (" .. host.root_class .. "): " .. tostring(oka and valid(slot)) ..
    (oka and "" or (" " .. tostring(erra))))
  if not valid(slot) then return end
  local place = {}
  if canvas then
    place[#place + 1] = "anchor=" .. tostring(pcall(function()
      slot:SetAnchors({ Minimum = { X = 0, Y = 1 }, Maximum = { X = 0, Y = 1 } })
      slot:SetAlignment({ X = 0, Y = 1 })
    end))
    place[#place + 1] = "position=" .. tostring(pcall(function() slot:SetPosition({ X = 70, Y = -150 }) end))
    place[#place + 1] = "autosize=" .. tostring(pcall(function() slot:SetAutoSize(true) end))
    place[#place + 1] = "on top=" .. tostring(pcall(function() slot:SetZOrder(1000) end))
  else -- Overlay: left / bottom alignment plus a margin (EHorizontalAlignment 1 = Left, EVerticalAlignment 3 = Bottom)
    place[#place + 1] = "align=" .. tostring(pcall(function()
      slot:SetHorizontalAlignment(1)
      slot:SetVerticalAlignment(3)
    end))
    place[#place + 1] = "margin=" .. tostring(pcall(function()
      slot:SetPadding({ Left = 70, Top = 0, Right = 0, Bottom = 150 })
    end))
  end
  AP.log("[ui] placed bottom left: " .. table.concat(place, " ") ..
    "  -> LOOK: is there a two-colour line above the Enter / PLAY LEVEL prompt?")
  Diag.ui_line = box
  -- A moment later: how big does our text want to be? 0 x 0 means it has nothing to draw (no font).
  ExecuteWithDelay(1500, function() ExecuteInGameThread(function()
    for i, tb in ipairs({ a, b }) do
      local size = "?"
      pcall(function()
        tb:ForceLayoutPrepass()
        local d = tb:GetDesiredSize()
        size = string.format("%.0f x %.0f", d.X, d.Y)
      end)
      local vis = "?"
      pcall(function() vis = tostring(tb:IsVisible()) .. "/" .. tostring(box:IsVisible()) end)
      AP.log("[ui] our text " .. i .. " measures " .. size .. " (visible text/line: " .. vis .. ")")
    end
  end) end)
end

-- Run the experiment (called a few seconds after the map / a level appears).
function Diag.ui_experiment(AP, where)
  if not Diag.ui_test then return end
  local screens = Diag.ui_screens(AP, where)
  local host = Diag.ui_pick_host(screens, where)
  if not host then AP.log("[ui] no screen built on a CanvasPanel found (" .. where .. "): nothing added"); return end
  AP.log("[ui] host for our text (" .. where .. "): " .. host.name)
  Diag.ui_hello(AP, host, where)
end

return Diag
