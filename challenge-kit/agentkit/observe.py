"""Structured trace: one JSON line per decision.

The trace is the evidence an interviewer asks for. It answers "why did this
item notify?" without replaying the run: rule, source, taint flag, confidence,
latency and tokens are all on the line.
"""

from __future__ import annotations

import json
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, TextIO

from .contracts import Decision
from .llm import Observation


def _now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds")


class Trace:
    """Append-only JSONL sink. Writes to a file, a stream, or nowhere."""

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

    def decision(self, decision: Decision, obs: Observation) -> None:
        self.emit(
            "decision",
            **decision.as_dict(),
            model_source=obs.source,
            taint_reasons=list(obs.taint_reasons),
            tokens=obs.tokens,
            latency_ms=obs.latency_ms,
            evidence=list(obs.signal.evidence) if obs.signal else [],
        )

    def summary(self, decisions: list[Decision], *, items: int) -> None:
        counts = {action: 0 for action in ("notify", "digest", "mute")}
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
