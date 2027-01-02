-- The mod on stand-ins for UE4SS (see standins.lua): the collected-items panel.
dofile(arg[2] .. "/standins.lua")
local Diag = require("diag")
local Items = require("ui_items")

-- ---------------------------------------------------------------- collected-items panel (ui_items.lua)
local have = { mask = { Akano = true }, character = {}, pass = { ["Salty Wharf"] = true } }
local rows = Items.rows(function(k, n) return have[k][n] == true end, function(k) return k ~= "character" end)
local function row_text(r) local t = {} for _, s in ipairs(r) do t[#t + 1] = s[1] .. ":" .. s[2] end return table.concat(t, "|") end
check(row_text(rows[1]):find("white:Akano", 1, true) and row_text(rows[1]):find("grey:Lani-Loli", 1, true),
  "items panel: masks you have are white, missing ones grey")
check(not row_text(rows[2]):find("Tawna", 1, true), "items panel: a kind that is not shuffled is not listed")
local all = ""
for i = 2, #rows do all = all .. row_text(rows[i]) .. "\n" end
check(all:find("white:Salty Wharf", 1, true) and all:find("grey:Cortex Island", 1, true)
  and not all:find("Final Boss", 1, true) and #rows == 6,
  "items panel: 9 passes in rows of 2 (white = have), no Final Boss portrait, " .. #rows .. " rows in all")
local saved_tex = Items.tex
Items.tex = { Akano = {} } -- pretend the Akano picture was found
local pic_h, text_h = Items.row_height(rows[1]), Items.row_height(rows[2])
Items.tex = saved_tex
check(pic_h == Items.icon_size + Items.row_gap and text_h == Items.line_h,
  "items panel: a row of pictures is taller than a text row (" .. pic_h .. " vs " .. text_h .. ")")
local prow = Items.rows(function(k, n) return have[k][n] == true end, function(k) return k == "pass" end, 5)
check(#prow == 2 and prow[1][2].pic == "pass:The Hazardous Wastes" and prow[2][#prow[2]].pic == "pass:Cortex Island",
  "items panel: pass pictures go 5 per row (" .. #prow .. " rows), story order, Cortex Island last")
for _, row in ipairs(prow) do for _, seg in ipairs(row) do
  if seg.pic then check(Items.pass_tex[seg.pic:sub(6)] ~= nil, "items panel: a picture for pass " .. seg.pic:sub(6)) end
end end
Items.tex = { Akano = {} }
Diag.items_new_screen()
check(Items.tex == nil, "items panel: a new map screen forgets the pictures (they may be freed after a level)")
local old_on_map = Diag.on_map
Diag.on_map = function() return false end
Items.tex = { Akano = {} }
Diag.items_tick({ slot = {}, received = {} }, 0)
check(Items.tex == nil, "items panel: off the map the pictures are forgotten too")
Diag.on_map = old_on_map
-- the map-return freeze: pictures are loaded a few per step, and the panel is drawn a few rows
-- per step, never all in one frame
do
  local o_load, loads = LoadAsset, 0
  LoadAsset = function(path) loads = loads + 1; return { IsValid = function() return true end } end
  local lines = {}
  local ap = { log = function(m) lines[#lines + 1] = m end }
  Items.tex, Items.tex_job = nil, nil
  local steps, per_step_max = 0, 0
  repeat
    local before = loads
    local done = Items.load_textures_step(ap, 2)
    steps = steps + 1
    per_step_max = math.max(per_step_max, loads - before)
  until done or steps > 50
  check(per_step_max == 2 and steps > 1 and Items.tex and Items.tex.Akano ~= nil
    and lines[#lines]:find("in " .. steps .. " steps", 1, true),
    "items panel: pictures loaded 2 per step (" .. steps .. " steps), all found in the end")
  LoadAsset = o_load
  -- drawing: two rows per step
  local o_host = Diag.items_host
  local drawn = 0
  local fake = { IsValid = function() return true end, AddChildToOverlay = function() drawn = drawn + 1
    return { IsValid = function() return true end, SetHorizontalAlignment = function() end,
      SetVerticalAlignment = function() end, SetPadding = function() end } end }
  Diag.items_host = { overlay = fake, tree = fake }
  Items.render(ap, { {}, {}, {}, {}, {} })
  local first = drawn
  local guard = 0
  while Items.draw and guard < 10 do Items.draw_step(ap); guard = guard + 1 end
  check(Items.draw == nil and lines[#lines - 1]:find("panel drawn: 5 rows", 1, true) or
    lines[#lines]:find("panel drawn: 5 rows", 1, true),
    "items panel: drawn over steps (" .. (guard + 1) .. " steps for 5 rows), then logged")
  Diag.items_host, Items.tex = o_host, nil
end
-- a status change redraws only the status lines, a change in what you own the whole panel
do
  local full, status_only = 0, 0
  local o_render, o_srender, o_rows, o_onmap = Items.render, Items.status_render, Items.current_rows, Diag.on_map
  local o_host, o_srow, o_hrow = Diag.items_host, Diag.status_row, Diag.status_hint_row
  Items.render = function() full = full + 1 end
  Items.status_render = function() status_only = status_only + 1; Items.status_sig = "drawn" end
  Diag.on_map = function() return true end
  local owned = { { { "white", "Akano" } } }
  Items.current_rows = function() return owned end
  Diag.items_host = { overlay = { IsValid = function() return true end } }
  Items.sig, Items.status_sig = nil, nil
  Diag.status_row = { { "orange", "Archipelago: " }, { "green", "Connected" } }
  Diag.items_tick({}, 0)
  check(full == 1, "items panel: first tick draws the whole panel")
  Items.status_sig = "drawn"
  Diag.status_row = { { "orange", "Archipelago: " }, { "red", "Offline" } }
  Diag.items_tick({}, 0)
  check(full == 1 and status_only == 1, "items panel: a status change redraws only the status lines")
  owned = { { { "white", "Akano" }, { "white", "Ika-Ika" } } }
  Diag.items_tick({}, 0)
  check(full == 2, "items panel: a new item redraws the whole panel")
  Items.render, Items.status_render, Items.current_rows, Diag.on_map = o_render, o_srender, o_rows, o_onmap
  Diag.items_host, Diag.status_row, Diag.status_hint_row = o_host, o_srow, o_hrow
  Items.sig, Items.status_sig = nil, nil
end
local mt = Items.mask_tex["Ika-Ika"]
check(mt == "/UserInterfaceArtProduction/Textures/ICONS/UI_OptionsMasks_004.UI_OptionsMasks_004",
  "items panel: mask pictures are loaded from the ICONS folder")

finish()
