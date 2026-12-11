# Crash Bandicoot 4: It's About Time

## What does randomization do to this game?

The 38 normal levels are shuffled over the map; the bosses stay where they are. You start on N. Sanity Island with
its two levels open. The other nine dimensions open one by one with **Progressive Dimension Passes**, in an order
picked for each seed (or all at once, if you choose "open" dimensions). With the difficulty curve on, easier levels
go where the map opens first.

Checks (locations) are:

- level clears;
- the six gems of each level;
- Flashback Tapes;
- Time Trial relics (you choose the tiers);
- optionally N. Sanely Perfect relics;
- optionally the N. Verted version of every level.

Every level except the two starting ones and the final boss has a **lock**: a number of tokens of one kind.
- The kinds are: gems, N. Verted gems, any gem, Sapphire relics, Gold relics, any relic, Flashback Tapes, or N. Sane
  relics.
- Locks grow as the map opens.
- The map tells you what a locked level needs.

## Where are the settings?

Generate a template YAML from the Archipelago Launcher ("Generate Template Options"). There are four presets: Easy,
Normal, Hard and Extreme.

## What is the goal?

Beat the final boss in The Past Unmasked. It opens once you have enough **Progressive Final Boss Keys** (by
default 4 of the 8 in the seed). The keys can be anywhere in the multiworld, and the final boss doesn't need its
dimension to be open.

## Which items can be in another player's world?

- Progressive Dimension Passes (one for each dimension after N. Sanity Island).
- Progressive Final Boss Keys.
- Tokens: the gems, relics, N. Sane relics and Flashback Tapes of every level. They are named after the check they
  come from, e.g. "Gem (Rude Awakening - Hidden)" or "Gold Relic (Stay Frosty)". They count towards locks.
- N. Brio's Potion: it opens the N. Verted levels (only when N. Verted checks are on). It is always placed among
  the first checks you can reach.
- Triple Spin: the faster spin you normally get from the final boss. It is needed in logic for Platinum and
  Developer relics, but the game never stops you from trying those without it.
- Extras: Extra Life, Wumpa Bundle, Aku Aku, Invincibility, Shrink.
- Traps: Wumpa Drain, Lose Aku Aku, Nitro Countdown, Lose a Life, Low Gravity, Grow.

## What happens when I receive an item?

Passes, keys, tokens and the two unlocks are tracked by the mod and shown on the map:
- the tracker panel lights up the dimensions that are open;
- it shows Triple Spin, N. Brio's Potion and your keys (for example "2/4").

Extras and traps happen in the running game (in your next level if you are on the map), and a message feed says
what happened.
