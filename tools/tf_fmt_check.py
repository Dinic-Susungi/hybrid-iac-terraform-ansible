#!/usr/bin/env python3
"""Offline approximation of `terraform fmt -check` for this repo's HCL style.

Checks what fmt would change in the shapes used here:
  * 2-space indentation that follows brace/bracket/paren nesting
  * "=" aligned across runs of consecutive single-line attributes
    (a blank line, comment, block or multi-line value ends a run)
  * no trailing whitespace, no tabs, exactly one final newline

`terraform fmt -check -recursive` in CI remains the source of truth; this
script exists so the files can be checked on machines without Terraform.

Usage: python tools/tf_fmt_check.py [--fix] [paths...]
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ATTR = re.compile(r"^(?P<indent>\s*)(?P<key>\"[^\"]+\"|[A-Za-z_][A-Za-z0-9_-]*)(?P<pad>\s*)=(?![=>])\s*(?P<val>.*)$")
OPENERS, CLOSERS = "{[(", "}])"


def strip_strings(line: str) -> str:
    """Remove string literals and trailing comments so brackets can be counted."""
    out, i, in_str = [], 0, False
    while i < len(line):
        c = line[i]
        if in_str:
            if c == "\\":
                i += 2
                continue
            if c == '"':
                in_str = False
        elif c == '"':
            in_str = True
        elif c == "#" or line.startswith("//", i):
            break
        else:
            out.append(c)
        i += 1
    return "".join(out)


def depth_delta(code: str) -> tuple[int, int]:
    """(net change, leading closers) for a line."""
    lead = len(code) - len(code.lstrip(CLOSERS + " "))
    leading_closers = sum(1 for ch in code[:lead] if ch in CLOSERS)
    net = sum(1 for ch in code if ch in OPENERS) - sum(1 for ch in code if ch in CLOSERS)
    return net, leading_closers


def format_text(text: str) -> str:
    lines = [ln.rstrip() for ln in text.replace("\t", "  ").split("\n")]
    while lines and lines[-1] == "":
        lines.pop()

    # 1. indentation
    depth, heredoc, fixed = 0, None, []
    for ln in lines:
        if heredoc:
            fixed.append(ln)
            if ln.strip() == heredoc:
                heredoc = None
            continue
        code = strip_strings(ln.strip())
        net, leading = depth_delta(code)
        # hclwrite indents one level per *line* that opens brackets, however
        # many it opens: `type = map(object({` -> +1, `}))` -> -1.
        indent = max(depth - (1 if leading else 0), 0)
        fixed.append(("  " * indent + ln.strip()) if ln.strip() else "")
        depth += (net > 0) - (net < 0)
        m = re.search(r"<<-?([A-Z_]+)\s*$", ln)
        if m:
            heredoc = m.group(1)

    # 2. alignment of single-line attribute runs at the same indent
    def single_line_attr(ln: str):
        m = ATTR.match(ln)
        if not m:
            return None
        net, _ = depth_delta(strip_strings(m.group("val")))
        return m if net == 0 else None

    out, i = [], 0
    while i < len(fixed):
        m = single_line_attr(fixed[i])
        if not m:
            out.append(fixed[i])
            i += 1
            continue
        run = [m]
        j = i + 1
        while j < len(fixed):
            n = single_line_attr(fixed[j])
            if not n or n.group("indent") != m.group("indent"):
                break
            run.append(n)
            j += 1
        width = max(len(r.group("key")) for r in run)
        for r in run:
            out.append(f"{r.group('indent')}{r.group('key').ljust(width)} = {r.group('val')}".rstrip())
        i = j
    return "\n".join(out) + "\n"


def main(argv: list[str]) -> int:
    fix = "--fix" in argv
    roots = [Path(a) for a in argv[1:] if a != "--fix"] or [Path("terraform")]
    files = sorted(p for r in roots for p in (r.rglob("*.tf") if r.is_dir() else [r]))
    bad = 0
    for f in files:
        original = f.read_text(encoding="utf-8")
        formatted = format_text(original)
        if formatted != original:
            bad += 1
            if fix:
                f.write_text(formatted, encoding="utf-8", newline="\n")
                print(f"fixed  {f}")
            else:
                print(f"would reformat {f}")
    print(f"{len(files)} files checked, {bad} {'fixed' if fix else 'need formatting'}")
    return 1 if bad and not fix else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
