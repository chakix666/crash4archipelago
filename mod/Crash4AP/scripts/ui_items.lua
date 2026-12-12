-- COLLECTED-ITEMS PANEL (in-game UI step 2, DESIGN.md "In-game client UI"): on the world map, top right below the
-- lives counter and the Tab prompt: the masks, characters and Dimension Passes of this seed as pictures, the ones
-- you have in full colour and the missing ones faded (names in white / grey if a picture is not found). Only the
-- kinds that are shuffled in this seed are listed. Done and tested in game.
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
Diag.items_per_row = 2   -- passes per row as names (narrower, taller)
Diag.items_pass_pics_per_row = 5 -- passes per row when they are pictures (9 passes -> 2 rows)

Diag.items_widgets = {}
Diag.items_status_widgets = {} -- the status and key-hint lines under the items (drawn on their own)
Diag.items_icons = true  -- pictures for masks / characters when the game's textures are found (else names)
Diag.items_icon_size = 44 -- default picture size
-- Per kind, if ever wanted (20:39 tried masks 60 / characters 48; 20:47 owner preferred all at 44).
Diag.items_icon_sizes = {}
Diag.items_pic_label_size = 22 -- label on a picture row (20:39 tried 30; owner preferred the normal 22)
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
function Diag.items_rows(has, shuffled, per_row)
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
    -- the nine dimensions after N. Sanity Island, in story order (not the seed's opening order)
    local names = {}
    for d = 2, #Diag.dim_names do names[#names + 1] = Diag.dim_names[d] end
    for i = 1, #names, per_row do
      local chunk = {}
      for j = i, math.min(i + per_row - 1, #names) do chunk[#chunk + 1] = names[j] end
      local row = { { "orange", i == 1 and "Passes: " or "" } }
      for j, n in ipairs(chunk) do
        local owned = has("pass", n)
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
    return slot.dimension_passes ~= 0 -- the passes row: none when every dimension is open
  end
  local function has(kind, name)
    if kind == "pass" then
      -- the passes stay in STORY order and light up as their dimension opens, so the seed's random opening order
      -- shows on the tracker
      for d, n in ipairs(Diag.dim_names) do if n == name then return not Diag.dim_locked(d) end end
      return false
    end
    return rec[kind] ~= nil and rec[kind][name] == true
  end
  local pics = Diag.items_icons and Diag.items_tex and Diag.items_tex["Cortex Island"]
  local rows = Diag.items_rows(has, shuffled, pics and Diag.items_pass_pics_per_row or Diag.items_per_row)
  local unlock = Diag.items_unlock_row(slot, rec)
  if unlock then rows[#rows + 1] = unlock end
  return rows
end
-- Polish: the Branch 1 unlock items in their own row (white / see-through = have / not yet): the Triple
-- Spin (Aku Aku's picture, the owner's pick: the game has no Triple Spin picture) and
-- N. Brio's Potion (was the N. Verted Pass; the Wumpa Berry, like the N. Verted Clear check; only with N. Verted
-- checks on). Branch 2 (round B2): the row is called "Progression" and ends with the Progressive Final Boss Keys:
-- a count then the key picture, e.g. "2/4 [key]" (owner: a count, not a picture per key; the count
-- first). The picture is white once you have enough keys.
function Diag.items_unlock_row(slot, rec)
  local names = {}
  names[#names + 1] = { "Triple Spin", rec.triplespin == true }
  if slot.include_nverted then
    names[#names + 1] = { "N. Brio's Potion", rec.nvunlock == true }
  end
  local keys = type(slot.final_boss_keys) == "table" and slot.final_boss_keys or nil
  if #names == 0 and not keys then return nil end
  local row = { { "orange", "Progression: " } }
  for i, n in ipairs(names) do
    row[#row + 1] = { n[2] and "white" or "grey", n[1], pic = "unlock:" .. n[1], owned = n[2] }
    if i < #names or keys then row[#row + 1] = { "grey", "  " } end
  end
  if keys then
    local have, need = rec.bosskeys or 0, tonumber(keys.needed) or 0
    local done = have >= need
    -- the count, then the picture (or the word "Keys" when the picture is not found)
    row[#row + 1] = { done and "white" or "grey", have .. "/" .. need .. " " }
    row[#row + 1] = { done and "white" or "grey", "Keys", pic = "key:Final Boss Key", owned = done }
  end
  return row
end

-- A line for the log saying what the Progression and Passes rows show (round B2 proof), e.g.
-- "Progression: Triple Spin no, N. Brio's Potion yes, keys 2/4; Passes: 3 of 9 open".
function Diag.items_summary_text(AP)
  local slot, rec = AP and AP.slot, AP and AP.received
  if not (slot and rec) then return nil end
  local parts = {}
  parts[#parts + 1] = "Triple Spin " .. (rec.triplespin and "yes" or "no")
  if slot.include_nverted then
    parts[#parts + 1] = "N. Brio's Potion " .. (rec.nvunlock and "yes" or "no")
  end
  local keys = slot.final_boss_keys or {}
  parts[#parts + 1] = "keys " .. (rec.bosskeys or 0) .. "/" .. tostring(keys.needed or "?")
  local text = "Progression: " .. table.concat(parts, ", ")
  if slot.dimension_passes ~= 0 then
    local open = 0
    for d = 2, #Diag.dim_names do if not Diag.dim_locked(d) then open = open + 1 end end
    text = text .. "; Passes: " .. open .. " of " .. (#Diag.dim_names - 1) .. " open"
  end
  return text
end

-- PICTURES (experiment): the game's loaded textures whose names mention a mask or character are
-- logged once ("[items] texture ..."). Mask pictures: UI_OptionsMasks_001..004 = Lani-Loli, Kupuna-Wa, Akano,
-- Ika-Ika (found in the FModel export, confirmed by the owner); they are NOT loaded on the map (20:28 log), so they
-- need loading by path: the FModel export has them in UserInterfaceArtProduction/Content/Textures/ICONS, i.e.
-- /UserInterfaceArtProduction/Textures/ICONS/UI_OptionsMasks_00N (21:xx, found by the agent). Characters: the rich-text icons, loaded on the map
-- (found in the 20:28 log): RichIcons_Tawna, RichIcons_Dingo, RichIcons_NeoCortex.
Diag.items_tex = nil -- item name -> the picture's object NAME (Round B), for the CURRENT map screen only.
-- Never keep these over a level visit (crash, twice, map loaded after a level): the game frees map
-- pictures (and the ones we loaded) while in a level, so a kept list points at freed memory and the game crashes
-- drawing it. Cleared off the map and on every new map screen; found again on the next map.
local function icon(n) return "/UserInterfaceArtProduction/Textures/ICONS/" .. n .. "." .. n end
local MASK_TEX = { ["Lani-Loli"] = icon("UI_OptionsMasks_001"), ["Kupuna-Wa"] = icon("UI_OptionsMasks_002"),
                   ["Akano"] = icon("UI_OptionsMasks_003"), ["Ika-Ika"] = icon("UI_OptionsMasks_004") }
Diag.items_mask_tex = MASK_TEX -- (for the tests)
-- Passes: a skin portrait for each dimension (owner's picks 20:53, changed 20:58 and 21:18; Shreddin' the Gnar for
-- The 11th Dimension confirmed 21:18). The game's skin list (SPSkinDataTable_PC) names them; all 512x512.
local function portrait(n) return "/UserInterfaceArtProduction/Textures/Portraits/" .. n .. "." .. n end
local PASS_TEX = {
  ["The Hazardous Wastes"] = portrait("UI_Portrait_Crash_RawkitHed_2160PlatformOnly"),
  ["Salty Wharf"] = portrait("UI_Portrait_Crash_BootySeeker_2160PlatformOnly"),
  ["Tranquility Falls"] = portrait("UI_Portrait_Coco_Papercut_2160PlatformOnly"),
  ["Mosquito Marsh"] = portrait("UI_Portrait_Crash_PartyGras_2160PlatformOnly"),
  ["The 11th Dimension"] = portrait("UI_Portrait_Crash_ShreddinTheGnar_2160PlatformOnly"),
  ["Eggipus Dimension"] = portrait("UI_Portrait_Coco_MarsupusErectus_2160PlatformOnly"),
  ["Bermugula's Orbit"] = portrait("UI_Portrait_Crash_InterstellarBuccaneer_2160PlatformOnly"),
  ["The Sn@xx Dimension"] = portrait("UI_Portrait_Crash_FuturePast_2160PlatformOnly"),
  ["Cortex Island"] = portrait("UI_Portrait_Crash_TheClassic_2160PlatformOnly"), -- The Classic (retro), 21:23
  -- (the Final Boss Pass portrait, Through the Wringer, went with the pass: keys are in the Progression row)
}
-- the Branch 1 unlocks: the Triple Spin has no picture of its own in the game, so Aku Aku's (1200x1200); the
-- N. Verted Pass the Wumpa Berry, like the N. Verted Clear check (128x128). Owner's picks.
local UNLOCK_TEX = { ["Triple Spin"] = icon("UI_AkuAku_001"),
  ["N. Brio's Potion"] = "/UserInterfaceArtProduction/Textures/RICH/RichIcons_WumpaBerry.RichIcons_WumpaBerry" }
-- Progressive Final Boss Key: the game has no key picture. Owner's pick after a trial of five: the final
-- boss's world-map icon. (Also tried: the locked-level padlock UI_GEM_Lock_Base, the boss forcefield, N. Tropy's boss
-- portrait, Uka Uka's mask skin; there is no flat Uka Uka picture in the UI files.)
local KEY_TEX = { ["Final Boss Key"] = icon("UI_Map_Icon_Boss_Neo2") }
Diag.items_key_tex = KEY_TEX -- (for the tests)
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

-- SPREAD OVER STEPS (Polish item 2/3, owner's test 2026-12-11): the game frees some of these pictures during a
-- level, and loading them all at once took 317-342 ms when the map came back (plus 84-273 ms to draw the panel: one
-- 400-600 ms freeze). Now at most Diag.items_tex_loads_per_step pictures are LOADED per step (a step every 250 ms
-- while there is work; pictures the game still has are found at once and cost nothing).
Diag.items_tex_loads_per_step = 2
Diag.items_rows_per_step = 2
local function texture_list()
  local list = {}
  for _, set in ipairs({ CHAR_TEX, MASK_TEX, PASS_TEX, UNLOCK_TEX, KEY_TEX }) do
    for name, path in pairs(set) do list[#list + 1] = { name, path } end
  end
  table.sort(list, function(x, y) return x[1] < y[1] end)
  return list
end
-- One step: returns true when every picture has been tried.
function Diag.items_load_textures_step(AP, budget)
  local job = Diag.items_tex_job
  if not job then
    job = { list = texture_list(), i = 1, tex = {}, report = {}, ms = 0, loads = 0, steps = 0 }
    Diag.items_tex_job = job
  end
  local t0 = Diag.now_ms()
  job.steps = job.steps + 1
  local loads = 0
  while job.list[job.i] do
    local name, path = job.list[job.i][1], job.list[job.i][2]
    local t = StaticFindObject(path)
    local how
    if valid(t) then how = "found"
    else
      if loads >= budget then break end -- (the next one needs loading: next step)
      loads = loads + 1
      t, how = get_texture(path)
    end
    if t then job.tex[name] = path end -- (Round B: the picture's NAME; looked up when drawn)
    job.report[#job.report + 1] = name .. "=" .. (how or "MISSING")
    job.i = job.i + 1
  end
  job.ms, job.loads = job.ms + (Diag.now_ms() - t0), job.loads + loads
  if job.list[job.i] then return false end
  table.sort(job.report)
  AP.log(string.format("[items] pictures (LoadAsset %s): %s (%.0f ms in %d steps, %d loaded)",
    type(LoadAsset) == "function" and "available" or "NOT available", table.concat(job.report, ", "), job.ms,
    job.steps, job.loads))
  Diag.items_tex, Diag.items_tex_job = job.tex, nil
  return true
end
-- All at once (kept for callers that need the pictures now).
function Diag.items_find_textures(AP)
  if Diag.items_tex then return Diag.items_tex end
  while not Diag.items_load_textures_step(AP, 1000) do end
  return Diag.items_tex
end

-- One picture (UImage) with the game texture; see-through when the item is missing.
function Diag.items_icon_size_of(pic)
  local kind = pic and pic:match("^(.-):")
  return (kind and Diag.items_icon_sizes[kind]) or Diag.items_icon_size
end

-- One picture (UImage) with the game texture; see-through when the item is missing.
-- Tried and dropped: an outline made of 8 nudged copies of each picture (20:59; it cannot be
-- white, as UI colours only multiply, and the ~150 extra pictures made the map's paths disappear) and a white round
-- badge behind owned pictures (21:11, the map's UI_Map_Icon_Boss_Base; owner did not like the look). Plain it is.
function Diag.items_image(tree, texture, owned, size)
  size = size or Diag.items_icon_size
  local img = new_widget("/Script/UMG.Image", tree)
  if not img then return nil end
  pcall(function() img:SetBrushFromTexture(texture, false) end)
  pcall(function()
    img.Brush.ImageSize.X = size
    img.Brush.ImageSize.Y = size
  end)
  if not owned then pcall(function() img:SetRenderOpacity(Diag.items_missing_opacity) end) end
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
    if found then return U.host(found, screen.WidgetTree) end -- (names only: util.lua)
  end
  return nil
end

-- (Round B, the crash rule: the drawn rows are kept by NAME and looked up to be removed)
local function clear(list)
  for _, p in ipairs(list) do
    local w = U.find(p)
    if w then pcall(function() w:RemoveFromParent() end) end
    U.drop(p)
  end
end

-- Draw rows into the panel's overlay from `top` down; the boxes go into `list`. Returns where the rows end.
local function draw_rows(host, rows, top, list)
  local old_size = Diag.feed_size
  for _, row in ipairs(rows) do
    local row_top = top
    top = top + Diag.items_row_height(row)
    local box = new_widget("/Script/UMG.HorizontalBox", host.tree)
    local pics = Diag.items_row_has_pics(row)
    Diag.feed_size = pics and Diag.items_pic_label_size or Diag.items_size -- Diag.feed_text uses the feed's size
    if box then
      for _, seg in ipairs(row) do
        if seg[2] ~= "" then
          local w
          local tex_path = seg.pic and Diag.items_icons and Diag.items_tex
            and Diag.items_tex[seg.pic:match(":(.*)$")]
          local tex = tex_path and U.find(tex_path)
          if tex then w = Diag.items_image(host.tree, tex, seg.owned, Diag.items_icon_size_of(seg.pic)) end
          local text = seg[2]
          if pics and not seg.pic and text == "  " then text = Diag.items_pic_gap end
          if not w and text ~= "" then w = Diag.feed_text(host.tree, text, seg[1]) end
          if w then pcall(function()
            local hs = box:AddChildToHorizontalBox(w)
          end) end
        end
      end
      local slot
      pcall(function() slot = host.overlay:AddChildToOverlay(box) end)
      if valid(slot) then
        pcall(function() slot:SetHorizontalAlignment(3) end) -- right
        pcall(function() slot:SetVerticalAlignment(1) end)   -- top
        pcall(function() slot:SetPadding({ Left = 0, Top = row_top, Right = Diag.items_right, Bottom = 0 }) end)
        list[#list + 1] = U.keep(box, host.overlay_path)
      end
    end
  end
  Diag.feed_size = old_size
  return top
end

-- The item rows (pictures). The status rows under them are drawn again too, as they start where the items end.
-- Drawn Diag.items_rows_per_step rows per step (Diag.items_draw_step), not all in one frame.
function Diag.items_render(AP, rows)
  clear(Diag.items_widgets)
  Diag.items_widgets = {}
  local host = Diag.items_host
  if not (host and valid(host.overlay)) then Diag.items_draw = nil; return end
  Diag.items_draw = { rows = rows, i = 1, top = Diag.items_top, ms = 0, steps = 0 }
  Diag.items_draw_step(AP)
end
-- One step of the drawing. Returns true when the panel is complete.
function Diag.items_draw_step(AP)
  local d = Diag.items_draw
  if not d then return true end
  local host = Diag.items_host
  if not (host and valid(host.overlay)) then Diag.items_draw = nil; return true end
  local t0 = Diag.now_ms()
  d.steps = d.steps + 1
  local n = 0
  while d.rows[d.i] and n < Diag.items_rows_per_step do
    d.top = draw_rows(host, { d.rows[d.i] }, d.top, Diag.items_widgets)
    d.i, n = d.i + 1, n + 1
  end
  d.ms = d.ms + (Diag.now_ms() - t0)
  if d.rows[d.i] then return false end
  Diag.items_draw = nil
  Diag.items_rows_end = d.top
  AP.log(string.format("[items] panel drawn: %d rows (%.0f ms in %d steps)", #d.rows, d.ms, d.steps))
  local summary = Diag.items_summary_text(AP)
  if summary then AP.log("[items] " .. summary) end
  Diag.items_status_render(AP)
  return true
end

-- The connection status and key hints under the items (ui_status.lua): on a status change only these two lines are
-- replaced, not the whole panel with its pictures.
function Diag.items_status_rows()
  local rows = {}
  if Diag.status_row then rows[#rows + 1] = Diag.status_row end
  if Diag.status_hint_row then rows[#rows + 1] = Diag.status_hint_row end
  return rows
end

function Diag.items_status_render(AP)
  clear(Diag.items_status_widgets)
  Diag.items_status_widgets = {}
  local host = Diag.items_host
  if not (host and valid(host.overlay)) then return end
  local rows = Diag.items_status_rows()
  Diag.items_status_sig = sig_of(rows)
  -- where the panel ends (the connect box opens just below it)
  Diag.items_bottom = draw_rows(host, rows, Diag.items_rows_end or Diag.items_top, Diag.items_status_widgets)
end

-- Once a second (from the feed's loop): on the map only. The item rows are drawn again when what you own or the
-- map screen changed; the status rows alone when only the status changed.
function Diag.items_tick(AP, now)
  Diag.items_busy = false
  if not Diag.items_on then return end
  if not Diag.on_map() then
    Diag.items_host, Diag.items_tex, Diag.items_tex_job, Diag.items_draw = nil, nil, nil, nil
    return
  end
  -- a panel being drawn: the next rows (then nothing else this step)
  if Diag.items_draw then
    if not Diag.items_draw_step(AP) then Diag.items_busy = true end
    return
  end
  local rows = Diag.items_current_rows(AP) or {}
  local status_rows = Diag.items_status_rows()
  if #rows == 0 and #status_rows == 0 then return end
  local host = Diag.items_host
  if not (host and valid(host.overlay)) then
    if now < (Diag.items_host_retry or 0) then return end
    Diag.items_host_retry = now + 2000
    Diag.items_host = Diag.items_find_host()
    if not Diag.items_host then return end
    Diag.items_sig = nil -- new screen: draw again
    Diag.items_tex_until = now + 4000 -- pictures still loading after 4 s: draw with what there is
  end
  -- the pictures, a few per step; the panel waits for them (at most 4 s)
  if Diag.items_icons and not Diag.items_tex then
    local ok, done = pcall(Diag.items_load_textures_step, AP, Diag.items_tex_loads_per_step)
    if ok and not done and now < (Diag.items_tex_until or 0) then Diag.items_busy = true; return end
    if not (ok and done) then Diag.items_tex, Diag.items_tex_job = (Diag.items_tex_job or {}).tex or {}, nil end
  end
  local sig = sig_of(rows)
  if sig ~= Diag.items_sig then
    Diag.items_sig = sig
    pcall(Diag.items_render, AP, rows)
    if Diag.items_draw then Diag.items_busy = true end
  elseif sig_of(status_rows) ~= Diag.items_status_sig then
    pcall(Diag.items_status_render, AP)
  end
end

function Diag.items_new_screen()
  Diag.items_host, Diag.items_sig, Diag.items_widgets, Diag.items_host_retry = nil, nil, {}, 0
  Diag.items_status_widgets, Diag.items_status_sig = {}, nil
  Diag.items_tex = nil -- pictures of an older map may be freed: find them again (see Diag.items_tex)
  Diag.items_tex_job, Diag.items_draw = nil, nil
end

return Diag
