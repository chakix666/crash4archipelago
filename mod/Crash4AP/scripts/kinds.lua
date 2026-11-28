-- kinds.lua: the kinds of check a level can have, built from generated_data.lua (which is made from the
-- apworld's data.py), so the mod and the apworld can never disagree about the numbers.
--
-- A location id is  D.location_base + level index * 100 + kind.  The kinds are:
--   0 clear, 1-6 gems, 11 N. Verted clear, 12-17 N. Verted gems, 30 tape, 31 N. Sane relic,
--   40-43 time-trial relics (Sapphire, Gold, Platinum, Developer).
-- (The numbers come from D.kind, D.gem_kinds and D.nv_gem_offset; the list above is only a reminder.)

local D = require("generated_data")
local Kinds = {}

-- gem kind (1-6) -> objective name, e.g. 1 -> "40% Fruit"
Kinds.gem_names = {}
for name, k in pairs(D.gem_kinds) do Kinds.gem_names[k] = name end
Kinds.gem_count = #Kinds.gem_names

function Kinds.gem(k) return k end                        -- normal gem kind (1-6)
function Kinds.nv_gem(k) return D.nv_gem_offset + k end   -- N. Verted gem kind (12-17)
function Kinds.relic(tier) return D.kind.relic_base + tier - 1 end -- tier 1-4 -> 40-43
Kinds.RELIC_TIERS = 4
Kinds.RELIC_NAMES = { "Sapphire", "Gold", "Platinum", "Developer" }

-- How each gem is stored in the game's save (FLevelCompletionData), by objective name.
-- These names are the game's, not the apworld's, so they live here.
local SAVE_GEM_PART = {
  ["40% Fruit"] = "WumpaLowPct", ["60% Fruit"] = "WumpaMediumPct", ["80% Fruit"] = "WumpaHighPct",
  ["All Crates"] = "Crates", ["Deaths 3 or Fewer"] = "LowDeaths", ["Hidden Gem"] = "Hidden",
}
Kinds.save_gem_field = {}    -- gem kind -> "bHasWumpaLowPctGem" ...
Kinds.save_nv_gem_field = {} -- gem kind -> "bHasBZWumpaLowPctGem" ...
for k, name in ipairs(Kinds.gem_names) do
  local part = assert(SAVE_GEM_PART[name], "kinds.lua: no save field for gem " .. name)
  Kinds.save_gem_field[k] = "bHas" .. part .. "Gem"
  Kinds.save_nv_gem_field[k] = "bHasBZ" .. part .. "Gem"
end
-- every save gem flag: { field, objective name, is N. Verted }  (normal gems first, then N. Verted)
Kinds.save_gem_flags = {}
for k, name in ipairs(Kinds.gem_names) do Kinds.save_gem_flags[#Kinds.save_gem_flags + 1] = { Kinds.save_gem_field[k], name, false } end
for k, name in ipairs(Kinds.gem_names) do Kinds.save_gem_flags[#Kinds.save_gem_flags + 1] = { Kinds.save_nv_gem_field[k], name, true } end

-- The check kinds shown on the level panel, in panel order: { short key, location kind }.
--   clear, nvclear, g1-g6, n1-n6, tape, nsane, r1-r4   (20 entries)
Kinds.check_kinds = { { "clear", D.kind.clear }, { "nvclear", D.kind.nv_clear } }
for k = 1, Kinds.gem_count do Kinds.check_kinds[#Kinds.check_kinds + 1] = { "g" .. k, Kinds.gem(k) } end
for k = 1, Kinds.gem_count do Kinds.check_kinds[#Kinds.check_kinds + 1] = { "n" .. k, Kinds.nv_gem(k) } end
Kinds.check_kinds[#Kinds.check_kinds + 1] = { "tape", D.kind.tape }
Kinds.check_kinds[#Kinds.check_kinds + 1] = { "nsane", D.kind.nsane }
for t = 1, Kinds.RELIC_TIERS do Kinds.check_kinds[#Kinds.check_kinds + 1] = { "r" .. t, Kinds.relic(t) } end

-- short key -> entry, e.g. Kinds.by_key.tape = { "tape", 30 }
Kinds.by_key = {}
for _, ck in ipairs(Kinds.check_kinds) do Kinds.by_key[ck[1]] = ck end

return Kinds
