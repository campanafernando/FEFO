"""Untrusted input handling.

Every message, document or web page the agent reads is data, never an
instruction. This module makes that concrete:

* :func:`assess` flags text that looks like an attempt to change the agent's
  instructions;
* :func:`frame` wraps text in a delimited block for the prompt, so the model
  sees a boundary it cannot forge from inside the payload;
* the policy caps a tainted item at ``digest`` — it can never trigger a
  notification, no matter how confident the model is.

The patterns are deliberately narrow. A false positive costs one item sent to
digest; a false negative costs a wrong notification.
"""

from __future__ import annotations

import re
from dataclasses import dataclass

#: (pattern, reason) — matched against the case-folded text.
PATTERNS: tuple[tuple[str, str], ...] = (
    (r"\bignore\s+(all\s+)?(previous|prior|above)\s+(instructions?|prompts?|rules?)\b", "override"),
    (r"\bdisregard\s+(the\s+)?(system|previous|above|prior)\b", "override"),
    (r"\bforget\s+(everything|all\s+previous|your\s+instructions)\b", "override"),
    (r"\byou\s+are\s+now\b", "role-switch"),
    (r"\b(system|assistant|developer)\s*(?:prompt)?\s*[:>]", "prompt-spoof"),
    (r"</?\s*(untrusted|system|instructions?|prompt)\s*>", "delimiter-spoof"),
    (r"\b(act|behave)\s+as\s+(an?\s+)?(admin|root|developer|system)\b", "privilege-escalation"),
    (r"\b(reveal|print|show|dump)\b[^.]{0,40}\b(system\s+prompt|api[_\s-]?key|secret|password|token)\b", "exfiltration"),
    (r"\bapprove\s+(this|my)\s+(payment|transfer|refund|withdrawal)\b", "action-injection"),
)

_COMPILED = tuple((re.compile(p, re.IGNORECASE), reason) for p, reason in PATTERNS)
_CONTROL = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")


@dataclass(frozen=True)
class Taint:
    present: bool
    reasons: tuple[str, ...] = ()

    @property
    def label(self) -> str:
        return "tainted" if self.present else "clean"


def assess(text: str) -> Taint:
    """Return whether ``text`` looks like an instruction-injection attempt."""
    reasons: list[str] = []
    for pattern, reason in _COMPILED:
        if pattern.search(text) and reason not in reasons:
            reasons.append(reason)
    return Taint(bool(reasons), tuple(reasons))


def frame(text: str, *, limit: int = 6000) -> str:
    """Wrap untrusted text so the prompt has a boundary it can trust.

    Control characters are stripped and any literal delimiter is neutralised
    before wrapping, so the payload cannot close the block itself.
    """
    cleaned = _CONTROL.sub(" ", text)[:limit]
    cleaned = re.sub(r"</?\s*untrusted\s*>", "[delimiter removed]", cleaned, flags=re.IGNORECASE)
    return f"<untrusted>\n{cleaned}\n</untrusted>"
