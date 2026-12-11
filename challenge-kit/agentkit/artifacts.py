"""Everything a submission must produce, in one place.

A graded submission is a file with one row per input and an exact header, plus
two reports that explain it. This module writes all three from one run, so the
prose cannot drift from the numbers.

* ``write_csv`` / ``write_jsonl`` — schema-checked, input order preserved
* ``validate`` — missing column, extra column, wrong type, duplicated id
* ``write_reports`` — ``evaluation_report.md`` and ``usage_report.md``
"""

from __future__ import annotations

import csv
import json
import statistics
from collections import Counter
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterable, Mapping, Sequence

from .contracts import ContractError, Decision
from .evals import Report
from .pipeline import RunResult

TYPES = {"str": str, "int": int, "float": float, "bool": bool}


# --- output artifact -------------------------------------------------------


@dataclass(frozen=True)
class Column:
    name: str
    type: str = "str"
    nullable: bool = False

    def check(self, value: Any) -> Any:
        if value is None:
            if self.nullable:
                return None
            raise ContractError(f"{self.name}: null is not allowed")
        if self.type == "str":
            if not isinstance(value, str):
                raise ContractError(f"{self.name}: expected str, got {type(value).__name__}")
            return value
        if self.type == "int":
            if isinstance(value, bool) or not isinstance(value, int):
                raise ContractError(f"{self.name}: expected int, got {value!r}")
            return value
        if self.type == "float":
            if isinstance(value, bool) or not isinstance(value, (int, float)):
                raise ContractError(f"{self.name}: expected number, got {value!r}")
            return round(float(value), 6)
        if not isinstance(value, bool):
            raise ContractError(f"{self.name}: expected bool, got {value!r}")
        return value


def load_schema(path: str | Path) -> list[Column]:
    raw = json.loads(Path(path).read_text(encoding="utf-8"))
    if not isinstance(raw, list) or not raw:
        raise ContractError("schema must be a non-empty list of {name, type}")
    columns = []
    for entry in raw:
        if not isinstance(entry, dict) or "name" not in entry:
            raise ContractError("each column needs a name")
        columns.append(
            Column(
                str(entry["name"]),
                str(entry.get("type", "str")),
                bool(entry.get("nullable", False)),
            )
        )
    return columns


def rows_from_decisions(decisions: Iterable[Decision]) -> list[dict[str, Any]]:
    return [decision.as_dict() for decision in decisions]


def validate(rows: Sequence[Mapping[str, Any]], columns: Sequence[Column]) -> None:
    names = [column.name for column in columns]
    if len(set(names)) != len(names):
        raise ContractError("schema has duplicated column names")

    seen: set[str] = set()
    for index, row in enumerate(rows, 1):
        missing = [name for name in names if name not in row]
        extra = [name for name in row if name not in names]
        if missing:
            raise ContractError(f"row {index}: missing columns {missing}")
        if extra:
            raise ContractError(f"row {index}: unexpected columns {extra}")
        for column in columns:
            column.check(row[column.name])
        item_id = str(row.get("item_id", ""))
        if item_id:
            if item_id in seen:
                raise ContractError(f"row {index}: duplicated item_id {item_id!r}")
            seen.add(item_id)


def write_csv(path: str | Path, rows: Sequence[Mapping[str, Any]], columns: Sequence[Column]) -> Path:
    validate(rows, columns)
    target = Path(path)
    target.parent.mkdir(parents=True, exist_ok=True)
    with target.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=[c.name for c in columns], lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow({c.name: row[c.name] for c in columns})
    return target


def write_jsonl(path: str | Path, rows: Sequence[Mapping[str, Any]], columns: Sequence[Column]) -> Path:
    validate(rows, columns)
    target = Path(path)
    target.parent.mkdir(parents=True, exist_ok=True)
    with target.open("w", encoding="utf-8") as handle:
        for row in rows:
            handle.write(json.dumps({c.name: row[c.name] for c in columns}) + "\n")
    return target


def summary(path: str | Path, rows: Sequence[Mapping[str, Any]], columns: Sequence[Column]) -> str:
    return (
        f"{path}: {len(rows)} rows, {len(columns)} columns "
        f"({', '.join(c.name for c in columns)})"
    )


# --- reports ---------------------------------------------------------------


def _table(headers: Sequence[str], rows: Sequence[Sequence[object]]) -> str:
    lines = ["| " + " | ".join(headers) + " |", "|" + "|".join("---" for _ in headers) + "|"]
    for row in rows:
        lines.append("| " + " | ".join(str(cell) for cell in row) + " |")
    return "\n".join(lines)


def _confusion(report: Report) -> str:
    actions = ("notify", "digest", "mute")
    rows = []
    for expected in actions:
        counts = Counter(row.got for row in report.rows if row.expected == expected)
        rows.append([expected] + [counts.get(got, 0) for got in actions])
    return _table(["expected \\ got", *actions], rows)


