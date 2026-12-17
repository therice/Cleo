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

    def test_commit_details_stay_with_their_subject_across_retries(self):
        self.markdown.write_text(
            "## 2027.0.2 (2026-12-08)\n\n### Features\n\n"
            "* **loot:** Expand awards ([1234567](https://example.test/commit))\n"
            "  - Select **Equipment** and Materials.\n"
            "  - Show priority #1 to #6 in raid\n    and #1 to #14 overall.\n"
            "* **ui:** Align Details\n\n"
            "## 2027.0.1 (2026-12-07)\n\n* Older subject\n  - Older detail\n",
            encoding="utf-8",
        )
        process(self.markdown, self.lua)
        process(self.markdown, self.lua)
        expected = (
            "2027.0.2 (2026-12-08)\n"
            "* loot: Expand awards (1234567)\n"
            "  - Select Equipment and Materials.\n"
            "  - Show priority #1 to #6 in raid and #1 to #14 overall.\n"
            "* ui: Align Details\n\n"
        )
        self.assertEqual(
            self.lua.read_text(encoding="utf-8"), self.original.replace("2027.0.1", expected + "2027.0.1", 1)
        )

    def test_lua_examples_cannot_end_the_changelog_string(self):
        self.markdown.write_text(
            "## 2027.0.2\n\n* Update the parser\n  - Handle `]=]` inside notes.\n",
            encoding="utf-8",
        )
        process(self.markdown, self.lua)
        updated = self.lua.read_text(encoding="utf-8")
        self.assertIn("AddOn.Changelog = [==[\n", updated)
        self.assertIn("  - Handle ]=] inside notes.", updated)
        self.assertTrue(updated.endswith("]==]"))
        process(self.markdown, self.lua)
        self.assertEqual(self.lua.read_text(encoding="utf-8"), updated)

    def test_empty_latest_release_is_rejected(self):
        self.markdown.write_text(
            "## 2027.0.1 (2026-12-07)\n\n## 2027.0.0\n\n* Earlier notes\n", encoding="utf-8"
        )

        with self.assertRaisesRegex(ValueError, "no changelog entries"):
            process(self.markdown, self.lua)
        self.assertEqual(self.lua.read_text(encoding="utf-8"), self.original)
