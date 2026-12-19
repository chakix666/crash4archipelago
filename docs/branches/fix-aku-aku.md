# Branch fix/aku-aku: an Aku Aku lost in a vehicle (#18)

## What happened

The owner's game on 18 Dec (archipelago.gg, with a friend). In Hit the Road (2-3), while riding the vehicle part of
the level, Froggy1 sent an Aku Aku. The bug report (F3, 12:41) shows:

```
received Aku Aku
[effect] Aku Aku: masks 0 -> 0
```

The game took the call (`GrantAkuAkuMask`, no error) but the mask level stayed 0, and the mod did not check: the item
was used up. The server counts it as delivered, so it cannot be sent again. The owner says nothing in the game should
stop a mask there (normal gameplay, in the vehicle).

Likely cause: in a vehicle the player controller's pawn (`K2_GetPawn`) is the vehicle, not Crash, so the mask goes
nowhere. Not confirmed yet: the new log line names the pawn's class.

## The fix

- `Effects.grant_aku` reads the mask level after the call and says whether it reached the level asked for.
- `Effects.run_mask` (Aku Aku and Invincibility): if it did not, `Effects.mask_defer` puts the item back at the end of
  the waiting list (saved, so a game restart keeps it), and `Effects.effect_deferred` skips it for
  `MASK_RETRY_MS` (5 s), so the other waiting items still run. A timer runs the list again then.
- After `MASK_TRIES_PER_LEVEL` (24, about 2 minutes) refusals in one level visit, it waits for the next level.
- Already at full power (Aku Aku at 3, or Invincibility while invincible): nothing to wait for, as before.
- Log lines: `the game did not give the mask (player: <class>): kept on the list, tried again every 5 s`, then
  `given after N tries`, or `... waits for the next level`.

Tests ("masks" in `tests/lua/test_load.lua`): refused -> back on the list and skipped until its time, the list run
again, the next try works (logged with the tries), 24 refusals -> next level, full power not kept, Invincibility kept.

## Round 1 (owner): works

A solo seed, a level with a vehicle part, `/send Chaki Aku Aku` from the server while riding. The log:

```
[effect] Aku Aku: masks 0 -> 0
[effect] Aku Aku: the game did not give the mask (player: BP_CL13389_BallMount_C): kept on the list, ...
[effect] Aku Aku: masks 0 -> 0      (every 5 s, 6 more times)
[effect] Aku Aku: masks 0 -> 1
[effect] Aku Aku: given after 8 tries
```

Confirmed: while riding, the player's pawn is the mount (`BP_CL13389_BallMount_C`), not Crash; the mask came as soon
as the owner got off it. Still open: the other effects on Crash (Shrink, Grow, Low Gravity, the Nitro Countdown and
DeathLink deaths) use the same pawn, so in a vehicle they may land on the mount too. Not seen yet.

## Round 2: the same protection for every effect on Crash (owner's request)

- `Effects.NEEDS_CRASH`: Aku Aku, Invincibility, Lose Aku Aku Trap, Shrink, Grow Trap, Low Gravity Trap, Nitro
  Countdown Trap. Extra Life, Lose a Life and the Wumpa ones act on the lives and the Wumpa count, not on the
  pawn, so they run as before.
- `Effects.on_crash(pawn)`: no while the pawn's class names a vehicle (`Effects.VEHICLE_CLASSES`, so far `Mount`).
  First tried: "the same class as at the level start", dropped: a level that starts on a vehicle would then block
  every effect once you get off it.
- Not on Crash: `Effects.crash_defer` (the round 1 retry, now for all of them): back on the list, tried again every
  5 s, after 24 tries the next level; `[effect] X: Crash is not the player right now (riding something?) (player:
  <class>): kept on the list, ...`, then `X: done after N tries`. Masks are still read back after giving them, for a
  vehicle not on the list yet.
- The level start logs `[rules] level start: the player is <class>`, to learn the characters' and vehicles' classes.
- Not changed (not seen yet): a Nitro Countdown already running stops if the player gets on a vehicle (its tick sees
  another pawn); a DeathLink death received while riding.

Tests: "masks" (renamed `crash_wait`, `CRASH_RETRY_MS`, `CRASH_TRIES_PER_LEVEL`) and the new "riding a vehicle"
block (Shrink waits and leaves the vehicle alone, the others on Crash wait, lives and Wumpa do not, Lose Aku Aku waits,
back on Crash it runs, logged with the tries, an unknown class is not blocked).

## Round 2 results (owner, solo seed): works

The level start logged `the player is BP_CP3701_C` (Crash). While riding: `Shrink: Crash is not the player right now
(riding something?) (player: BP_CL13389_BallMount_C): kept on the list`; a Wumpa Bundle sent after it ran at once
(+10 Wumpa, not held up); after getting off, `Shrink: done after 8 tries`, `on for 10 s`. The vehicle was not resized.

## Release

Owner's choice: released on its own as 1.0.2 (version bump and release notes on this branch, merged, then built from
main).
