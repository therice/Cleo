from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from relnotes import process


class ReleaseNotesTest(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.markdown = Path(directory.name) / "CHANGELOG.md"
        self.lua = Path(directory.name) / "Changelog.lua"
        self.original = (
            "local _, AddOn = ...\n"
            "AddOn.Changelog = [=[\n"
            "2027.0.1 (2026-12-06)\n* Superseded notes\n\n"
            "2027.0.1 (2026-12-06)\n* Duplicate notes\n\n"
            "2027.0.0 (2026-12-05)\n* Earlier notes\n\n"
            "2021.1.0\n* Initial release\n]=]"
        )
        self.lua.write_text(self.original, encoding="utf-8")

    def test_retry_replaces_stale_entries_and_keeps_other_versions(self):
        self.markdown.write_text(
            "## [2027.0.1](https://example.test/compare) (2026-12-07)\n\n"
            "### Bug Fixes\n\n"
            "* **forever:** Fix `GetInfoText` ([7c3ad4e](https://example.test/commit))\n\n"
            "### ⚠ BREAKING CHANGES\n\n"
            "* Use the native\n  Forever client API.\n\n"
            "## 2027.0.0 (2026-12-05)\n\n* Ignore previous notes in the input.\n",
            encoding="utf-8",
        )

        process(self.markdown, self.lua)
        updated = self.lua.read_text(encoding="utf-8")
        self.assertEqual(
            updated,
            "local _, AddOn = ...\n"
            "AddOn.Changelog = [=[\n"
            "2027.0.1 (2026-12-07)\n"
            "* forever: Fix GetInfoText (7c3ad4e)\n"
            "* Breaking change — Use the native Forever client API.\n\n"
            "2027.0.0 (2026-12-05)\n* Earlier notes\n\n"
            "2021.1.0\n* Initial release\n]=]",
        )

        process(self.markdown, self.lua)
        self.assertEqual(self.lua.read_text(encoding="utf-8"), updated)

    def test_empty_latest_release_is_rejected(self):
        self.markdown.write_text(
            "## 2027.0.1 (2026-12-07)\n\n## 2027.0.0\n\n* Earlier notes\n", encoding="utf-8"
        )

        with self.assertRaisesRegex(ValueError, "no changelog entries"):
            process(self.markdown, self.lua)
        self.assertEqual(self.lua.read_text(encoding="utf-8"), self.original)
