"""The test files' shared check() (code review 2026-12-11, A 4.1).

A failed check is printed and remembered, and the test carries on, so one run shows EVERY broken thing, not just the
first. done() at the end lists the failures and exits with an error code (the GitHub checks then show a red cross).
If a later part of a test crashes because an earlier check failed, the run still ends with an error.

    from checks import check, done
    check(1 + 1 == 2, "adding works")
    done()
"""
import sys

FAILED = []


def check(cond, msg) -> bool:
    if cond:
        print("ok  :", msg)
        return True
    print("FAIL:", msg)
    FAILED.append(msg)
    return False


def done() -> None:
    if FAILED:
        print(f"\n{len(FAILED)} check(s) FAILED:")
        for msg in FAILED:
            print("  -", msg)
        sys.exit(1)
    print("\nall good")
