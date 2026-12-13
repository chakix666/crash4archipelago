"""The progression rules, checked on worlds that Archipelago itself builds: the start, the dimension passes, the keys,
N. Brio's Potion, the Triple Spin and "open" dimensions."""
from . import Crash4TestBase
from .. import KEY_TO_LEVEL
from ..data import DIMENSIONS, FINAL_LEVEL, LEVELS, START_NODES
from ..items import FINAL_BOSS_KEY, NVERTED_PASS, PROGRESSIVE_PASS, TRIPLE_SPIN
from ..options import OPTION_PRESETS


class TestStartPassesKeys(Crash4TestBase):
    def start_levels(self):
        return {KEY_TO_LEVEL[self.world.node_to_level[n]].name for n in START_NODES}

    def test_start(self):
        """With no items, only the two levels on N. Sanity Island can be played."""
        start = self.start_levels()
        for lv in LEVELS:
            self.assertEqual(self.can_reach_region(lv.name), lv.name in start, lv.name)

    def test_passes_open_in_seed_order(self):
        """The n-th Progressive Dimension Pass opens the n-th dimension of the seed's order."""
        passes = self.get_items_by_name(PROGRESSIVE_PASS)
        self.assertEqual(len(passes), 9)
        for n, d in enumerate(self.world.dim_order):
            self.assertFalse(self.can_reach_region(DIMENSIONS[d - 1]), f"{DIMENSIONS[d - 1]} before pass {n + 1}")
            self.collect(passes[n])
            self.assertTrue(self.can_reach_region(DIMENSIONS[d - 1]), f"{DIMENSIONS[d - 1]} after pass {n + 1}")

    def test_final_boss_needs_keys_only(self):
        """The final boss opens with enough keys, and nothing else (not even its dimension)."""
        keys = self.get_items_by_name(FINAL_BOSS_KEY)
        need = self.world.keys_needed
        self.assertEqual((len(keys), need), (8, 4))
        self.collect(keys[:need - 1])
        self.assertFalse(self.can_reach_region(FINAL_LEVEL))
        self.collect(keys[need - 1])
        self.assertTrue(self.can_reach_region(FINAL_LEVEL))
        self.assertBeatable(True)


class TestOpenNoLocks(Crash4TestBase):
    options = {"dimension_passes": "open", "level_locks": False, "include_nverted": True, "relic_checks": "all"}

    def test_everything_but_the_final_boss_is_open(self):
        for lv in LEVELS:
            self.assertEqual(self.can_reach_region(lv.name), lv.name != FINAL_LEVEL, lv.name)
        self.assertEqual(self.get_items_by_name(PROGRESSIVE_PASS), [])

    def test_nverted_needs_the_potion(self):
        loc = f"{LEVELS[0].name} (N. Verted) - Clear"
        self.assertFalse(self.can_reach_location(loc))
        self.collect_by_name(NVERTED_PASS)
        self.assertTrue(self.can_reach_location(loc))

    def test_platinum_and_developer_need_the_triple_spin(self):
        """In logic only (the game never blocks a time trial); Sapphire and Gold don't need it."""
        lv = LEVELS[0].name
        self.assertTrue(self.can_reach_location(f"{lv} - Gold Relic"))
        for tier in ("Platinum", "Developer"):
            self.assertFalse(self.can_reach_location(f"{lv} - {tier} Relic"))
        self.collect_by_name(TRIPLE_SPIN)
        for tier in ("Platinum", "Developer"):
            self.assertTrue(self.can_reach_location(f"{lv} - {tier} Relic"))


# Each preset as Archipelago's standard checks see it: every location reachable with every item, something
# reachable with none, and the fill finishes.
class TestPresetEasy(Crash4TestBase):
    options = OPTION_PRESETS["Easy"]


class TestPresetHard(Crash4TestBase):
    options = OPTION_PRESETS["Hard"]


class TestPresetExtreme(Crash4TestBase):
    options = OPTION_PRESETS["Extreme"]
