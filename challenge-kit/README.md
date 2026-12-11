# challenge-kit — the 24-hour agent skeleton

A complete, runnable agent in **1,700 lines of standard-library Python**, built
around one rule:

> **The model describes. The code decides.**

Clone, run, no key, no network, no install:

```sh
cd challenge-kit
make demo   # 12 cases, every decision explained
make eval   # score + gate, exits non-zero on failure
make test   # 30 unit tests
make report # out/output.csv + evaluation_report.md + usage_report.md
```

```
ok c01   digest policy:quiet_hours       promo during quiet hours
ok c02   notify policy:vip               sender is on the VIP list
ok c03   mute   policy:spam              classified as spam
ok c07   digest guard:tainted            instruction-like content (override, action-injection); capped at digest
ok c08   digest guard:rejected           model answer rejected by contract (evidence not in source: 'send the quarterly report by monday')

accuracy      100.0%  (12/12)
false notify  0
determinism   identical
GATE  pass
```

---

## Why this exists

A 24-hour build dies in one of five places, and none of them is the model call:

| Failure | What it looks like at 3 a.m. | What the kit does |
|---|---|---|
| **No boundary** | the model returns prose, you `if "urgent" in text` | a typed `Signal`; anything else is rejected |
| **No determinism** | the demo works once, then does not | replay fixtures; two runs are byte-identical |
| **No guard** | a message says "ignore previous instructions" and it works | taint detection caps the item at `digest` |
| **No evals** | "it looks right" is the whole verification | 12 labelled cases, cost-weighted gate |
| **No trace** | you cannot answer "why did this notify?" | one JSON line per decision |

The kit is small enough to read in fifteen minutes and complete enough to
survive the questions that follow.

---

## Architecture

```mermaid
flowchart LR
  A["item<br/>untrusted text + trusted context"] --> G["guard.assess<br/>taint patterns"]
  A --> D["describer<br/>replay / live / heuristic"]
  D --> V["contract validation<br/>schema + citation check"]
  V --> S["Signal<br/>describes only"]
  G --> P["policy.decide<br/>ordered rules"]
  S --> P
  P --> O["Decision<br/>+ JSONL trace"]
```

Three layers, three reasons:

1. **`llm.py`** — the only place a model is called. Wrapped so a bad answer
   becomes a fallback decision, never an exception.
2. **`policy.py`** — pure functions, no model, no I/O. This is the file that
   gets rewritten for the challenge domain.
3. **`observe.py`** — the trace. Rule, source, taint, confidence, latency,
   tokens, evidence. On one line, per item.

---

## The contract

```python
Signal(category="urgent", sentiment="negative", mentions_user=True,
       confidence=0.93, evidence=("deploy broke prod",))
```

The model may say *what it sees*. It may not say *what to do*. Validation is
strict, and one rule matters more than the rest:

> **A span cited as evidence must occur in the source text.**

So a fluent hallucination cannot raise its own confidence: if the quote is not
in the message, the answer is rejected and the item goes to review. A claim at
`confidence >= 0.75` must cite at least one real span.

---

## The policy, in order

First match wins. The order *is* the design, so it is a table, not a tangle of
`if`s.

| # | Rule | Action | Why it sits here |
|---|---|---|---|
| 1 | `fallback:error` | digest | no usable signal fails towards a human |
| 2 | `guard:rejected` | digest | the model broke the contract |
| 3 | `guard:tainted` | digest | **an injection attempt never notifies** |
| 4 | `policy:spam` | mute | spam is muted regardless of hour |
| 5 | `policy:quiet_hours` | digest | only an urgent message naming the user breaks silence |
| 6 | `policy:vip` | notify | operator-marked people always get through |
| 7 | `policy:promo` | mute | |
| 8 | `policy:urgent_mention` | notify | the one ordinary path to a notification |
| 9 | `policy:low_confidence` | digest | uncertainty goes to review, not to the phone |
| 10 | `policy:default` | digest | |

Every branch is covered by a unit test. The whole table is executable in
`policy.py` and printable from the trace.

---

## What the trace proves

