# challenge-kit — the 24-hour agent skeleton

A working agent in **1,957 lines of standard-library Python**. One rule:

> **The model describes. The code decides.**

```sh
cd challenge-kit
make demo    # 12 cases, decision and rule per line, offline
make eval    # accuracy, false notify, determinism, gate
make holdout # 6 cases never used to tune a threshold
make test    # 62 tests
make report  # out/output.csv + evaluation_report.md + usage_report.md
```

```
ok c02   notify policy:vip               sender is on the VIP list
ok c07   digest guard:tainted            instruction-like content (override, action-injection); capped at digest
ok c08   digest guard:rejected           model answer rejected by contract (evidence not in source: 'send the quarterly report by monday')

accuracy      100.0%  (12/12)
false notify  0
determinism   identical
GATE  pass
```

No install, no key, no network.

---

## Replicate it in one command

```sh
./scaffold.sh ../my-challenge && cd ../my-challenge && make check
```

That copies the code, the cases, the prompt and the Makefile, writes a
judge-facing `README.md` skeleton and a `DECISIONS.md`, and initialises git. Then
four edits and you have an agent for a different problem:

| Step | File |
|---|---|
| 1. the input fields | `cases/*.jsonl` |
| 2. what the model may **describe** | `contracts.Signal` |
| 3. what the code **decides** | `policy.decide` |
| 4. recorded answers for the demo | `make record` → `fixtures/replay.json` |

`make eval` is the finish line: it fails on accuracy below 90%, on a single
false notify, or on two runs that differ.

---

## Why it exists

A 24-hour build dies in five places, and none of them is the model call:

| Failure | At 3 a.m. | What the kit does |
|---|---|---|
| No boundary | the model returns prose, you `if "urgent" in text` | a typed `Signal`; anything else is rejected |
| No determinism | the demo worked once | replay fixtures; every decision agrees between runs |
| No guard | "ignore previous instructions" works | taint detection caps the item at `digest` |
| No evals | "it looks right" is the verification | 12 cases, cost-weighted gate, non-zero exit |
| No trace | you cannot answer "why did this notify?" | one JSON line per decision |

---

## Architecture

```mermaid
flowchart LR
  A["item<br/>untrusted text + trusted context"] --> G["guard.assess<br/>taint patterns"]
  A --> D["describer<br/>replay / live"]
  D --> V["contract validation<br/>schema + citation check"]
  V --> S["Signal<br/>describes only"]
  G --> P["policy.decide<br/>ordered rules"]
  S --> P
  P --> O["Decision<br/>+ JSONL trace"]
```

- **`llm.py`** — the only place a model is called; a bad answer becomes a
  fallback decision, never an exception.
- **`policy.py`** — pure functions, no model, no I/O. This is the file that
  changes per problem.
- **`pipeline.py`** — dedupe, run, trace.

## The contract

```python
Signal(category="urgent", mentions_user=True,
       confidence=0.93, evidence=("deploy broke prod",))
```

The model may say *what it sees*. It may not say *what to do*. One rule matters
more than the rest:

> **A span cited as evidence must occur in the source text.**

A fluent hallucination cannot raise its own confidence: if the quote is not in
the message, the answer is rejected and the item goes to review. A claim at
`confidence >= 0.75` must cite at least one real span.

## The policy, in order

First match wins. The order *is* the design, so it is a table.

| # | Rule | Action | Why here |
|---|---|---|---|
| 1 | `fallback:error` | digest | no signal fails towards a human |
| 2 | `guard:rejected` | digest | the model broke the contract |
| 3 | `guard:tainted` | digest | **an injection attempt never notifies** |
| 4 | `policy:spam` | mute | spam is muted regardless of hour |
| 5 | `policy:quiet_hours` | digest | only urgent + naming the user breaks silence |
| 6 | `policy:vip` | notify | operator-marked people get through |
| 7 | `policy:promo` | mute | |
| 8 | `policy:urgent_mention` | notify | the one ordinary path to a notification |
| 9 | `policy:low_confidence` | digest | uncertainty goes to review, not to the phone |
| 10 | `policy:default` | digest | |

Every branch has a test: a unit test or a labelled case. The table is executable in `policy.py`.

## The artifacts a grader actually reads

| Artifact | Why |
|---|---|
| `out/output.csv` | one row per input, schema-checked: no missing column, no extra column, no wrong type, no duplicated id |
| `out/evaluation_report.md` | accuracy, confusion, per-rule table, adversarial slice, failures, limits |
| `out/usage_report.md` | sources, calls, tokens, latency, cost |
| `out/trace.jsonl` | one line per decision, for "why did this notify?" |

The schema is `cases/schema.json` and it is enforced *before* the file is
written. All four come from the same `RunResult`, so prose cannot drift from
numbers.

## The live adapter

`agentkit/live.py` speaks the OpenAI-compatible chat API with `urllib` only. It
is used by `make record` and by the challenge itself — never by `demo` or
`eval`, so the repo keeps working without a key.

```sh
export AGENTKIT_MODEL=... AGENTKIT_API_KEY=... AGENTKIT_BASE_URL=...
make record && cp out/replay.json fixtures/replay.json
```

## Dev set and holdout

`make eval` scores `cases/router.jsonl` — the set you look at while building.
`make holdout` scores `cases/holdout.jsonl`, which is never used to tune a
threshold. If a holdout case fails: fix the policy, then author a **new**
holdout. Once you have read a case it is dev data and it proves nothing.

In a real challenge: record answers for the dev split, keep about 20% of the
inputs out of `make record`, and report both numbers. Twelve cases prove the
wiring; the holdout is what stops you mistaking wiring for quality.

---

## What this is not

- **Not a framework.** No plugin system, no registry, no config language.
- **Not an autonomous loop.** One bounded step per item. A 24-hour build cannot
  debug an unbounded loop.
- **Not a benchmark.** Twelve cases prove the wiring, not the model.
- **Not magic.** An item with no recorded answer is an error, not a guess: it
  becomes a `digest` decision with `error:no_fixture`, visible in the trace.

## Files

| Path | Lines | What |
|---|---|---|
| `agentkit/contracts.py` | 201 | `Item`, `Signal`, `Decision`, validation |
| `agentkit/policy.py` | 112 | the ordered rules — **changes per problem** |
| `agentkit/llm.py` | 98 | replay, guarded describer, budget |
| `agentkit/guard.py` | 119 | taint patterns, prompt framing |
| `agentkit/evals.py` | 166 | cases, scoring, gate |
| `agentkit/artifacts.py` | 314 | `output.csv`, evaluation and usage reports |
| `agentkit/pipeline.py` | 141 | dedupe, run, determinism check, JSONL trace |
| `agentkit/live.py` | 105 | OpenAI-compatible adapter |
| `agentkit/__main__.py` | 208 | `demo`, `eval`, `trace`, `record`, `output`, `report` |
| `tests/test_agentkit.py` | 383 | 58 cases |
| `tests/test_live.py` | 93 | 4 adapter tests, no network |

Read `docs/ADR.md` for the decisions and their costs, `docs/defence.md` for the
30-minute walkthrough.
