const conventionalCommits = require("conventional-changelog-conventionalcommits")

// Keep the normal Conventional Commits sections, links and breaking change notes.
const types = [
    { type: "docs", scope: "release", hidden: true },
    { type: "feat", section: "Features" },
    { type: "fix", section: "Bug Fixes" },
    { type: "breaking", section: "Breaking Changes" },
    { type: "perf", section: "Performance Improvements" },
    { type: "revert", section: "Reverts" },
    { type: "refactor", section: "Refactoring" },
    { type: "style", section: "Styles" },
    { type: "docs", section: "Documentation" },
    { type: "chore", section: "Maintenance" },
]

const trailer = /^(?:[\w-]+-by|Change-Id|Release-As|Refs?|See-also):\s/i
const footer = /^(?:BREAKING[ -]CHANGES?:|(?:close[sd]?|fix(?:es|ed)?|resolve[sd]?)[:\s]+(?:[\w.-]+\/[\w.-]+)?#\d+|This reverts commit )/i
const squashTypes = new Set([...types.map(t => t.type), "test", "ci", "build"])

function squashHeader(line) {
    const match = /^\* ([a-z]+)(?:\(([^)]+)\))?!?: (.+)$/.exec(line)
    if (match && squashTypes.has(match[1])) return match
}

// Each body paragraph or list item becomes a child of the linked subject.
// Keep wrapped lines together and leave Git trailers out of player-facing notes.
function detailsFor(commit) {
    // The parser treats priority numbers like #14 as the start of a footer.
    // Read the original lines so a rank never truncates the rest of the notes.
    const lines = commit.message.trim().split(/\r?\n/).slice(1)
    const details = []
    let current = "", inFooter = false
    function flush() {
        if (current && current !== commit.subject && current !== commit.header) details.push(current)
        current = ""
    }
    for (const line of lines) {
        const text = line.trim()
        // A GitHub squash can contain another commit after a breaking change.
        const squashed = squashHeader(line)
        if (squashed) {
            flush()
            const [, type, scope, subject] = squashed
            const section = types.find(t => t.type === type && (!t.scope || t.scope === scope))
            inFooter = !section || !!section.hidden
            if (!inFooter && line.slice(2) !== commit.header.replace(/ \(#\d+\)$/, "")) {
                details.push(scope ? scope + ": " + subject : subject)
            }
            continue
        }
        if (trailer.test(text) || footer.test(text)) inFooter = true
        if (inFooter) continue
        const bullet = /^(?:[-*+]|\d+[.)])\s+/.exec(text)
        if (!text || bullet) flush()
        if (text) current += (current ? " " : "") + (bullet ? text.slice(bullet[0].length) : text)
    }
    flush()
    return details
}

module.exports = async () => {
    const preset = await conventionalCommits({ types })
    preset.parserOpts.noteKeywords.push("BREAKING CHANGES")
    const { writerOpts } = preset
    const transform = writerOpts.transform
    writerOpts.transform = (commit, context) => {
        const entry = transform(commit, context)
        if (!entry) return
        entry.details = detailsFor(entry)
        // Keep explicit issue closures, without marking player ranks as closed issues.
        const ranks = new Set(entry.details.join(" ").match(/#\d+\b/g))
        entry.references = entry.references.filter(ref => ref.action || !ranks.has(ref.prefix + ref.issue))
        for (const note of entry.notes) {
            const lines = note.text.split(/\r?\n/)
            const end = lines.findIndex(line => trailer.test(line) || squashHeader(line))
            if (end >= 0) note.text = lines.slice(0, end).join("\n").trim()
        }
        return entry
    }
    writerOpts.commitPartial += "{{#each details}}\n  - {{this}}\n{{/each}}\n"
    return preset
}
