"""Run with python3 tests/hooks.py. No agent accounts or administrator access needed."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


INSTALL = Path(__file__).resolve().parents[1] / "install-hooks.py"


class HookTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name) / "Ada's Mac"
        self.agy = self.home / ".gemini/config/hooks.json"
        self.agy.parent.mkdir(parents=True)
        self.gemini = self.home / ".gemini/settings.json"
        self.activity = self.home / ".nosleepagent/activity"

    def install(self):
        subprocess.run([sys.executable, INSTALL], check=True, stdout=subprocess.PIPE,
                       env={**os.environ, "HOME": str(self.home), "PATH": "/usr/bin:/bin"})

    def test_google(self):
        other = {"custom": {"Stop": []}}
        self.agy.write_text(json.dumps(other))
        self.gemini.write_text('{"theme":"dark"}')
        self.install()
        files = [self.agy, self.gemini, self.home / ".claude/settings.json",
                 self.home / ".codex/hooks.json"]
        before = [p.stat().st_ino for p in files]
        self.install()
        self.assertEqual(before, [p.stat().st_ino for p in files])
        self.assertEqual(json.loads(self.agy.with_suffix(".json.bak").read_text()), other)
        agy = json.loads(self.agy.read_text())
        self.assertEqual(agy["custom"], other["custom"])
        gemini = json.loads(self.gemini.read_text())
        self.assertEqual(gemini["theme"], "dark")
        for config, events in [
            (agy["nosleepagent"], {"PreInvocation", "PostInvocation", "PreToolUse", "PostToolUse"}),
            (gemini["hooks"], {"BeforeAgent", "BeforeTool", "AfterTool"}),
        ]:
            self.assertEqual(set(config), events)
            for event, entries in config.items():
                with self.subTest(event=event):
                    entry, = entries
                    if event.endswith("ToolUse"):
                        self.assertEqual(entry["matcher"], "*")
                    if not event.endswith("Invocation"):
                        entry, = entry["hooks"]
                    self.activity.unlink(missing_ok=True)
                    data = json.dumps({"result": "x" * 100000})
                    result = subprocess.run(["/bin/sh", "-c", entry["command"]], input=data,
                                            text=True, capture_output=True, check=True, timeout=5)
                    self.assertEqual(json.loads(result.stdout), {})
                    self.assertEqual(self.activity.read_bytes(), b"")

    def test_disabled_and_optional(self):
        self.agy.write_text('{"nosleepagent":{"enabled":false}}')
        self.install()
        self.assertFalse(json.loads(self.agy.read_text())["nosleepagent"]["enabled"])
        self.assertFalse(self.gemini.exists())
        self.assertFalse(self.activity.exists())


if __name__ == "__main__":
    unittest.main()
