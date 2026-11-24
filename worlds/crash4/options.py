from dataclasses import dataclass

from Options import DeathLink, DefaultOnToggle, PerGameCommonOptions, Range, Toggle


class IncludeGems(DefaultOnToggle):
    """Each level's six gem objectives (40/60/80% fruit, all crates, 3 or fewer deaths,
    hidden gem) become locations. Boss levels have no gems."""
    display_name = "Gem Checks"


class IncludeNVerted(Toggle):
    """N. Verted (mirror) levels become locations: one clear check per level, plus gem
    checks if Gem Checks is on. N. Verted unlocks after beating the first boss (Stage Dive)."""
    display_name = "N. Verted Checks"


class IncludeTapes(DefaultOnToggle):
    """The 21 Flashback Tapes become locations. A tape only counts if you reach it
    without dying in that level."""
    display_name = "Flashback Tape Checks"


class IncludeRelics(DefaultOnToggle):
    """The Gold time-trial relic of every normal level (not bosses or B levels) becomes a location."""
    display_name = "Gold Relic Checks"


class IncludePlatinumRelics(Toggle):
    """The Platinum time-trial relic of every normal level becomes an extra location."""
    display_name = "Platinum Relic Checks"


class IncludeDeveloperRelics(Toggle):
    """The Developer time-trial relic of every normal level becomes an extra location (very hard)."""
    display_name = "Developer Relic Checks"


class ShuffleDimensions(DefaultOnToggle):
    """Each dimension after N. Sanity Island needs its own 'Pass' item before you can enter
    it. If off, dimensions open in story order and passes are not added."""
    display_name = "Dimension Passes"


class ShuffleMasks(DefaultOnToggle):
    """The four Quantum Masks become items. Levels that require a mask (see
    LEVEL_MASK_REQUIREMENTS in data.py) need that item in logic."""
    display_name = "Shuffle Quantum Masks"


class TrapPercentage(Range):
    """Percentage of filler items that are traps (Wumpa Drain, Nitro)."""
    display_name = "Trap Percentage"
    range_start = 0
    range_end = 100
    default = 10


@dataclass
class Crash4Options(PerGameCommonOptions):
    include_gems: IncludeGems
    include_nverted: IncludeNVerted
    include_tapes: IncludeTapes
    include_relics: IncludeRelics
    include_platinum_relics: IncludePlatinumRelics
    include_developer_relics: IncludeDeveloperRelics
    shuffle_dimensions: ShuffleDimensions
    shuffle_masks: ShuffleMasks
    trap_percentage: TrapPercentage
    death_link: DeathLink
