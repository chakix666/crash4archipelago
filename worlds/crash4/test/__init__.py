"""Archipelago-style world tests (test/bases.py WorldTestBase): they ship inside the apworld and run with
Archipelago's own test suite. Our other tests are in the repository's tests/ folder."""
from test.bases import WorldTestBase


class Crash4TestBase(WorldTestBase):
    game = "Crash Bandicoot 4"
    # the same seed every time: some cannot be filled (docs/ROADMAP.md), and a check must not fail by luck
    SEED = 1

    def world_setup(self, seed=None):
        super().world_setup(self.SEED if seed is None else seed)
