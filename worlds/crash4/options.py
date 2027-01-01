from dataclasses import dataclass

from Options import (Choice, DeathLink, DefaultOnToggle, OptionCounter, OptionGroup, PerGameCommonOptions, Range,
                     Toggle, Visibility)


# ------------------------------------------------------------------------------------------------------- checks
class IncludeGems(DefaultOnToggle):
    """Each level's six gem objectives (40/60/80% fruit, all crates, 3 or fewer deaths,
    hidden gem) become locations. Boss levels have no gems."""
    display_name = "Gem Checks"


class IncludeWumpaGems(DefaultOnToggle):
    """The three Wumpa fruit gems (40% / 60% / 80%) of each level are locations.
    Only matters when Gem Checks is on; the other three gems are unaffected."""
    display_name = "Wumpa Gem Checks"


class IncludeNVerted(Toggle):
    """N. Verted (mirror) levels become locations: one clear check per level, plus gem checks if Gem Checks is on.
    N. Verted opens when you receive N. Brio's Potion, an item that is always placed among the first checks you can
    reach (with Level Locks on: in the two starting levels). N. Verted gems are their own kind of token. Runs get
    longer: there are many more checks."""
    display_name = "N. Verted Checks"


class IncludeTapes(DefaultOnToggle):
    """The 21 Flashback Tapes become locations. A tape only counts if you reach it
    without dying in that level."""
    display_name = "Flashback Tape Checks"


class IncludeNSaneRelics(Toggle):
    """The N. Sane Relic (N. Sanely Perfect run) of every normal level becomes a location."""
    display_name = "N. Sane Relic Checks"


class RelicChecks(Choice):
    """Which time-trial relic tiers become locations on every normal level (all 38 levels that are not bosses,
    the Tawna / Dingodile / Cortex levels included). Each tier includes the ones below it.
    With Platinum or Developer on, the generator counts on those two only after you have the Triple Spin (an item,
    then placed among the first checks you can reach). Until it arrives the level panel does not list them (it says
    "Requires: Triple Spin"); you may still try them without it."""
    display_name = "Time Trial Relic Checks"
    option_none = 0
    option_sapphire = 1
    option_sapphire_gold = 2
    option_sapphire_gold_platinum = 3
    option_all = 4          # Sapphire, Gold, Platinum and Developer
    default = 2


# ----------------------------------------------------------------------------------------------- map and locks
class DimensionPasses(Choice):
    """progressive: the dimensions after N. Sanity Island open one by one, in an order picked at random for each
    seed: each Progressive Dimension Pass you receive opens the next one. A locked dimension's levels say which pass
    opens it (e.g. "Requires: 1/3 Dimension Passes"); the spoiler log lists the whole order.
    open: every dimension is open from the start and there are no passes."""
    display_name = "Dimension Passes"
    option_open = 0
    option_progressive = 1
    default = 1


class DifficultyCurve(Choice):
    """How the level shuffle uses each level's difficulty rating (1 to 10) along the order the dimensions open.
    off: fully random.
    balanced: early levels lean easier; a hard level turns up early now and then.
    easy: levels roughly follow difficulty, from the first to open to the last."""
    display_name = "Difficulty Curve"
    option_off = 0
    option_easy = 2
    option_balanced = 3
    default = 3


class LevelLocks(DefaultOnToggle):
    """Every level except the two starting ones and the final boss needs a number of tokens (gems, N. Verted gems,
    relics, Flashback Tapes or N. Sane Relics, whichever this seed has) before you can play it. A lock asks for
    about two thirds of what the levels opened before it could give, so you never have to do everything to move on.
    Locks grow from dimension to dimension, and step up inside a dimension too."""
    display_name = "Level Locks"


class ShuffleMasks(Toggle):
    """(Hidden, not offered yet.) The four Quantum Masks become items; levels that need a mask need that item."""
    display_name = "Shuffle Quantum Masks"
    visibility = Visibility.none


class ShuffleCharacters(Toggle):
    """(Hidden, not offered yet.) Tawna, Dingodile and Cortex become items; their levels need them."""
    display_name = "Shuffle Characters"
    visibility = Visibility.none


# -------------------------------------------------------------------------------------------------------- goal
class FinalBossKeys(Range):
    """How many Progressive Final Boss Keys are placed in the multiworld. Spare keys (more than are needed) mean you
    don't have to find every one."""
    display_name = "Final Boss Keys in the Seed"
    range_start = 1
    range_end = 20
    default = 8


class FinalBossKeysNeeded(Range):
    """How many Progressive Final Boss Keys open the final boss (The Past Unmasked); beating it is the goal.
    Never more than the keys in the seed (lowered to that if set higher)."""
    display_name = "Final Boss Keys Needed"
    range_start = 1
    range_end = 20
    default = 4


