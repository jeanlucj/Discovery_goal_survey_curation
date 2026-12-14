#!/usr/bin/env python3
"""Discovery Goal triage diff for the USDA-ARS Wheat Discovery Goals survey.

Compares the current curated long-format file (output/SpecificObjectives
Long.csv, written by CurateNames.R) with the most recent triaged baseline
(output/baseline/SpecificObjectives Long_YYYYMMDD.csv), carries over the triage
of unchanged goals, and writes a diff of how the previously Very Broad goals
(and any new goals) now stand.

Subcommands
  annotate  Add triage columns to a Long csv from a filled triage file
            (used once, to triage a baseline that has no triage columns yet).
  prepare   Match current rows to the baseline; write a worklist of changed and
            new goals whose rubric items must be scored.
  finalize  Combine carried-over calls with the scored worklist; write the new
            dated baseline and the diff csv.

Matching
  Rows are matched on (email, setNumber). Goal text is compared after collapsing
  whitespace, so edits that only change spacing count as unchanged. If a
  respondent's goals were renumbered, a current goal whose text exactly matches
  an unused baseline goal from the same email is treated as unchanged.

Triage rule (white box)
  Each goal is scored 0/1 on five rubric items (Discovery_goal_grouping_methods.docx,
  Table 2):
    r1_target       names a specific pest, disease, gene, trait or process
    r2_material     names specific germplasm, population, species or system
    r3_deliverable  names a concrete product (markers, lines, database, model, protocol)
    r4_bounded      scope can be completed in five years (not "any", "all", "full spectrum")
    r5_actionable   phrased as a goal, not a question, a need, or "continue..."
  triageScore = sum of items.
  veryBroad   = triageScore <= 2  OR  (r1_target == 0 AND r2_material == 0).
  Blank goals are scored 0 on every item and are always veryBroad.
"""
import argparse
import csv
import datetime as dt
import os
import re
import sys
from collections import Counter, defaultdict

RUBRIC = ["r1_target", "r2_material", "r3_deliverable", "r4_bounded", "r5_actionable"]
FAIL_TEXT = {
    "r1_target": "no specific target",
    "r2_material": "no specific material/system",
    "r3_deliverable": "no concrete product",
    "r4_bounded": "scope not bounded to 5 yr",
    "r5_actionable": "not phrased as an actionable goal",
}
TRIAGE_COLS = ["veryBroad", "triageScore", "triageNote"] + RUBRIC
CATEGORIES = ["Changed and good now", "Changed and still very broad", "Unchanged",
              "New and good", "New and very broad"]


def norm(text):
    return re.sub(r"\s+", " ", text or "").strip()


def key(row):
    return (row["email"].strip().lower(), str(row["setNumber"]).strip())


def read_csv(path):
    with open(path, encoding="utf-8-sig", newline="") as f:
        rd = csv.DictReader(f)
        rows = list(rd)
        fields = list(rd.fieldnames)
    dups = [k for k, n in Counter(key(r) for r in rows).items() if n > 1]
    if dups:
        sys.exit(f"ERROR: duplicate (email, setNumber) in {path}: {dups}")
    return fields, rows


