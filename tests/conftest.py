"""Lets `python -m pytest tests` run the test scripts (code review 2026-11-30, CR4-006).

The tests here are plain scripts, run one by one with `python -I tests/<name>.py` (that is how the GitHub checks run
them too). They do their work when the file runs, so pytest must not import them. Instead, pytest gets one test per
script that runs the script in a separate Python and passes when it exits with 0 and printed no "FAIL" line."""
import os
import subprocess
import sys

import pytest


def pytest_pycollect_makemodule(module_path, parent):
    """Each tests/test_*.py becomes one script test instead of an imported module."""
    return ScriptFile.from_parent(parent, path=module_path)


class ScriptFile(pytest.File):
    def collect(self):
        yield ScriptItem.from_parent(self, name=self.path.stem)


class ScriptItem(pytest.Item):
    def runtest(self):
        res = subprocess.run([sys.executable, "-I", str(self.path)], capture_output=True, text=True,
                             cwd=os.path.dirname(os.path.dirname(str(self.path))))
        fails = [line for line in res.stdout.splitlines() if line.startswith("FAIL")]
        if res.returncode != 0 or fails:
            raise AssertionError("\n".join(fails) or (res.stdout[-2000:] + res.stderr[-2000:]))

    def repr_failure(self, excinfo, style=None):
        return str(excinfo.value)

    def reportinfo(self):
        return self.path, 0, f"script {self.path.name}"