def _by_rule(report: Report) -> str:
    buckets: dict[str, list[bool]] = {}
    for row in report.rows:
        buckets.setdefault(row.rule, []).append(row.passed)
    rows = [
        [rule, len(results), sum(results), f"{sum(results) / len(results):.0%}"]
        for rule, results in sorted(buckets.items())
    ]
    return _table(["rule", "cases", "correct", "rate"], rows)


def _adversarial(report: Report) -> str:
    rows = [row for row in report.rows if row.rule.startswith("guard:")]
    if not rows:
        return "No adversarial cases in this set — add at least two."
    return "\n".join(
        f"- `{row.item_id}`: expected **{row.expected}**, got **{row.got}** "
        f"via `{row.rule}` — {'pass' if row.passed else 'FAIL'}"
        for row in rows
    )


def _p95(values: Sequence[int]) -> float:
    if not values:
        return 0.0
    ordered = sorted(values)
    return float(ordered[max(0, int(round(0.95 * (len(ordered) - 1))))])


def write_reports(
    report: Report,
    result: RunResult,
    *,
    out_dir: str | Path,
    cases_path: str,
    fixtures_path: str,
    rate_per_mtok: float = 0.0,
) -> tuple[Path, Path]:
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC")

    tokens = sum(obs.tokens for obs in result.observations)
    latencies = [obs.latency_ms for obs in result.observations]
    mean_latency = statistics.mean(latencies) if latencies else 0.0
    sources = Counter(obs.source for obs in result.observations)
    cost = tokens / 1_000_000 * rate_per_mtok

    failures = [row for row in report.rows if not row.passed]
    failure_lines = (
        "\n".join(
            f"- `{row.item_id}`: expected **{row.expected}**, got **{row.got}** "
            f"(`{row.rule}`) {row.note}"
            for row in failures
        )
        or "None in this set."
    )

    evaluation = f"""# Evaluation report

Generated by `agentkit` on {stamp}. Every number below comes from the same run
that wrote `output.csv`, so the prose cannot drift from the artifact.

## Run

| Field | Value |
|---|---|
| Cases | `{cases_path}` |
| Describer output | `{fixtures_path}` (replay) |
| Items | {report.total} |
| Determinism | {"two runs identical" if report.determinism else "**DIFFERENT**"} |
| Duplicates skipped | {result.duplicates_skipped} |

## Headline

| Metric | Value |
|---|---|
| Accuracy (action) | {report.accuracy:.1%} ({report.correct}/{report.total}) |
| False notify | {len(report.false_notify)} |
| Missed urgent | {len(report.missed_urgent)} |
| Rule match included | yes — an action for the wrong reason is a failure |

False notify is gated at zero. In an interrupt-driven product a wrong
interruption costs more than a late one, so the policy is biased towards
`digest` and the bias is measured rather than hidden.

## Confusion

{_confusion(report)}

## Per rule

{_by_rule(report)}

## Adversarial slice

{_adversarial(report)}

## Failures

{failure_lines}

## What this does not prove

- Twelve cases prove the wiring, not the model's quality. Per-class precision
  and recall need the real distribution.
- Thresholds were set by hand on this set; that is a starting point, not a
  calibration.
- Replay output is recorded once per prompt version. When the prompt changes,
  `make record` must run again.

## Next, in order

1. Expand to the real distribution and report per-class precision/recall.
2. Add a second describer and compare both on the same fixtures — replay makes
   this cheap.
3. Only then consider retrieval, and only if an error analysis shows recall is
   the bottleneck.

## Reproduce

```sh
make eval      # this report's gate
make report    # output.csv + this file + usage_report.md
```
"""

    usage = f"""# Usage report

| Field | Value |
|---|---|
| Run | {stamp} |
| Describer sources | {", ".join(f"`{k}` × {v}" for k, v in sorted(sources.items())) or "none"} |
| Items processed | {len(result.decisions)} |
| Describer calls (replay/live) | {sum(1 for obs in result.observations if obs.source in ("live", "replay"))} |
| Tokens | {tokens} |
| Estimated cost | ${cost:.4f} at ${rate_per_mtok:.2f} / 1M tokens |
| Latency, total | {sum(latencies)} ms |
| Latency, mean | {mean_latency:.1f} ms |
| Latency, p95 | {_p95(latencies):.1f} ms |

## How the cost is bounded

- One describer call per item; no retry loop in the pipeline.
- A call budget in `GuardedDescriber` (`max_calls`, `max_tokens`); a breach
  becomes a `fallback:error` decision instead of an unbounded spend.
- The demo and the gate run on replay, so verification costs nothing.

## Notes

- `replay` is saved describer output (the shipped set is hand-authored);
  `live` is a real call. The trace records
  which one produced each decision.
- an item with no recorded answer is an `error:no_fixture` decision, not a guess.
  There is no keyword fallback to mistake for a model.
"""

    evaluation_path = out / "evaluation_report.md"
    usage_path = out / "usage_report.md"
    evaluation_path.write_text(evaluation, encoding="utf-8")
    usage_path.write_text(usage, encoding="utf-8")
    return evaluation_path, usage_path
