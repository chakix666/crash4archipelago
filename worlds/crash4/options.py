from dataclasses import dataclass

from Options import Choice, DeathLink, DefaultOnToggle, PerGameCommonOptions, Range, Toggle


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
    checks if Gem Checks is on. N. Verted unlocks after beating the first boss (Stage Dive)."""
    display_name = "N. Verted Checks"


class IncludeTapes(DefaultOnToggle):
    """The 21 Flashback Tapes become locations. A tape only counts if you reach it
    without dying in that level."""
    display_name = "Flashback Tape Checks"


class IncludeNSaneRelics(Toggle):
    """The N. Sane relic (N. Sanely Perfect run) of every normal level becomes a location."""
    display_name = "N. Sane Relic Checks"


class RelicChecks(Choice):
    """Which time-trial relic tiers become locations on every normal level (not bosses or B levels).
    Each tier includes the ones below it."""
    display_name = "Time Trial Relic Checks"
    option_none = 0
    option_sapphire = 1
    option_sapphire_gold = 2
    option_sapphire_gold_platinum = 3
    option_all = 4          # Sapphire, Gold, Platinum and Developer
    default = 2


class ShuffleDimensions(DefaultOnToggle):
    """Each dimension after N. Sanity Island needs its own 'Pass' item before you can enter
    it. If off, dimensions open in story order and passes are not added."""
    display_name = "Dimension Passes"


class ShuffleMasks(DefaultOnToggle):
    """The four Quantum Masks become items. Levels that require a mask (see
    LEVEL_MASK_REQUIREMENTS in data.py) need that item in logic."""
    display_name = "Shuffle Quantum Masks"


class ShuffleCharacters(DefaultOnToggle):
    """Tawna, Dingodile and Cortex become items. A level played as one of them
    (see LEVEL_CHARACTER_REQUIREMENTS in data.py) needs that item in logic."""
    display_name = "Shuffle Characters"


class TrapPercentage(Range):
    """Percentage of filler items that are traps (Wumpa Drain, Nitro)."""
    display_name = "Trap Percentage"
    range_start = 0
    range_end = 100
    default = 10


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
    trap_percentage: TrapPercentage
    death_link: DeathLink
