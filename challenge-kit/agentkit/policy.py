"""The deterministic decision layer.

This is the file that gets swapped for the challenge domain. The shape stays:
an ordered list of rules, first match wins, each rule named in the trace.

The model never reaches this file directly. It contributes a :class:`Signal`;
the rules decide. That is what makes the agent explainable ("rule
``policy:quiet_hours`` fired") and testable without a model.
"""

from __future__ import annotations

from dataclasses import dataclass

from .contracts import Decision, Item, Signal
from .llm import Observation


@dataclass(frozen=True)
class Policy:
    """Thresholds and allowlists. Tuned on the eval set, not on vibes."""

    notify_threshold: float = 0.75
    review_threshold: float = 0.55


DEFAULT = Policy()


def decide(item: Item, obs: Observation, policy: Policy = DEFAULT) -> Decision:
    """Return the action for one item. Pure: same inputs, same output."""

    # 1. No usable signal. The model failed, broke the contract, or ran out of
    #    budget. Fail towards human review, never towards a notification.
    if obs.signal is None:
        if obs.source.startswith("rejected:"):
            return Decision(
                item.id, "digest", "guard:rejected",
                f"model answer rejected by contract ({obs.source.split(':', 1)[1]})",
                obs.source, obs.tainted, None,
            )
        return Decision(
            item.id, "digest", "fallback:error",
            f"no usable signal ({obs.source}); routed to review",
            obs.source, obs.tainted, None,
        )

    signal: Signal = obs.signal

    # 2. Tainted input never notifies. The attempt itself is the signal.
    if obs.tainted:
        return Decision(
            item.id, "digest", "guard:tainted",
            f"instruction-like content ({', '.join(obs.taint_reasons)}); capped at digest",
            obs.source, True, signal.confidence,
        )

    # 3. Clear spam is muted regardless of hour or sender.
    if signal.category == "spam":
        return Decision(
            item.id, "mute", "policy:spam",
            "classified as spam", obs.source, False, signal.confidence,
        )

    # 4. Quiet hours: only an urgent message that names the user breaks through.
    quiet = bool(item.trusted.get("quiet_hours"))
    if quiet and not (signal.category == "urgent" and signal.mentions_user):
        return Decision(
            item.id, "digest", "policy:quiet_hours",
            f"{signal.category} during quiet hours", obs.source, False, signal.confidence,
        )

    # 5. People the operator marked as important always break through.
    vip = tuple(str(s) for s in (item.trusted.get("vip_senders") or ()))
    if item.sender in vip:
        return Decision(
            item.id, "notify", "policy:vip",
            "sender is on the VIP list", obs.source, False, signal.confidence,
        )

    # 6. Promotions are muted outside VIP.
    if signal.category == "promo":
        return Decision(
            item.id, "mute", "policy:promo",
            "promotional content", obs.source, False, signal.confidence,
        )

    # 7. The only path to a notification for ordinary senders.
    if (
        signal.category == "urgent"
        and signal.mentions_user
        and signal.confidence >= policy.notify_threshold
    ):
        return Decision(
            item.id, "notify", "policy:urgent_mention",
            f"urgent, addresses the user, confidence {signal.confidence:.2f}",
            obs.source, False, signal.confidence,
        )

    # 8. Uncertain items go to the human, not to the phone.
    if signal.confidence < policy.review_threshold:
        return Decision(
            item.id, "digest", "policy:low_confidence",
            f"confidence {signal.confidence:.2f} below review threshold",
            obs.source, False, signal.confidence,
        )

    # 9. Default: wait, do not interrupt.
    return Decision(
        item.id, "digest", "policy:default",
        f"{signal.category} does not meet any notify rule",
        obs.source, False, signal.confidence,
    )
