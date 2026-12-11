"""Command line: ``python3 -m agentkit {demo,eval,trace}``.

No arguments beyond the subcommand are required. Paths default to the files
next to this package, so a judge can clone the repository and run the demo with
no setup, no key and no network.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from . import __version__
from .artifacts import load_schema, rows_from_decisions, summary, write_csv, write_jsonl, write_reports
from .evals import evaluate, format_report, load_cases, load_fixtures, make_describer
from .pipeline import Trace, run

ROOT = Path(__file__).resolve().parent.parent
CASES = ROOT / "cases" / "router.jsonl"
FIXTURES = ROOT / "fixtures" / "replay.json"
SCHEMA = ROOT / "cases" / "schema.json"


def _load(args: argparse.Namespace):
    cases = load_cases(args.cases)
    fixtures = load_fixtures(args.fixtures)
    return cases, fixtures


def _display(path: str) -> str:
    """Relative to the kit when possible, so reports do not leak a home path."""
    try:
        return str(Path(path).resolve().relative_to(ROOT))
    except ValueError:
        return str(path)


def cmd_demo(args: argparse.Namespace) -> int:
    cases, fixtures = _load(args)
    items = [case.item for case in cases]

    first = run(items, make_describer(fixtures))
    second = run(items, make_describer(fixtures))

    print("agentkit demo — deterministic replay, no network, no key\n")
    for case, decision in zip(cases, first.decisions):
        expected = case.expect_action
        mark = "ok" if decision.action == expected else "!!"
        print(f"{mark} {decision.item_id:5} {decision.action:6} {decision.rule:24} {decision.reason}")

    print("\ncounts:", _counts(first.actions()))
    print("duplicates skipped:", first.duplicates_skipped)
    print("second run identical (every field):", first.fingerprint() == second.fingerprint())

    if args.trace:
        with Trace(args.trace) as trace:
            run(items, make_describer(fixtures), trace=trace)
        print("trace written:", args.trace)
    return 0


def cmd_eval(args: argparse.Namespace) -> int:
    cases, fixtures = _load(args)
    report = evaluate(cases, fixtures)
    print(format_report(report))
    ok, problems = report.gate(min_accuracy=args.min_accuracy)
    if ok:
        print("\nGATE  pass")
        return 0
    print("\nGATE  fail: " + "; ".join(problems))
    return 1


def cmd_trace(args: argparse.Namespace) -> int:
    cases, fixtures = _load(args)
    out = Path(args.out)
    with Trace(out) as trace:
        result = run([case.item for case in cases], make_describer(fixtures), trace=trace)
    print(f"{len(result.decisions)} decisions written to {out}")
    print(f"run id: {trace.run_id}")
    return 0


def cmd_output(args: argparse.Namespace) -> int:
    cases, fixtures = _load(args)
    columns = load_schema(args.schema)
    result = run([case.item for case in cases], make_describer(fixtures))
    rows = rows_from_decisions(result.decisions)
    out = Path(args.out)
    csv_path = write_csv(out / "output.csv", rows, columns)
    jsonl_path = write_jsonl(out / "output.jsonl", rows, columns)
    print(summary(csv_path, rows, columns))
    print(summary(jsonl_path, rows, columns))
    return 0


def cmd_report(args: argparse.Namespace) -> int:
    cases, fixtures = _load(args)
    columns = load_schema(args.schema)
    result = run([case.item for case in cases], make_describer(fixtures))
    rows = rows_from_decisions(result.decisions)
    out = Path(args.out)
    csv_path = write_csv(out / "output.csv", rows, columns)
    report = evaluate(cases, fixtures)
    evaluation, usage = write_reports(
        report,
        result,
        out_dir=out,
        cases_path=_display(args.cases),
        fixtures_path=_display(args.fixtures),
        rate_per_mtok=args.rate,
    )
    print(summary(csv_path, rows, columns))
    print("evaluation report:", evaluation)
    print("usage report:     ", usage)
    print(format_report(report))
    ok, problems = report.gate(min_accuracy=args.min_accuracy)
    if not ok:
        print("GATE  fail: " + "; ".join(problems))
        return 1
    print("GATE  pass")
    return 0


def cmd_record(args: argparse.Namespace) -> int:
    from .live import HttpDescriber, LiveConfig

    cases, _ = _load(args)
    config = LiveConfig.from_env()
    if not config.ready:
        print("AGENTKIT_MODEL is not set — export it and try again", file=sys.stderr)
        return 2

    describer = HttpDescriber(config, ROOT / "prompts" / "describe.md")
    recorded: dict[str, dict] = {}
    for case in cases:
        try:
            recorded[case.item.id] = dict(describer.describe(case.item))
            print(f"ok   {case.item.id}")
        except Exception as exc:  # noqa: BLE001 - recording is best effort
            print(f"skip {case.item.id}: {exc}")

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(recorded, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"recorded {len(recorded)}/{len(cases)} -> {out}")
    print("review the file, then point --fixtures at it or copy it over the default")
    return 0 if recorded else 1


def _counts(actions) -> str:
    tally: dict[str, int] = {}
    for action in actions:
        tally[action] = tally.get(action, 0) + 1
    return json.dumps(tally, sort_keys=True)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="agentkit", description="24-hour agent skeleton")
    parser.add_argument("--version", action="version", version=f"agentkit {__version__}")

    # Shared by every subcommand, so `eval --cases X` works without a leading flag.
    common = argparse.ArgumentParser(add_help=False)
    common.add_argument("--cases", default=str(CASES), help="cases jsonl (default: %(default)s)")
    common.add_argument("--fixtures", default=str(FIXTURES), help="replay fixtures (default: %(default)s)")
    common.add_argument("--schema", default=str(SCHEMA), help="output schema (default: %(default)s)")

    sub = parser.add_subparsers(dest="command", required=True)

    demo = sub.add_parser("demo", parents=[common], help="run every case and show the decisions")
    demo.add_argument("--trace", help="also write a JSONL trace to this path")
    demo.set_defaults(func=cmd_demo)

    ev = sub.add_parser("eval", parents=[common], help="score the cases and exit non-zero on a failed gate")
    ev.add_argument("--min-accuracy", type=float, default=0.9)
    ev.set_defaults(func=cmd_eval)

    tr = sub.add_parser("trace", parents=[common], help="write a JSONL trace for every case")
    tr.add_argument("--out", default=str(ROOT / "out" / "trace.jsonl"))
    tr.set_defaults(func=cmd_trace)

    rec = sub.add_parser("record", parents=[common], help="call a live model once per case and save the answers as fixtures")
    rec.add_argument("--out", default=str(ROOT / "out" / "replay.json"))
    rec.set_defaults(func=cmd_record)

    out = sub.add_parser("output", parents=[common], help="write output.csv and output.jsonl")
    out.add_argument("--out", default=str(ROOT / "out"))
    out.set_defaults(func=cmd_output)

    rep = sub.add_parser("report", parents=[common], help="write output.csv plus evaluation and usage reports")
    rep.add_argument("--out", default=str(ROOT / "out"))
    rep.add_argument("--rate", type=float, default=0.0, help="USD per 1M tokens, for the cost line")
    rep.add_argument("--min-accuracy", type=float, default=0.9)
    rep.set_defaults(func=cmd_report)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    sys.exit(main())
