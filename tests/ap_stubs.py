"""Tiny stand-ins for the parts of Archipelago the apworld imports, so the world's
logic can be tested without installing Archipelago. This is NOT the real thing:
real generation (fill, entrance logic, option parsing) is more involved. A test
passing here means "my code is self-consistent", not "Archipelago will accept it".
Run the real generator (docs/TESTING.md) before trusting a seed.
"""
import collections
import enum
import os
import random
import sys
import types
from dataclasses import dataclass, fields
from typing import Callable, Dict, List, Optional

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))



class OptionError(ValueError):
    pass

class ItemClassification(enum.IntFlag):
    filler = 0
    progression = 1
    useful = 2
    trap = 4
    skip_balancing = 8
    progression_skip_balancing = 9


class Item:
    def __init__(self, name, classification, code, player):
        self.name, self.classification, self.code, self.player = name, classification, code, player
        self.location = None

    @property
    def advancement(self):
        return bool(self.classification & ItemClassification.progression)


class Location:
    def __init__(self, player, name="", address=None, parent=None):
        self.player, self.name, self.address, self.parent_region = player, name, address, parent
        self.item = None
        self.access_rule: Callable = lambda state: True
        self.item_rule: Callable = lambda item: True  # which items may be placed here (like Archipelago)

    def place_locked_item(self, item):
        self.item = item
        item.location = self


class Entrance:
    def __init__(self, player, name, parent):
        self.player, self.name, self.parent_region = player, name, parent
        self.connected_region = None
        self.access_rule: Callable = lambda state: True


class Region:
    def __init__(self, name, player, multiworld):
        self.name, self.player, self.multiworld = name, player, multiworld
        self.locations: List[Location] = []
        self.exits: List[Entrance] = []

    def connect(self, region, name=None, rule=None):
        ent = Entrance(self.player, name or f"{self.name}->{region.name}", self)
        ent.connected_region = region
        if rule:
            ent.access_rule = rule
        self.exits.append(ent)
        return ent


@dataclass
class Tutorial:
    tutorial_name: str
    description: str
    language: str
    file_name: str
    link: str
    authors: list


class MultiWorld:
    def __init__(self):
        self.regions: List[Region] = []
        self.itempool: List[Item] = []
        self.completion_condition: Dict[int, Callable] = {}
        self.precollected_items: Dict[int, List[Item]] = {}
        self.worlds: Dict[int, "World"] = {}  # player -> world (World.__init__ adds itself)
        self.early_items: Dict[int, Dict[str, int]] = {}
        self.player_name: Dict[int, str] = {}  # like Archipelago: player number -> slot name

    def get_player_name(self, player):
        return self.player_name.get(player, f"Player{player}")

    def push_precollected(self, item):
        self.precollected_items.setdefault(item.player, []).append(item)

    def get_locations(self, player):
        return [l for r in self.regions if r.player == player for l in r.locations]

    def get_location(self, name, player):
        for l in self.get_locations(player):
            if l.name == name:
                return l
        raise KeyError(name)


class CollectionState:
    """Stand-in for Archipelago's CollectionState, with the same counting rules (BaseClasses.CollectionState):
    everything a player has lives in prog_items[player][name], and only the world's collect / remove put it there.
    The base World.collect (below) only adds PROGRESSION items, so a useful / filler / trap item changes nothing,
    exactly like real Archipelago (its own tests check this: test/general/test_items.py)."""

    def __init__(self, multiworld, owned=()):
        self.multiworld = multiworld
        self.prog_items = collections.defaultdict(collections.Counter)
        # Like Archipelago: items given at the start always count as owned.
        pre = [i for items in multiworld.precollected_items.values() for i in items]
        for it in list(owned) + pre:
            self._collect_quiet(it)
        self._collect_events()

    def _collect_quiet(self, item):
        world = getattr(self.multiworld, "worlds", {}).get(item.player)
        if world is not None:
            world.collect(self, item)
        elif item.advancement:  # no world for that player (another game in a test): the base rule
            self.prog_items[item.player][item.name] += 1

    def collect(self, item):
        """Like CollectionState.collect: add one item (through its world's collect)."""
        self._collect_quiet(item)
        self.__dict__.pop("_region_cache", None)
        self._collect_events()

    def remove(self, item):
        """Like CollectionState.remove: take one item off (through its world's remove)."""
        world = getattr(self.multiworld, "worlds", {}).get(item.player)
        if world is not None:
            world.remove(self, item)
        self.__dict__.pop("_region_cache", None)

    def copy(self):
        new = CollectionState.__new__(CollectionState)
        new.multiworld = self.multiworld
        new.prog_items = collections.defaultdict(collections.Counter,
                                                 {p: collections.Counter(c) for p, c in self.prog_items.items()})
        return new

    def _collect_events(self):
        """Like Archipelago's sweep: event items (locked items on locations without an address, e.g. Victory) are
        picked up as soon as their location is reachable, until nothing new is found."""
        players = {r.player for r in self.multiworld.regions}
        got = self.__dict__.setdefault("_events_got", set())
        while True:
            new = []
            for player in players:
                for l in self.reachable_locations(player):
                    if l.address is None and l.item is not None and id(l) not in got:
                        new.append(l)
            if not new:
                return
            for l in new:
                got.add(id(l))
                self.prog_items[l.item.player][l.item.name] += 1   # events are always progression
            self.__dict__.pop("_region_cache", None)  # reachability can grow with the new event items

    def has(self, name, player, count=1):
        return self.count(name, player) >= count

    def count(self, name, player):
        return self.prog_items[player].get(name, 0)

    def _reachable_regions(self, player):
        # Worked out once and remembered until the state changes (collect / remove clear it), like Archipelago's own
        # cache. Without this every N. Verted rule re-walked the whole map.
        cache = self.__dict__.setdefault("_region_cache", {})
        if player in cache:
            return cache[player]
        seen = set()
        stack = [r for r in self.multiworld.regions if r.name == "Menu" and r.player == player]
        while stack:
            r = stack.pop()
            if r.name in seen:
                continue
            seen.add(r.name)
            for e in r.exits:
                if e.access_rule(self):
                    stack.append(e.connected_region)
        cache[player] = seen
        return seen

    def can_reach_region(self, name, player):
        return name in self._reachable_regions(player)

    def reachable_locations(self, player):
        regs = self._reachable_regions(player)
        return [l for l in self.multiworld.get_locations(player)
                if l.parent_region.name in regs and l.access_rule(self)]

    def has_victory(self, player):
        return self.has("Victory", player)  # an event item: collected by _collect_events


