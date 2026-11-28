-- DEBUG AND RESEARCH TOOLS: finished read-only probes (results, time trial, deaths, panel, icons, islands, input...),
-- the debug panel file (debug_state.lua), dumps and the developer test keys. Nothing here is needed to play; the
-- probes are switched off by their Diag.* flags. Kept because they document how the game was figured out and are
-- handy for the next investigation. diagnostics.lua loads it.
local D = require("generated_data")
local Diag = require("diag")
local U = require("util")
local try, text_of, norm_name, val, valid, node_name = U.try, U.text_of, U.norm_name, U.val, U.valid, U.node_name
local Req = require("requirements") -- the debug panel's test requirements


local LEVEL_TABLES = {
  "/UserInterfaceSPProduction/Data/SP_GameLevels.SP_GameLevels",
  "/UserInterfaceSPProduction/Data/SP_SPLevelList.SP_SPLevelList",
}

-- NOTE: reading the level table's rows from Lua crashed the game (an out-array
-- parameter can't be faked with a Lua table). The keys are captured instead
-- when a level finishes (see Diag.hook_level_end). Do not call
-- GetDataTableRowNames / ForEachRow from here.
local function dump_table(AP, path)
  local ok, tbl = pcall(StaticFindObject, path)
  AP.log("[diag] table " .. path .. " exists=" .. tostring(ok and tbl and tbl:IsValid()))
  return {}
end

local function probe_keys(AP, sm, names)
  local shown = 0
  for _, n in ipairs(names) do
    local ok, res = pcall(function() return sm:IsLevelUnlocked(n) end)
    if shown < 3 then
      shown = shown + 1
      AP.log("[diag] IsLevelUnlocked('" .. n .. "') ok=" .. tostring(ok) .. " -> " .. tostring(res))
    end
    if ok and res == true then AP.log("[diag] unlocked key: " .. n) end
  end
end

