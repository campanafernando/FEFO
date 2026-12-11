"""Typed boundaries.

Two rules keep the agent testable without a model in the loop:

1. The model only *describes* an item (:class:`Signal`): a category, a
   sentiment, whether the user is mentioned, a confidence, and the spans it
   cites as evidence.
2. Code *decides* (:class:`Decision`): an ordered, deterministic policy that
   lives in ``policy.py``.

Everything the model produces is validated before it is allowed to influence a
decision. That includes the citation check: every span must really occur in the
source text, so a fluent hallucination cannot raise its own confidence.
"""

from __future__ import annotations

import json
import re
from dataclasses import dataclass, field
from typing import Any, Mapping

ACTIONS: tuple[str, ...] = ("notify", "digest", "mute")
CATEGORIES: tuple[str, ...] = ("urgent", "personal", "work", "promo", "spam", "unknown")
SENTIMENTS: tuple[str, ...] = ("positive", "neutral", "negative", "unknown")

#: A confident claim must cite at least one span that exists in the source.
CITATION_REQUIRED_AT = 0.75

#: A citation shorter than this cannot support anything.
MIN_SPAN_CHARS = 3

#: The prompt asks for at most three spans; the contract enforces it.
MAX_EVIDENCE = 3

#: Categories that can cause an action need a cited reason at any confidence.
ACTION_CATEGORIES = ("spam", "promo", "urgent")

_WS = re.compile(r"\s+")


def normalize(text: str) -> str:
    """Whitespace-collapsed, case-folded form used for citation checks."""
    return _WS.sub(" ", text).strip().casefold()


class ContractError(ValueError):
    """A model answer, a case file or a fixture broke the agreed shape."""


@dataclass(frozen=True)
class Item:
    """One unit of work: an untrusted text plus trusted context."""

    id: str
    text: str
    channel: str = "chat"
    sender: str = "unknown"
    ts: str = ""
    context: Mapping[str, Any] = field(default_factory=dict)

    @classmethod
    def from_mapping(cls, raw: Mapping[str, Any]) -> "Item":
        if not isinstance(raw, Mapping):
            raise ContractError("item must be an object")
        for key in ("id", "text"):
            if key not in raw:
                raise ContractError(f"item missing {key!r}")
        return cls(
            id=str(raw["id"]),
            text=str(raw["text"]),
            channel=str(raw.get("channel", "chat")),
            sender=str(raw.get("sender", "unknown")),
            ts=str(raw.get("ts", "")),
            context=dict(raw.get("context") or {}),
        )

    @property
    def trusted(self) -> Mapping[str, Any]:
        """Context supplied by the operator, never by the message body."""
        return self.context


@dataclass(frozen=True)
class Signal:
    """What the model is allowed to say. No verbs, no actions."""

    category: str
    sentiment: str
    mentions_user: bool
    confidence: float
    evidence: tuple[str, ...] = ()

    @classmethod
    def from_mapping(cls, raw: Mapping[str, Any], *, source_text: str) -> "Signal":
        if not isinstance(raw, Mapping):
            raise ContractError("signal must be an object")

        # Exact keys: a model that adds `action` or `priority` is answering a
        # different question than the one it was asked.
        expected = {"category", "sentiment", "mentions_user", "confidence", "evidence"}
        missing = sorted(expected - set(raw))
        extra = sorted(set(raw) - expected)
        if missing or extra:
            raise ContractError(f"unexpected keys: missing={missing} extra={extra}")

        category = str(raw["category"]).strip().lower()
        if category not in CATEGORIES:
            raise ContractError(f"unknown category {category!r}")

        sentiment = str(raw["sentiment"]).strip().lower()
        if sentiment not in SENTIMENTS:
            raise ContractError(f"unknown sentiment {sentiment!r}")

        mentions = raw["mentions_user"]
        if not isinstance(mentions, bool):
            raise ContractError("mentions_user must be a boolean")

        # bool is an int in Python: True must not become 1.0, and "0.9" must not
        # be coerced. The model was asked for a number.
        confidence_raw = raw["confidence"]
        if isinstance(confidence_raw, bool) or not isinstance(confidence_raw, (int, float)):
            raise ContractError("confidence must be a number")
        confidence = float(confidence_raw)
        if not 0.0 <= confidence <= 1.0:
            raise ContractError("confidence must be between 0 and 1")

        evidence_raw = raw["evidence"]
        if not isinstance(evidence_raw, list):
            raise ContractError("evidence must be a list")
        if len(evidence_raw) > MAX_EVIDENCE:
            raise ContractError(f"at most {MAX_EVIDENCE} spans")
        if any(not isinstance(span, str) for span in evidence_raw):
            raise ContractError("evidence spans must be strings")
        evidence = tuple(span.strip() for span in evidence_raw if span.strip())

        haystack = normalize(source_text)
        for span in evidence:
            if len(normalize(span)) < MIN_SPAN_CHARS:
                raise ContractError(f"span too short to mean anything: {span!r}")
            if normalize(span) not in haystack:
                raise ContractError(f"evidence not in source: {span!r}")

        if confidence >= CITATION_REQUIRED_AT and not evidence:
            raise ContractError(
                f"confidence {confidence:.2f} needs at least one cited span"
            )

        # Categories that cause an action need a reason, at any confidence.
        if category in ACTION_CATEGORIES and not evidence:
            raise ContractError(f"{category!r} needs at least one cited span")

        return cls(category, sentiment, mentions, confidence, evidence)

    def as_dict(self) -> dict[str, Any]:
        return {
            "category": self.category,
            "sentiment": self.sentiment,
            "mentions_user": self.mentions_user,
            "confidence": round(self.confidence, 4),
            "evidence": list(self.evidence),
        }


@dataclass(frozen=True)
class Decision:
    """What the agent did, why, and which rule fired."""

    item_id: str
    action: str
    rule: str
    reason: str
    source: str = "policy"
    tainted: bool = False
    confidence: float | None = None

    def __post_init__(self) -> None:
        if self.action not in ACTIONS:
            raise ContractError(f"unknown action {self.action!r}")

    def as_dict(self) -> dict[str, Any]:
        return {
            "item_id": self.item_id,
            "action": self.action,
            "rule": self.rule,
            "reason": self.reason,
            "source": self.source,
            "tainted": self.tainted,
            "confidence": None if self.confidence is None else round(self.confidence, 4),
        }

    def to_json(self) -> str:
        return json.dumps(self.as_dict(), sort_keys=True)
