-- LEVEL DETAILS: a level's gems, tape, relic and star, drawn with the checks as on the map's panel. Used by the two
-- screens that show them with the same game widgets: Level Stats (journal.lua) and the level preview (preview.lua).
--   outline: red = check still to do, green = done, dark purple = not available now / not in this seed
--   filled gem: its item was received (also of a locked level: what you have does not depend on the lock)
--
-- Nothing here starts an animation (the game's SetValue / SetRank / setStar do): started by the mod again and again,
-- they crashed the game (docs/FINDING_HOOKS.md, "The game's animations"). Only pictures are shown or hidden.
-- The crash rule: these functions use the widget they are given and keep nothing.
local D = require("generated_data")
local Diag = require("diag")
local U = require("util")
local Kinds = require("kinds")
local Panel = require("level_panel")
local Details = {}

-- The outline colours of these two screens: the map's, with a darker purple for "not now" (the outline is added to what
-- is behind it, and these screens are blue).
Details.colors = { todo = Panel.outline_colors.todo, done = Panel.outline_colors.done, off = { 0.22, 0.015, 0.25 } }

-- The level's record in the save (nil: not readable).
function Details.saved(row)
  local saved
  pcall(function() saved = Diag.save_manager():GetLevelCompletionData(row) end)
  return saved
end

-- Was the item of one of the level's checks received? kind = the check's number (Diag.check_kinds, generated_data.lua)
local function item_received(row, kind)
  local AP, name = Diag.AP, Diag.key_to_name[row]
  local idx = name and Diag.level_index_by_norm[U.norm_name(name)]
  local collect = AP and AP.received and AP.received.collect
  return idx ~= nil and collect ~= nil and collect[D.location_base + idx * 100 + kind] == true
end

-- Is a gem filled? Asked of the received items, not of the save: the save gets them on the map only, and during a level
-- the game writes what you collect there. (A gem that is no check in this seed has no item: as in the save.)
function Details.has_gem(row, k, nverted, saved)
  local check = Diag.check_kind[(nverted and "n" or "g") .. k]
  if Diag.check_state(row, check, true) ~= "off" then return item_received(row, check[2]) end
  local ok, have = pcall(function()
    return saved[(nverted and Kinds.save_nv_gem_field or Kinds.save_gem_field)[k]] == true
  end)
  return ok and have
end

