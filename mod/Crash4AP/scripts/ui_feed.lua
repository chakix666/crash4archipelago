-- MESSAGE FEED (DESIGN.md "In-game client UI"): the server messages that involve this slot,
-- in Archipelago's colours, bottom left, the newest at the bottom, each one fading after a few seconds.
--
-- Where the client puts them: feed.txt in the seed's bridge folder (worlds/crash4/feed.py), one message per line:
--     <number> TAB <colour> TAB <text> TAB <colour> TAB <text> ...
-- The number only grows: a line is shown once. At start-up the mod skips what is already in the file.
--
-- How it is drawn (summary in ui_common.lua):
--   * only widgets added to an OVERLAY panel are drawn (added to a CanvasPanel they never show);
--   * map: the map screen's Overlay_Button_Bottom_Left (the area of the "Enter PLAY LEVEL" prompt);
--   * level: the HUD screen's root Overlay (UI_SP_HUD_Screen_PC_C);
--   * colour and font are written into the text block's own structs (a Set...() call with a table arrives as zeros).
-- When anything changes (a new message, one timing out, a new map / level) all lines are taken off and added again:
-- adding is what is known to work, moving widgets that are already shown is not tested.
local Diag = require("diag")
-- (This file's own names live in its own table, Feed; only the names other files use stay on the
-- shared Diag table: Diag.feed_dirty, Diag.feed_find_host, Diag.feed_install, Diag.feed_level_pad, Diag.feed_local,
-- Diag.feed_map_gap, Diag.feed_msgs, Diag.feed_new_screen, Diag.feed_text, Diag.ui_slow_ms. Tests reach the rest
-- through require("ui_feed").)
local Feed = {}
local U = require("util")
local valid = U.valid

Feed.on = true
Feed.max = 5          -- lines on screen at most
Feed.show_ms = 10000  -- how long a line stays fully shown
Feed.fade_ms = 1500   -- then it fades out over this long
Feed.line_h = 38      -- height of one line (layout units)
Diag.feed_size = 26        -- font size
Diag.feed_level_pad = { left = 70, bottom = 150 } -- level HUD: from the bottom left corner
Diag.feed_map_gap = 6      -- map: space between the prompt area and the lowest line

Diag.feed_msgs = {}        -- { segs = {{colour, text}...}, born = ms first SEEN (nil = not shown yet) }
Feed.last = nil       -- number of the last feed.txt line handled (nil = not read yet)
Diag.feed_widgets = {}
Diag.feed_lift = 0         -- map: extra room under the lines (the chat box sits there while open)
Diag.ui_slow_ms = 15       -- UI work slower than this is logged as "[time] ..." (to find hitches)
Diag.feed_host = nil       -- { overlay, tree, kind = "map"/"level", key }

local made = 0
local function new_widget(class_path, outer)
  local cls = StaticFindObject(class_path)
  if not valid(cls) then return nil end
  made = made + 1
  local ok, w = pcall(StaticConstructObject, cls, outer, FName("Crash4AP_Feed_" .. made))
  if ok and valid(w) then return w end
  return nil
end

-- One coloured text block (colour and font written into its own structs: the way that works).
function Diag.feed_text(tree, text, colour)
  local tb = new_widget("/Script/UMG.TextBlock", tree)
  if not tb then return nil end
  pcall(function() tb:SetText(FText(text)) end)
  local c = Diag.ui_linear(Diag.ui_colours[colour] or "FFFFFF")
  pcall(function()
    local s = tb.ColorAndOpacity.SpecifiedColor
    s.R, s.G, s.B, s.A = c.R, c.G, c.B, 1.0
    tb.ColorAndOpacity.ColorUseRule = 0
  end)
  pcall(function()
    tb.ShadowOffset.X, tb.ShadowOffset.Y = 2, 2
    local sc = tb.ShadowColorAndOpacity
    sc.R, sc.G, sc.B, sc.A = 0, 0, 0, 0.85
  end)
  local font = StaticFindObject("/UserInterfaceArtProduction/Fonts/UI_Body_Font.UI_Body_Font")
  pcall(function() if valid(font) then tb.Font.FontObject = font end end)
  pcall(function() tb.Font.Size = Diag.feed_size end)
  return tb
