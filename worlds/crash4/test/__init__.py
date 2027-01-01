"""Archipelago-style world tests (test/bases.py WorldTestBase): they ship inside the apworld and run with
Archipelago's own test suite. Our other tests are in the repository's tests/ folder."""
from test.bases import WorldTestBase


class Crash4TestBase(WorldTestBase):
    game = "Crash Bandicoot 4"
