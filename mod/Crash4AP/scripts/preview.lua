-- THE LEVEL PREVIEW (UI_SP_LevelEntry_Layout_002_C): the screen after choosing a level on the map or in Level Stats,
-- with "Play Level" and, once it is open, the N. Verted version beside it. The mod shows the checks there as on the
-- map's panel: outlines on gems, tape and relic, the star = the (N. Verted) clear, and the line above the level's name
-- ("SALTY WHARF, 1717") becomes the map's "Checks: ...   Requires: ...   Items: ...".
--
-- The game fills the screen in Activate and plays a short intro; our hooks run after it, and everything is drawn again
-- when the intro is over. No animation is started (details.lua). The crash rule: the screen is kept by name only.
local Diag = require("diag")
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

function Preview.draw(AP, screen)
  if not Diag.seed_mode() then return end
  local row
  pcall(function() row = screen.LevelRowName:ToString() end)
  if not (row and Diag.key_to_name and Diag.key_to_name[row]) then return end -- (a flashback level: left alone)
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
  notes[#notes + 1] = Details.tape_and_relic(screen, row, open, "UI_SP_Journal_Nsane", "NsaneOFF")
  step("line", function()
    local text = require("level_panel").level_line(row) or ""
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
  pcall(Preview.draw, AP, screen)
  -- (the early ones: the game fills its lower row a few frames later, which would hide the N. Sane relic for a moment)
  for _, ms in ipairs({ 16, 33, 66, 120, 250, 700, 1300 }) do
    ExecuteWithDelay(ms, function() ExecuteInGameThread(function()
      if Preview.turn ~= turn then return end
      local again = path and U.find(path)
      if again then pcall(Preview.draw, AP, again) end
    end) end)
  end
end

-- A preview was just made (ui_common.lua's new-widget notice): the first time, hook it by the class's own path.
function Preview.opened(AP, obj)
  if Preview.hooked then return end
  local cls
  pcall(function() cls = obj:GetClass():GetFullName() end)
  if not cls then return end
  Preview.hooked = true -- (once per game session: the class stays loaded)
  local path, first = tostring(cls):match("^%S+%s+(.+)$") or tostring(cls), U.path_of(obj)
  -- (a moment later, not while the game is still making the screen; it may be open already then: drawn once by hand)
  ExecuteWithDelay(200, function() ExecuteInGameThread(function()
    Preview.hook(AP, path)
    local screen = first and U.find(first)
    if screen then Preview.draw_soon(AP, screen) end
  end) end)
end

function Preview.hook(AP, path)
  local function hook(what, fn)
    local ok, err = pcall(RegisterHook, path .. ":" .. what, fn)
    AP.log("[preview] hook " .. what .. ": " .. (ok and "ok" or ("FAILED " .. tostring(err))))
  end
  local function redraw(self)
    local screen
    pcall(function() screen = self:get() end)
    if screen then pcall(Preview.draw_soon, AP, screen) end
  end
  hook("Activate", redraw)
  hook("List Item Selected", redraw) -- (normal <-> N. Verted: the game fills the lower part again)
  hook("Deactivate", function() Preview.turn = Preview.turn + 1 end)
end

Diag.preview_opened = Preview.opened
return Preview
