#!/usr/bin/env python3
"""Check relative links and in-page anchors in Markdown files.

Usage: python3 tests/docs/check_links.py [root]

- Checks links of the form [text](path), [text](path#anchor), and [text](#anchor).
- Skips http(s), mailto, and links inside fenced code blocks or inline code.
- Skips docs/archive/ (read-only copies of older drafts).
- Anchors follow GitHub's heading slug rules.
Exit code is 1 if any link is broken.
"""
import re
import sys
from pathlib import Path

SKIP_DIRS = {".git", "node_modules", ".venv", "docs/archive"}
LINK_RE = re.compile(r"(?<!\!)\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
HEADING_RE = re.compile(r"^(#{1,6})\s+(.*?)\s*#*\s*$")
FENCE_RE = re.compile(r"^\s*(```|~~~)")


def slugify(text: str) -> str:
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", text)  # [t](u) -> t
    text = text.replace("`", "")
    text = re.sub(r"[*_]{1,3}(\S.*?\S|\S)[*_]{1,3}", r"\1", text)
    text = text.strip().lower()
    out = []
    for ch in text:
        if ch.isalnum() or ch in "-_":
            out.append(ch)
        elif ch == " ":
            out.append("-")
    return "".join(out)


def iter_markdown(root: Path):
    for path in sorted(root.rglob("*.md")):
        rel = path.relative_to(root).as_posix()
        if any(rel == d or rel.startswith(d + "/") or f"/{d}/" in f"/{rel}" for d in SKIP_DIRS):
            continue
        yield path


def parse(path: Path):
    """Return (anchors, links) where links are (line_no, target)."""
    anchors, links, seen = set(), [], {}
    in_fence = False
    for no, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if FENCE_RE.match(line):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        m = HEADING_RE.match(line)
        if m:
            slug = slugify(m.group(2))
            n = seen.get(slug, 0)
            seen[slug] = n + 1
            anchors.add(slug if n == 0 else f"{slug}-{n}")
        no_code = re.sub(r"`[^`]*`", "", line)
        for lm in LINK_RE.finditer(no_code):
            links.append((no, lm.group(1)))
    return anchors, links


def main() -> int:
    root = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    parsed = {p: parse(p) for p in iter_markdown(root)}
    errors = []
    for path, (_, links) in parsed.items():
        for no, target in links:
            if re.match(r"^(https?:|mailto:)", target):
                continue
            file_part, _, frag = target.partition("#")
            dest = path if not file_part else (path.parent / file_part).resolve()
            where = f"{path.relative_to(root)}:{no}"
            if not dest.exists():
                errors.append(f"{where}: file tidak ada: {target}")
                continue
            if frag and dest.suffix == ".md":
                if dest not in parsed:
                    parsed[dest] = parse(dest)
                if frag.lower() not in parsed[dest][0]:
                    errors.append(f"{where}: anchor tidak ada: {target}")
    if errors:
        print("\n".join(errors))
        print(f"\n{len(errors)} tautan rusak")
        return 1
    print(f"OK: {len(parsed)} berkas Markdown diperiksa, semua tautan relatif valid")
    return 0


if __name__ == "__main__":
    sys.exit(main())
