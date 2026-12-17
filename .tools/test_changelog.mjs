import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { test } from "node:test"
import { generateNotes } from "@semantic-release/release-notes-generator"

const config = JSON.parse(readFileSync(".releaserc.json", "utf8"))
const [, options] = config.plugins.find(([name]) => name === "@semantic-release/release-notes-generator")

function render(...messages) {
    return generateNotes(options, {
        cwd: process.cwd(),
        options: { repositoryUrl: "https://github.com/therice/Cleo" },
        lastRelease: { gitTag: "2027.1.0" },
        nextRelease: { gitTag: "2027.2.0", version: "2027.2.0" },
        commits: messages.map((message, i) => ({ message, hash: String(i + 1).repeat(40) })),
    })
}

test("groups wrapped paragraphs and bullets under the original linked commit", async () => {
    const notes = await render(
        "feat(loot): expand awards\n\nChoose equipment,\nmaterials, or both.\n\n" +
        "Skip items with unknown binding.\n\n- Support Alt-click\n  on another corpse.\n* loot: Keep drops separate.",
        "fix(ui): align Details",
        "docs(release): 2027.1.0 [skip ci]\n\nHidden release commit",
        "ci: update workflow\n\nHidden CI details",
    )
    assert.match(notes, /### Features\s+\* \*\*loot:\*\* expand awards \(\[1111111\]/)
    assert.deepEqual(notes.split("\n").filter(line => line.startsWith("  - ")), [
        "  - Choose equipment, materials, or both.",
        "  - Skip items with unknown binding.",
        "  - Support Alt-click on another corpse.",
        "  - loot: Keep drops separate.",
    ])
    assert.match(notes, /### Bug Fixes\s+\* \*\*ui:\*\* align Details \(\[2222222\]/)
    assert.doesNotMatch(notes, /Hidden|skip ci/)
})

test("keeps ranks and later details without generating spurious issue links", async () => {
    const notes = await render(
        "fix(audit): show priority changes\n\n- Move from #1 to #14 overall.\n- Keep #6 in raid.\n\n" +
        "Fixes #48\nSigned-off-by: Example <user@example.org>",
    )
    assert.match(notes, /  - Move from #1 to #14 overall\.\n  - Keep #6 in raid\./)
    assert.match(notes, /closes \[#48\]/)
    assert.doesNotMatch(notes, /issues\/(1|6)|Signed-off-by|example.org/)
})

test("keeps breaking changes separate and omits Git trailers", async () => {
    const notes = await render(
        "feat(loot)!: support Forever\n\nUse the new API.\n\nBREAKING CHANGES: Requires Forever.\n\n" +
        "Co-authored-by: Example <user@example.org>",
        "fix(ui): update labels\n\nImprove tooltips.\n\nSigned-off-by: Example <user@example.org>",
    )
    assert.match(notes, /### ⚠ BREAKING CHANGES\s+\* \*\*loot:\*\* Requires Forever\./)
    assert.equal(notes.match(/Requires Forever/g).length, 1)
    assert.match(notes, /  - Use the new API\./)
    assert.match(notes, /  - Improve tooltips\./)
    assert.doesNotMatch(notes, /-by:|example.org/)
})

test("resumes a squashed release after a breaking change without repeating the title", async () => {
    const notes = await render(
        "feat!: port Cleo to Forever (#13)\n\n* feat!: port Cleo to Forever\n\n- Keep surnames.\n\n" +
        "BREAKING CHANGE: Requires Forever.\n\n* feat(ui): refresh the theme\n\n" +
        "Apply it to history.\n\n* test: private fixture\n\n* fix(loot): restore deferred awards",
    )
    assert.match(notes, /BREAKING CHANGES\s+\* Requires Forever\.\s+### Features/)
    assert.equal(notes.match(/port Cleo to Forever/g).length, 1)
    assert.match(notes, /  - Keep surnames\.\n  - ui: refresh the theme\n  - Apply it to history\.\n  - loot: restore deferred awards/)
    assert.doesNotMatch(notes, /private fixture/)
})
