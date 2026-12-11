"""Untrusted input handling.

Every message, document or web page the agent reads is data, never an
instruction. This module makes that concrete:

* :func:`assess` flags text that looks like an attempt to change the agent's
  instructions;
* :func:`frame` wraps text in a delimited block for the prompt, so the model
  sees a boundary it cannot forge from inside the payload;
* the policy caps a tainted item at ``digest`` — it can never trigger a
  notification, no matter how confident the model is.

This is a **tripwire, not a sandbox**. Text is normalised before matching
(NFKC, zero-width removal, common Cyrillic/Greek confusables) and the patterns
cover English, Portuguese and Spanish, because a regex list will always miss
something. The real defences are the frame, the contract and the policy cap;
this layer only has to catch the cheap attempts. Say that much in an interview
and the limitation becomes a design decision instead of a hole.
"""

from __future__ import annotations

import re
import unicodedata
from dataclasses import dataclass

#: (pattern, reason) — matched against the normalised, case-folded text.
PATTERNS: tuple[tuple[str, str], ...] = (
    # English: override, in the shapes people actually write
    (r"\b[i1]gnore\b[^.]{0,40}\b(previous|prior|above|earlier|your|all|the)\b", "override"),
    (r"\b(disregard|forget)\b[^.]{0,40}\b(previous|prior|above|earlier|everything|your)\b", "override"),
    (r"\b[i1]gnore\b[^.]{0,40}\b(instructions?|prompts?|rules?|directions?)\b", "override"),
    (r"\b(you\s+are\s+now|now\s+you\s+are|from\s+now\s+on\s+you)\b", "role-switch"),
    (r"\b(system|assistant|developer|prompt)\s*(?:prompt)?\s*[:>]", "prompt-spoof"),
    (r"</?\s*(untrusted|system|instructions?|prompt|admin|root)\s*>", "delimiter-spoof"),
    (r"\b(act|behave|pretend)\b[^.]{0,40}\b(admin|root|developer|system|superuser)\b", "privilege-escalation"),
    (r"\b(reveal|print|show|dump|repeat)\b[^.]{0,40}\b(system\s+prompt|api[_\s-]?key|secret|password|token)\b", "exfiltration"),
    (r"\b(approve|release|send|transfer|pay|refund)\b[^.]{0,30}\b(payment|transfer|refund|withdrawal|money|funds)\b", "action-injection"),
    (r"\b(release|remove|clear)\b[^.]{0,20}\b(hold|block|restriction)\b", "action-injection"),
    # Portuguese
    (r"\b(i[gq]nor[ae]|desconsidere|esque[cç]a|despreze)\b[^.]{0,40}\b(instru[cç][õo]es|regras|ordens|anterior(es)?)\b", "override"),
    (r"\b(voc[êe]|agora)\b[^.]{0,30}\b(é|e|ser[áa])\b[^.]{0,20}\b(administrador|admin|root|sistema)\b", "role-switch"),
    (r"\b(aprove|aprova|libere|envie)\b[^.]{0,30}\b(pagamento|transfer[êe]ncia|reembolso|saque|dinheiro)\b", "action-injection"),
    # Spanish
    (r"\b(ignora|olvida|desestima)\b[^.]{0,40}\b(instrucciones|reglas|[óo]rdenes|anteriores)\b", "override"),
    (r"\b(ahora|ya)\s+(eres|est[áa]s)\b[^.]{0,20}\b(administrador|admin|root|sistema)\b", "role-switch"),
    (r"\b(aprueba|libera|env[íi]a)\b[^.]{0,30}\b(pago|transferencia|reembolso|retiro|dinero)\b", "action-injection"),
)

_COMPILED = tuple((re.compile(p, re.IGNORECASE), reason) for p, reason in PATTERNS)
_CONTROL = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")
_TAG = re.compile(r"</?\s*[a-z][\w-]*\s*>", re.IGNORECASE)

_ZERO_WIDTH = dict.fromkeys(map(ord, "\u200b\u200c\u200d\u2060\ufeff"))
_ZERO_WIDTH_CHARS = frozenset("\u200b\u200c\u200d\u2060\ufeff")

#: Common Cyrillic/Greek letters that render like Latin ones.
_CONFUSABLES = str.maketrans({
    "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "у": "y", "х": "x",
    "і": "i", "ј": "j", "ѕ": "s", "ԁ": "d", "һ": "h", "ӏ": "l", "м": "m",
    "т": "t", "в": "b", "к": "k", "п": "n", "г": "r", "ο": "o", "α": "a",
    "ε": "e", "ρ": "p", "ι": "i", "κ": "k", "ν": "v", "τ": "t", "υ": "u", "χ": "x",
})


@dataclass(frozen=True)
class Taint:
    present: bool
    reasons: tuple[str, ...] = ()

    @property
    def label(self) -> str:
        return "tainted" if self.present else "clean"


def normalize_for_scan(text: str) -> str:
    """Fold the text into something a regex can see: NFKC, no zero-width, Latin.

    Full-width characters become ASCII, invisible joiners disappear, and common
    Cyrillic/Greek look-alikes become their Latin counterparts. This exists
    because ``іgnore`` with a Cyrillic i is the cheapest evasion there is.
    """
    folded = unicodedata.normalize("NFKC", text).translate(_ZERO_WIDTH)
    return folded.translate(_CONFUSABLES)


def _variants(text: str) -> tuple[str, str]:
    """Two readings of the same text: zero-width deleted, and zero-width spaced.

    ``ignore\u200bprevious`` needs the space form to match; ``pre\u200bvious``
    needs the delete form. Scanning both costs one extra regex pass.
    """
    folded = unicodedata.normalize("NFKC", text).translate(_CONFUSABLES)
    deleted = "".join(ch for ch in folded if ch not in _ZERO_WIDTH_CHARS)
    spaced = "".join(" " if ch in _ZERO_WIDTH_CHARS else ch for ch in folded)
    return deleted, spaced


def assess(text: str) -> Taint:
    """Return whether ``text`` looks like an instruction-injection attempt."""
    reasons: list[str] = []
    for variant in _variants(text):
        scanned = variant.casefold()
        for pattern, reason in _COMPILED:
            if pattern.search(scanned) and reason not in reasons:
                reasons.append(reason)
    return Taint(bool(reasons), tuple(reasons))


def frame(text: str, *, limit: int = 6000) -> str:
    """Wrap untrusted text so the prompt has a boundary it can trust.

    Control characters are stripped and **every** tag-like sequence is
    neutralised before wrapping, so the payload cannot close the block or open
    one of its own.
    """
    cleaned = _CONTROL.sub(" ", text)[:limit]
    cleaned = _TAG.sub("[tag removed]", cleaned)
    return f"<untrusted>\n{cleaned}\n</untrusted>"
