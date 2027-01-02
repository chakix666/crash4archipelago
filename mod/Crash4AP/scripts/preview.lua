-- THE LEVEL PREVIEW (UI_SP_LevelEntry_Layout_002_C): the screen after choosing a level on the map or in Level Stats,
-- with "Play Level" and, once it is open, the N. Verted version beside it. The mod shows the checks there as on the
-- map's panel: outlines on gems, tape and relic, the star = the (N. Verted) clear, and the line above the level's name
-- ("SALTY WHARF, 1717") becomes the map's "Checks: ...   Requires: ...   Items: ...".
--
-- The game fills the screen in Activate and plays a short intro; our hooks run after it, and everything is drawn again
-- when the intro is over. No animation is started (details.lua). The crash rule: the screen is kept by name only.
local Diag = require("diag")
-- (This file's own names live in its own table, Preview; tests reach them through require("preview"). On the shared
-- table, for other files: Diag.preview_opened, Diag.preview_refresh.)
local U = require("util")
local Details = require("details")
local Preview = {}
Preview.hooked = false
Preview.turn = 0 -- counts openings, choices and closings: an older delayed drawing then does nothing

-- The line: its size, smaller for a long one (an icon counts as 2 letters; the whole width of the screen is free).
Preview.FONT, Preview.FONT_MIN, Preview.FITS = 30, 18, 2900
function Preview.font(text)
  local letters = math.max(1, #text:gsub("<img [^>]*>", "xx"))
  return math.max(Preview.FONT_MIN, math.min(Preview.FONT, Preview.FITS // letters))
end

-- The intro fades the lower row in about 0.3 s after the screen opens. Until then the N. Sane Relic is not shown: the mod
-- makes it visible itself, and it came up before the rest of the row.
Preview.ROW_MS = 290
function Preview.waiting(screen)
  if Preview.opened_ms and Diag.now_ms() - Preview.opened_ms < Preview.ROW_MS then return true end
  local ok, before = pcall(function()
    return screen:IsAnimationPlaying(screen.Intro) and screen:GetAnimationCurrentTime(screen.Intro) < Preview.ROW_MS / 1000
  end)
  return ok and before == true
end

local function row_of(screen)
  local row
  pcall(function() row = screen.LevelRowName:ToString() end)
  return row and Diag.key_to_name and Diag.key_to_name[row] and row or nil -- (nil: a flashback level, left alone)
end

-- All that is drawn, as one text: when it changes, the preview has to be drawn again.
local function drawn_now(row)
  return row .. " " .. Details.signature(row, not Diag.level_locked(row)) .. " " ..
    tostring(require("level_panel").level_line(row, true))
end

function Preview.draw(AP, screen)
  if not Diag.seed_mode() then return end
  local row = row_of(screen)
  if not row then return end
  Preview.drawn = drawn_now(row)
  local notes = {}
  local function step(name, f)
    local ok, err = pcall(f)
    if not ok then notes[#notes + 1] = name .. " FAILED: " .. tostring(err) end
  end
  local open, saved, gems = not Diag.level_locked(row), Details.saved(row), 0
  local buttons = 0
  step("buttons", function()
    local list = screen.TfbUIListEx_62
    for i = 0, math.min(tonumber(list:GetItemCount()) or 0, 2) - 1 do
      local b = list:GetUIListItemFromIndex(i) -- (0 = the normal level, 1 = N. Verted; each has both kinds of gems)
      if U.valid(b) then
        buttons = buttons + 1
        for k = 1, row:find("BOSS", 1, true) and 0 or 6 do -- (a boss has no gems)
          if Details.gem(b["Normal_00" .. k], row, k, false, saved, open) then gems = gems + 1 end
          if Details.gem(b["Nverted_00" .. k], row, k, true, saved, open) then gems = gems + 1 end
        end
        step("star", function()
          Details.star(b.UI_SP_Level_Image, Details.state(row, open, i == 0 and "clear" or "nvclear") == "done")
        end)
      end
    end
  end)
  notes[#notes + 1] = Details.tape_and_relic(screen, row, open, "UI_SP_Journal_Nsane",
    { screen = screen, wait = Preview.waiting(screen) })
  step("line", function()
    local text = require("level_panel").level_line(row, true) or ""
    local w = screen.IslandNameDate
    if w:GetText():ToString() ~= text then
      w:SetFontSizeOverride(Preview.font(text))
      w:SetTextAndRebuild(FText(text))
    end
  end)
  local said = row .. ": " .. buttons .. " button(s), " .. gems .. " gems" ..
    (#notes > 0 and (", " .. table.concat(notes, ", ")) or "")
  if Preview.logged ~= said then
    Preview.logged = said
    AP.log("[preview] " .. said)
  end
end

-- Draw now, and again when the intro is over (the screen is looked up by name then).
function Preview.draw_soon(AP, screen)
  Preview.turn = Preview.turn + 1
  local path, turn = U.path_of(screen), Preview.turn
  Preview.path = path -- (open from now on: Preview.refresh)
  U.guard(Preview.draw, AP, screen)
  -- (the early ones: the game fills its lower row a few frames later; 300 and 400: the N. Sane Relic comes with the row)
  for _, ms in ipairs({ 16, 33, 66, 120, 300, 400, 700, 1300 }) do
    U.later(ms, function()
      if Preview.turn ~= turn then return end
      local again = path and U.find(path)
      if again then U.guard(Preview.draw, AP, again) end
    end)
  end
end

-- While the preview is open (core.lua's watcher, every 2 s): show what has arrived since it was drawn.
function Preview.refresh(AP)
  if not (Preview.path and Diag.seed_mode()) then return end
  local screen = U.find(Preview.path)
  local row = screen and row_of(screen)
  if not row or Preview.waiting(screen) or drawn_now(row) == Preview.drawn then return end
  AP.log("[preview] " .. row .. " changed while open: drawn again")
  Preview.draw(AP, screen)
end

-- A preview was just made (ui_common.lua's new-widget notice): the first time, hook it by the class's own path.
function Preview.opened(AP, obj)
  if Preview.hooked then return end
  local path = U.path_of_class(obj)
  if not path then return end
  Preview.hooked = true -- (once per game session: the class stays loaded)
  local first = U.path_of(obj)
  -- (a moment later, not while the game is still making the screen; it may be open already then: drawn once by hand)
  U.later(200, function()
    Preview.hook(AP, path)
    local screen = first and U.find(first)
    if screen then Preview.draw_soon(AP, screen) end
  end)
end

function Preview.hook(AP, path)
  local function hook(what, fn)
    local ok, err = pcall(RegisterHook, path .. ":" .. what, fn)
    AP.log("[preview] hook " .. what .. ": " .. (ok and "ok" or ("FAILED " .. tostring(err))))
  end
  local function redraw(self)
    local screen
    pcall(function() screen = self:get() end)
    if screen then U.guard(Preview.draw_soon, AP, screen) end
  end
  hook("Activate", function(self)
    Preview.opened_ms = Diag.now_ms()
    redraw(self)
  end)
  hook("List Item Selected", redraw) -- (normal <-> N. Verted: the game fills the lower part again)
  hook("Deactivate", function(self)
    Preview.turn, Preview.path = Preview.turn + 1, nil
    pcall(function()
      local screen = self:get()
      if Diag.seed_mode() then Details.hide_nsane(screen, screen.LevelRowName:ToString()) end
    end)
  end)
end

Diag.preview_opened, Diag.preview_refresh = Preview.opened, Preview.refresh
return Preview