local function describe_class(AP, cls, fields)
  local ok, objs = pcall(FindAllOf, cls)
  if not ok or not objs then AP.log("[diag] " .. cls .. ": none"); return end
  AP.log("[diag] " .. cls .. ": count=" .. #objs)
  for i, o in ipairs(objs) do
    if i > 2 then break end
    AP.log("[diag]   " .. try(function() return o:GetFullName() end))
    for _, f in ipairs(fields or {}) do
      AP.log("[diag]     " .. f .. " = " .. try(function() return text_of(o[f]) end))
    end
  end
end

function Diag.dump(AP, label)
  AP.log("[diag] ===== snapshot " .. (label or "") .. " =====")
  AP.log("[diag] world: " .. try(function() return FindFirstOf("World"):GetFullName() end))

  local names = {}
  for _, path in ipairs(LEVEL_TABLES) do
    for _, n in ipairs(dump_table(AP, path)) do names[#names + 1] = n end
  end

  local sm = FindFirstOf("LavaSaveManager")
  if sm and sm:IsValid() then probe_keys(AP, sm, names) else AP.log("[diag] no save manager") end

  describe_class(AP, "LavaPlayerState", { "CollectedWumpa", "TotalWumpa", "LivesWumpaKey" })
  describe_class(AP, "LD_LevelEnd_C", { "CurrentLevel", "LevelEnded", "Int_ClearGem", "Int_VHS" })
  describe_class(AP, "LavaCollectibleGem", { "GemType" })
  AP.log("[diag] ===== end snapshot =====")
end

-- Ask the save for completion data under guessed key spellings built from the
-- map id (e.g. /L134/Maps/... -> "L134"). The right spelling returns bCompleted
-- = true / a non-zero crate count for a level you have finished.
local probed = {}
local function probe_save(AP, world)
  local n = world:match("/L(%d+)/")
  if not n or probed[n] then return end
  probed[n] = true
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then AP.log("[diag] probe: no save manager"); return end
  local cands = { "L" .. n, n, "Level" .. n, "Level_" .. n, "L" .. n .. "_Main", "LS" .. n,
                  "L" .. n .. "_Gameplay", "L0" .. n, "RudeAwakening", "Rude Awakening", "Rude_Awakening" }
  for _, c in ipairs(cands) do
    local ok, r = pcall(function() return sm:GetLevelCompletionData(c) end)
    local desc = tostring(ok)
    if ok and r ~= nil then
      desc = desc .. " type=" .. type(r)
      pcall(function()
        desc = desc .. " completed=" .. tostring(r.bCompleted) .. " unlocked=" .. tostring(r.bUnlocked) ..
          " crates=" .. tostring(r.NumCratesCollected) .. " hidden=" .. tostring(r.bHasHiddenGem) ..
          " deaths=" .. tostring(r.DeathCount)
      end)
    end
    local ok2, dc = pcall(function() return sm:GetDeathCountInLevel(c, false) end)
    AP.log("[diag] probe key [" .. c .. "]: " .. desc .. " | deathCount ok=" .. tostring(ok2) .. " -> " .. tostring(dc))
  end
end
local function read_level(self)
  local key, display, idx = "?", "?", "?"
  pcall(function()
    local o = self:get()
    key = text_of(o.CurrentLevel)
    display = text_of(o.DataTableRow.DisplayName)
    idx = tostring(o.LevelDataIndex)
  end)
  return key, display, idx
end

-- Death detection: the game's death events are native C++ and never reach Lua
-- hooks, so we watch ALavaGameMode:GetPlayerDeaths() instead. The object is
-- cached; FindFirstOf only runs when the cache is invalid (level change).
local gm, last_deaths
Diag.poll_deaths = false
function Diag.check_deaths(AP)
  if not (gm and gm:IsValid()) then
    gm = FindFirstOf("BP_GameState_Crash_C") or FindFirstOf("LavaSPGameState") or FindFirstOf("LavaGameState")
    last_deaths = nil
    if not (gm and gm:IsValid()) then return end
  end
  local ok, n = pcall(function() return gm:GetPlayerDeaths() end)
  if not ok or type(n) ~= "number" then
    if not ok and not Diag.warned then Diag.warned = true; AP.log("[diag] GetPlayerDeaths error on " .. try(function() return gm:GetFullName() end) .. ": " .. type(n)) end
    return
  end
  if last_deaths == nil then
    last_deaths = n
    AP.log("[diag] death watcher attached, deaths=" .. n)
  elseif n > last_deaths then
    AP.log("[diag] DEATH detected: " .. last_deaths .. " -> " .. n)
    last_deaths = n
    if AP.died then AP.died() end
  elseif n < last_deaths then
    last_deaths = n
  end
end


-- ===== world-map probe (read-only) =====
-- F7: list every overland map node (ALavaOverlandMapLocation) with the level it
-- targets and its unlocked/completed flags. One FindAllOf per key press only.
-- Also logs each node the first time it is hovered, so you can say "this is the
-- one I'm pointing at" and we can match names to nodes.
local function handle_row(h)
  local s = "?"
  pcall(function() s = h.RowName:ToString() end)
  return s
end

local function describe_node(n)
  local name = try(function() return n:GetFullName() end)
  local short = name:match("([^%.:]+)$") or name
  return short .. " target=" .. try(function() return handle_row(n.TargetLevel) end) ..
    " unlocked=" .. try(function() return n.bUnlocked end) ..
    " completed=" .. try(function() return n.bCompleted end) ..
    " active=" .. try(function() return n.bActive end) ..
    " adjacentWorld=" .. try(function() return handle_row(n.AdjacentWorld) end)
end

-- DEBUG PANEL: debug_panel.py writes %LOCALAPPDATA%\Crash4AP\debug_state.lua. We re-read it every 2 s and,
-- when its text changed, replace the test values (owned items, locked dimensions, fake counts, requirements).
Diag.debug_last_text = nil
function Diag.load_debug_state(AP)
  local f = io.open(AP.root .. "debug_state.lua", "r")
  if not f then return end
  local text = f:read("*a")
  f:close()
  if not text or text == "" or text == Diag.debug_last_text then return end
  local chunk, err = load(text, "debug_state", "t", {})
  if not chunk then AP.log("[debug] debug_state.lua does not parse: " .. tostring(err)); return end
  local ok, st = pcall(chunk)
  if not ok or type(st) ~= "table" then AP.log("[debug] debug_state.lua did not return a table"); return end
  Diag.debug_last_text = text
  -- A sync request is carried out only when its id CHANGES while the game runs (never from an old file at start-up).
  local sid = st.sync and st.sync.id
  if Diag.debug_loaded_once and sid and sid ~= Diag.sync_done_id then
    Diag.sync_done_id = sid
    local n = tonumber(st.sync.gems) or 0
    AP.log("[sync] request: " .. n .. " gems")
    Diag.sync_gems(AP, n)
  else
    Diag.sync_done_id = sid or Diag.sync_done_id
  end
  local iid = st.iconprobe and st.iconprobe.id
  if Diag.debug_loaded_once and iid and iid ~= Diag.iconprobe_done_id then
    Diag.iconprobe_done_id = iid
    pcall(Diag.icon_probe, AP)
  else
    Diag.iconprobe_done_id = iid or Diag.iconprobe_done_id
  end
  local pid = st.probe and st.probe.id
  if Diag.debug_loaded_once and pid and pid ~= Diag.probe_done_id then
    Diag.probe_done_id = pid
    pcall(Diag.panel_probe, AP)
  else
    Diag.probe_done_id = pid or Diag.probe_done_id
  end
  Diag.debug_loaded_once = true
  local function set_of(list, num)
    local out = {}
    for _, v in ipairs(list or {}) do out[num and tonumber(v) or v] = true end
    return out
  end
  Diag.held_masks = set_of(st.masks)
  Diag.held_chars = set_of(st.chars)
  Diag.lock_dims = set_of(st.dims, true)
  Diag.fake_counts = st.fake
  local by_level, counts = {}, {}
  for key, e in pairs(st.reqs or {}) do
    if e.mask or e.character then by_level[key] = { mask = e.mask, character = e.character } end
    local c
    for _, kind in ipairs(Diag.count_kinds) do
      if e[kind] and e[kind] > 0 then c = c or {}; c[kind] = e[kind] end
    end
    if c then counts[key] = c end
  end
  Diag.panel_checks = st.checks or {}
  Req.by_level = by_level
  Req.counts = counts
  AP.log("[debug] debug panel state loaded (fake counts: " .. tostring(st.fake ~= nil) .. ")")
  -- Redraw the level panel right away if the player is standing on a level.
  if Diag.overlay_key then
    local k = Diag.overlay_key
    ExecuteInGameThread(function() pcall(Diag.apply_level_overlay, AP, k) end)
  end
end
-- SAVE SYNC EXPERIMENT (debug panel button): make the save hold exactly N gem flags, so the game's own screens
-- show N gems. Sets the first N flags (normal levels, normal-mode gems first, then Bizarro) to true and the rest to
-- false. Sending of Archipelago checks is paused for the rest of this game session so these are not reported.
function Diag.sync_gems(AP, n)
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then AP.log("[sync] no LavaSaveManager"); return end
  AP.suppress_checks = true
  if AP.scan then pcall(AP.scan) end
  local before = AP.counts and AP.counts.gems or -1
  local slots = {}
  for _, bz in ipairs({ false, true }) do
    for _, lv in ipairs(D.levels) do
      local key = D.game_keys[lv.name]
      if key and not lv.boss and not key:match("B$") then
        for gt = 0, 5 do slots[#slots + 1] = { key = key, bz = bz, gt = gt } end
      end
    end
  end
  local okc, failc = 0, 0
  for i, sl in ipairs(slots) do
    local want = i <= n
    local ok = pcall(function() sm:SetHasGem(sl.key, sl.bz, sl.gt, want) end)
    if ok then okc = okc + 1 else failc = failc + 1 end
  end
  AP.log("[sync] set " .. #slots .. " gem flags (first " .. n .. " true): ok=" .. okc .. " failed=" .. failc)
  ExecuteWithDelay(1000, function() ExecuteInGameThread(function()
    if AP.scan then pcall(AP.scan) end
    AP.log("[sync] gems before=" .. tostring(before) .. " after=" .. tostring(AP.counts and AP.counts.gems))
  end) end)
end

-- PANEL PROBE (read-only): lists every Image / TextBlock / RichTextBlock under the live map info panel, with
-- visibility, the texture an image shows, and the text a text block holds. Triggered by the debug panel button.
function Diag.panel_probe(AP)
  local live
  for _, w in ipairs(FindAllOf("UI_SP_Map_Level_Info_C") or {}) do
    pcall(function()
      if w:IsValid() then
        local fn = w:GetFullName()
        if not fn:find("WidgetArchetype", 1, true) and fn:find("Crash_C_", 1, true) then live = w end
      end
    end)
  end
  if not live then AP.log("[probe] no live info panel (hover a node on the map first)"); return end
  local tail = live:GetFullName():match("(UI_SP_Map_Screen_C_%d+%.WidgetTree_0%.UI_SP_Map_Level_Info)")
  if not tail then AP.log("[probe] could not work out the panel path"); return end
  AP.log("[probe] ---- info panel probe, path tail: " .. tail)
  local n = 0
  for _, cls in ipairs({ "Image", "TextBlock", "RichTextBlock" }) do
    for _, w in ipairs(FindAllOf(cls) or {}) do
      pcall(function()
        if not w:IsValid() then return end
        local full = w:GetFullName()
        if not full:find(tail, 1, true) or full:find("WidgetArchetype", 1, true) then return end
        n = n + 1
        if n > 160 then return end
        local rest = full:match(tail .. "(.*)$") or full
        local vis = "?"
        pcall(function() vis = tostring(w.Visibility) end)
        local extra = ""
        if cls == "Image" then
          local tex = "?"
          pcall(function() tex = w.Brush.ResourceObject:GetFullName() end)
          extra = " texture=" .. tostring(tex):sub(-70)
        else
          local txt = "?"
          pcall(function() txt = w:GetText():ToString() end)
          extra = " text=[" .. tostring(txt):sub(1, 60) .. "]"
        end
        AP.log("[probe] " .. cls .. " vis=" .. vis .. " " .. rest:sub(-90) .. extra)
      end)
    end
  end
  AP.log("[probe] ---- end (" .. n .. " widgets)")
end

-- TEXT ICON PROBE (read-only): which image decorators exist, which table they use, and which on-screen rich texts
-- already contain tags like <img id="..."/>. Triggered by the debug panel button.
function Diag.icon_probe(AP)
  AP.log("[icons] ---- text icon probe")
  for _, cls in ipairs({ "LavaRichTextAndImageDecorator", "RichTextBlockImageDecorator" }) do
    for _, d in ipairs(FindAllOf(cls) or {}) do
      pcall(function()
        if not d:IsValid() then return end
        local tbl = "?"
        pcall(function() tbl = d.ImageSet:GetFullName() end)
        AP.log("[icons] decorator " .. cls .. " " .. d:GetFullName():sub(-80) .. " ImageSet=" .. tostring(tbl))
      end)
    end
  end
  local seen, n = {}, 0
  for _, w in ipairs(FindAllOf("RichTextBlock") or {}) do
    pcall(function()
      if not w:IsValid() then return end
      local txt = w:GetText():ToString()
      if txt:find("<", 1, true) and not seen[txt] and n < 80 then
        seen[txt] = true
        n = n + 1
        AP.log("[icons] tagged text from " .. w:GetFullName():sub(-70) .. " = [" .. txt:sub(1, 160) .. "]")
      end
    end)
  end
  AP.log("[icons] ---- end (" .. n .. " tagged texts)")
end

-- Gem icons follow the Archipelago state instead of the save: an icon looks "missing" only for a check that is
-- still to do. Everything else on the level that is still to do is added to the top line (dimension name) as text.
-- One-time probe: what is the gem outline picture made of, and which colour parameters does its material have?
Diag.outline_probed = true -- probe finished; answers are in docs
function Diag.outline_probe(AP, gem)
  if Diag.outline_probed then return end
  Diag.outline_probed = true
  pcall(function()
    local img = gem.OutlineColor
    local res
    pcall(function() res = img.Brush.ResourceObject end)
    local tint = "?"
    pcall(function() local t = img.Brush.TintColor.SpecifiedColor; tint = string.format("%.2f,%.2f,%.2f,%.2f", t.R, t.G, t.B, t.A) end)
    local cc = "?"
    pcall(function() local t = img.ColorAndOpacity; cc = string.format("%.2f,%.2f,%.2f,%.2f", t.R, t.G, t.B, t.A) end)
    AP.log("[outline] brush tint=" .. tint .. " colorAndOpacity=" .. cc)
    if not (res and res:IsValid()) then AP.log("[outline] no resource object"); return end
    AP.log("[outline] resource=" .. res:GetFullName())
    -- Read the instance's own parameter lists (names + values). Log before each step so a crash shows where.
    local function dump_params(prop, label)
      AP.log("[outline] reading " .. label .. " ...")
      local arr = res[prop]
      AP.log("[outline] " .. label .. " count=" .. tostring(#arr))
      for i = 1, #arr do
        local e = arr[i]
        local nm = "?"
        pcall(function() nm = e.ParameterInfo.Name:ToString() end)
        local val = "?"
        pcall(function()
          local v = e.ParameterValue
          if type(v) == "number" then val = tostring(v) else val = string.format("%.3f,%.3f,%.3f,%.3f", v.R, v.G, v.B, v.A) end
        end)
        AP.log("[outline] " .. label .. "[" .. i .. "] " .. nm .. " = " .. val)
      end
    end
    pcall(dump_params, "VectorParameterValues", "vectors")
    pcall(dump_params, "ScalarParameterValues", "scalars")
    AP.log("[outline] param lists done")
    -- Other materials built from the same master: their parameter names/values show which settings set the colour.
    local shown = 0
    for _, m in ipairs(FindAllOf("MaterialInstanceConstant") or {}) do
      if shown >= 25 then break end
      pcall(function()
        if not m:IsValid() then return end
        local par = m.Parent
        if not (par and par:IsValid()) then return end
        if not par:GetFullName():find("UI_MC_Gradient_C6_C5_Container", 1, true) then return end
        local arr = m.VectorParameterValues
        if #arr == 0 then return end
        shown = shown + 1
        local parts = {}
        for i = 1, #arr do
          local e = arr[i]
          local nm = "?"
          pcall(function() nm = e.ParameterInfo.Name:ToString() end)
          local v = e.ParameterValue
          parts[#parts + 1] = string.format("%s=%.2f,%.2f,%.2f", nm, v.R, v.G, v.B)
        end
        AP.log("[outline] sibling " .. m:GetName() .. ": " .. table.concat(parts, " | "))
      end)
    end
    AP.log("[outline] siblings listed=" .. shown)
    if true then return end
    local names = { "Color", "Colour", "Tint", "TintColor", "OutlineColor", "Outline", "BaseColor", "Color_1", "Colour_1",
      "Color1", "Color2", "Emissive", "Glow", "GemColor", "Gem_Color", "Fill", "Rim", "Edge", "Param", "Blue", "Mask",
      "Opacity", "Brightness", "Intensity", "Hue", "Saturation" }
    local more = { "Outline_Color", "OutlineColour", "Outline Color", "Color_Outline", "Glow_Color", "Emissive_Color",
      "Gem_Colour", "Colour_Outline", "Base_Color", "Main_Color", "MainColor", "Color A", "Color B", "ColorA", "ColorB",
      "Tint_Color", "Tint Color", "Border", "BorderColor", "Border_Color", "Light", "Dark", "Primary", "Secondary" }
    for _, n in ipairs(more) do names[#names + 1] = n end
    -- Master material is "Gradient_C6_C5_Container": try names built around C1..C9
    for i = 1, 9 do
      for _, pat in ipairs({ "C%d", "c%d", "Color%d", "Color %d", "Color_%d", "Colour%d", "Colour %d", "Colour_%d",
        "Color_C%d", "Colour_C%d", "Color C%d", "Colour C%d", "Gradient_C%d", "Gradient C%d", "Gradient Color %d",
        "Gradient_Color_%d", "GradientColor%d", "Gradient%d", "Col%d", "Col_%d", "Tint%d", "Tint_%d" }) do
        names[#names + 1] = string.format(pat, i)
      end
    end
    for _, n in ipairs({ "Gradient", "Gradient_Color", "GradientColor", "Gradient Color", "Gradient_Colour", "Color_Top",
      "Color_Bottom", "Top", "Bottom", "Top_Color", "Bottom_Color", "ColorTop", "ColorBottom", "Color_Start", "Color_End",
      "Start", "End", "Start_Color", "End_Color", "Container", "Container_Color", "Container Color", "Fill_Color" }) do
      names[#names + 1] = n
    end
    local mats = { res }
    pcall(function()
      local par = res.Parent
      if par and par:IsValid() then
        AP.log("[outline] parent=" .. par:GetFullName())
        mats[#mats + 1] = par
        local gp = par.Parent
        if gp and gp:IsValid() then AP.log("[outline] grandparent=" .. gp:GetFullName()); mats[#mats + 1] = gp end
      end
    end)
    for mi, m in ipairs(mats) do
      for _, n in ipairs(names) do
        pcall(function()
          local c = m:K2_GetVectorParameterValue(FName(n))
          if c and not (c.R == 0 and c.G == 0 and c.B == 0 and c.A == 1) and (c.R ~= 0 or c.G ~= 0 or c.B ~= 0 or c.A ~= 0) then
            AP.log(string.format("[outline] FOUND vector (level %d) '%s' = %.2f,%.2f,%.2f,%.2f", mi, n, c.R, c.G, c.B, c.A))
          end
        end)
        pcall(function()
          local v = m:K2_GetScalarParameterValue(FName(n))
          if v and v ~= 0 then AP.log(string.format("[outline] FOUND scalar (level %d) '%s' = %.3f", mi, n, v)) end
        end)
      end
    end
    AP.log("[outline] probe finished")
  end)
end

-- LIVE OUTLINE TEST: reads %LOCALAPPDATA%\Crash4AP\outline_test.lua every tick and applies it to the 6+6 gem outlines of the
-- open info panel through a per-image dynamic material. Format: return { vec = { MenuColor5 = {1,0,0,1}, ... }, scal = { UseGlobal = 0 } }
function Diag.outline_test(AP)
  local c = Diag.ov_cache
  if not (c and c.panel) then return end
  local ok = false
  pcall(function() ok = c.panel:IsValid() end)
  if not ok then return end
  local f = io.open(AP.root .. "outline_test.lua", "r")
  if not f then return end
  local text = f:read("*a"); f:close()
  if text == Diag.outline_test_last then return end
  local chunk = load(text)
  if not chunk then AP.log("[otest] file does not parse"); return end
  local okc, cfg = pcall(chunk)
  if not okc or type(cfg) ~= "table" then AP.log("[otest] file did not return a table"); return end
  Diag.outline_test_last = text
  Diag.outline_mids = Diag.outline_mids or {}
  local applied = 0
  for i = 1, 12 do
    local okall, err = pcall(function()
      local g = c.gems[i]
      if not (g and g:IsValid()) then error("gem widget invalid") end
      local img = g.OutlineColor
      local key = img:GetFullName()
      local mid = Diag.outline_mids[key]
      if not (mid and mid:IsValid()) then
        mid = img:GetDynamicMaterial()
        Diag.outline_mids[key] = mid
        if i == 1 then AP.log("[otest] new dynamic material: " .. tostring(mid and mid:IsValid() and mid:GetFullName())) end
      end
      if not (mid and mid:IsValid()) then error("no dynamic material") end
      for name, col in pairs(cfg.vec or {}) do
        local ok1, e1 = pcall(function() mid:SetVectorParameterValue(FName(name), { R = col[1], G = col[2], B = col[3], A = col[4] or 1 }) end)
        if i == 1 then
          local back = "?"
          pcall(function() local v = mid:K2_GetVectorParameterValue(FName(name)); back = string.format("%.2f,%.2f,%.2f", v.R, v.G, v.B) end)
          AP.log("[otest] set vec " .. name .. " ok=" .. tostring(ok1) .. " err=" .. tostring(e1) .. " readback=" .. back)
        end
      end
      for name, v in pairs(cfg.scal or {}) do
        local ok2, e2 = pcall(function() mid:SetScalarParameterValue(FName(name), v) end)
        if i == 1 then
          local back = "?"
          pcall(function() back = tostring(mid:K2_GetScalarParameterValue(FName(name))) end)
          AP.log("[otest] set scalar " .. name .. " ok=" .. tostring(ok2) .. " err=" .. tostring(e2) .. " readback=" .. back)
        end
      end
      if i == 1 then
        local still = "?"
        pcall(function() still = tostring(img.Brush.ResourceObject:GetFullName()) end)
        AP.log("[otest] image brush resource now: " .. still)
      end
    end)
    if okall then applied = applied + 1 elseif i == 1 then AP.log("[otest] gem 1 error: " .. tostring(err)) end
  end
  AP.log("[otest] applied to " .. applied .. " outlines")
end
-- LIVE TEXT TEST: %LOCALAPPDATA%\Crash4AP\text_test.lua = return { levelName = "text", worldName = "text" } ; applied to the
-- open info panel's own text boxes. Also logs once which text boxes exist under the panel.
function Diag.text_test(AP)
  local c = Diag.ov_cache
  if not (c and c.panel) then return end
  local ok = false
  pcall(function() ok = c.panel:IsValid() end)
  if not ok then return end
  if not Diag.text_listed then
    Diag.text_listed = true
    local tail = c.panel:GetFullName():match("(UI_SP_Map_Screen_C_%d+%.WidgetTree_0%.UI_SP_Map_Level_Info)")
    for _, cls in ipairs({ "TextBlock", "RichTextBlock", "TfbUISingleLineRichText", "TfbUIRichTextBlock" }) do
      for _, w in ipairs(FindAllOf(cls) or {}) do
        pcall(function()
          if w:IsValid() and tail and w:GetFullName():find(tail, 1, true) and not w:GetFullName():find("WidgetArchetype", 1, true) then
            local t = "?"
            pcall(function() t = w:GetText():ToString() end)
            AP.log("[ttest] " .. cls .. " " .. w:GetFullName():match("[^%.]+%.[^%.]+$") .. " text=" .. t)
          end
        end)
      end
    end
  end
  local f = io.open(AP.root .. "text_test.lua", "r")
  if not f then return end
  local text = f:read("*a"); f:close()
  local chunk = load(text)
  if not chunk then return end
  local okc, cfg = pcall(chunk)
  if not okc or type(cfg) ~= "table" then return end
  if next(cfg) == nil then return end
  local first = (text ~= Diag.text_test_last)
  Diag.text_test_last = text
  if cfg._vis then
    -- visibility of text wrappers anywhere under the panel: { RichText = 4, richTextnew = 4 }  (0 visible, 1 collapsed, 2 hidden, 4 self-hit-test-invisible)
    local tail = c.panel:GetFullName():match("(UI_SP_Map_Screen_C_%d+%.WidgetTree_0%.UI_SP_Map_Level_Info)")
    for _, w in ipairs(FindAllOf("TfbUISingleLineRichText") or {}) do
      pcall(function()
        if not (w:IsValid() and tail and w:GetFullName():find(tail, 1, true) and not w:GetFullName():find("WidgetArchetype", 1, true)) then return end
        local short = w:GetFullName():match("([^%.]+)$"):gsub("_%d+$", "")
        local v = cfg._vis[short]
        if v then
          w:SetVisibility(v)
          if first then AP.log("[ttest] visibility " .. w:GetFullName():match("[^%.]+%.[^%.]+$") .. " -> " .. v) end
        end
      end)
    end
  end
  for name, str in pairs(cfg) do
    if name == "_vis" then goto continue end
    local ok2, e2 = pcall(function()
      if name == "_title" then
        -- the inner rich text box that really draws the big level name (newest RichTextBlock under the panel)
        local tail = c.panel:GetFullName():match("(UI_SP_Map_Screen_C_%d+%.WidgetTree_0%.UI_SP_Map_Level_Info)")
        local last
        for _, w3 in ipairs(FindAllOf("RichTextBlock") or {}) do
          pcall(function()
            local n3 = w3:GetFullName()
            if w3:IsValid() and tail and n3:find(tail, 1, true) and not n3:find("TextScramble", 1, true)
               and not n3:find("WidgetArchetype", 1, true) then last = w3 end
          end)
        end
        last:SetText(FText(str))
      else
        local w = c.panel[name]
        local okr = pcall(function() w:SetTextAndRebuild(FText(str)) end)
        if not okr then w:SetText(FText(str)) end
      end
    end)
    if first then AP.log("[ttest] set " .. name .. " ok=" .. tostring(ok2) .. " err=" .. tostring(e2)) end
    ::continue::
  end
end

-- DECORATOR PROBE (one-shot, risky: reads TArray of classes). Logs before each step so a crash shows where.
-- For every TfbUISingleLineRichText wrapper under the open panel: how many DecoratorClasses, and which.
function Diag.decorator_probe(AP)
  local c = Diag.ov_cache
  if not (c and c.panel) or Diag.deco_probed then return end
  Diag.deco_probed = true
  local tail = c.panel:GetFullName():match("(UI_SP_Map_Screen_C_%d+%.WidgetTree_0%.UI_SP_Map_Level_Info)")
  for _, w in ipairs(FindAllOf("TfbUISingleLineRichText") or {}) do
    pcall(function()
      if not (w:IsValid() and tail and w:GetFullName():find(tail, 1, true)) then return end
      local short = w:GetFullName():match("[^%.]+%.[^%.]+$")
      AP.log("[deco] reading " .. short .. " ...")
      local arr = w.DecoratorClasses
      local n = #arr
      AP.log("[deco] " .. short .. " DecoratorClasses count=" .. tostring(n))
      for i = 1, n do
        pcall(function() AP.log("[deco]   [" .. i .. "] " .. tostring(arr[i]:GetFullName())) end)
      end
    end)
  end
  AP.log("[deco] probe finished")
end

-- F2: log the current world / map name (read-only). Press on the world map and inside
-- a level to learn the real map package names the game loads.
-- Read-only property dump (incl. Blueprint-added variables) of the map's key objects.
local function dump_props(AP, obj, label)
  if not obj or not obj:IsValid() then AP.log("[props] " .. label .. ": none"); return end
  AP.log("[props] === " .. label .. " = " .. tostring(obj:GetFullName()))
  local cls, n = obj:GetClass(), 0
  while cls and cls:IsValid() and n < 400 do
    local cname = cls:GetFName():ToString()
    if cname == "Actor" or cname == "Object" or cname == "UserWidget" or cname == "Widget" or cname == "Info" then break end
    cls:ForEachProperty(function(prop)
      n = n + 1
      local pname = prop:GetFName():ToString()
      local v = "<unread>"
      pcall(function()
        local x = obj[pname]
        if type(x) == "userdata" then
          local ok1, s1 = pcall(function() return x:ToString() end)
          if ok1 and s1 then v = s1
          else
            local ok2, s2 = pcall(function() return "RowName=" .. x.RowName:ToString() end)
            if ok2 then v = s2 else
              local ok3, s3 = pcall(function() return x:GetFullName() end)
              v = ok3 and s3 or "<userdata>"
            end
          end
        else v = tostring(x) end
      end)
      AP.log("[props]   " .. cname .. "." .. pname .. " = " .. tostring(v):sub(1, 110))
    end)
    cls = cls:GetSuperStruct()
  end
end

-- Names + types only (no value reads: reading values of some Blueprint properties crashed the game).
local function dump_names(AP, obj, label)
  if not obj or not obj:IsValid() then AP.log("[names] " .. label .. ": none"); return end
  AP.log("[names] === " .. label .. " = " .. tostring(obj:GetFullName()))
  local cls, n = obj:GetClass(), 0
  while cls and cls:IsValid() and n < 300 do
    local cname = cls:GetFName():ToString()
    if cname == "Actor" or cname == "Object" or cname == "Info" then break end
    cls:ForEachProperty(function(prop)
      n = n + 1
      local pname, ptype = "?", "?"
      pcall(function() pname = prop:GetFName():ToString() end)
      pcall(function() ptype = prop:GetClass():GetFName():ToString() end)
      AP.log("[names]   " .. cname .. "." .. pname .. " : " .. ptype)
    end)
    cls = cls:GetSuperStruct()
  end
end

function Diag.dump_map_objects(AP)
  -- Simple values only (no arrays/structs: reading an array property crashed the game).
  local gf = FindFirstOf("LavaOverlandMapGameFlow")
  local cur = gf and gf:IsValid() and gf:GetCurrentLocation() or nil
  if not cur then AP.log("[cam] no current node"); return end
  local inf = nil
  pcall(function() inf = cur.CamInfluencer end)
  if not (inf and inf:IsValid()) then AP.log("[cam] no camera influencer"); return end
  local parts = {}
  for _, name in ipairs({ "Index", "Active", "AtLocation", "PathPosition", "SpeedMultiplier", "IsCrash_Saved", "PathSplineLength" }) do
    local v = "?"
    pcall(function() v = tostring(inf[name]) end)
    parts[#parts + 1] = name .. "=" .. v
  end
  for _, name in ipairs({ "CurrentLoc", "NextLoc", "MapLocation" }) do
    local v = "?"
    pcall(function() local o = inf[name]; v = (o and o:IsValid()) and o:GetFullName():match("[^.]+$") or "nil" end)
    parts[#parts + 1] = name .. "=" .. v
  end
  AP.log("[cam] node " .. cur:GetFullName():match("[^.]+$") .. " target=" .. node_name(cur) .. " | influencer " ..
    inf:GetFullName():match("[^.]+$") .. " | " .. table.concat(parts, " "))
end

function Diag.node_list(AP)
  -- READ-ONLY: list every map node with its level and simple flags (no arrays/structs).
  local n = 0
  for _, cname in ipairs({ "BP_MapLocation_C" }) do
    for _, node in ipairs(FindAllOf(cname) or {}) do
      pcall(function()
        if node:IsValid() then
          local full = node:GetFullName()
          if full:find("Default__", 1, true) or full:find("WidgetArchetype", 1, true) then return end
          n = n + 1
          local flags = {}
          for _, f in ipairs({ "bUnlocked", "bCompleted", "bActive" }) do
            local v = "?"
            pcall(function() v = tostring(node[f]) end)
            flags[#flags + 1] = f .. "=" .. v
          end
          local cls = "?"
          pcall(function() cls = node:GetClass():GetFName():ToString() end)
          AP.log("[nodes] " .. n .. " " .. full:match("[^.]+$") .. " (" .. cls .. ") level=" .. tostring(node_name(node)) .. " " .. table.concat(flags, " "))
        end
      end)
    end
  end
  AP.log("[nodes] total " .. n)
end

function Diag.world_name(AP)
  local gm = FindFirstOf("LavaGameMode")
  local names = {}
  if gm and gm:IsValid() then
    pcall(function() names[#names+1] = "world=" .. gm:GetWorld():GetFullName() end)
    pcall(function() names[#names+1] = "levelID=" .. gm:GetCurrentLevelID(gm):ToString() end)
  else
    names[#names+1] = "no LavaGameMode"
  end
  local gf = FindFirstOf("LavaGameFlow") or FindFirstOf("LavaOverlandMapGameFlow")
  if gf and gf:IsValid() then pcall(function() names[#names+1] = "flowWorld=" .. gf:GetWorld():GetFullName() end) end
  AP.log("[map] F2 " .. table.concat(names, " | "))
end

-- F1: one-off read-only scan of all UObjects; writes names that look related to level
-- selection / loading to Win64\\objscan.txt (may freeze a few seconds).
function Diag.obj_scan(AP)
  local pats = { "CameraInfluencer", "CamLoc",
    "LevelSelect", "LevelConfirm", "ConfirmLevel", "LevelInfo", "LevelDetail", "LevelPreview",
    "OLMap", "OverlandMap", "LevelLoad", "LoadLevel", "StartLevel", "EnterLevel", "PlayLevel",
    "OpenLevel", "TravelTo", "LevelButton", "LevelNode", "LevelPopup" }
  local out, n, total = {}, 0, 0
  ForEachUObject(function(obj)
    total = total + 1
    if n >= 6000 then return end
    local ok, name = pcall(function() return obj:GetFullName() end)
    if ok and type(name) == "string" then
      for _, p in ipairs(pats) do
        if name:find(p, 1, true) then
          -- keep functions and classes, skip noisy per-instance sub-objects
          if name:find("^Function ") or name:find("^BlueprintGeneratedClass ") or name:find("^Class ") then
            n = n + 1; out[n] = name
          end
          break
        end
      end
    end
  end)
  local path = "objscan.txt" -- relative to the game exe folder (Win64), which Claude can read
  local f = io.open(path, "w")
  if f then f:write(table.concat(out, "\n")); f:close() end
  AP.log("[scan] scanned " .. total .. " objects, kept " .. n .. " -> " .. path)
end

function Diag.map_probe(AP)
  local nodes = FindAllOf("LavaOverlandMapLocation")
  if not nodes then AP.log("[map] no LavaOverlandMapLocation objects (not on the world map?)"); return end
  AP.log("[map] ===== " .. #nodes .. " map nodes =====")
  for _, n in ipairs(nodes) do
    if n:IsValid() then AP.log("[map] " .. describe_node(n)) end
  end
  local gf = FindFirstOf("LavaOverlandMapGameFlow")
  AP.log("[map] game flow: " .. (gf and gf:IsValid() and try(function() return gf:GetFullName() end) or "none"))
  AP.log("[map] ===== end =====")
end

local hovered_seen = {}
local function hook_map(AP)
  local ok = pcall(RegisterHook, "/Script/Lava.LavaOverlandMapLocation:OnLocationHovered", function(self)
    pcall(function()
      local n = self:get()
      local key = describe_node(n)
      if not hovered_seen[key] then
        hovered_seen[key] = true
        AP.log("[map] HOVER " .. key)
      end
    end)
  end)
  AP.log("[map] hover hook: " .. tostring(ok))
end
-- PROBE (dimensions 3 and 4 do not load): once, list for every node which islands ("worlds") it asks the
-- game to load, and its neighbouring world. Read-only.
Diag.island_probed = true -- probe done (2026-11-25: the TMap could not be read; not needed any more)
function Diag.island_probe(AP, nodes)
  if Diag.island_probed then return end
  Diag.island_probed = true
  local rows = {}
  for i, nd in ipairs(nodes) do
    pcall(function()
      if not nd:IsValid() then return end
      local keys = {}
      local okf, errf = pcall(function()
        nd.WorldsToUncull:ForEach(function(k, v)
          local ks = "?"
          pcall(function() ks = k:get():ToString() end)
          if ks == "?" then pcall(function() ks = tostring(k:ToString()) end) end
          keys[#keys + 1] = ks
        end)
      end)
      local adj = "?"
      pcall(function() adj = nd.AdjacentWorld.RowName:ToString() end)
      rows[#rows + 1] = string.format("#%02d %-8s worlds=[%s]%s adjacent=%s unlocked=%s", i, node_name(nd),
        table.concat(keys, ","), okf and "" or (" (map not readable: " .. tostring(errf) .. ")"), adj, tostring(nd.bUnlocked))
    end)
  end
  table.sort(rows)
  for _, r in ipairs(rows) do AP.log("[islands] " .. r) end
end

-- F5: list the widget classes alive on screen (one-off scan) to find a text
-- widget we can reuse for lock messages.
function Diag.widget_dump(AP)
  local ws = FindAllOf("UserWidget")
  if not ws then AP.log("[ui] no UserWidget objects"); return end
  local counts = {}
  for _, w in ipairs(ws) do
    if w:IsValid() then
      local c = try(function() return w:GetClass():GetFullName() end)
      c = c:gsub("^%S+%s+", "")
      counts[c] = (counts[c] or 0) + 1
    end
  end
  AP.log("[ui] ===== " .. #ws .. " user widgets =====")
  local names = {}
  for c in pairs(counts) do names[#names + 1] = c end
  table.sort(names)
  for _, c in ipairs(names) do AP.log("[ui] " .. counts[c] .. "x " .. c) end
  AP.log("[ui] ===== end =====")
end

-- Try several ways of looking inside a UE struct parameter (UE4SS API differs by version).
local function probe_struct(AP, tag, p)
  local okg, v = pcall(function() return p:get() end)
  if not okg then AP.log("[" .. tag .. "] get failed"); return end
  local function t(label, f)
    local ok, r = pcall(f)
    if ok then
      local okn, nm = pcall(function() return r:ToString() end)
      AP.log("[" .. tag .. "] " .. label .. " = " .. ((okn and type(nm) == "string") and nm or tostring(r)))
    else
      AP.log("[" .. tag .. "] " .. label .. " FAILED")
    end
  end
  t("type()", function() return type(v) end)
  t("GetFullName", function() return v:GetFullName() end)
  t("GetFName", function() return v:GetFName() end)
  t("GetClass", function() return v:GetClass():GetFullName() end)
  t("GetStruct", function() return v:GetStruct():GetFullName() end)
  for _, nm in ipairs({ "EventName", "Name", "Key", "EventKey", "EventID", "EventId", "Id", "Type", "EventType", "Tag", "Action", "InputEvent", "Data", "Value" }) do
    local ok, r = pcall(function() return v[nm] end)
    if ok and r ~= nil then
      local okn, s2 = pcall(function() return r:ToString() end)
      AP.log("[" .. tag .. "] field " .. nm .. " = " .. ((okn and type(s2) == "string") and s2 or tostring(r)))
    end
  end
  pcall(function()
    v:ForEachProperty(function(pr) AP.log("[" .. tag .. "] struct prop " .. pr:GetFName():ToString()) end)
  end)
end


-- F10: read-only probe of the cull component of the node the player stands on:
-- logs the class and the NAMES of its functions and properties (no values).
function Diag.cull_probe(AP)
  local mover = FindFirstOf("LavaOverlandMapMover")
  local nodes = FindAllOf("LavaOverlandMapLocation")
  if not (mover and nodes) then AP.log("[cull] not on the map"); return end
  local p = mover:K2_GetActorLocation()
  local best, bd
  for _, n in ipairs(nodes) do
    if n:IsValid() then
      local q = n:K2_GetActorLocation()
      local d = (q.X-p.X)^2 + (q.Y-p.Y)^2 + (q.Z-p.Z)^2
      if not bd or d < bd then best, bd = n, d end
    end
  end
  AP.log("[cull] nearest node " .. node_name(best))
  local comp = best.CullComponent
  if not (comp and comp:IsValid()) then AP.log("[cull] no CullComponent"); return end
  local cls = comp:GetClass()
  AP.log("[cull] component class: " .. cls:GetFullName())
  local c = cls
  local depth = 0
  while c and depth < 4 do
    AP.log("[cull] --- class " .. c:GetFullName())
    pcall(function()
      c:ForEachFunction(function(f) AP.log("[cull] fn  " .. f:GetFName():ToString()) end)
    end)
    pcall(function()
      c:ForEachProperty(function(pr) AP.log("[cull] prop " .. pr:GetFName():ToString()) end)
    end)
    c = c:GetSuperStruct()
    depth = depth + 1
    if c and c:GetFullName():find("ActorComponent") then break end
  end
  AP.log("[cull] ===== end =====")
end


-- Read-only probe: names of functions/properties of the map state machine and UI event handlers.
local function dump_class_chain(AP, tag, cls, stop_at)
  local c, depth = cls, 0
  while c and depth < 5 do
    local full = c:GetFullName()
    AP.log("[" .. tag .. "] --- class " .. full)
    pcall(function() c:ForEachFunction(function(f) AP.log("[" .. tag .. "] fn  " .. f:GetFName():ToString()) end) end)
    pcall(function() c:ForEachProperty(function(p) AP.log("[" .. tag .. "] prop " .. p:GetFName():ToString()) end) end)
    if stop_at and full:find(stop_at, 1, true) then break end
    c = c:GetSuperStruct()
    depth = depth + 1
  end
end

function Diag.input_probe(AP)
  local gf = FindFirstOf("LavaOverlandMapGameFlow")
  if gf and gf:IsValid() then
    local sm = gf.StateMachine
    if sm and sm:IsValid() then
      AP.log("[sm] state machine: " .. sm:GetClass():GetFullName())
      dump_class_chain(AP, "sm", sm:GetClass(), "/Script/CoreUObject.Object")
    else
      AP.log("[sm] no StateMachine")
    end
  else
    AP.log("[sm] no game flow (not on the map?)")
  end
  -- Info panel widget: property NAMES and TYPES only (no values), to find its text fields.
  do
    local w = FindFirstOf("UI_SP_Map_Level_Info_C")
    if w and w:IsValid() then
      AP.log("[panel] widget: " .. w:GetFullName())
      local c, depth = w:GetClass(), 0
      while c and depth < 3 do
        local full = c:GetFullName()
        AP.log("[panel] --- class " .. full)
        pcall(function() c:ForEachProperty(function(p)
          AP.log("[panel] prop " .. p:GetFName():ToString() .. " : " .. p:GetClass():GetFName():ToString())
        end) end)
        if full:find("UserWidget", 1, true) then break end
        c = c:GetSuperStruct()
        depth = depth + 1
      end
    else
      AP.log("[panel] no UI_SP_Map_Level_Info_C instance")
    end
  end
  for _, cn in ipairs({}) do
    local o = FindFirstOf(cn)
    if o and o:IsValid() then
      AP.log("[inp] " .. cn .. " instance: " .. o:GetFullName())
      dump_class_chain(AP, "inp", o:GetClass(), "/Script/Engine.Actor")
    else
      AP.log("[inp] no " .. cn)
    end
  end
  local hs = FindAllOf("TfbUIEventHandler")
  AP.log("[uiev] handlers alive: " .. tostring(hs and #hs or 0))
  local seen = {}
  for _, h in ipairs(hs or {}) do
    if h:IsValid() then
      local n = h:GetFullName()
      AP.log("[uiev] instance " .. n)
      local cn = h:GetClass():GetFullName()
      seen[cn] = true
    end
  end
  AP.log("[sm] ===== end =====")
end

Diag.map_names = { "L111_MASTER", "/L111/Maps/L111_MASTER", "L111" }
function Diag.try_load_map(AP)
  local gf = FindFirstOf("LavaSPGameFlow")
  if not (gf and gf:IsValid()) then AP.log("[keys] F3: no level game flow (are you inside a level?)"); return end
  Diag.map_try = ((Diag.map_try or 0) % #Diag.map_names) + 1
  local nm = Diag.map_names[Diag.map_try]
  local ok, err = pcall(function() gf:LoadLevel(FName(nm)) end)
  AP.log("[keys] F3: LoadLevel('" .. nm .. "') ok=" .. tostring(ok) .. " " .. tostring(err))
end
function Diag.results_probe(AP, tag)
  local P = "[results " .. tag .. "] "
  -- 1. the finish-line actor: crate / challenge / collectible counters
  pcall(function()
    local a = Diag.level_end_actor
    if not (a and a:IsValid()) then AP.log(P .. "no finish-line actor"); return end
    local parts = {}
    for _, f in ipairs({ "CurrentLevel", "LevelEnded", "Data_Crate_Count", "Data_Crate_Max", "Data_Challenges_Count",
        "Data_Challenges_Max", "Data_Collectibles_Count", "Data_Collectibles_Max", "Data_BuddyPath", "Int_VHS",
        "Int_VHS_Total", "Int_ClearGem", "Int_ClearGem_Total", "Int_BuddyPathsCompleted", "Int_TimeTrialCompleted",
        "LevelDataIndex" }) do
      local v = "?"
      pcall(function() v = val(a[f]) end)
      parts[#parts + 1] = f .. "=" .. v
    end
    AP.log(P .. "finish line: " .. table.concat(parts, " "))
  end)
  -- 2. the end-of-level rules: the names of the result keys, and their values on the results blackboard
  pcall(function()
    local rules = FindAllOf("ObjectRules_SPEndOfLevel") or {}
    AP.log(P .. "end-of-level rules objects: " .. #rules)
    for i, ru in ipairs(rules) do
      if ru:IsValid() then
        local keys = {}
        for _, f in ipairs({ "HasWumpaLowPctGemKey", "HasWumpaMediumPctGemKey", "HasWumpaHighPctGemKey",
            "HasLowDeathsGemKey", "HasCratesGemKey", "HasColorGemKey", "HasCollectiblesGemKey", "MaxDeathsGemKey",
            "WumpaRequiredLowKey", "WumpaRequiredMediumKey", "WumpaRequiredHighKey", "BlackboardKey", "FrontendKey" }) do
          local k = "?"
          pcall(function() k = ru[f]:ToString() end)
          keys[#keys + 1] = { f, k }
        end
        local line = {}
        for _, kv in ipairs(keys) do line[#line + 1] = kv[1] .. "=" .. kv[2] end
        AP.log(P .. "rules #" .. i .. " " .. ru:GetFullName():sub(-60) .. " | " .. table.concat(line, " ") ..
          " | MaxDeathsForGem=" .. val(ru.MaxDeathsForGem))
        -- read each key from every UI blackboard that exists
        for bi, bb in ipairs(FindAllOf("TfbUIBlackboard") or {}) do
          if bb:IsValid() then
            local got = {}
            for _, kv in ipairs(keys) do
              local out = {}
              local ok, res = pcall(function() return bb:GetData(FName(kv[2]), out) end)
              if ok and res then
                local d = out
                pcall(function() d = out.outData or out end)
                got[#got + 1] = kv[2] .. "=(int " .. val(d._dataInt) .. ", float " .. val(d._dataFloat) ..
                  ", str " .. val(d._dataString) .. ")"
              end
            end
            if #got > 0 then AP.log(P .. "  blackboard #" .. bi .. " " .. bb:GetFullName():sub(-50) .. ": " .. table.concat(got, " ; ")) end
          end
        end
      end
    end
  end)
  -- 3. flashback tape(s) in the level: their state (0 collectable, 1 not, 2 already collected, 3 none)
  pcall(function()
    for _, t in ipairs(FindAllOf("LavaFlashbackCollectible") or {}) do
      if t:IsValid() then
        local st = "?"
        pcall(function() st = val(t:GetCurrentFlashbackCollectibleState()) end)
        AP.log(P .. "tape " .. t:GetFullName():sub(-50) .. " state=" .. st)
      end
    end
  end)
  -- 4. gem actors in the level (the hidden gem is one): type and whether still there / hidden
  pcall(function()
    local gems = FindAllOf("LavaCollectibleGem") or {}
    AP.log(P .. "gem actors: " .. #gems)
    for _, g in ipairs(gems) do
      if g:IsValid() then
        local ty, hid = "?", "?"
        pcall(function() ty = g.GemType:ToString() end)
        pcall(function() hid = val(g.bHidden) end)
        AP.log(P .. "  gem " .. g:GetFullName():sub(-50) .. " type=" .. ty .. " hidden=" .. hid)
      end
    end
  end)
  -- 5. the player's wumpa
  pcall(function()
    local ps = FindFirstOf("LavaPlayerState")
    if ps and ps:IsValid() then
      local parts = {}
      for _, f in ipairs({ "CollectedWumpa", "ScoredWumpa", "TotalWumpa" }) do
        local v = "?"
        pcall(function() v = val(ps[f]) end)
        parts[#parts + 1] = f .. "=" .. v
      end
      AP.log(P .. "player state: " .. table.concat(parts, " "))
    end
  end)
end
function Diag.tt_save_line(AP, key)
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then return "no save manager" end
  if not key then return "no level key" end
  local parts = {}
  pcall(function()
    local r = sm:GetLevelCompletionData(key)
    for _, f in ipairs({ "bCompleted", "TimeTrialTime", "TimeTrialRelic", "FlashbackRelic", "bHasNSaneSkull" }) do
      parts[#parts + 1] = f .. "=" .. val(r[f])
    end
  end)
  pcall(function() parts[#parts + 1] = "GetTimeTrialRelic()=" .. val(sm:GetTimeTrialRelic(key)) end)
  pcall(function() parts[#parts + 1] = "GetBestTimeTrialTime()=" .. val(sm:GetBestTimeTrialTime(key)) end)
  pcall(function() parts[#parts + 1] = "IsTimeTrialUnlocked()=" .. val(sm:IsTimeTrialUnlocked()) end)
  return key .. ": " .. table.concat(parts, " ")
end
-- Every entry of every UI blackboard. The results screen's one (FrontendBlackboard) is listed in full; the
-- others only entries whose name mentions time / relic / medal / trial / ghost / record.
Diag.tt_guess_keys = { "timeTrialTime", "timeTrialRelic", "relicType", "relic", "medal", "medalType", "hasRelic",
  "relicEarned", "newRecord", "bestTime", "time", "timeTrialMedal", "TimeTrialRelic", "TimeTrialTime" }
function Diag.tt_dump_blackboards(AP, P)
  for bi, bb in ipairs(FindAllOf("TfbUIBlackboard") or {}) do
    pcall(function()
      if not bb:IsValid() then return end
      local name = bb:GetFullName()
      local front = name:find("FrontendBlackboard", 1, true) ~= nil
      local lines, n = {}, 0
      local ok, err = pcall(function()
        bb._entries:ForEach(function(k, v)
          n = n + 1
          local key, d = "?", nil
          pcall(function() key = k:get():ToString() end)
          pcall(function() d = v:get() end)
          local low = key:lower()
          if front or low:find("time") or low:find("relic") or low:find("medal") or low:find("trial")
              or low:find("ghost") or low:find("record") then
            local s = "?"
            pcall(function() s = "i=" .. val(d._dataInt) .. " f=" .. val(d._dataFloat) .. " s=" .. val(d._dataString) end)
            lines[#lines + 1] = key .. "(" .. s .. ")"
          end
        end)
      end)
      if not ok then
        -- listing the entries is not supported here: ask for some likely names one by one instead
        AP.log(P .. "blackboard #" .. bi .. " " .. name:sub(-50) .. ": cannot list entries (" .. tostring(err) .. ")")
        for _, g in ipairs(Diag.tt_guess_keys) do
          local data = {}
          local ok2, res = pcall(function() return bb:GetData(FName(g), data) end)
          if ok2 and res then
            local d = data
            pcall(function() d = data.outData or data end)
            lines[#lines + 1] = g .. "(i=" .. val(d._dataInt) .. " f=" .. val(d._dataFloat) .. " s=" .. val(d._dataString) .. ")"
          end
        end
      end
      if front or #lines > 0 then
        AP.log(P .. "blackboard #" .. bi .. " " .. name:sub(-50) .. " entries=" .. n .. " shown=" .. #lines)
        for i = 1, #lines, 6 do
          AP.log(P .. "   " .. table.concat(lines, "; ", i, math.min(i + 5, #lines)))
        end
      end
    end)
  end
end
function Diag.tt_probe(AP, tag)
  local P = "[tt " .. tag .. "] "
  -- 1. are we in a Time Trial? (these rule objects only exist then)
  local counts = {}
  for _, cls in ipairs({ "GameRules_TimeTrials", "GameRules_InsaneTimeTrial", "ObjectRules_TimeAttack",
      "ObjectRules_InsaneTimeAttack", "ObjectRules_SPEndOfLevel_TimeTrials", "ObjectRules_TimeTrialTracker",
      "LavaClockTimeTrial" }) do
    local n = 0
    pcall(function() for _, o in ipairs(FindAllOf(cls) or {}) do if o:IsValid() then n = n + 1 end end end)
    counts[#counts + 1] = cls .. "=" .. n
  end
  AP.log(P .. "objects: " .. table.concat(counts, " "))
  -- 2. the Time Trial rules: the run's times
  for _, cls in ipairs({ "ObjectRules_TimeAttack", "ObjectRules_InsaneTimeAttack" }) do
    for i, o in ipairs(FindAllOf(cls) or {}) do
      pcall(function()
        if not o:IsValid() then return end
        local parts = {}
        for _, fn in ipairs({ "GetTimeTrialSaveTime", "GetTotalTimeTrialPauseTime", "GetTimeTrialPauseTime",
            "GetIsTimerShowing", "GetCurrentGhostTime" }) do
          local v = "?"
          pcall(function() v = val(o[fn](o)) end)
          parts[#parts + 1] = fn .. "=" .. v
        end
        AP.log(P .. cls .. " #" .. i .. ": " .. table.concat(parts, " "))
      end)
    end
  end
  -- 3. the finish-line actor's Time Trial counters
  pcall(function()
    local a = Diag.level_end_actor
    if not (a and a:IsValid()) then AP.log(P .. "no finish-line actor"); return end
    local parts = {}
    for _, f in ipairs({ "CurrentLevel", "LevelEnded", "Int_TimeTrialCompleted", "Int_TimeTrialTotals",
        "Int_TimeTrialPlatinum" }) do
      local v = "?"
      pcall(function() v = val(a[f]) end)
      parts[#parts + 1] = f .. "=" .. v
    end
    AP.log(P .. "finish line: " .. table.concat(parts, " "))
  end)
  -- 4. the save record of this level, and the results screen data
  AP.log(P .. "save " .. Diag.tt_save_line(AP, Diag.tt_level_key(AP)))
  Diag.tt_dump_blackboards(AP, P)
end
-- Log-only hooks on the game's Time Trial functions (no parameters declared: declaring wrong ones corrupts memory).
function Diag.tt_hooks(AP)
  if Diag.tt_hooked then return end
  Diag.tt_hooked = true
  local base = "/Script/Lava.ObjectRules_TimeAttack:"
  local res = {}
  for _, fn in ipairs({ "SetTimeTrialStartTime", "SetTimeTrialEndTime", "CompletedTimeAttack", "EndTimeAttack",
      "ResetTimeAttack" }) do
    local ok = pcall(RegisterHook, base .. fn, function(self)
      AP.log("[tt] game called " .. fn)
      if fn == "CompletedTimeAttack" then
        for _, ms in ipairs({ 200, 3000, 8000 }) do
          ExecuteWithDelay(ms, function() ExecuteInGameThread(function() pcall(Diag.tt_probe, AP, "completed+" .. ms .. "ms") end) end)
        end
      end
    end)
    res[#res + 1] = fn .. "=" .. tostring(ok)
  end
  local ok = pcall(RegisterHook, "/Script/Lava.LavaSaveManager:SetTimeTrialRelic", function(self)
    AP.log("[tt] game called SetTimeTrialRelic")
  end)
  res[#res + 1] = "SetTimeTrialRelic=" .. tostring(ok)
  AP.log("[tt] hooks: " .. table.concat(res, " "))
end
-- level start (+4 s): find the objects once and log their settings
function Diag.death_setup(AP)
  local d = {}
  d.pc = FindFirstOf("LavaPlayerController")
  d.lives = FindFirstOf("ObjectRules_PlayerLives")
  d.deaths = FindFirstOf("ObjectRules_PlayerDeaths")
  local parts = { "controller=" .. tostring(valid(d.pc)), "lives rules=" .. tostring(valid(d.lives)),
    "deaths rules=" .. tostring(valid(d.deaths)) }
  if valid(d.lives) then
    pcall(function() parts[#parts + 1] = "DefaultLives=" .. val(d.lives.DefaultLives) .. " MaxLives=" ..
      val(d.lives.MaxLives) .. " bCanLoseLives=" .. val(d.lives.bCanLoseLives) .. " LivesKey=" .. d.lives.LivesKey:ToString() end)
  end
  if valid(d.deaths) then
    pcall(function()
      d.deaths_key = d.deaths.DeathsKey:ToString()
      d.bb_name = d.deaths.BlackboardKey:ToString()
      parts[#parts + 1] = "DeathsKey=" .. d.deaths_key .. " BlackboardKey=" .. d.bb_name .. " FrontendKey=" ..
        d.deaths.FrontendKey:ToString()
    end)
  end
  -- the blackboards that hold that key
  if d.deaths_key then
    for _, b in ipairs(FindAllOf("TfbUIBlackboard") or {}) do
      pcall(function()
        local data = {}
        if b:IsValid() and b:GetData(FName(d.deaths_key), data) then
          d.bb = d.bb or b
          parts[#parts + 1] = "found on " .. b:GetFullName():sub(-40)
        end
      end)
    end
  end
  Diag.death_objs = d
  d.last_lives, d.last_deaths = Diag.death_read(d)
  AP.log("[death] level start: " .. table.concat(parts, " ") .. " | lives=" .. tostring(d.last_lives) ..
    " deaths=" .. tostring(d.last_deaths))
end
function Diag.death_read(d)
  local lives, deaths
  if valid(d.lives) and valid(d.pc) then pcall(function() lives = tonumber(d.lives:GetPlayerLives(d.pc)) end) end
  if valid(d.bb) and d.deaths_key then
    pcall(function()
      local data = {}
      if d.bb:GetData(FName(d.deaths_key), data) then
        local x = data.outData or data
        deaths = tonumber(x._dataInt)
      end
    end)
  end
  return lives, deaths
end
-- every 2 s in a level: log changes
function Diag.death_poll(AP)
  local d = Diag.death_objs
  if not d then return end
  local lives, deaths = Diag.death_read(d)
  if lives ~= d.last_lives or deaths ~= d.last_deaths then
    AP.log(string.format("[death] changed: lives %s -> %s, deaths %s -> %s", tostring(d.last_lives),
      tostring(lives), tostring(d.last_deaths), tostring(deaths)))
    d.last_lives, d.last_deaths = lives, deaths
  end
end
function Diag.try_kill(AP, way)
  Diag.kill_player(AP, way == "H" and "fall" or "nitro")
end

-- Ctrl+L: one extra life, then ask the lives rules to redraw the lives counter
function Diag.try_extra_life(AP)
  local d = Diag.death_objs or {}
  local rules, pc = d.lives, d.pc
  if not valid(rules) then rules = FindFirstOf("ObjectRules_PlayerLives") end
  if not valid(pc) then pc = FindFirstOf("LavaPlayerController") end
  local before, after
  pcall(function() before = rules:GetPlayerLives(pc) end)
  local ok, err = pcall(function() rules:UpdatePlayerLives(pc, 1, false) end)
  local okui, errui = pcall(function() rules:UpdateUI(pc, false) end)
  pcall(function() after = rules:GetPlayerLives(pc) end)
  AP.log("[death] Ctrl+L: +1 life: " .. tostring(ok) .. (ok and "" or (" " .. tostring(err))) .. ", redraw: " ..
    tostring(okui) .. (okui and "" or (" " .. tostring(errui))) .. " | lives " .. tostring(before) .. " -> " .. tostring(after))
end
-- Ctrl+W: ten Wumpa (AddWumpa)
function Diag.try_wumpa(AP)
  local pawn, pc = Diag.player_pawn()
  local ps = FindFirstOf("LavaPlayerState")
  local gm = FindFirstOf("LavaGameMode")
  if not (valid(ps) and valid(gm) and valid(pc)) then AP.log("[death] Ctrl+W: missing player state / game mode"); return end
  local function counts()
    local out = "?"
    pcall(function() out = "Collected " .. val(ps.CollectedWumpa) .. " Scored " .. val(ps.ScoredWumpa) ..
      " Total " .. val(ps.TotalWumpa) .. " TotalCollected " .. val(ps.TotalCollectedWumpa) end)
    return out
  end
  local before = counts()
  -- (the game mode's GameEvent_WumpaCollected changed nothing, 2026-11-28; AddWumpa raises the count but the
  --  counter on screen is only redrawn when real fruit is picked up: does it then show the added fruit too?)
  local ok, err = pcall(function() ps:AddWumpa(10) end)
  AP.log("[death] Ctrl+W: AddWumpa(10): " .. tostring(ok) .. (ok and "" or (" " .. tostring(err))) ..
    " | " .. before .. " -> " .. counts())
end
-- When a level STARTS, mark the results as "not known yet" (-1), so the previous level's results can never be
-- read by mistake. Values 0 / 1 only appear once this level's results screen has worked them out.
-- How: read each value (the game hands back a complete result struct), set its number to -1 and write that back.
-- (Until 2026-11-27 the mod built the struct itself from 3 of its 5 fields and every write failed.) Then read it
-- again to make sure. Diag.results_reset_ok says whether this level's reset worked.
local function bb_get(b, key)
  local data = {}
  local ok, res = pcall(function() return b:GetData(FName(key), data) end)
  if not (ok and res) then return nil end
  local d = data
  pcall(function() d = data.outData or data end)
  return d
end
function Diag.reset_result_gems(AP)
  local n, verified, err = 0, 0, nil
  for _, b in ipairs(FindAllOf("TfbUIBlackboard") or {}) do
    pcall(function()
      if b:IsValid() and b:GetFullName():find("FrontendBlackboard", 1, true) then
        for _, g in ipairs(Diag.result_gems) do
          local d = bb_get(b, g[1])
          local ok, e = pcall(function()
            if d == nil then error("no value " .. g[1]) end
            d._dataInt = -1
            return b:UpdateData(FName(g[1]), d)
          end)
          if not ok then
            -- second way: let the game turn a text into a complete struct
            ok, e = pcall(function()
              local out = {}
              b:ConvertStringToBlackboardData("-1", out)
              local d2 = out.outData or out
              d2._dataInt = -1
              return b:UpdateData(FName(g[1]), d2)
            end)
          end
          if ok then n = n + 1
          elseif not err then
            -- the error came back as a function: try calling it, it may hand back the message
            local msg = tostring(e)
            if type(e) == "function" then
              local okm, m = pcall(e)
              msg = "function, calling it gave: " .. tostring(okm) .. " / " .. tostring(m)
            end
            err = msg
          end
          local after = bb_get(b, g[1])
          local v
          pcall(function() v = tonumber(after._dataInt) end)
          if v == -1 then verified = verified + 1 end
        end
      end
    end)
  end
  Diag.results_reset_ok = verified == #Diag.result_gems
  AP.log(string.format("[results] level start: %d result values reset, %d of %d confirmed%s", n, verified,
    #Diag.result_gems, err and (" (error: " .. err .. ")") or ""))
end
function Diag.reset_arrival_cutscenes(AP)
  local sm = FindFirstOf("LavaSaveManager")
  if not (sm and sm:IsValid()) then AP.log("[keys] F5: no save manager (load a save first)"); return end
  local names, seen = {}, {}
  for _, nd in ipairs(FindAllOf("LavaOverlandMapLocation") or {}) do
    pcall(function()
      if not nd:IsValid() then return end
      local c = nd.PlayerFirstArrivesCutscene:ToString()
      if c ~= "" and c ~= "None" and not seen[c] then
        seen[c] = true
        local before = "?"
        pcall(function() before = tostring(sm:GetHasSeenCinematic(FName(c))) end)
        sm:SetHasSeenCinematic(FName(c), false)
        names[#names + 1] = node_name(nd) .. ":" .. c .. "(was " .. before .. ")"
      end
    end)
  end
  -- Dimension entry / unlock cutscenes are stored per level instead ("has seen unlock cinematic").
  local unl = {}
  for _, key in pairs(D.game_keys) do
    pcall(function()
      if sm:GetHasSeenUnlockCinematic(FName(key)) then
        sm:SetHasSeenUnlockCinematic(FName(key), false)
        unl[#unl + 1] = key
      end
    end)
  end
  -- Guess other cinematic names (only names the save marks as SEEN are reset and listed).
  local guessed = {}
  for _, key in pairs(D.game_keys) do
    for _, pat in ipairs({ "Arrive%s", "Unlock%s", "Enter%s", "Intro%s", "%s", "Arrive_%s", "Unlock_%s", "OL_%s", "Map%s" }) do
      local nm = string.format(pat, key)
      pcall(function()
        if sm:GetHasSeenCinematic(FName(nm)) == true then
          sm:SetHasSeenCinematic(FName(nm), false)
          guessed[#guessed + 1] = nm
        end
      end)
    end
  end
  table.sort(guessed)
  AP.log("[keys] F5: other seen cinematics reset (" .. #guessed .. "): " .. table.concat(guessed, ", "))
  table.sort(unl)
  AP.log("[keys] F5: first-arrival cutscenes reset (" .. #names .. "): " .. table.concat(names, ", "))
  AP.log("[keys] F5: unlock cutscenes reset (" .. #unl .. "): " .. table.concat(unl, ", "))
end

return Diag
