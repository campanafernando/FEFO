"""The model boundary — the only place a model is called.

Three properties are deliberate:

* **Narrow.** A describer answers one question about one item. It cannot act.
* **Guarded.** Every answer is parsed against the contract before use; a bad
  answer becomes a fallback decision, never an exception in the pipeline.
* **Replayable.** ``ReplayDescriber`` returns recorded answers, so the demo and
  the evals run offline, deterministically, with no key and no rate limit.

There is no fallback describer. An item with no answer becomes an
``error:no_fixture`` decision and goes to review: an eval that silently falls
back to a keyword matcher measures the matcher, not the system.
"""

from __future__ import annotations

import re
import time
from dataclasses import dataclass
from typing import Any, Mapping, Protocol

from . import guard
from .contracts import ContractError, Item, Signal


@dataclass(frozen=True)
class Observation:
    """What came back for one item, valid or not. Never raises."""

    signal: Signal | None
    source: str
    tainted: bool
    taint_reasons: tuple[str, ...] = ()
    tokens: int = 0
    latency_ms: int = 0

    @property
    def is_signal(self) -> bool:
        return self.signal is not None


class Describer(Protocol):
    name: str

    def describe(self, item: Item) -> Mapping[str, Any]:
        ...


class ReplayDescriber:
    """Recorded answers keyed by item id."""

    name = "replay"

    def __init__(self, fixtures: Mapping[str, Mapping[str, Any]]) -> None:
        self._fixtures = {str(k): dict(v) for k, v in fixtures.items()}

    def describe(self, item: Item) -> Mapping[str, Any]:
        try:
            return dict(self._fixtures[item.id])
        except KeyError:
            raise LookupError(f"no fixture for {item.id}") from None


class GuardedDescriber:
    """Wrap a describer with taint detection, budget and contract parsing."""

    def __init__(
        self,
        inner: Describer,
        *,
        fallback: Describer | None = None,
        max_calls: int = 256,
        max_tokens: int = 400_000,
    ) -> None:
        self.inner = inner
        self.fallback = fallback
        self.max_calls = max_calls
        self.max_tokens = max_tokens
        self.calls = 0
        self.tokens = 0

    def observe(self, item: Item) -> Observation:
        # The sender and channel are attacker-controlled too.
        taint = guard.assess(f"{item.sender}\n{item.channel}\n{item.text}")

        if self.calls >= self.max_calls or self.tokens >= self.max_tokens:
            return Observation(None, "error:budget", taint.present, taint.reasons)

        started = time.perf_counter()
        source = self.inner.name
        try:
            payload = dict(self.inner.describe(item))
        except LookupError:
            if self.fallback is None:
                return Observation(None, "error:no_fixture", taint.present, taint.reasons)
            source = self.fallback.name
            try:
                payload = dict(self.fallback.describe(item))
            except Exception as exc:  # noqa: BLE001 - the pipeline must not die
                return Observation(None, f"error:{type(exc).__name__}", taint.present, taint.reasons)
        except Exception as exc:  # noqa: BLE001
            return Observation(None, f"error:{type(exc).__name__}", taint.present, taint.reasons)

        tokens = int(payload.pop("_tokens", 0) or 0)
        self.calls += 1
        self.tokens += tokens
        elapsed = int((time.perf_counter() - started) * 1000)

        try:
            signal = Signal.from_mapping(payload, source_text=item.text)
        except ContractError as exc:
            return Observation(None, f"rejected:{exc}", taint.present, taint.reasons, tokens, elapsed)

        return Observation(signal, source, taint.present, taint.reasons, tokens, elapsed)