def write_csv(path, fields, rows):
    with open(path, "w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fields, lineterminator="\n", extrasaction="ignore")
        w.writeheader()
        w.writerows(rows)


def score(items, note, text):
    """Apply the rubric rule. items: dict of RUBRIC -> 0/1."""
    if not norm(text):
        items = {k: 0 for k in RUBRIC}
        note = note or "blank entry"
    vals = {}
    for k in RUBRIC:
        v = str(items.get(k, "")).strip()
        if v not in ("0", "1"):
            raise ValueError(f"rubric item {k} must be 0 or 1, got {v!r}")
        vals[k] = int(v)
    total = sum(vals.values())
    very_broad = total <= 2 or (vals["r1_target"] == 0 and vals["r2_material"] == 0)
    parts = ([norm(note)] if norm(note) else []) + [FAIL_TEXT[k] for k in RUBRIC if vals[k] == 0]
    out = {"veryBroad": "TRUE" if very_broad else "FALSE",
           "triageScore": str(total), "triageNote": "; ".join(parts)}
    out.update({k: str(vals[k]) for k in RUBRIC})
    return out


def base_fields(fields):
    return [f for f in fields if f not in TRIAGE_COLS]


def match(base_rows, cur_rows):
    by_key = {key(b): b for b in base_rows}
    by_email = defaultdict(list)
    for b in base_rows:
        by_email[key(b)[0]].append(b)
    used = set()
    out = []
    for c in cur_rows:  # pass 1: same key, same text
        b = by_key.get(key(c))
        if b is not None and norm(b["discoveryGoal"]) == norm(c["discoveryGoal"]):
            out.append([c, "unchanged", b])
            used.add(key(b))
        else:
            out.append([c, None, None])
    for m in out:  # pass 2: same email, same text, renumbered
        if m[1]:
            continue
        for b in by_email.get(key(m[0])[0], []):
            if key(b) not in used and norm(b["discoveryGoal"]) == norm(m[0]["discoveryGoal"]):
                m[1], m[2] = "unchanged", b
                used.add(key(b))
                break
    for m in out:  # pass 3: same key, text changed; else new
        if m[1]:
            continue
        b = by_key.get(key(m[0]))
        if b is not None and key(b) not in used:
            m[1], m[2] = "changed", b
            used.add(key(b))
        else:
            m[1] = "new"
    removed = [b for b in base_rows if key(b) not in used]
    return out, removed


def require_triaged(fields, path):
    missing = [c for c in TRIAGE_COLS if c not in fields]
    if missing:
        sys.exit(f"ERROR: {path} has no triage columns ({missing}). Triage it first "
                 "with the 'annotate' subcommand.")


def load_scores(path):
    _, rows = read_csv(path)
    return {key(r): r for r in rows}


# ---------------------------------------------------------------- annotate
def cmd_annotate(a):
    fields, rows = read_csv(a.input)
    scores = load_scores(a.triage)
    out = []
    for r in rows:
        s = scores.get(key(r))
        if s is None and norm(r["discoveryGoal"]):
            sys.exit(f"ERROR: no rubric scores for {key(r)} in {a.triage}")
        r = {f: r[f] for f in base_fields(fields)}
        r.update(score(s or {}, (s or {}).get("note", ""), r["discoveryGoal"]))
        out.append(r)
    write_csv(a.out or a.input, base_fields(fields) + TRIAGE_COLS, out)
    n = sum(r["veryBroad"] == "TRUE" for r in out)
    print(f"Annotated {len(out)} rows; {n} very broad -> {a.out or a.input}")


# ----------------------------------------------------------------- prepare
def cmd_prepare(a):
    bfields, base = read_csv(a.baseline)
    require_triaged(bfields, a.baseline)
    _, cur = read_csv(a.current)
    matched, removed = match(base, cur)
    work = []
    for c, status, b in matched:
        if status == "unchanged":
            continue
        work.append({
            "status": status, "email": c["email"], "setNumber": c["setNumber"],
            "name": c["name"], "strategicOutcome": c.get("strategicOutcome", ""),
            "oldVeryBroad": b["veryBroad"] if b else "",
            "oldTriageNote": b["triageNote"] if b else "",
            "oldDiscoveryGoal": b["discoveryGoal"] if b else "",
            "discoveryGoal": c["discoveryGoal"],
            **{k: "" for k in RUBRIC}, "note": "",
        })
    cols = ["status", "email", "setNumber", "name", "strategicOutcome", "oldVeryBroad",
            "oldTriageNote", "oldDiscoveryGoal", "discoveryGoal"] + RUBRIC + ["note"]
    write_csv(a.worklist, cols, work)
    st = Counter(m[1] for m in matched)
    print(f"Baseline rows: {len(base)}   Current rows: {len(cur)}")
    print(f"Unchanged: {st['unchanged']}   Changed: {st['changed']}   New: {st['new']}   "
          f"Removed from current: {len(removed)}")
    for b in removed:
        print(f"  REMOVED: {b['name']} set {b['setNumber']} (veryBroad={b['veryBroad']})")
    print(f"Worklist ({len(work)} rows to score) -> {a.worklist}")


# ---------------------------------------------------------------- finalize
def cmd_finalize(a):
    bfields, base = read_csv(a.baseline)
    require_triaged(bfields, a.baseline)
    cfields, cur = read_csv(a.current)
    scores = load_scores(a.worklist)
    matched, removed = match(base, cur)
    date = a.date or dt.date.today().strftime("%Y%m%d")
    outdir = a.outdir or os.path.dirname(os.path.abspath(a.baseline))
    keep = base_fields(cfields)

    new_base, diff, good_changed = [], [], []
    for c, status, b in matched:
        row = {f: c[f] for f in keep}
        if status == "unchanged":
            row.update({k: b[k] for k in TRIAGE_COLS})
        else:
            s = scores.get(key(c))
            if s is None or (norm(s.get("discoveryGoal", "")) and
                             norm(s["discoveryGoal"]) != norm(c["discoveryGoal"])):
                sys.exit(f"ERROR: worklist has no current scores for {key(c)}; rerun prepare")
            row.update(score(s, s.get("note", ""), c["discoveryGoal"]))
        new_base.append(row)

        was_broad = b is not None and b["veryBroad"] == "TRUE"
        now_broad = row["veryBroad"] == "TRUE"
        if status == "unchanged" and was_broad:
            cat = "Unchanged"
        elif status == "changed" and was_broad:
            cat = "Changed and still very broad" if now_broad else "Changed and good now"
        elif status == "new":
            cat = "New and very broad" if now_broad else "New and good"
        else:
            if status == "changed":
                good_changed.append((c, row))
            continue
        diff.append({
            "category": cat, "name": c["name"], "email": c["email"],
            "setNumber": c["setNumber"], "researchUnit": c.get("researchUnit", ""),
            "strategicOutcome": c.get("strategicOutcome", ""),
            "marketClass": c.get("marketClass", ""),
            "oldVeryBroad": b["veryBroad"] if b else "",
            "newVeryBroad": row["veryBroad"], "triageScore": row["triageScore"],
            "triageNote": row["triageNote"],
            "oldDiscoveryGoal": b["discoveryGoal"] if b else "",
            "newDiscoveryGoal": c["discoveryGoal"],
        })
    diff.sort(key=lambda d: (CATEGORIES.index(d["category"]), d["name"], int(d["setNumber"] or 0)))

    base_path = os.path.join(outdir, f"SpecificObjectives Long_{date}.csv")
    diff_path = os.path.join(outdir, f"SpecificObjectives_Diff_{date}.csv")
    if os.path.abspath(base_path) == os.path.abspath(a.baseline):
        sys.exit("ERROR: new baseline would overwrite the baseline being compared; "
                 "pick an earlier baseline or another date")
    write_csv(base_path, keep + TRIAGE_COLS, new_base)
    dcols = ["category", "name", "email", "setNumber", "researchUnit", "strategicOutcome",
             "marketClass", "oldVeryBroad", "newVeryBroad", "triageScore", "triageNote",
             "oldDiscoveryGoal", "newDiscoveryGoal"]
    write_csv(diff_path, dcols, diff)

    cnt = Counter(d["category"] for d in diff)
    print(f"New baseline: {len(new_base)} rows, "
          f"{sum(r['veryBroad'] == 'TRUE' for r in new_base)} very broad -> {base_path}")
    print(f"Diff: {len(diff)} rows -> {diff_path}")
    for c in CATEGORIES:
        print(f"  {c}: {cnt.get(c, 0)}")
    if good_changed:
        print("Changed goals that were NOT very broad before (not in diff):")
        for c, row in good_changed:
            print(f"  {c['name']} set {c['setNumber']}: now veryBroad={row['veryBroad']}")
    for b in removed:
        print(f"REMOVED from current: {b['name']} set {b['setNumber']} (veryBroad={b['veryBroad']})")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("annotate")
    s.add_argument("--input", required=True)
    s.add_argument("--triage", required=True, help="csv: email,setNumber,r1..r5,note")
    s.add_argument("--out", help="default: overwrite --input")
    s.set_defaults(fn=cmd_annotate)
    s = sub.add_parser("prepare")
    s.add_argument("--baseline", required=True)
    s.add_argument("--current", required=True)
    s.add_argument("--worklist", required=True)
    s.set_defaults(fn=cmd_prepare)
    s = sub.add_parser("finalize")
    s.add_argument("--baseline", required=True)
    s.add_argument("--current", required=True)
    s.add_argument("--worklist", required=True)
    s.add_argument("--date", help="YYYYMMDD, default today")
    s.add_argument("--outdir", help="default: folder of --baseline")
    s.set_defaults(fn=cmd_finalize)
    a = p.parse_args()
    a.fn(a)


if __name__ == "__main__":
    main()
