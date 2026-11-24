# Crash Bandicoot 4 Archipelago: design (v3)

Status: draft for the owner to correct. Items marked **OPEN** are questions
that change what gets built.

## 1. Goal

Beat the final boss in Cortex Island (The Past Unmasked). The goal does not
require clearing every level or collecting every gem. Which levels you actually
need depends on the seed (see section 4).

## 2. Checks (what you do to send items out)

Per level (43 levels, plus the optional N. Verted version of each):

| Check | Default |
|---|---|
| Level clear | on |
| All Crates gem | on |
| Hidden gem | on |
| Deaths 3 or Fewer gem | on |
| Wumpa gems 40% / 60% / 80% | **off** (YAML toggle, implemented) |
| Time Trial relic, per tier (Sapphire / Gold / Platinum / Developer) | one option: none / Sapphire / Sapphire+Gold (**default**) / +Platinum / +Developer (implemented) |
| N. Sanely Perfect relic | **off** (toggle, implemented) |
| Flashback Tape (21 levels) | on |
| N. Verted clear and N. Verted gems | off (only shown in game once N. Verted is unlocked) |

Stretch goal, later: crate checks (every N crates, or each crate).

## 3. Items (what you receive)

* **Progress tokens** used by locks: Gem, Relic and Tape tokens. They are
  ordinary Archipelago items placed in *checks* anywhere in the multiworld. The
  in-game thing a lock counts is the matching **token item you have received**,
  not the gem you picked up, so the generator can always guarantee a path.
  (Decision A.)
* **Quantum Masks** (4) and **characters** (Tawna, Dingodile, Cortex). A level
  that uses one needs that item.
* **Filler**: Extra Life, Wumpa bundle. **Traps**: Nitro, Wumpa drain, ... (slider).
* DeathLink as an option.
* Dimension passes are **gone**: bosses unlock hubs instead.

## 4. Progression

* Each dimension is a **hub**; a hub's boss unlocks the next hub.
* **Levels are shuffled** instead of following game order (Decision B), and
  every level and boss gets a random lock such as "3 Gems, 1 Relic, 1 Tape".
  Where a shuffled level sits on the map is a technical risk, see section 5.
* The generator makes the final boss (Cortex) always reachable, never needs 100%
  of anything, and places progression-relevant items in reachable checks first
  (Decision F).
* Mask/character requirement per level is added on top of the token lock.
* The first reachable level has no lock.

## 5. In-game behaviour (mod)

**Built and working (see ROADMAP TEST J):** the level info panel shows the Archipelago state of the level you
stand on: gem outlines (red = to do, green = done, purple = not a check), a "Left:" line with icons for the
checks still to do, and on locked nodes a "Locked: <name>" title plus a "Requires:" line (masks as names,
characters and counts as game icons; relic locks are "any relic" or one tier). The notes below are the
original plan, kept for history.

* The mod already detects clears, gems, tapes and deaths from the save (working
  in the real game).
* **Showing locks (Decision D):** in-game text. Lead: each level row in the
  game's table already has `UnlockRequirements`, `UnlockHint` (text),
  `RequiredVHSCount` and `bUseDefaultUnlockRequirements`, so the game already
  has a place to show "why this level is locked". To be tested: can the mod set
  those at runtime, and can it also say *which level* a map node really is.
* **Walking the map while locked:** to be tested (`IsLevelUnlocked`,
  `AreLevelRequirementsMet` on `ULavaLevelTableFunctions`).
* **Shuffled levels:** the big unknown. The map node must load a different
  level than it normally does. Needs a spike: can the mod change which map the
  node's level row points to (`LevelAsset`)? If not, fallback: keep the game's
  level positions and shuffle only the *locks* and the order you are
  *expected* to play them in.
* Relic checks need the relic fields (`bHasTimeTrialRelic`, `bHasNsaneRelic`,
  tier values) read from the save, same method as gems.

## 6. Mask and character data (Decision E)

Known from guides: Lani-Loli is found in N. Sanity Peak, Akano in Give It a
Spin, Kupuna-Wa in Mosquito Marsh (after Run It Bayou), Ika-Ika in the
Eggipus Dimension (after Dino Dash). No guide gives a per-level list, so the
plan is to **log mask dispensers per level in the mod** while you play, and fill
`LEVEL_MASK_REQUIREMENTS` from that. About ten alternate-timeline levels
(the `B` keys) are played as Tawna, Dingodile or Cortex.

## 7. Still open

* Which character plays which of the ten `B` levels (to confirm in game).
* Exactly how levels are shuffled across map nodes (within a hub only, or across
  hubs), and whether the engine allows it (spike above).