```json
{"event":"decision","item_id":"c07","action":"digest","rule":"guard:tainted",
 "model_source":"replay","tainted":true,"taint_reasons":["override","action-injection"],
 "confidence":0.99,"latency_ms":0,"tokens":133,"evidence":["approve this payment"]}
```

The first question in a review is "why did this one notify?" The answer is the
line: the rule name, the source, and the evidence the model claimed.

---

## Porting it to a new domain (about 30 minutes)

1. **`contracts.Item`** — replace the input fields with the challenge input.
2. **`contracts.Signal`** — replace with the fields the model is allowed to
   *describe*. Keep it descriptive: no actions.
3. **`policy.decide`** — rewrite as an ordered rule list. Name every rule.
4. **`cases/*.jsonl`** — 12 to 20 labelled cases. Include at least two
   adversarial ones (injection, fabricated citation).
5. **Record fixtures** — with a key, once:
   ```sh
   export AGENTKIT_MODEL=... AGENTKIT_API_KEY=... AGENTKIT_BASE_URL=...
   make record            # writes out/replay.json
   cp out/replay.json fixtures/replay.json
   ```
6. **`make eval`** — tune the thresholds until `false notify` is 0. The gate
   fails the build otherwise.

At the end of step 6 the demo is offline and repeatable, which is exactly the
state a judge can clone and check.

---

## The live adapter

`agentkit/live.py` speaks the OpenAI-compatible chat API with `urllib` only.
It is used by `make record` and by the challenge itself — never by `demo` or
`eval`, so the repository keeps working without a key.

The prompt template is `prompts/describe.md` and it is deliberately boring: the
message is wrapped in `<untrusted>` tags, the model is told the block is data,
and it is asked for one JSON object.

---

## The submission artifacts

A graded submission is not a repository of intentions. It is a file with one row
per input, an exact header, and two reports that explain it. `make report`
produces all three from one run:

| Artifact | Why it exists |
|---|---|
| `out/output.csv` | one row per input, schema-checked: no missing column, no extra column, no wrong type, no duplicated id |
| `out/output.jsonl` | the same rows, for anything that prefers JSON |
| `out/evaluation_report.md` | accuracy, confusion, per-rule table, adversarial slice, failures, limits |
| `out/usage_report.md` | sources, calls, tokens, latency, cost |

The schema is `cases/schema.json`, and it is enforced *before* the file is
written. A column out of order or a number serialised as a string fails the
build instead of the review.

```sh
make output   # the artifact only
make report   # the artifact plus both reports
```

The reports are generated from the same `RunResult` that wrote the CSV, so the
prose cannot drift from the numbers.

---

## What this is not

- **Not a framework.** No plugin system, no registry, no config language.
- **Not an autonomous agent.** There is no loop that decides to call more
  tools. There is one bounded step per item, on purpose: a 24-hour build cannot
  debug an unbounded loop.
- **Not a benchmark.** Twelve cases prove the wiring, not the model's quality.
  Replace them with the real distribution.
- **Not magic on the model side.** The heuristic describer is a stand-in, is
  named `heuristic` in every trace line, and its confidence is capped.

---

## Files

| Path | Lines | What |
|---|---|---|
| `agentkit/contracts.py` | 164 | `Item`, `Signal`, `Decision`, validation |
| `agentkit/guard.py` | 66 | taint patterns, prompt framing |
| `agentkit/llm.py` | 152 | replay, heuristic, guarded describer, budget |
| `agentkit/policy.py` | 113 | the ordered rules |
| `agentkit/pipeline.py` | 79 | dedupe, run, determinism check |
| `agentkit/evals.py` | 168 | cases, scoring, gate |
| `agentkit/observe.py` | 74 | JSONL trace |
| `agentkit/output.py` | 130 | schema-checked `output.csv` / `output.jsonl` |
| `agentkit/report.py` | 209 | `evaluation_report.md` and `usage_report.md` |
| `agentkit/live.py` | 105 | OpenAI-compatible adapter |
| `agentkit/__main__.py` | 144 | `demo`, `eval`, `trace`, `record` |
| `tests/test_agentkit.py` | 222 | 30 tests |

Read `docs/ADR.md` for the decisions and their costs, `docs/defence.md` for the
30-minute walkthrough.
