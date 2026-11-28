-- COLLECTED-ITEMS PANEL (in-game UI step 2, DESIGN.md "In-game client UI"): on the world map, top right below the
-- lives counter and the Tab prompt: the masks, characters and Dimension Passes of this seed, the ones you have in
-- white and the missing ones in grey. Only the kinds that are shuffled in this seed are listed.
--
-- Drawn like the message feed (ui_feed.lua): new text blocks added to an OVERLAY of the map screen (the only kind of
-- panel that draws added widgets). The still overlay closest to that corner is Overlay_Button_Bottom_Right (the
-- Space Bar / SKINS prompt area), so the rows are placed relative to it and pushed up with a negative top margin
-- (Diag.items_top, tuned in game). Rebuilt when what you own changes or a new map screen appears.
local D = require("generated_data")
local Diag = require("diag")
local U = require("util")
local valid = U.valid

Diag.items_on = true
Diag.items_size = 22     -- font size
Diag.items_line_h = 32   -- row height
Diag.items_top = -640    -- first row, relative to the top of the bottom-right prompt overlay (negative = higher)
Diag.items_right = 0     -- margin from the right edge of that overlay
Diag.items_per_row = 3   -- passes per row

Diag.ui_colours.grey = Diag.ui_colours.grey or "6E6E6E"
Diag.items_widgets = {}
Diag.items_host = nil
Diag.items_sig = nil

local made = 0
local function new_widget(class_path, outer)
  local cls = StaticFindObject(class_path)
  if not valid(cls) then return nil end
  made = made + 1
  local ok, w = pcall(StaticConstructObject, cls, outer, FName("Crash4AP_Items_" .. made))
  if ok and valid(w) then return w end
  return nil
end

-- The rows to show: { { {colour, text}, ... }, ... } (pure: no game objects, so it can be tested).
-- has(kind, name) tells whether an item is owned; shuffled(kind) whether that kind is an item in this seed.
function Diag.items_rows(has, shuffled, final_pass)
  local rows = {}
  local function list_row(label, names, kind)
    local row = { { "orange", label } }
    for i, n in ipairs(names) do
      row[#row + 1] = { has(kind, n) and "white" or "grey", n }
      if i < #names then row[#row + 1] = { "grey", "  " } end
    end
    return row
  end
  if shuffled("mask") then rows[#rows + 1] = list_row("Masks: ", { "Lani-Loli", "Akano", "Kupuna-Wa", "Ika-Ika" }, "mask") end
  if shuffled("character") then rows[#rows + 1] = list_row("Characters: ", { "Tawna", "Dingodile", "Cortex" }, "character") end
  if shuffled("pass") then
    local passes = {}
    for code, it in pairs(D.items) do if it.kind == "pass" then passes[#passes + 1] = { code = code, name = it.name } end end
    table.sort(passes, function(a, b) return a.code < b.code end)
    local names = {}
    for _, p in ipairs(passes) do names[#names + 1] = p.name end
    names[#names + 1] = "Final Boss"
    for i = 1, #names, Diag.items_per_row do
      local chunk = {}
      for j = i, math.min(i + Diag.items_per_row - 1, #names) do chunk[#chunk + 1] = names[j] end
      local row = { { "orange", i == 1 and "Passes: " or "" } }
      for j, n in ipairs(chunk) do
        local owned = (n == "Final Boss") and final_pass or has("pass", n)
        row[#row + 1] = { owned and "white" or "grey", n }
        if j < #chunk then row[#row + 1] = { "grey", "  " } end
      end
      rows[#rows + 1] = row
    end
  end
  return rows
end

-- What the panel shows for the current seed (nil without a seed).
function Diag.items_current_rows(AP)
  if not (AP and AP.slot and AP.received) then return nil end
  local slot, rec = AP.slot, AP.received
  local function shuffled(kind)
    if kind == "mask" then return slot.shuffle_masks ~= false end
    if kind == "character" then return slot.shuffle_characters ~= false end
    return slot.shuffle_dimensions ~= false
  end
  local function has(kind, name) return rec[kind] ~= nil and rec[kind][name] == true end
  return Diag.items_rows(has, shuffled, rec.finalpass == true)
end

local function sig_of(rows)
  local parts = {}
  for _, row in ipairs(rows) do for _, seg in ipairs(row) do parts[#parts + 1] = seg[1] .. ":" .. seg[2] end end
  return table.concat(parts, "|")
end

function Diag.items_find_host()
  local screen = FindFirstOf("UI_SP_Map_Screen_C")
  if not valid(screen) then return nil end
  local spath = screen:GetFullName():match("^%S+%s+(.+)$") or ""
  for _, o in ipairs(FindAllOf("Overlay") or {}) do
    local found
    pcall(function()
      local full = o:GetFullName()
      if full:find(spath, 1, true) and full:sub(-28) == ".Overlay_Button_Bottom_Right" then found = o end
    end)
    if found then return { overlay = found, tree = screen.WidgetTree } end
  end
  return nil
end

local function clear()
  for _, w in ipairs(Diag.items_widgets) do pcall(function() if w:IsValid() then w:RemoveFromParent() end end) end
  Diag.items_widgets = {}
end

function Diag.items_render(AP, rows)
  clear()
  local host = Diag.items_host
  if not (host and valid(host.overlay)) then return end
  local old_size = Diag.feed_size
  Diag.feed_size = Diag.items_size -- Diag.feed_text uses the feed's font size
  for i, row in ipairs(rows) do
    local box = new_widget("/Script/UMG.HorizontalBox", host.tree)
    if box then
      for _, seg in ipairs(row) do
        if seg[2] ~= "" then
          local tb = Diag.feed_text(host.tree, seg[2], seg[1])
          if tb then pcall(function() box:AddChildToHorizontalBox(tb) end) end
        end
      end
      local slot
      pcall(function() slot = host.overlay:AddChildToOverlay(box) end)
      if valid(slot) then
        pcall(function() slot:SetHorizontalAlignment(3) end) -- right
        pcall(function() slot:SetVerticalAlignment(1) end)   -- top
        pcall(function() slot:SetPadding({ Left = 0, Top = Diag.items_top + (i - 1) * Diag.items_line_h,
          Right = Diag.items_right, Bottom = 0 }) end)
        Diag.items_widgets[#Diag.items_widgets + 1] = box
      end
    end
  end
  Diag.feed_size = old_size
  AP.log("[items] panel drawn: " .. #rows .. " rows")
end

-- Once a second (from the feed's loop): on the map only; redraw when the content or the map screen changed.
function Diag.items_tick(AP, now)
  if not Diag.items_on then return end
  if not Diag.on_map() then Diag.items_host = nil; return end
  local rows = Diag.items_current_rows(AP)
  if not rows or #rows == 0 then return end
  local sig = sig_of(rows)
  local host = Diag.items_host
  if not (host and valid(host.overlay)) then
    if now < (Diag.items_host_retry or 0) then return end
    Diag.items_host_retry = now + 2000
    Diag.items_host = Diag.items_find_host()
    if not Diag.items_host then return end
    Diag.items_sig = nil -- new screen: draw again
  end
  if sig ~= Diag.items_sig then
    Diag.items_sig = sig
    pcall(Diag.items_render, AP, rows)
  end
end

function Diag.items_new_screen()
  Diag.items_host, Diag.items_sig, Diag.items_widgets, Diag.items_host_retry = nil, nil, {}, 0
end

return Diag
