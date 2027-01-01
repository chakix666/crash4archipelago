-- The Journal (the map's "Level Stats" screen, UI_SP_Journal_Screen_C): it lists every level by dimension and can
-- start any of them. Issue #20: levels locked in the seed could be started there, and the mod then took the level to
-- be the last one entered from the map.
--
-- PROBE (read only): when the Journal opens, its "on launch level" and "PopulateLevelList" and its level buttons'
-- "OnActivated" are hooked, and what they see is logged (the Journal's values, the levels listed per dimension, what
-- a pressed button knows). Nothing is changed.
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

-- An element of an array, as text (it may come as the value itself or wrapped).
local function text_of(el)
  local s
  pcall(function() s = el:ToString() end)
  if s == nil then pcall(function() s = el:get():ToString() end) end
  if s == nil then pcall(function() s = el:GetFullName() end) end
  if s == nil then pcall(function() s = el:get():GetFullName() end) end
  return s or tostring(el)
end

-- The level names a TArray<FName> holds, as text, and how many there are.
local function names_of(arr)
  local out, n = {}, -1
  pcall(function() n = arr:GetArrayNum() end)
  pcall(function()
    arr:ForEach(function(_, el) out[#out + 1] = text_of(el) end)
  end)
  if #out == 0 and n > 0 then
    for i = 1, n do
      local e
      pcall(function() e = arr[i] end)
      out[#out + 1] = text_of(e)
    end
  end
  return out, n
end

-- PROBE: every simple value (name, number, yes/no, text, list size) of an object's own class, as one line.
local SIMPLE = { NameProperty = true, IntProperty = true, BoolProperty = true, StrProperty = true,
  FloatProperty = true, ArrayProperty = true, ObjectProperty = true }
function Journal.dump(obj)
  local out = {}
  pcall(function()
    obj:GetClass():ForEachProperty(function(prop)
      local n, t
      pcall(function() n = prop:GetFName():ToString() end)
      pcall(function() t = prop:GetClass():GetFName():ToString() end)
      if not (n and SIMPLE[t]) then return end
      local v
      pcall(function() v = obj[n] end)
      local shown
      if t == "ArrayProperty" then
        local items, cnt = names_of(v)
        shown = "#" .. tostring(cnt) .. (#items > 0 and ("[" .. table.concat(items, " ", 1, math.min(#items, 12)) ..
          "]") or "")
      elseif t == "NameProperty" or t == "StrProperty" then
        shown = text_of(v)
      elseif t == "ObjectProperty" then
        if n:find("UI_SP_", 1, true) or n:find("Canvas", 1, true) or n:find("Image", 1, true) then return end
        shown = text_of(v)
      else
        shown = tostring(v)
      end
      out[#out + 1] = n .. "=" .. tostring(shown)
    end)
  end)
  return table.concat(out, "; ")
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
    AP.log("[journal] the Journal's values: " .. Journal.dump(j))
  end)
  -- a level button pressed: what the button knows (its label, its item data)
  local btn = path:gsub("UI_SP_Journal_Screen%.UI_SP_Journal_Screen_C$",
    "UI_SP_Journal_LevelSelectButton.UI_SP_Journal_LevelSelectButton_C")
  local okb, errb = pcall(RegisterHook, btn .. ":OnActivated", function(self)
    local b
    pcall(function() b = self:get() end)
    if not b then return end
    local data
    pcall(function() data = b["item data"] end)
    AP.log("[journal] level button pressed: " .. Journal.dump(b))
    if data then AP.log("[journal] its item data (" .. text_of(data) .. "): " .. Journal.dump(data)) end
  end)
  AP.log("[journal] hook on the level button (" .. btn .. "): " .. (okb and "ok" or ("FAILED " .. tostring(errb))))
  local okp, errp = pcall(RegisterHook, path .. ":PopulateLevelList", function(self, world)
    local j, w
    pcall(function() j = self:get() end)
    pcall(function() w = fname(world:get()) end)
    if not j then return end
    local items, cnt = names_of(read(j, "currentLevelNames"))
    AP.log("[journal] PopulateLevelList " .. tostring(w) .. ": " .. tostring(cnt) .. " names: " ..
      table.concat(items, ", "))
  end)
  AP.log("[journal] hooks: on launch level " .. (okl and "ok" or ("FAILED " .. tostring(errl))) ..
    ", PopulateLevelList " .. (okp and "ok" or ("FAILED " .. tostring(errp))))
end

Diag.journal_opened = Journal.opened
return Journal
