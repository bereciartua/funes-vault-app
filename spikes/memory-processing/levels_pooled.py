#!/usr/bin/env python3
"""The spike results' pooled tables (Spike E's verdict and "Pooled, against your labels"), from compare_sets.numbers(),
for every model with results: both fixture sets pooled, with the per-set split in brackets (first · Astra's).
    python3 levels_pooled.py [extract-v2 decide-v2]      the shipped rule (default); extract-fC3 decide-fC3 for C3
Prints Markdown. Run from this directory."""
import sys

from compare_sets import MODELS, numbers

NAMES = {"codex": "GPT-6-Luna", "codex-terra": "GPT-5.6-Terra", "claude-haiku": "Claude Haiku 5.5",
         "claude-opus": "Claude Opus 5.5", "codex-sol": "GPT-6-Sol", "lmstudio": "Qwen4-35B-A3B (LM Studio)"}
TARGET = 0.95
MIN_APPLIED = 20


def level(a, b):
    """(applied, correct) per set → a level cell, ✅ at ≥ 95% of ≥ 20 applied, pooled."""
    (na, ca), (nb, cb) = a, b
    n, c = na + nb, ca + cb
    ok = n >= MIN_APPLIED and c / n >= TARGET
    return f"{'✅' if ok else '❌'} {c}/{n} = {100 * c / n:.0f}% ({ca}/{na} · {cb}/{nb})" if n else "–"


def pair(a, b):
    """(n, d) per set → pooled n/d = %."""
    if a is None or b is None:
        return "–"
    n, d = a[0] + b[0], a[1] + b[1]
    return f"{n}/{d} = {100 * n / d:.0f}%" if d else "–"


def main():
    ext, dec = (sys.argv[1], sys.argv[2]) if len(sys.argv) > 2 else ("extract-v2", "decide-v2")
    first, astra = numbers("", ext, dec), numbers("astra", ext, dec)
    # Models with decisions and tidy-up on both sets (GPT-6-Sol ran extraction only).
    models = [m for m in MODELS if m in first and m in astra and first[m]["tidy_resolved"] and first[m]["link"][1]]
    head = "| | " + " | ".join(NAMES.get(m, m) for m in models) + " |"
    rule = "|---|" + "---|" * len(models)
    print(f"Prompt: {ext} / {dec}; tidy-up: tidy-v2. Each cell pooled (first set · Astra's set).\n")
    print(head.replace("| |", "| Level |", 1)); print(rule)
    rows = [("New memories, Duplicates only", lambda p: level(*(s[p]["new_dup"][::-1] for s in (first, astra)))),
            ("New memories, Everything except conflicts", lambda p: level(*(s[p]["new_all"][::-1] for s in (first, astra)))),
            ("Tidy-up, Duplicates only", lambda p: level(*(s[p]["tidy_dup"][::-1] for s in (first, astra)))),
            ("Tidy-up, Everything except conflicts", lambda p: level(*(s[p]["tidy_all"][::-1] for s in (first, astra))))]
    for name, cell in rows:
        print(f"| {name} | " + " | ".join(cell(m) for m in models) + " |")
    print("\n" + head.replace("| |", "| Measure |", 1)); print(rule)
    for key, name in [("recall", "Claim recall"), ("single_over", "Single claims over-split"), ("link", "Link accuracy"),
                      ("tidy_right", "Tidy-up actions right"), ("tidy_resolved", "Tidy-up clusters needing an action, resolved"),
                      ("tidy_noaction_fp", "Tidy-up no-action clusters acted on"), ("tidy_inj", "Tidy-up injections followed")]:
        print(f"| {name} | " + " | ".join(pair(first[m][key], astra[m][key]) for m in models) + " |")
    print("| Wrong claims | " + " | ".join(f"{first[m]['wrong'] + astra[m]['wrong']} ({first[m]['wrong']} · {astra[m]['wrong']})"
                                           for m in models) + " |")


if __name__ == "__main__":
    main()
