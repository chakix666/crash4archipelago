-- Made-up requirements for developer mode's test locks (no seed loaded). In a seed they come from the slot data.
local R = {}
R.by_level = {
  ["1-2"] = { mask = "Ika-Ika", character = "Tawna" }, -- TEST: shows the mask word + a character icon on the Requires: line
  ["2-1"] = { mask = "Lani-Loli" },
  ["2-3B"] = { character = "Tawna" },
  ["3-1"] = { mask = "Ika-Ika" },
  ["3-1B"] = { character = "Cortex" },
  ["4-1B"] = { character = "Tawna" },
  ["4-3"] = { mask = "Akano" },
  ["5-2"] = { mask = "Lani-Loli" },
  ["5-3B"] = { character = "Dingodile" },
  ["6-1B"] = { character = "Tawna" },
  ["6-2"] = { mask = "Kupuna-Wa" },
  ["6-3B"] = { character = "Cortex" },
  ["7-3"] = { mask = "Kupuna-Wa" },
  ["7-3B"] = { character = "Cortex" },
  ["8-1"] = { mask = "Akano" },
  ["8-1B"] = { character = "Tawna" },
  ["8-2"] = { mask = "Kupuna-Wa" },
  ["8-3"] = { mask = "Kupuna-Wa" },
  ["9-1"] = { mask = "Kupuna-Wa" },
  ["9-3B"] = { character = "Dingodile" },
  ["10-3B"] = { character = "Cortex" },
}
-- PLACEHOLDER count requirements: how many of something you must have to enter the level.
-- Change the numbers freely to test. Kinds: gems, relics, tapes.
R.counts = {
  ["1-2"] = { gems = 20, relics = 3, tapes = 2 }, -- TEST: first dimension, shows all icons on the Requires: line
  ["5-1"] = { gems = 3 },
  ["6-2"] = { gems = 6 },
  ["7-1"] = { relics = 1 },
  ["9-2"] = { gems = 10, relics = 2 },
  ["10-1"] = { tapes = 1 },
}
return R