end

-- Parse one feed.txt line: number, {{colour, text}, ...} (nil if broken).
function Feed.parse(line)
  local fields = {}
  for f in (line .. "\t"):gmatch("([^\t]*)\t") do fields[#fields + 1] = f end
  local num = tonumber(fields[1] or "")
  if not num or #fields < 3 or #fields % 2 == 0 then return nil end
  local segs = {}
  for i = 2, #fields, 2 do segs[#segs + 1] = { fields[i], fields[i + 1] } end
  return num, segs
end

-- Read new lines of feed.txt. The first read only notes where the file ends (old messages are not shown again).
function Feed.read(AP, now)
  if not AP.dir then return false end
  local first = Feed.last == nil
  local f = io.open(AP.dir .. "feed.txt", "r")
  if not f then Feed.last = Feed.last or 0; return false end
  local last, added = Feed.last or 0, false
  for line in f:lines() do
    local num, segs = Feed.parse(line)
    if num then
      if not first and num > (Feed.last or 0) then Feed.add(segs, now); added = true end
      if num > last then last = num end
    end
  end
  f:close()
  Feed.last = last
  return added
end

-- A new line starts UNSEEN (born = nil): its 10 s only start once it is drawn where the player can see it. (A check
-- made at a level's finish line arrives during the results / loading screen, and its line would otherwise time out
-- before the map appears.)
function Feed.add(segs, now)
  table.insert(Diag.feed_msgs, { segs = segs, born = nil, added = now })
  while #Diag.feed_msgs > Feed.max do table.remove(Diag.feed_msgs, 1) end
end

-- Lines just drawn on a screen the player sees start their 10 s now. Not seen: no screen to draw on (menus,
-- loading), or a level that has finished (its results screen and the loading after it cover the HUD).
function Feed.mark_seen(now)
  local host = Diag.feed_host
  if not (host and valid(host.overlay)) then return end
  if host.kind == "level" and Diag.feed_level_over then return end
  for _, m in ipairs(Diag.feed_msgs) do
    if m.born == nil and U.find(m.widget_path) then m.born = now end
  end
end

-- Drop lines that have been seen and faded out. Returns true when one was dropped (redraw).
function Feed.expire(now)
  local changed = false
  for i = #Diag.feed_msgs, 1, -1 do
    local born = Diag.feed_msgs[i].born
    if born and now - born > Feed.show_ms + Feed.fade_ms then
      table.remove(Diag.feed_msgs, i)
      changed = true
    end
  end
  return changed
end

-- Where to draw: the map screen's bottom-left prompt overlay, or the level HUD's root overlay.
function Diag.feed_find_host(AP)
  if Diag.on_map() then
    local screen = FindFirstOf("UI_SP_Map_Screen_C")
    if not valid(screen) then return nil end
    local spath = screen:GetFullName():match("^%S+%s+(.+)$") or ""
    for _, o in ipairs(FindAllOf("Overlay") or {}) do
      local found
      pcall(function()
        local full = o:GetFullName()
        if full:find(spath, 1, true) and full:sub(-27) == ".Overlay_Button_Bottom_Left" then found = o end
      end)
      if found then return U.host(found, screen.WidgetTree, "map") end -- (names only: util.lua)
    end
    return nil
  end
  -- a finished level (results screen, then loading): its screen is taken down soon, never draw on it (a crash:
  -- lines that arrived after the finish line were drawn on it just as the game freed it)
  if Diag.feed_level_over then return nil end
  -- in a level: the level screen the watcher handed over (ui_common.lua), never a search while it runs: right after a
  -- restart a search can find the OLD screen still being taken down, and use it once it is freed
  if Diag.ui_watching then
    local h = Diag.ui_hud_host
    if h and h.gen == Diag.ui_level_gen and Diag.ui_in_level then return h end
    return nil
  end
  for _, h in ipairs(FindAllOf("UI_SP_HUD_Screen_PC_C") or {}) do
    local ok = false
    pcall(function()
      ok = h:IsValid() and h:IsInViewport() and tonumber(h:GetVisibility()) ~= 1 and not h:GetFullName():find("Default__", 1, true)
    end)
    if ok then
      local root
      pcall(function() root = h.WidgetTree.RootWidget end)
      if valid(root) then return U.host(root, h.WidgetTree, "level") end
    end
  end
  return nil
end

-- (Diag.feed_widgets and m.widget_path hold NAMES of our line widgets, looked up for each use: util.lua)
local function clear_widgets()
  for _, path in ipairs(Diag.feed_widgets) do
    local w = U.find(path)
    if w then pcall(function() w:RemoveFromParent() end) end
    U.drop(path)
  end
  Diag.feed_widgets = {}
end

-- Take all lines off and add the current ones again (newest at the bottom).
function Feed.render(AP)
  clear_widgets()
  local host = Diag.feed_host
  if not (host and valid(host.overlay)) then return end
  local n = #Diag.feed_msgs
  for i, m in ipairs(Diag.feed_msgs) do
    local k = n - i -- 0 = newest (lowest line)
    local box = new_widget("/Script/UMG.HorizontalBox", host.tree)
    if box then
      for _, seg in ipairs(m.segs) do
        local tb = Diag.feed_text(host.tree, seg[2], seg[1] ~= "" and seg[1] or "white")
        if tb then pcall(function() box:AddChildToHorizontalBox(tb) end) end
      end
      local slot
      pcall(function() slot = host.overlay:AddChildToOverlay(box) end)
      if valid(slot) then
        pcall(function() slot:SetHorizontalAlignment(1) end) -- left
        if host.kind == "map" then
          -- above the prompt area: lines stack upwards from the top of the bottom-left prompt overlay
          pcall(function() slot:SetVerticalAlignment(1) end) -- top
          pcall(function() slot:SetPadding({ Left = 0, Top = -(k + 1) * Feed.line_h - Diag.feed_map_gap
            - (Diag.feed_lift or 0), Right = 0, Bottom = 0 }) end)
        else
          pcall(function() slot:SetVerticalAlignment(3) end) -- bottom
          pcall(function() slot:SetPadding({ Left = Diag.feed_level_pad.left, Top = 0, Right = 0,
            Bottom = Diag.feed_level_pad.bottom + k * Feed.line_h + (Diag.feed_lift or 0) }) end)
        end
        m.widget_path = U.keep(box, host.overlay_path)
        Diag.feed_widgets[#Diag.feed_widgets + 1] = m.widget_path
      end
    end
  end
end

-- Every 250 ms on the game thread: read new messages, time old ones out, fade, redraw when something changed.
function Feed.tick(AP)
  if not Feed.on then return end
  local now = Diag.now_ms()
  Feed.read_due = (Feed.read_due or 0) - 1
  local changed = Diag.feed_dirty == true
  Diag.feed_dirty = false
  if Feed.read_due <= 0 then
    Feed.read_due = 4 -- read the file once a second
    if Feed.read(AP, now) then changed = true end
    if Diag.status_tick then pcall(Diag.status_tick, AP) end -- the connection status (ui_status.lua)
    if Diag.chat_tick then pcall(Diag.chat_tick, AP) end -- the chat box (ui_chat.lua)
    if Diag.items_tick then pcall(Diag.items_tick, AP, now) end -- the collected-items panel (ui_items.lua)
  elseif Diag.items_busy and Diag.items_tick then
    pcall(Diag.items_tick, AP, now) -- the items panel is loading pictures / drawing: a step every 250 ms
  end
  -- drop lines that were seen and have faded out (unseen lines wait for a screen)
  if Feed.expire(now) then changed = true end
  -- the level is finished: let go of its screen without touching it (no redraw, no fade); the lines wait for the map
  if (Diag.feed_level_over and Diag.feed_host and Diag.feed_host.kind == "level")
     or (Diag.leaving_map and Diag.feed_host and Diag.feed_host.kind == "map") then -- (leaving the map, too)
    Diag.feed_host = nil
    Diag.feed_widgets = {}
    for _, m in ipairs(Diag.feed_msgs) do m.widget_path = nil end
  end
  -- the host: kept while valid; looked for again after a map / level change (at most every 2 s)
  local host = Diag.feed_host
  if not (host and valid(host.overlay)) then
    if host then -- its screen is gone, and the lines on it: forget their names (asking for them costs time)
      for _, path in ipairs(Diag.feed_widgets) do U.drop(path) end
      Diag.feed_widgets = {}
      for _, m in ipairs(Diag.feed_msgs) do m.widget_path = nil end
    end
    Diag.feed_host = nil
    if #Diag.feed_msgs > 0 and now >= (Feed.host_retry or 0) then
      Feed.host_retry = now + 2000
      Diag.feed_host = Diag.feed_find_host(AP)
      if Diag.feed_host then
        AP.log("[feed] drawing on the " .. Diag.feed_host.kind .. (Diag.feed_host.kind == "map" and " (bottom-left prompt area)" or " (level HUD)"))
        changed = true
      end
    end
  end
  if changed then
    local t0 = Diag.now_ms()
    pcall(Feed.render, AP)
    local ms = Diag.now_ms() - t0
    if ms >= Diag.ui_slow_ms then AP.log(string.format("[time] feed redraw took %.0f ms", ms)) end
  end
  Feed.mark_seen(now) -- lines now on a screen the player sees start their 10 s
  -- fade
  for _, m in ipairs(Diag.feed_msgs) do
    local age = m.born and (now - m.born) or 0
    local w = age > Feed.show_ms and U.find(m.widget_path)
    if w then
      local a = 1 - (age - Feed.show_ms) / Feed.fade_ms
      pcall(function() w:SetRenderOpacity(math.max(0, a)) end)
    end
  end
end

-- Called when a map or level appears: the old host is gone with it.
function Diag.feed_new_screen()
  if Diag.ui_boxes_forget then pcall(Diag.ui_boxes_forget) end -- an open F1 / F2 box went with the old screen
  Diag.feed_host = nil
  Diag.status_level = nil -- the level status marker (ui_status.lua) went with the old screen: forget, never touch
  Diag.feed_widgets = {}
  Feed.host_retry = 0
end

function Diag.feed_install(AP)
  if Feed.installed then return end
  Feed.installed = true
  pcall(LoopAsync, 250, function()
    ExecuteInGameThread(function()
      local ok, err = pcall(Feed.tick, AP)
      if not ok and not Diag.feed_err_logged then Diag.feed_err_logged = true; AP.log("[feed] error: " .. tostring(err)) end
    end)
    return false
  end)
  AP.log("[feed] message feed on (feed.txt, " .. Feed.max .. " lines, " .. Feed.show_ms / 1000 .. " s each)")
end

-- A line from the mod itself (e.g. "connecting to ..."), shown like a server message. It only asks for a redraw at the next
-- tick: dropping the host here would make every such line search all Overlays of the game again (FindAllOf), a
-- hitch on every connect box click.
function Diag.feed_local(segs)
  Feed.add(segs, Diag.now_ms())
  Diag.feed_dirty = true
  Feed.host_retry = 0 -- no host yet (e.g. at start-up): may look for it at once
end

return Feed
