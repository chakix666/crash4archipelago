-- The Journal (the map's "Level Stats" screen, UI_SP_Journal_Screen_C): it lists every level by dimension and can
-- start any of them. Issue #20: levels locked in the seed could be started there, and the mod then took the level to
-- be the last one entered from the map.
--
-- PROBE (read only): when the Journal opens, its "on launch level" and "PopulateLevelList" are hooked, and what they
-- see is logged (the chosen level's key, N. Verted or not, the levels listed per dimension). Nothing is changed.
-- The crash rule: the Journal is never kept; each hook reads the object it is given, at once.
local Diag = require("diag")

local Journal = {}
Journal.hooked = false

local function fname(v)
  local s = "?"
  pcall(function() s = v:ToString() end)
  return s
end

local function read(obj, field)
  local v
  pcall(function() v = obj[field] end)
  return v
end

-- The level names a TArray<FName> holds, as text.
local function names_of(arr)
  local out = {}
  pcall(function()
    arr:ForEach(function(_, el) out[#out + 1] = fname(el:get()) end)
  end)
  return out
end

-- What the Journal says about the level it is about to start.
function Journal.describe(j)
  local parts = {
    "launchLevelKey=" .. fname(read(j, "launchLevelKey")),
    "tempLevelRowName=" .. fname(read(j, "tempLevelRowName")),
    "recentLevelRowName=" .. fname(read(j, "recentLevelRowName")),
    "launchAsBizarro=" .. tostring(read(j, "launchAsBizarro")),
    "worldSelectedIndex=" .. tostring(read(j, "worldSelectedIndex")),
    "unlockAllLevels=" .. tostring(read(j, "unlockAllLevels")),
    "is gameplay level=" .. tostring(read(j, "is gameplay level")),
  }
  return table.concat(parts, ", ")
end

-- The Journal was just made (ui_common.lua's new-widget notice). The first time, hook its functions by the class's
-- own path (a Blueprint class: only known once it is loaded).
function Journal.opened(AP, obj)
  local cls
  pcall(function() cls = obj:GetClass():GetFullName() end)
  AP.log("[journal] opened: " .. tostring(cls))
  if Journal.hooked or not cls then return end
  Journal.hooked = true -- (once per game session: the class stays loaded)
  local path = tostring(cls):match("^%S+%s+(.+)$") or tostring(cls) -- (drop "WidgetBlueprintGeneratedClass ")
  -- (the hooks are set a moment later, not while the game is still making the widget)
  ExecuteWithDelay(200, function() ExecuteInGameThread(function() Journal.hook(AP, path) end) end)
end

function Journal.hook(AP, path)
  local okl, errl = pcall(RegisterHook, path .. ":on launch level", function(self)
    local j
    pcall(function() j = self:get() end)
    if not j then return end
    AP.log("[journal] on launch level: " .. Journal.describe(j) .. " (the mod's level from the map: " ..
      tostring(Diag.entered_level) .. ")")
  end)
  local okp, errp = pcall(RegisterHook, path .. ":PopulateLevelList", function(self, world)
    local j, w
    pcall(function() j = self:get() end)
    pcall(function() w = fname(world:get()) end)
    if not j then return end
    AP.log("[journal] PopulateLevelList " .. tostring(w) .. ": " ..
      table.concat(names_of(read(j, "currentLevelNames")), ", "))
  end)
  AP.log("[journal] hooks: on launch level " .. (okl and "ok" or ("FAILED " .. tostring(errl))) ..
    ", PopulateLevelList " .. (okp and "ok" or ("FAILED " .. tostring(errp))))
end

Diag.journal_opened = Journal.opened
return Journal
