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
Diag.items_line_h = 32   -- row height (text-only rows)
Diag.items_row_gap = 8   -- extra space under a row of pictures (they are taller than text)
Diag.items_top = -640    -- first row, relative to the top of the bottom-right prompt overlay (negative = higher)
Diag.items_right = 0     -- margin from the right edge of that overlay
Diag.items_per_row = 2   -- passes per row as names (owner's choice 2026-11-28: narrower, taller)
Diag.items_pass_pics_per_row = 5 -- passes per row when they are pictures (10 passes -> 2 rows)

Diag.ui_colours.grey = Diag.ui_colours.grey or "6E6E6E"
Diag.items_widgets = {}
Diag.items_icons = true  -- pictures for masks / characters when the game's textures are found (else names)
Diag.items_icon_size = 44 -- default picture size
-- Per kind, if ever wanted (20:39 tried masks 60 / characters 48; 20:47 owner preferred all at 44).
Diag.items_icon_sizes = {}
Diag.items_pic_label_size = 22 -- label on a picture row (20:39 tried 30; owner preferred the normal 22)
Diag.items_centre_labels = false -- centre labels next to pictures (tried 20:39; owner preferred the old look)
Diag.items_pic_gap = " " -- space between two pictures (21:02 owner: a bit less than the two spaces between names)
Diag.items_missing_opacity = 0.3 -- a missing item's picture is drawn see-through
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
-- per_row: passes per row (optional; pictures fit more per row than names).
function Diag.items_rows(has, shuffled, final_pass, per_row)
  per_row = per_row or Diag.items_per_row
  local rows = {}
  local function list_row(label, names, kind)
    local row = { { "orange", label } }
    for i, n in ipairs(names) do
      row[#row + 1] = { has(kind, n) and "white" or "grey", n, pic = kind .. ":" .. n, owned = has(kind, n) }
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
    for i = 1, #names, per_row do
      local chunk = {}
      for j = i, math.min(i + per_row - 1, #names) do chunk[#chunk + 1] = names[j] end
      local row = { { "orange", i == 1 and "Passes: " or "" } }
      for j, n in ipairs(chunk) do
        local owned = (n == "Final Boss") and final_pass or has("pass", n)
        row[#row + 1] = { owned and "white" or "grey", n, pic = "pass:" .. n, owned = owned }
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
  local pics = Diag.items_icons and Diag.items_tex and Diag.items_tex["Final Boss"]
  return Diag.items_rows(has, shuffled, rec.finalpass == true,
    pics and Diag.items_pass_pics_per_row or Diag.items_per_row)
end

-- PICTURES (2026-11-28, experiment): the game's loaded textures whose names mention a mask or character are
-- logged once ("[items] texture ..."). Mask pictures: UI_OptionsMasks_001..004 = Lani-Loli, Kupuna-Wa, Akano,
-- Ika-Ika (found in the FModel export, confirmed by the owner); they are NOT loaded on the map (20:28 log), so they
-- need loading by path: the FModel export has them in UserInterfaceArtProduction/Content/Textures/ICONS, i.e.
-- /UserInterfaceArtProduction/Textures/ICONS/UI_OptionsMasks_00N (21:xx, found by the agent). Characters: the rich-text icons, loaded on the map
-- (found in the 20:28 log): RichIcons_Tawna, RichIcons_Dingo, RichIcons_NeoCortex.
Diag.items_tex = nil -- name -> Texture2D
local function icon(n) return "/UserInterfaceArtProduction/Textures/ICONS/" .. n .. "." .. n end
local MASK_TEX = { ["Lani-Loli"] = icon("UI_OptionsMasks_001"), ["Kupuna-Wa"] = icon("UI_OptionsMasks_002"),
                   ["Akano"] = icon("UI_OptionsMasks_003"), ["Ika-Ika"] = icon("UI_OptionsMasks_004") }
Diag.items_mask_tex = MASK_TEX -- (for the tests)
-- Passes: a skin portrait for each dimension (owner's picks 2026-11-28 20:53, changed 20:58; The 11th Dimension was not picked,
-- so Shreddin' the Gnar is a stand-in). The game's skin list (SPSkinDataTable_PC) names them; all 512x512.
local function portrait(n) return "/UserInterfaceArtProduction/Textures/Portraits/" .. n .. "." .. n end
local PASS_TEX = {
  ["The Hazardous Wastes"] = portrait("UI_Portrait_Crash_RawkitHed_2160PlatformOnly"),
  ["Salty Wharf"] = portrait("UI_Portrait_Crash_BootySeeker_2160PlatformOnly"),
  ["Tranquility Falls"] = portrait("UI_Portrait_Coco_Papercut_2160PlatformOnly"),
  ["Mosquito Marsh"] = portrait("UI_Portrait_Crash_PartyGras_2160PlatformOnly"),
  ["The 11th Dimension"] = portrait("UI_Portrait_Crash_ShreddinTheGnar_2160PlatformOnly"),
  ["Eggipus Dimension"] = portrait("UI_Portrait_Coco_MarsupusErectus_2160PlatformOnly"),
  ["Bermugula's Orbit"] = portrait("UI_Portrait_Crash_InterstellarBuccaneer_2160PlatformOnly"),
  ["The Sn@xx Dimension"] = portrait("UI_Portrait_Coco_FuturePast_2160PlatformOnly"),
  ["Cortex Island"] = portrait("UI_Portrait_Crash_GoneBatty_2160PlatformOnly"), -- Subject #299
  ["Final Boss"] = portrait("UI_Portrait_Crash_ThroughTheWringer_2160PlatformOnly"),
}
Diag.items_pass_tex = PASS_TEX -- (for the tests)
local CHAR_TEX = {
  Tawna = "/UserInterfaceArtProduction/Textures/RICH/RichIcons_Tawna.RichIcons_Tawna",
  Dingodile = "/UserInterfaceArtProduction/Textures/RICH/RichIcons_Dingo.RichIcons_Dingo",
  Cortex = "/UserInterfaceArtProduction/Textures/RICH/RichIcons_NeoCortex.RichIcons_NeoCortex",
}
-- Find a texture by its path; if the game has not loaded it yet, ask UE4SS to load it (game thread only).
-- Returns the texture and how it was found ("found", "loaded" or nil).
local function get_texture(path)
  local t = StaticFindObject(path)
  if valid(t) then return t, "found" end
  if type(LoadAsset) ~= "function" then return nil end
  local ok, r = pcall(LoadAsset, path)
  if ok and valid(r) then return r, "loaded" end
  t = StaticFindObject(path) -- LoadAsset may return nothing useful but still load it
  if valid(t) then return t, "loaded" end
  return nil
end

function Diag.items_find_textures(AP)
  if Diag.items_tex then return Diag.items_tex end
  local tex, report = {}, {}
  local t0 = Diag.now_ms()
  for _, set in ipairs({ CHAR_TEX, MASK_TEX, PASS_TEX }) do
    for name, path in pairs(set) do
      local t, how = get_texture(path)
      if t then tex[name] = t end
      report[#report + 1] = name .. "=" .. (how or "MISSING")
    end
  end
  table.sort(report)
  AP.log(string.format("[items] pictures (LoadAsset %s): %s (%.0f ms)",
    type(LoadAsset) == "function" and "available" or "NOT available", table.concat(report, ", "), Diag.now_ms() - t0))
  Diag.items_tex = tex
  return tex
end

-- One picture (UImage) with the game texture; see-through when the item is missing.
function Diag.items_icon_size_of(pic)
  local kind = pic and pic:match("^(.-):")
  return (kind and Diag.items_icon_sizes[kind]) or Diag.items_icon_size
end

-- Outline (20:59 owner: "an outline to each of the icons"). UMG has no outline setting for a picture, so the
-- picture is drawn 8 times in one colour (white), nudged by Diag.items_outline_px in each direction, with the real picture on
-- top; the coloured copies peek out around its edges. Only for owned items: a faded (see-through) picture would show
-- the black copies through it and look muddy.
Diag.items_outline = false -- OFF (21:06): a white tint cannot work (UI colours only multiply, and are capped at
-- full brightness), and the map paths were missing in that test; off to see if the extra pictures were the cause.
Diag.items_outline_px = 3
Diag.items_outline_rgb = { 1, 1, 1 } -- white (21:02 owner: the map behind is usually dark)
Diag.items_outline_stats = { outlined = 0, failed = 0 }

local function plain_image(tree, texture, size)
  local img = new_widget("/Script/UMG.Image", tree)
  if not img then return nil end
  pcall(function() img:SetBrushFromTexture(texture, false) end)
  pcall(function()
    img.Brush.ImageSize.X = size
    img.Brush.ImageSize.Y = size
  end)
  return img
end

-- The 9 places (left, top) inside the outline box: 8 nudged black copies, then the picture itself in the middle.
function Diag.items_outline_offsets(t)
  local spots = {}
  for _, dy in ipairs({ -t, 0, t }) do
    for _, dx in ipairs({ -t, 0, t }) do
      if dx ~= 0 or dy ~= 0 then spots[#spots + 1] = { t + dx, t + dy, black = true } end
    end
  end
  spots[#spots + 1] = { t, t }
  return spots
end

local function outlined_image(tree, texture, size, faded)
  local box = new_widget("/Script/UMG.Overlay", tree)
  if not box then return nil end
  local t = Diag.items_outline_px
  local spots = Diag.items_outline_offsets(t)
  if faded then spots = { spots[#spots] } end -- a missing item: no black copies, just the same empty border
  for _, spot in ipairs(spots) do
    local img = plain_image(tree, texture, size)
    if not img then return nil end
    if spot.black then
      local c = img.ColorAndOpacity -- written in place (a whole new table arrives as zeros)
      c.R = Diag.items_outline_rgb[1]; c.G = Diag.items_outline_rgb[2]; c.B = Diag.items_outline_rgb[3]; c.A = 1
    end
    local slot = box:AddChildToOverlay(img)
    slot:SetHorizontalAlignment(1) -- left
    slot:SetVerticalAlignment(1)   -- top
    slot:SetPadding({ Left = spot[1], Top = spot[2], Right = 2 * t - spot[1], Bottom = 2 * t - spot[2] })
  end
  if faded then box:SetRenderOpacity(Diag.items_missing_opacity) end
  return box
end

-- One picture with the game texture: outlined when owned, see-through when missing.
function Diag.items_image(tree, texture, owned, size)
  size = size or Diag.items_icon_size
  if Diag.items_outline then
    local ok, box = pcall(outlined_image, tree, texture, size, not owned)
    local st = Diag.items_outline_stats
    if ok and box then
      if owned then st.outlined = st.outlined + 1 end
      return box
    end
    st.failed = st.failed + 1
    if st.failed == 1 and Diag.items_log then Diag.items_log("[items] outline failed: " .. tostring(box)) end
  end
  local img = plain_image(tree, texture, size)
  if img and not owned then pcall(function() img:SetRenderOpacity(Diag.items_missing_opacity) end) end
  return img
end

-- How tall a row is: a text line, or a picture plus a small gap when the row shows pictures.
function Diag.items_row_has_pics(row)
  if not (Diag.items_icons and Diag.items_tex) then return false end
  for _, seg in ipairs(row) do
    if seg.pic and Diag.items_tex[seg.pic:match(":(.*)$")] then return true end
  end
  return false
end

function Diag.items_row_height(row)
  if not Diag.items_row_has_pics(row) then return Diag.items_line_h end
  local h = 0
  for _, seg in ipairs(row) do
    if seg.pic then h = math.max(h, Diag.items_icon_size_of(seg.pic)) end
  end
  if Diag.items_outline then h = h + 2 * Diag.items_outline_px end -- the outline border around each picture
  return math.max(Diag.items_line_h, h + Diag.items_row_gap)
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
  Diag.items_log = AP.log
  Diag.items_outline_stats = { outlined = 0, failed = 0 }
  local host = Diag.items_host
  if not (host and valid(host.overlay)) then return end
  local old_size = Diag.feed_size
  Diag.feed_size = Diag.items_size -- Diag.feed_text uses the feed's font size
  local top = Diag.items_top
  for i, row in ipairs(rows) do
    local row_top = top
    top = top + Diag.items_row_height(row)
    local box = new_widget("/Script/UMG.HorizontalBox", host.tree)
    local pics = Diag.items_row_has_pics(row)
    Diag.feed_size = pics and Diag.items_pic_label_size or Diag.items_size
    if box then
      for _, seg in ipairs(row) do
        if seg[2] ~= "" then
          local w
          local tex = seg.pic and Diag.items_icons and Diag.items_tex and Diag.items_tex[seg.pic:match(":(.*)$")]
          if tex then w = Diag.items_image(host.tree, tex, seg.owned, Diag.items_icon_size_of(seg.pic)) end
          local text = seg[2]
          if pics and not seg.pic and text == "  " then text = Diag.items_pic_gap end
          if not w and text ~= "" then w = Diag.feed_text(host.tree, text, seg[1]) end
          if w then pcall(function()
            local hs = box:AddChildToHorizontalBox(w)
            if pics and Diag.items_centre_labels then hs:SetVerticalAlignment(2) end -- centre labels by pictures
          end) end
        end
      end
      local slot
      pcall(function() slot = host.overlay:AddChildToOverlay(box) end)
      if valid(slot) then
        pcall(function() slot:SetHorizontalAlignment(3) end) -- right
        pcall(function() slot:SetVerticalAlignment(1) end)   -- top
        pcall(function() slot:SetPadding({ Left = 0, Top = row_top,
          Right = Diag.items_right, Bottom = 0 }) end)
        Diag.items_widgets[#Diag.items_widgets + 1] = box
      end
    end
  end
  Diag.feed_size = old_size
  local st = Diag.items_outline_stats
  AP.log(string.format("[items] panel drawn: %d rows, %d pictures outlined, %d outlines failed",
    #rows, st.outlined, st.failed))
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
    if Diag.items_icons then pcall(Diag.items_find_textures, AP) end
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
