#!/usr/bin/env python3

import argparse
from pathlib import Path
import re

import mistune


VERSION_HEADING = r"\d+\.\d+\.\d+(?:-[\w.-]+)?(?: \(\d{4}-\d{2}-\d{2}\))?"
LUA_HEADER = re.compile(r"^AddOn\.Changelog = \[(=+)\[\n", re.MULTILINE)


def plain_text(node):
    if "children" in node:
        return "".join(plain_text(child) for child in node["children"])
    return node.get("text", " " if node["type"] in ("linebreak", "softbreak") else "")


def list_entries(block, breaking=False, depth=0):
    prefix = "  " * depth + ("- " if depth else "* ")
    if breaking and not depth:
        prefix += "Breaking change — "
    for item in block["children"]:
        paragraphs = (
            plain_text(child)
            for child in item["children"]
            if child["type"] in ("block_text", "paragraph")
        )
        entry = " ".join(" ".join(paragraphs).split())
        if entry:
            yield prefix + entry
        for child in item["children"]:
            if child["type"] == "list":
                yield from list_entries(child, depth=depth + 1)


def render_release(markdown):
    heading, entries = None, []
    breaking = False
    for block in mistune.create_markdown(renderer="ast")(markdown):
        if block["type"] == "heading":
            title = plain_text(block).strip()
            if re.fullmatch(VERSION_HEADING, title):
                if heading:
                    break
                heading = title
            breaking = title.upper().endswith(("BREAKING CHANGE", "BREAKING CHANGES"))
        elif heading and block["type"] == "list":
            entries.extend(list_entries(block, breaking))

    if not heading or not entries:
        raise ValueError("The latest release has no changelog entries")
    return heading.split()[0], "\n".join([heading, *entries]) + "\n\n"


def process(input_file, output_file):
    version, release = render_release(input_file.read_text(encoding="utf-8"))
    source = output_file.read_text(encoding="utf-8")
    header = LUA_HEADER.search(source)
    if not header:
        raise ValueError(f"Could not find the changelog in {output_file}")
    delimiter = header.group(1)
    history, terminator, suffix = source[header.end():].rpartition(f"]{delimiter}]")
    if not terminator:
        raise ValueError(f"Could not find the changelog in {output_file}")

    # A retry may start from a release commit written before its tag reached GitHub.
    sections = re.split(rf"(?m)(?=^{VERSION_HEADING}$)", history)
    other_releases = "".join(
        section for section in sections if not section.startswith((f"{version} ", f"{version}\n"))
    )
    # A commit may itself mention a Lua long-string delimiter.
    content = release + other_releases
    while f"]{delimiter}]" in content:
        delimiter += "="
    output_file.write_text(
        source[:header.start()] + f"AddOn.Changelog = [{delimiter}[\n{content}]{delimiter}]" + suffix,
        encoding="utf-8",
    )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("-i", type=Path, required=True)
    parser.add_argument("-o", type=Path, required=True)
    args = parser.parse_args()
    try:
        process(args.i, args.o)
    except ValueError as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
