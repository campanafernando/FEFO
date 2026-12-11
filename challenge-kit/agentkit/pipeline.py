"""The run loop and its trace.

The loop does four things and nothing else: deduplicate by item id, ask the
guarded describer for a signal, apply the deterministic policy, and write one
JSON line per decision. An exception inside one item never kills the run — the
item goes to review.
"""

from __future__ import annotations

import json
import sys
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterable, Sequence, TextIO

from .contracts import ACTIONS, Decision, Item, Observation
from .llm import GuardedDescriber
from .policy import DEFAULT, Policy, decide


@dataclass(frozen=True)
class RunResult:
    decisions: tuple[Decision, ...]
    observations: tuple[Observation, ...]
    duplicates_skipped: int = 0

    def actions(self) -> tuple[str, ...]:
        return tuple(d.action for d in self.decisions)

    def fingerprint(self) -> tuple[str, ...]:
        """Every decision, field by field — what "deterministic" must mean."""
        return tuple(json.dumps(d.as_dict(), sort_keys=True) for d in self.decisions)


def run(
    items: Iterable[Item],
    describer: GuardedDescriber,
    *,
    policy: Policy = DEFAULT,
    trace: "Trace | None" = None,
) -> RunResult:
    decisions: list[Decision] = []
    observations: list[Observation] = []
    seen: set[str] = set()
    duplicates = 0

    for item in items:
        if item.id in seen:
            duplicates += 1
            continue
        seen.add(item.id)

        obs = describer.observe(item)
        decision = decide(item, obs, policy)

        observations.append(obs)
        decisions.append(decision)
        if trace is not None:
            trace.decision(decision, obs, item)

    if trace is not None:
        trace.summary(decisions, items=len(decisions))

    return RunResult(tuple(decisions), tuple(observations), duplicates)


def run_twice(
    items: Sequence[Item],
    make_describer,
    *,
    policy: Policy = DEFAULT,
) -> tuple[RunResult, RunResult]:
    """Run the same input twice with fresh describers.

    Determinism is a property the caller must be able to check, not a claim in
    a README. With replay fixtures every decision agrees, field by field.
    """
    first = run(items, make_describer(), policy=policy)
    second = run(items, make_describer(), policy=policy)
    return first, second


def _now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds")


class Trace:
    """Append-only JSONL sink: a file, a stream, or nowhere."""

    def __init__(self, path: str | Path | None = None, stream: TextIO | None = None) -> None:
        self._stream = stream
        self._fh = None
        if path is not None:
            target = Path(path)
            target.parent.mkdir(parents=True, exist_ok=True)
            self._fh = target.open("w", encoding="utf-8")
        self.run_id = _now()

    def emit(self, event: str, **fields: Any) -> None:
        line = {"ts": _now(), "run": self.run_id, "event": event, **fields}
        text = json.dumps(line, sort_keys=True)
        if self._fh is not None:
            self._fh.write(text + "\n")
        elif self._stream is not None:
            self._stream.write(text + "\n")

    def decision(self, decision: Decision, obs: Observation, item: Item) -> None:
        # item_ts lives only in the trace: output.csv keeps its frozen schema.
        self.emit(
            "decision",
            **decision.as_dict(),
            item_ts=item.ts,
            model_source=obs.source,
            taint_reasons=list(obs.taint_reasons),
            tokens=obs.tokens,
            latency_ms=obs.latency_ms,
            evidence=list(obs.signal.evidence) if obs.signal else [],
        )

    def summary(self, decisions: list[Decision], *, items: int) -> None:
        counts = {action: 0 for action in ACTIONS}
        for decision in decisions:
            counts[decision.action] = counts.get(decision.action, 0) + 1
        self.emit("summary", items=items, decisions=len(decisions), **counts)

    def close(self) -> None:
        if self._fh is not None:
            self._fh.close()
            self._fh = None

    def __enter__(self) -> "Trace":
        return self

    def __exit__(self, *exc: object) -> None:
        self.close()


def stderr_trace() -> Trace:
    return Trace(stream=sys.stderr)
