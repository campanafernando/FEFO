"""The output artifact — the cheapest thing to verify and the most expensive to get wrong.

A challenge submission is graded on a file with one row per input and an exact
header. Columns out of order, a missing row, or a number serialised as a string
cost the whole row.

This module makes the artifact a build product, not a copy-paste:

* the schema lives in ``cases/schema.json`` and is checked before writing;
* the writer emits CSV and JSONL from the same rows, in input order;
* validation fails the build on a missing column, an extra column, a wrong
  type, or a duplicated id.
"""

from __future__ import annotations

import csv
import json
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Iterable, Mapping, Sequence

from .contracts import ContractError, Decision

TYPES = {
    "str": str,
    "int": int,
    "float": float,
    "bool": bool,
}


@dataclass(frozen=True)
class Column:
    name: str
    type: str = "str"
    nullable: bool = False

    def check(self, value: Any) -> Any:
        if value is None:
            if self.nullable:
                return None
            raise ContractError(f"{self.name}: null is not allowed")
        expected = TYPES.get(self.type)
        if expected is None:
            raise ContractError(f"unknown column type {self.type!r} for {self.name!r}")
        if self.type == "str":
            if not isinstance(value, str):
                raise ContractError(f"{self.name}: expected str, got {type(value).__name__}")
            return value
        if self.type == "int":
            if isinstance(value, bool) or not isinstance(value, int):
                raise ContractError(f"{self.name}: expected int, got {value!r}")
            return value
        if self.type == "float":
            if isinstance(value, bool) or not isinstance(value, (int, float)):
                raise ContractError(f"{self.name}: expected number, got {value!r}")
            return round(float(value), 6)
        if not isinstance(value, bool):
            raise ContractError(f"{self.name}: expected bool, got {value!r}")
        return value


def load_schema(path: str | Path) -> list[Column]:
    raw = json.loads(Path(path).read_text(encoding="utf-8"))
    if not isinstance(raw, list):
        raise ContractError("schema must be a list of {name, type}")
    columns = []
    for entry in raw:
        if not isinstance(entry, dict) or "name" not in entry:
            raise ContractError("each column needs a name")
        columns.append(Column(str(entry["name"]), str(entry.get("type", "str")), bool(entry.get("nullable", False))))
    if not columns:
        raise ContractError("schema is empty")
    return columns


def rows_from_decisions(decisions: Iterable[Decision]) -> list[dict[str, Any]]:
    return [decision.as_dict() for decision in decisions]


def validate(rows: Sequence[Mapping[str, Any]], columns: Sequence[Column]) -> None:
    names = [column.name for column in columns]
    if len(set(names)) != len(names):
        raise ContractError("schema has duplicated column names")

    seen: set[str] = set()
    for index, row in enumerate(rows, 1):
        missing = [name for name in names if name not in row]
        extra = [name for name in row if name not in names]
        if missing:
            raise ContractError(f"row {index}: missing columns {missing}")
        if extra:
            raise ContractError(f"row {index}: unexpected columns {extra}")
        for column in columns:
            column.check(row[column.name])
        item_id = str(row.get("item_id", ""))
        if item_id:
            if item_id in seen:
                raise ContractError(f"row {index}: duplicated item_id {item_id!r}")
            seen.add(item_id)


def write_csv(path: str | Path, rows: Sequence[Mapping[str, Any]], columns: Sequence[Column]) -> Path:
    validate(rows, columns)
    target = Path(path)
    target.parent.mkdir(parents=True, exist_ok=True)
    with target.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=[c.name for c in columns], lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow({c.name: row[c.name] for c in columns})
    return target


def write_jsonl(path: str | Path, rows: Sequence[Mapping[str, Any]], columns: Sequence[Column]) -> Path:
    validate(rows, columns)
    target = Path(path)
    target.parent.mkdir(parents=True, exist_ok=True)
    with target.open("w", encoding="utf-8") as handle:
        for row in rows:
            handle.write(json.dumps({c.name: row[c.name] for c in columns}, sort_keys=False) + "\n")
    return target


def summary(path: str | Path, rows: Sequence[Mapping[str, Any]], columns: Sequence[Column]) -> str:
    return (
        f"{path}: {len(rows)} rows, {len(columns)} columns "
        f"({', '.join(c.name for c in columns)})"
    )
