"""The run loop.

Small on purpose. It does four things and nothing else:

* deduplicates by item id, so a retry cannot double-process;
* asks the guarded describer for a signal;
* applies the deterministic policy;
* writes one trace line per decision.

An exception inside one item never kills the run: the item goes to review.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Iterable, Sequence

from .contracts import Decision, Item
from .llm import GuardedDescriber, Observation
from .observe import Trace
from .policy import DEFAULT, Policy, decide


@dataclass(frozen=True)
class RunResult:
    decisions: tuple[Decision, ...]
    observations: tuple[Observation, ...]
    duplicates_skipped: int = 0

    def actions(self) -> tuple[str, ...]:
        return tuple(d.action for d in self.decisions)


def run(
    items: Iterable[Item],
    describer: GuardedDescriber,
    *,
    policy: Policy = DEFAULT,
    trace: Trace | None = None,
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
            trace.decision(decision, obs)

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
    a README. With replay fixtures the two runs are byte-identical.
    """
    first = run(items, make_describer(), policy=policy)
    second = run(items, make_describer(), policy=policy)
    return first, second
