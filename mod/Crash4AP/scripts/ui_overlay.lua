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
--   Result of try 3 (19:23): TEXT SHOWS IN A LEVEL (bottom left, the engine font works: our text measures 174 x 40),
--   but dark grey instead of magenta / plum, and on the map nothing shows although the line measures and counts as
--   visible. Borrowing the game font failed (SetFont with a struct read from another text block). Try 4:
--   * colour: three ways, one per text block, each read back and logged (the one that shows in colour wins);
--   * font: change the font object and size inside our text's own font struct instead of copying a struct;
--   * map: log where things are on screen (size and position of the screen's root panel and of our line), and add
--     a second line next to the game's "PLAY LEVEL" prompt, in that prompt's own parent panel.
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
-- Colour, three ways (try 4 finds out which one this UE4SS / game accepts). Logs what the text block holds after.
--   1 = SetColorAndOpacity with a new table (try 3: no colour, dark grey)
--   2 = change the numbers inside the text block's own colour struct, then SetColorAndOpacity with it
--   3 = write the numbers straight into the property, then SynchronizeProperties (pushes properties to the screen)
function Diag.ui_set_colour(AP, tb, colour, way)
  local c = Diag.ui_linear(Diag.ui_colours[colour] or "FFFFFF")
  local ok, err = pcall(function()
    if way == 1 then
      tb:SetColorAndOpacity({ SpecifiedColor = c, ColorUseRule = 0 })
    elseif way == 2 then
      local sc = tb.ColorAndOpacity
      sc.SpecifiedColor.R, sc.SpecifiedColor.G, sc.SpecifiedColor.B, sc.SpecifiedColor.A = c.R, c.G, c.B, 1.0
      sc.ColorUseRule = 0
      tb:SetColorAndOpacity(sc)
    else
      tb.ColorAndOpacity.SpecifiedColor.R = c.R
      tb.ColorAndOpacity.SpecifiedColor.G = c.G
      tb.ColorAndOpacity.SpecifiedColor.B = c.B
      tb.ColorAndOpacity.SpecifiedColor.A = 1.0
      tb.ColorAndOpacity.ColorUseRule = 0
      tb:SynchronizeProperties()
    end
  end)
  local now = "?"
  pcall(function()
    local s = tb.ColorAndOpacity.SpecifiedColor
    now = string.format("%.2f %.2f %.2f %.2f rule %s", s.R, s.G, s.B, s.A, tostring(tb.ColorAndOpacity.ColorUseRule))
  end)
  AP.log(string.format("[ui] colour way %d (%s, wanted %.2f %.2f %.2f): %s; text block now holds %s",
    way, colour, c.R, c.G, c.B, ok and "ok" or ("failed " .. tostring(err)), now))
end

function Diag.ui_text(AP, outer, text, colour)
  local tb = new_widget(AP, "/Script/UMG.TextBlock", outer, "Text")
  if not tb then return nil end
  local steps = {}
  steps[#steps + 1] = "text=" .. tostring(pcall(function() tb:SetText(FText(text)) end))
  -- try 4: the colour tells the way: magenta = way 1, plum = way 2, cyan (the map's prompt line) = way 3
  pcall(Diag.ui_set_colour, AP, tb, colour, ({ magenta = 1, plum = 2, cyan = 3 })[colour] or 1)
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
      if not font and fam ~= "?" then font = { object = t.Font.FontObject, size = t.Font.Size, name = fam } end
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
      local ok, err = pcall(function()
        local f = tb.Font
        f.FontObject = font.object
        f.Size = font.size
        tb:SetFont(f)
      end)
      local now = "?"
      pcall(function() now = tb.Font.FontObject:GetFullName() .. " size " .. tostring(tb.Font.Size) end)
      AP.log("[ui] game font on our text: " .. (ok and "ok" or ("failed " .. tostring(err))) .. "; now " .. now)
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
    Diag.ui_where(AP, root, "the screen's root panel (" .. host.name .. ")")
    Diag.ui_where(AP, box, "our line")
  end) end)
  if where == "map" then pcall(Diag.ui_next_to_prompt, AP, host) end
end

-- Where is a widget on screen? Size and top-left corner in screen pixels (from its last drawn geometry).
function Diag.ui_where(AP, w, label)
  local lib = StaticFindObject("/Script/UMG.Default__SlateBlueprintLibrary")
  local msg = "?"
  pcall(function()
    local g = w:GetCachedGeometry()
    local size = lib:GetLocalSize(g)
    local abs = lib:GetAbsoluteSize(g)
    local pos = lib:LocalToAbsolute(g, { X = 0, Y = 0 })
    msg = string.format("local size %.0f x %.0f, on screen %.0f x %.0f at %.0f, %.0f", size.X, size.Y, abs.X, abs.Y, pos.X, pos.Y)
  end)
  local opacity = "?"
  pcall(function() opacity = string.format("%.2f", w:GetRenderOpacity()) end)
  AP.log("[ui] where: " .. label .. ": " .. msg .. ", opacity " .. opacity)
end

-- Map: put a second line right next to the game's own "PLAY LEVEL" prompt, in the prompt's own parent panel
-- (which certainly is drawn). Logs the prompt's parents on the way up.
function Diag.ui_next_to_prompt(AP, host)
  local hpath = ""
  pcall(function() hpath = host.widget:GetFullName():match("^%S+%s+(.+)$") or "" end)
  local prompt
  for _, t in ipairs(FindAllOf("TextBlock") or {}) do
    pcall(function()
      if prompt or not t:IsValid() or not t:GetFullName():find(hpath, 1, true) then return end
      local txt = t:GetText():ToString():upper()
      if txt == "PLAY LEVEL" or txt == "PAN" or txt == "SKINS" then prompt = t end
    end)
  end
  if not prompt then AP.log("[ui] prompt: no 'PLAY LEVEL' / 'PAN' / 'SKINS' text found on the map screen"); return end
  pcall(Diag.ui_where, AP, prompt, "the game's prompt text")
  local p, canvas = prompt, nil
  for depth = 1, 8 do
    local parent
    pcall(function() parent = p:GetParent() end)
    if not valid(parent) then break end
    local cls = class_name(parent)
    local vis = "?"
    pcall(function() vis = tostring(parent:GetVisibility()) end)
    AP.log("[ui] prompt parent " .. depth .. ": " .. cls .. " (visibility " .. vis .. ")")
    pcall(Diag.ui_where, AP, parent, "prompt parent " .. depth)
    if not canvas and cls == "CanvasPanel" then canvas = parent end
    p = parent
  end
  if not canvas then AP.log("[ui] prompt: no CanvasPanel above the prompt"); return end
  local tree = host.widget.WidgetTree
  local t = Diag.ui_text(AP, tree, "Archipelago (next to the prompt)", "cyan")
  if not t then return end
  local slot
  local ok = pcall(function() slot = canvas:AddChildToCanvas(t) end)
  AP.log("[ui] prompt line added to the prompt's canvas: " .. tostring(ok and valid(slot)))
  if not valid(slot) then return end
  pcall(function()
    slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 0, Y = 0 } })
    slot:SetPosition({ X = 0, Y = -60 })
    slot:SetAutoSize(true)
    slot:SetZOrder(1000)
  end)
  ExecuteWithDelay(1500, function() ExecuteInGameThread(function() pcall(Diag.ui_where, AP, t, "the prompt line") end) end)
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
