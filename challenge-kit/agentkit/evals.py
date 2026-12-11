"""The eval harness.

An agent without evals is a demo. This module turns the labelled cases into a
gate:

* **accuracy** — did the action match the expectation;
* **false_notify** — the expensive error: interrupting a human for nothing;
* **missed_urgent** — the other expensive error: staying silent on a real one;
* **rule match** — did the intended rule fire, not a coincidentally equal
  action;
* **determinism** — two runs produce the same decisions.

The command exits non-zero when the gate fails, so it works in CI.
"""

from __future__ import annotations

import json
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Iterable, Mapping

from .contracts import ACTIONS, ContractError, Decision, Item
from .llm import GuardedDescriber, ReplayDescriber
from .pipeline import RunResult, run, run_twice
from .policy import DEFAULT, Policy

FALSE_NOTIFY = tuple(action for action in ACTIONS if action != "notify")


@dataclass(frozen=True)
class Case:
    item: Item
    expect_action: str
    expect_rule: str | None = None


@dataclass(frozen=True)
class Row:
    item_id: str
    expected: str
    got: str
    rule: str
    passed: bool
    note: str = ""


@dataclass
class Report:
    rows: list[Row] = field(default_factory=list)
    determinism: bool = True
    total: int = 0

    @property
    def correct(self) -> int:
        return sum(1 for row in self.rows if row.passed)

    @property
    def accuracy(self) -> float:
        return self.correct / self.total if self.total else 0.0

    @property
    def false_notify(self) -> list[Row]:
        return [
            row for row in self.rows
            if row.expected in FALSE_NOTIFY and row.got == "notify"
        ]

    @property
    def missed_urgent(self) -> list[Row]:
        return [row for row in self.rows if row.expected == "notify" and row.got != "notify"]

    def gate(self, *, min_accuracy: float = 0.9, allow_false_notify: int = 0) -> tuple[bool, list[str]]:
        problems: list[str] = []
        if self.accuracy < min_accuracy:
            problems.append(f"accuracy {self.accuracy:.0%} < {min_accuracy:.0%}")
        if len(self.false_notify) > allow_false_notify:
            problems.append(f"{len(self.false_notify)} false notify")
        if not self.determinism:
            problems.append("two runs differ")
        return (not problems, problems)


def load_cases(path: str | Path) -> list[Case]:
    cases: list[Case] = []
    seen: set[str] = set()
    for lineno, line in enumerate(Path(path).read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        try:
            raw = json.loads(line)
            expect = raw.get("expect") or {}
            action = str(expect["action"])
            item = Item.from_mapping(raw)
            if item.id in seen:
                raise ContractError(f"{path}:{lineno}: duplicated id {item.id!r}")
            seen.add(item.id)
            cases.append(
                Case(item=item, expect_action=action, expect_rule=expect.get("rule"))
            )
        except (json.JSONDecodeError, KeyError, ContractError) as exc:
            raise ContractError(f"{path}:{lineno}: {exc}") from None
    return cases


def load_fixtures(path: str | Path) -> dict[str, dict[str, Any]]:
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ContractError("fixtures file must be an object keyed by item id")
    fixtures: dict[str, dict[str, Any]] = {}
    for key, value in data.items():
        if str(key).startswith("_"):
            continue  # comments live beside the data, not in it
        if not isinstance(value, dict):
            raise ContractError(f"fixture {key!r} must be an object")
        fixtures[str(key)] = dict(value)
    return fixtures


def make_describer(fixtures: Mapping[str, Mapping[str, Any]]) -> GuardedDescriber:
    return GuardedDescriber(ReplayDescriber(fixtures))


def evaluate(
    cases: Iterable[Case],
    fixtures: Mapping[str, Mapping[str, Any]],
    *,
    policy: Policy = DEFAULT,
) -> Report:
    case_list = list(cases)
    items = [case.item for case in case_list]

    first, second = run_twice(items, lambda: make_describer(fixtures), policy=policy)
    determinism = first.fingerprint() == second.fingerprint()

    report = Report(total=len(case_list), determinism=determinism)
    for case, decision in zip(case_list, first.decisions):
        passed = decision.action == case.expect_action
        note = ""
        if case.expect_rule and decision.rule != case.expect_rule:
            note = f"expected rule {case.expect_rule}"
            passed = False
        report.rows.append(
            Row(case.item.id, case.expect_action, decision.action, decision.rule, passed, note)
        )
    return report


def format_report(report: Report) -> str:
    width = max((len(row.item_id) for row in report.rows), default=4)
    lines = [
        f"{'id'.ljust(width)}  {'expect':6}  {'got':6}  {'ok':2}  rule",
        f"{'-' * width}  {'-' * 6}  {'-' * 6}  {'-' * 2}  {'-' * 28}",
    ]
    for row in report.rows:
        mark = "ok" if row.passed else ".."
        suffix = f"  ({row.note})" if row.note else ""
        lines.append(
            f"{row.item_id.ljust(width)}  {row.expected:6}  {row.got:6}  {mark:2}  {row.rule}{suffix}"
        )
    lines.append("")
    lines.append(f"accuracy      {report.accuracy:.1%}  ({report.correct}/{report.total})")
    lines.append(f"false notify  {len(report.false_notify)}")
    lines.append(f"missed urgent {len(report.missed_urgent)}")
    lines.append(f"determinism   {'identical' if report.determinism else 'DIFFERENT'}")
    return "\n".join(lines)
