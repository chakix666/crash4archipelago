from dataclasses import dataclass

from Options import Choice, DeathLink, DefaultOnToggle, OptionCounter, PerGameCommonOptions, Range, Toggle


class IncludeGems(DefaultOnToggle):
    """Each level's six gem objectives (40/60/80% fruit, all crates, 3 or fewer deaths,
    hidden gem) become locations. Boss levels have no gems."""
    display_name = "Gem Checks"


class IncludeWumpaGems(DefaultOnToggle):
    """The three Wumpa fruit gems (40% / 60% / 80%) of each level are locations.
    Only matters when Gem Checks is on; the other three gems are unaffected."""
    display_name = "Wumpa Gem Checks"


class IncludeNVerted(Toggle):
    """N. Verted (mirror) levels become locations: one clear check per level, plus gem
    checks if Gem Checks is on. N. Verted opens when you receive the N. Verted Pass item (added to the item pool
    with this option; not by beating N. Brio as in the normal game)."""
    display_name = "N. Verted Checks"


class IncludeTapes(DefaultOnToggle):
    """The 21 Flashback Tapes become locations. A tape only counts if you reach it
    without dying in that level."""
    display_name = "Flashback Tape Checks"


class IncludeNSaneRelics(Toggle):
    """The N. Sane relic (N. Sanely Perfect run) of every normal level becomes a location."""
    display_name = "N. Sane Relic Checks"


class RelicChecks(Choice):
    """Which time-trial relic tiers become locations on every normal level (all 38 levels that are not bosses,
    the Tawna / Dingodile / Cortex levels included). Each tier includes the ones below it."""
    display_name = "Time Trial Relic Checks"
    option_none = 0
    option_sapphire = 1
    option_sapphire_gold = 2
    option_sapphire_gold_platinum = 3
    option_all = 4          # Sapphire, Gold, Platinum and Developer
    default = 2


class ShuffleDimensions(DefaultOnToggle):
    """Each dimension after N. Sanity Island needs its own 'Pass' item before you can enter
    it. If off, every dimension is open from the start and passes are not added."""
    display_name = "Dimension Passes"


class ShuffleMasks(DefaultOnToggle):
    """The four Quantum Masks become items. Levels that require a mask (see
    LEVEL_MASK_REQUIREMENTS in data.py) need that item in logic."""
    display_name = "Shuffle Quantum Masks"


class ShuffleCharacters(DefaultOnToggle):
    """Tawna, Dingodile and Cortex become items. A level played as one of them
    (see LEVEL_CHARACTER_REQUIREMENTS in data.py) needs that item in logic."""
    display_name = "Shuffle Characters"


class FinalBossRequirement(Choice):
    """What you need before the final boss (The Past Unmasked) can be played.
    dimension_passes: every Dimension Pass plus the Final Boss Pass item.
    gems_and_relics: the number of gem and relic items set below.
    both: all of the above."""
    display_name = "Final Boss Requirement"
    option_dimension_passes = 0
    option_gems_and_relics = 1
    option_both = 2
    default = 0


class FinalBossGems(Range):
    """Gem items needed for the final boss (when the requirement uses gems and relics).
    Lowered automatically if the seed has fewer gem items."""
    display_name = "Final Boss Gems"
    range_start = 0
    range_end = 456
    default = 60


class FinalBossRelics(Range):
    """Relic items needed for the final boss (when the requirement uses gems and relics).
    Lowered automatically if the seed has fewer relic items."""
    display_name = "Final Boss Relics"
    range_start = 0
    range_end = 152  # 38 normal levels x 4 tiers (code review 2026-11-30: was 140)
    default = 10


class LockStrictness(Choice):
    """How often levels are locked behind gem / relic / tape items, and how many they need.
    Masks and characters always gate the levels that need them, whatever this is set to.
    none: only Dimension Passes (and masks / characters) lock levels."""
    display_name = "Level Lock Strictness"
    option_none = 0
    option_easy = 1
    option_medium = 2
    option_hard = 3
    default = 2


class LockScaling(Choice):
    """How big a level's lock is (how many gems / relics / tapes it asks for).
    progressive: the generator walks through the game in the order you're likely to play it, and each lock asks
    for at most part of what you could have collected by that point. Early locks are small, later ones bigger.
    classic: any lock can ask for anything up to the strictness maximum, wherever it is."""
    display_name = "Lock Scaling"
    option_classic = 0
    option_progressive = 1
    default = 1


class LockWeightGems(Range):
    """How often a lock asks for gems, compared with the other lock weights. 0 = never."""
    display_name = "Lock Weight: Gems"
    range_start = 0
    range_end = 10
    default = 4


class LockWeightRelics(Range):
    """How often a lock asks for relics, compared with the other lock weights. 0 = never."""
    display_name = "Lock Weight: Relics"
    range_start = 0
    range_end = 10
    default = 2


class LockWeightTapes(Range):
    """How often a lock asks for Flashback Tapes, compared with the other lock weights. 0 = never."""
    display_name = "Lock Weight: Tapes"
    range_start = 0
    range_end = 10
    default = 1


class LockWeightNSane(Range):
    """How often a lock asks for N. Sane Relics, compared with the other lock weights. 0 = never.
    Only used when N. Sane Relic Checks is on (otherwise there are none to count)."""
    display_name = "Lock Weight: N. Sane Relics"
    range_start = 0
    range_end = 10
    default = 1


class DifficultyCurve(Choice):
    """How much the level shuffle puts easier levels on the early map nodes.
    Each level has a difficulty rating from 1 to 10 (community opinion, length, story position, masks needed...).
    off: fully random.
    balanced: early nodes lean slightly easier; a hard level turns up early now and then.
    gentle: early nodes clearly easier; the hardest levels never come early.
    strict: levels roughly follow difficulty from the first node to the last."""
    display_name = "Difficulty Curve"
    option_off = 0
    option_balanced = 3
    option_gentle = 1
    option_strict = 2
    default = 1


class ShowLevelItems(DefaultOnToggle):
    """The map's level panel lists what is behind the checks you still have to do in that level
    (e.g. "Items: 2 Gems, Akano Mask, 3 for others"). Turn off for a blind run."""
    display_name = "Show Level Items"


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


@dataclass
class Crash4Options(PerGameCommonOptions):
    include_gems: IncludeGems
    include_wumpa_gems: IncludeWumpaGems
    include_nverted: IncludeNVerted
    include_tapes: IncludeTapes
    relic_checks: RelicChecks
    include_nsane: IncludeNSaneRelics
    shuffle_dimensions: ShuffleDimensions
    shuffle_masks: ShuffleMasks
    shuffle_characters: ShuffleCharacters
    final_boss_requirement: FinalBossRequirement
    final_boss_gems: FinalBossGems
    final_boss_relics: FinalBossRelics
    lock_strictness: LockStrictness
    lock_scaling: LockScaling
    lock_weight_gems: LockWeightGems
    lock_weight_relics: LockWeightRelics
    lock_weight_tapes: LockWeightTapes
    lock_weight_nsane: LockWeightNSane
    difficulty_curve: DifficultyCurve
    show_level_items: ShowLevelItems
    trap_percentage: TrapPercentage
    extra_weights: ExtraWeights
    trap_weights: TrapWeights
    death_link: DeathLink
