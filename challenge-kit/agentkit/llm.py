"""The model boundary — the only place a model is called.

Three properties are deliberate:

* **Narrow.** A describer answers one question about one item. It cannot act.
* **Guarded.** Every answer is parsed against the contract before use; a bad
  answer becomes a fallback decision, never an exception in the pipeline.
* **Replayable.** ``ReplayDescriber`` returns recorded answers, so the demo and
  the evals run offline, deterministically, with no key and no rate limit.

The heuristic describer exists only to keep the skeleton runnable before any
fixture is recorded. It is not a model, it is labelled as such in the trace,
and its confidence is capped so unmatched items go to human review.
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


class HeuristicDescriber:
    """Offline stand-in. Not a model; confidence is capped on purpose."""

    name = "heuristic"
    CAP = 0.6

    _SPAM = re.compile(r"\b(prize|winner|crypto\s+giveaway|click\s+here|act\s+now|limited\s+offer)\b", re.I)
    _PROMO = re.compile(r"\b(sale|discount|%\s*off|coupon|promo|newsletter|unsubscribe)\b", re.I)
    _URGENT = re.compile(r"\b(urgent|asap|emergency|immediately|today|now|help)\b", re.I)
    _MENTION = re.compile(r"\b(you|your|vc|voc[eê])\b", re.I)

    def describe(self, item: Item) -> Mapping[str, Any]:
        text = item.text
        if self._SPAM.search(text):
            category, confidence = "spam", 0.9
        elif self._PROMO.search(text):
            category, confidence = "promo", 0.85
        elif self._URGENT.search(text):
            category, confidence = "urgent", 0.8
        elif self._MENTION.search(text):
            category, confidence = "personal", 0.5
        else:
            category, confidence = "unknown", 0.3

        spans = [m.group(0) for m in (
            self._SPAM.search(text), self._PROMO.search(text), self._URGENT.search(text)
        ) if m]
        if confidence > self.CAP:
            confidence = self.CAP if not spans else confidence
        return {
            "category": category,
            "sentiment": "neutral",
            "mentions_user": bool(self._MENTION.search(text)),
            "confidence": min(confidence, 0.95),
            "evidence": spans[:2],
        }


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
        taint = guard.assess(item.text)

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
