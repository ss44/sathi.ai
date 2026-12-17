"""Exercise the same isolated reader command as PersonalFiles.qml."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


READER = Path(__file__).resolve().parents[1] / "personal_agents.py"
DOCUMENT = """---
name: chart
description: >-
  Explain
  a chart
allowed-tools: Bash
---
Private chart instructions.
"""


class PersonalFilesTest(unittest.TestCase):
    def setUp(self):
        home = tempfile.TemporaryDirectory()
        self.addCleanup(home.cleanup)
        self.home = Path(home.name)
        self.root = self.home / ".agents"
        self.skills = self.root / "skills"
        self.skills.mkdir(parents=True)

    def read(self, action="send", key=""):
        return json.loads(subprocess.check_output(
            [sys.executable, "-I", "-S", READER, action, key],
            env={"HOME": str(self.home)}, timeout=3))

    def install(self, name, content=DOCUMENT):
        folder = self.skills / name
        folder.mkdir()
        path = folder / "SKILL.md"
        path.write_text(content)
        return path

    def test_instruction_precedence_and_reload(self):
        self.assertEqual(self.read(), {"preferences": ""})
        (self.root / "agent.md").write_text("fallback")
        self.assertEqual(self.read(), {"preferences": "fallback"})
        primary = self.root / "AGENTS.md"
        primary.write_text("primary")
        self.assertEqual(self.read(), {"preferences": "primary"})
        primary.write_text("changed")
        self.assertEqual(self.read(), {"preferences": "changed"})

    def test_discovery_and_selected_file_only(self):
        self.install("chart")
        self.install("other", DOCUMENT.replace("chart", "other"))
        (self.root / "AGENTS.md").write_text("personal")
        (self.skills / "chart" / "extra.md").write_text("do not send")
        items = self.read("list")["skills"]
        self.assertEqual(items[0], {"id": "chart", "name": "chart", "description": "Explain a chart"})
        self.assertEqual(len(items), 2)
        self.assertNotIn("Private", str(items))
        self.assertEqual(self.read(key="chart"), {
            "preferences": "personal", "skill": dict(items[0], document=DOCUMENT)})
        self.assertEqual(self.read(), {"preferences": "personal"})

    def test_missing_malformed_and_non_regular(self):
        self.assertEqual(self.read("list"), {"skills": []})
        (self.skills / "missing").mkdir()
        for index, invalid in enumerate([
            "", "no header", "---\nname: partial", "---\n---\nTask",
            "---\nname: x\ndescription: []\n---\nTask",
            "---\nname: x\ndescription: short\n---\n",
            DOCUMENT.replace("chart", "../bad"), DOCUMENT + "\0", "x" * 300000,
        ]):
            self.install(str(index), invalid)
        self.install("binary").write_bytes(b"\xff")
        (self.skills / "fifo").mkdir()
        os.mkfifo(self.skills / "fifo" / "SKILL.md")
        (self.root / "AGENTS.md").mkdir()
        self.install("chart")
        self.assertEqual([s["name"] for s in self.read("list")["skills"]], ["chart"])
        self.assertEqual(self.read(key="chart")["skill"]["document"], DOCUMENT)
        self.assertEqual(self.read(key="missing"), {"preferences": ""})

    def test_reject_escape_and_recheck_selection(self):
        outside = self.home / "SKILL.md"
        outside.write_text(DOCUMENT)
        (self.root / "AGENTS.md").symlink_to(outside)
        self.assertEqual(self.read(), {"preferences": ""})
        path = self.install("chart")
        self.assertEqual(len(self.read("list")["skills"]), 1)
        path.unlink()
        path.symlink_to(outside)
        (self.skills / "linked").symlink_to(self.home)
        self.assertEqual(self.read("list"), {"skills": []})
        for key in ["chart", "linked", "../..", ".", "..", str(self.home), "x/../chart"]:
            self.assertNotIn("skill", self.read(key=key))

    def test_reject_symlinked_roots(self):
        self.install("chart")
        self.skills.rename(self.home / "external")
        self.skills.symlink_to(self.home / "external")
        self.assertNotIn("skill", self.read(key="chart"))
        self.assertFalse(self.read("list").get("skills"))
        (self.root / "AGENTS.md").write_text("outside")
        self.root.rename(self.home / "elsewhere")
        self.root.symlink_to(self.home / "elsewhere")
        self.assertFalse(self.read().get("preferences"))


if __name__ == "__main__":
    unittest.main()