# ----------------------------------------------------------------------------------------------- extras, traps
class TrapPercentage(Range):
    """Percentage of filler items that are traps (the rest are extras). Which trap and which extra: Trap Weights and
    Extra Weights."""
    display_name = "Trap Percentage"
    range_start = 0
    range_end = 100
    default = 10


class ExtraWeights(OptionCounter):
    """How often each extra is picked, compared with the others (0 = never). Extras are the helpful filler items.
    Aku Aku: one more mask (like a mask crate). Invincibility: the game's third-mask invincibility. Shrink:
    your character smaller and a little faster for 10 seconds (any character). A name left out counts as 0."""
    display_name = "Extra Weights"
    valid_keys = ["Extra Life", "Wumpa Bundle", "Aku Aku", "Invincibility", "Shrink"]
    min = 0
    max = 100
    default = {"Extra Life": 25, "Wumpa Bundle": 35, "Aku Aku": 25, "Invincibility": 5, "Shrink": 10}


class TrapWeights(OptionCounter):
    """How often each trap is picked, compared with the others (0 = never). Lose Aku Aku: your masks are gone. Nitro
    Countdown: break 10 crates within 30 seconds or Crash goes boom (in a time trial: freeze the clock for 10
    seconds). Lose a Life: one life (never your last). Low Gravity and Grow (your character bigger and a little
    slower) last 10 seconds. A name left out counts as 0."""
    display_name = "Trap Weights"
    valid_keys = ["Wumpa Drain Trap", "Lose Aku Aku Trap", "Nitro Countdown Trap", "Lose a Life Trap",
                  "Low Gravity Trap", "Grow Trap"]
    min = 0
    max = 100
    default = {"Wumpa Drain Trap": 25, "Lose Aku Aku Trap": 20, "Nitro Countdown Trap": 15, "Lose a Life Trap": 15,
               "Low Gravity Trap": 15, "Grow Trap": 10}


# ----------------------------------------------------------------------------------------------------- display
class ShowLevelItems(DefaultOnToggle):
    """The level panel on the map, the Tracker and the level preview list what is behind the checks you still have to do
    in an open level (e.g. "Items: 2 Gems, a Progressive Final Boss Key, 3 for others"). Turn off for a blind run."""
    display_name = "Show Level Items"


@dataclass
class Crash4Options(PerGameCommonOptions):
    include_gems: IncludeGems
    include_wumpa_gems: IncludeWumpaGems
    include_nverted: IncludeNVerted
    include_tapes: IncludeTapes
    relic_checks: RelicChecks
    include_nsane: IncludeNSaneRelics
    dimension_passes: DimensionPasses
    difficulty_curve: DifficultyCurve
    level_locks: LevelLocks
    shuffle_masks: ShuffleMasks
    shuffle_characters: ShuffleCharacters
    final_boss_keys: FinalBossKeys
    final_boss_keys_needed: FinalBossKeysNeeded
    show_level_items: ShowLevelItems
    trap_percentage: TrapPercentage
    extra_weights: ExtraWeights
    trap_weights: TrapWeights
    death_link: DeathLink


# The website's options page and the YAML template group the options like this.
OPTION_GROUPS = [
    OptionGroup("Checks", [IncludeGems, IncludeWumpaGems, IncludeNVerted, IncludeTapes, RelicChecks,
                           IncludeNSaneRelics]),
    OptionGroup("Map and Locks", [DimensionPasses, DifficultyCurve, LevelLocks]),
    OptionGroup("Goal", [FinalBossKeys, FinalBossKeysNeeded]),
    OptionGroup("Extras and Traps", [TrapPercentage, ExtraWeights, TrapWeights]),
    OptionGroup("Display", [ShowLevelItems]),
]

# Ready-made option sets on the website. Anything not listed keeps its default.
OPTION_PRESETS = {
    "Easy": {"difficulty_curve": "easy", "final_boss_keys": 8, "final_boss_keys_needed": 3,
             "relic_checks": "sapphire", "include_nsane": False, "include_nverted": False, "trap_percentage": 5},
    "Normal": {"difficulty_curve": "balanced", "final_boss_keys": 8, "final_boss_keys_needed": 4,
               "relic_checks": "sapphire_gold", "include_nsane": False, "include_nverted": False,
               "trap_percentage": 10},
    "Hard": {"difficulty_curve": "off", "final_boss_keys": 8, "final_boss_keys_needed": 5,
             "relic_checks": "sapphire_gold_platinum", "include_nsane": True, "include_nverted": False,
             "trap_percentage": 15},
    "Extreme": {"difficulty_curve": "off", "final_boss_keys": 8, "final_boss_keys_needed": 6,
                "relic_checks": "all", "include_nsane": True, "include_nverted": True, "trap_percentage": 20},
}