-- The level's 12 gems as one text ("1" = filled), to notice when one arrives.
function Details.filled(row)
  local saved, out = Details.saved(row), {}
  for k = 1, 6 do
    out[#out + 1] = Details.has_gem(row, k, false, saved) and "1" or "0"
    out[#out + 1] = Details.has_gem(row, k, true, saved) and "1" or "0"
  end
  return table.concat(out)
end

-- One gem. k = 1 to 6 (the order of the check kinds g1-g6 / n1-n6), nverted = its N. Verted twin, open = the level is
-- open in the seed (a locked one: purple), hidden = nobody is to know which level it is (empty too). Returns true when
-- it was drawn.
function Details.gem(w, row, k, nverted, saved, open, hidden)
  return (pcall(function()
    Panel.fill_gem(w, nverted, not hidden and Details.has_gem(row, k, nverted, saved))
    local state = open and Diag.check_state(row, Diag.check_kind[(nverted and "n" or "g") .. k]) or "off"
    Panel.draw_outline(w, state, nil, Details.colors)
  end))
end

-- The state of several checks taken together: "todo" while any is left, else "done", else "off".
function Details.state(row, open, ...)
  if not open then return "off" end
  local all = "off"
  for _, kind in ipairs({ ... }) do
    local st = Diag.check_state(row, Diag.check_kind[kind])
    if st == "todo" then return st elseif st == "done" then all = st end
  end
  return all
end

-- Was the level's tape / N. Sane Relic received as an item (kind = "tape" / "nsane")? Not read from the save: there it is
-- hidden for the run while its check is still to do (level_results.lua).
function Details.received(row, kind) return item_received(row, D.kind[kind]) end

-- THE N. SANE RELIC (a skull). The game shows it only once it is in the save, and has no outline picture for it.
-- Here, in a seed where it is a check, it always shows, in the style of the tape: in its colours when its item was
-- received, else just its dark shape, with a thin outline.
--   Eight pictures in the shape of the skull lie behind it, each moved a little in another direction: what sticks out is
--   an even line. (One larger skull behind it: the edge is thick in some places and missing in others.)
--   Their material is the one of the game's outlines. It multiplies its colour with those of the picture, and adds up where
--   the eight lie on each other: only a full colour comes out even. So the purple is a full blue (far more than full: the
--   lower half of the skull's picture has almost none) with a little red, which makes the difference to a pink.
Details.OUTLINE = "/UserInterfaceArtProduction/Materials/Menu/GEM/VHS/UI_MC_GEM_VHS_256_Outline." ..
  "UI_MC_GEM_VHS_256_Outline"
Details.NSANE_LINE = 7.5 -- how far they are moved (the skull's picture is 256 wide, with a soft black edge)
Details.nsane_colors = { todo = Details.colors.todo, done = Details.colors.done, off = { 0.12, 0, 300.0 } }
-- An image's own colour: written into its own struct, SetOpacity hands the whole colour on to the screen.
local function tint(image, v)
  local c = image.ColorAndOpacity
  c.R, c.G, c.B = v, v, v
  image:SetOpacity(1)
end
local made = 0
-- Once per widget: the skull's own shadow (behind it) becomes the first of the eight, seven new ones are added, and the
-- skull is put back on top of them. They share one material, so its colour is set in one place.
local function make_outline(w)
  local outline = StaticFindObject(Details.OUTLINE)
  if not U.valid(outline) then error("no outline material") end
  local overlay, icon, shadow = w.Icon:GetParent(), w.Icon, w.Shadow
  shadow:SetBrushFromMaterial(outline)
  local material = shadow:GetDynamicMaterial()
  material:SetTextureParameterValue(FName("Alpha"), icon.Brush.ResourceObject)
  tint(shadow, 1)
  local function add(image)
    local slot = overlay:AddChildToOverlay(image)
    slot:SetHorizontalAlignment(0) -- (both: fill)
    slot:SetVerticalAlignment(0)
  end
  for i = 0, 7 do
    local image = shadow
    if i > 0 then
      made = made + 1
      image = StaticConstructObject(StaticFindObject("/Script/UMG.Image"), w.WidgetTree, FName("Crash4AP_Nsane_" .. made))
      if not U.valid(image) then error("no picture made") end
      image:SetBrushFromMaterial(material)
      image.Brush.ImageSize.X, image.Brush.ImageSize.Y = 256, 256
      add(image)
    end
    local angle = i * math.pi / 4
    image:SetRenderTranslation({ X = Details.NSANE_LINE * math.cos(angle), Y = Details.NSANE_LINE * math.sin(angle) })
  end
  overlay:RemoveChild(icon)
  add(icon)
end
-- The part of the screen that holds the skull (the game hides it while the relic is not in the save), or nil.
local function holder(w)
  local box = w
  for _ = 1, 6 do
    box = box:GetParent()
    if not U.valid(box) then return nil end
    if tostring(U.path_of(box)):lower():match("nsane[^%.]*$") then return box end
  end
end
-- preview (nil in Level Stats): { screen =, wait = }. The preview shows or hides the skull with an animation that runs for
-- seconds and does it again in every frame, so it is stopped (once: it does not play any more then). wait = the preview's
-- lower row has not faded in yet: the skull is not to be seen, but its place is kept, so the row does not jump later.
function Details.nsane(w, row, open, preview)
  local check = Diag.check_state(row, Diag.check_kind.nsane)
  if check == "off" then return end -- (not a check in this seed: the game's own look)
  local shadow = w.Shadow
  if not tostring(shadow.Brush.ResourceObject:GetFullName()):find("^Material") then -- (not made yet)
    Diag.AP.log("[details] making the outline of the N. Sane Relic") -- (should it ever crash)
    make_outline(w)
  end
  Panel.draw_outline({ OutlineColor = shadow }, open and check or "off", 1, Details.nsane_colors)
  tint(w.Icon, Details.received(row, "nsane") and 1 or 0)
  -- the game lets it bob up and down all the time; an empty tape or gem stands still, so this does too
  if U.valid(w.Loop) and w:IsAnimationPlaying(w.Loop) then w:StopAnimation(w.Loop) end
  local box = holder(w)
  if not box then return end
  if preview then
    for _, name in ipairs({ "NsaneOFF", "NsaneON" }) do
      local anim = preview.screen[name]
      if U.valid(anim) and preview.screen:IsAnimationPlaying(anim) then preview.screen:StopAnimation(anim) end
    end
  end
  box:SetVisibility(preview and preview.wait and 2 or 4) -- (hidden with its place kept / shown)
end

-- The preview closes: the skull goes at once, as the rest of the row does. (Only one that the mod shows.)
function Details.hide_nsane(screen, row)
  if Diag.check_state(row, Diag.check_kind.nsane) == "off" then return end
  local box = holder(screen.UI_SP_Journal_Nsane)
  if box then box:SetVisibility(2) end
end

-- The tape (filled = its item was received), the outlines of the tape and the relic (one for all its tiers), and the
-- N. Sane Relic. owner = the widget that holds them, nsane = the name of the last one in it, preview = see Details.nsane.
-- Returns an error, if any.
function Details.tape_and_relic(owner, row, open, nsane, preview)
  U.guard(function() owner.UI_SP_Journal_VHS.Icon:SetVisibility(Details.received(row, "tape") and 4 or 1) end)
  U.guard(function() Panel.draw_outline(owner.UI_SP_Journal_VHS, Details.state(row, open, "tape"), 1, Details.colors) end)
  U.guard(function()
    Panel.draw_outline(owner.UI_SP_Journal_TimeTrial_Hint2.UI_SP_Journal_Relic,
      Details.state(row, open, "r1", "r2", "r3", "r4"), 1, Details.colors)
  end)
  local ok, err = U.guard(function() Details.nsane(owner[nsane], row, open, preview) end)
  return not ok and ("N. Sane Relic FAILED: " .. tostring(err)) or nil
end

-- All that is drawn of a level, as one text: when it changes, the level has to be drawn again.
function Details.signature(row, open)
  local out = { open and "open" or "locked", tostring(Details.received(row, "tape")),
    tostring(Details.received(row, "nsane")), Details.filled(row) }
  for _, ck in ipairs(Diag.check_kinds) do out[#out + 1] = Diag.check_state(row, ck) end
  return table.concat(out, " ")
end

-- The star on a level's picture (UI_SP_Level_Image_C): gold = done; shown = false hides the whole star.
function Details.star(image, done, shown)
  local star = image.UI_SP_Star
  star.Star:SetVisibility(done and 4 or 1) -- (its gold part: shown / collapsed)
  star:SetRenderOpacity(shown == false and 0 or 1)
end

return Details
