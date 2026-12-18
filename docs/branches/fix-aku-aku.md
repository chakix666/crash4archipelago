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

## Round 1 (owner): to test

A solo seed, a level with a vehicle part (Hit the Road), `/send Chaki Aku Aku` from the server while riding.