# ------------------------------------------------------------------ Options
class _Opt:
    default = 0

    def __init__(self, value=None):
        self.value = self.default if value is None else value

    def __bool__(self):
        return bool(self.value)


class Toggle(_Opt):
    default = 0


class DefaultOnToggle(Toggle):
    default = 1


class Choice(_Opt):
    pass


class Visibility(enum.IntFlag):
    none = 0b0000
    template = 0b0001
    simple_ui = 0b0010
    complex_ui = 0b0100
    spoiler = 0b1000
    all = 0b1111


class OptionGroup:
    def __init__(self, name, options, start_collapsed=False):
        self.name, self.options, self.start_collapsed = name, options, start_collapsed


class DeathLink(Toggle):
    """When you die, everyone who enabled death link dies. Of course, the reverse is true too."""
    display_name = "Death Link"


class OptionCounter(_Opt):
    default: dict = {}

    def __init__(self, value=None):
        self.value = dict(self.default if value is None else value)


class Range(_Opt):
    range_start = 0
    range_end = 1
    default = 0


@dataclass
class PerGameCommonOptions:
    def as_dict(self, *option_names, toggles_as_bools=False):
        """Like Archipelago's Options.as_dict (0.6.7 / 0.6.8, snake_case keys): each option's value; with
        toggles_as_bools, toggles (incl. DefaultOnToggle and DeathLink) as True / False; choices stay numbers."""
        import dataclasses
        assert option_names, "options.as_dict() was used without any option names."
        hints = {f.name: f.type for f in dataclasses.fields(self)}
        out = {}
        for name in option_names:
            if name not in hints:
                raise ValueError(f"{name} not found in {tuple(hints)}")
            value = getattr(self, name).value
            if isinstance(value, set):
                value = sorted(value)
            elif toggles_as_bools and issubclass(hints[name], Toggle):
                value = bool(value)
            out[name] = value
        return out


class WebWorld:
    pass


class World:
    options_dataclass = None

    def __init__(self, multiworld, player):
        self.multiworld, self.player = multiworld, player
        if hasattr(multiworld, "worlds"):
            multiworld.worlds[player] = self
        self.random = random.Random(1234)
        self.options = self.options_dataclass(
            **{f.name: f.type() for f in fields(self.options_dataclass)})


    # Exactly Archipelago's World.collect / remove (worlds/AutoWorld.py): only progression items go into the state.
    def collect(self, state, item):
        if item.advancement:
            state.prog_items[self.player][item.name] += 1
            return True
        return False

    def remove(self, state, item):
        if item.advancement:
            counts = state.prog_items[self.player]
            counts[item.name] -= 1
            if counts[item.name] < 1:
                del counts[item.name]
            return True
        return False


def set_rule(spot, rule):
    spot.access_rule = rule


def add_rule(spot, rule):
    old = spot.access_rule
    spot.access_rule = lambda state: old(state) and rule(state)


def add_item_rule(spot, rule):
    old = spot.item_rule
    spot.item_rule = lambda item: old(item) and rule(item)


def install():
    """Register the stub modules so `import worlds.crash4` works."""
    bc = types.ModuleType("BaseClasses")
    for n in ("Item", "ItemClassification", "Location", "Region", "Entrance", "Tutorial",
              "CollectionState", "MultiWorld"):
        setattr(bc, n, globals()[n])
    opts = types.ModuleType("Options")
    opts.OptionError = OptionError
    for n in ("Toggle", "DefaultOnToggle", "Choice", "DeathLink", "Range", "PerGameCommonOptions", "OptionCounter",
              "Visibility", "OptionGroup"):
        setattr(opts, n, globals()[n])

    worlds = types.ModuleType("worlds")
    worlds.__path__ = [os.path.join(REPO, "worlds")]
    auto = types.ModuleType("worlds.AutoWorld")
    auto.World, auto.WebWorld = World, WebWorld
    generic = types.ModuleType("worlds.generic")
    generic.__path__ = []
    rules = types.ModuleType("worlds.generic.Rules")
    rules.set_rule, rules.add_rule, rules.add_item_rule = set_rule, add_rule, add_item_rule

    sys.modules.update({
        "BaseClasses": bc, "Options": opts, "worlds": worlds, "worlds.AutoWorld": auto,
        "worlds.generic": generic, "worlds.generic.Rules": rules,
    })
    sys.path.insert(0, REPO)
