"""Produce a self-contained report. No browser or third-party packages required."""
import json, sys
import statistics
from pathlib import Path

here = Path(__file__).resolve().parent
results = Path(sys.argv[1]) if len(sys.argv) > 1 else here.parent / 'results'
kinds = ["main", "webgl", "gpui"]
counts = [5, 8, 20, 40, 80]
specs = [
    ("After visits", "MiB", "idle", "mib"),
    ("With history", "MiB", "history", "mib"),
    ("Viewer only, history", "MiB", "history", "viewer"),
    ("CPU idle", "%", "idle", "cpu"),
    ("CPU spinner", "%", "spinner", "cpu"),
    ("CPU redraw", "%", "redraw", "cpu"),
    ("Redraw", "fps", "redraw", "fps"),
    ("CPU scroll", "%", "scroll", "cpu"),
    ("Scroll", "fps", "scroll", "fps"),
    ("Bulk output", "MB/s", "bulk", "mbps"),
    ("Echo to render", "ms", "keys", "keys"),
    ("Visit a new tab", "ms", "", "visits"),
]


def value(row, phase, key):
    if key == "visits":
        return statistics.median(row[key][1:])
    record = row[phase]
    if key == "mib":
        return sum(record["mib"].values())
    if key == "viewer":
        return record["mib"]["viewer"]
    if key == "keys":
        return statistics.median(record[key])
    return record[key]


def load(kind, count):
    rows = [json.loads(line) for line in (results / f"{kind}.jsonl").read_text().splitlines()]
    selected = [r for r in rows if r["sessions"] == count]
    assert len(selected) == 3, (kind, count, len(selected))
    for r in selected:
        assert r["kind"] == kind and r["mounted"] == 3
        assert len(r["visits"]) == count and len(r["keys"]["keys"]) == 20
        assert (r["cols"], r["rows"]) == (80, 32)
        if kind == "gpui":
            assert r["scroll"]["offset"] == 360
        else:
            assert r["bulk"]["gpu"] == (kind == "webgl")
    return [[round(value(r, phase, key), 2) for r in selected] for _, _, phase, key in specs]


matrix = {count: {kind: load(kind, count) for kind in kinds} for count in counts}
doc = (here / 'report.html').read_text()
doc = doc.replace("/*MATRIX*/", json.dumps(matrix)).replace("/*SPECS*/", json.dumps(specs))
(results / "index.html").write_text(doc)
for count in counts:
    print(count)
    for kind in kinds:
        print(kind, " ".join(f"{statistics.median(m):.1f}" for m in matrix[count][kind]))
