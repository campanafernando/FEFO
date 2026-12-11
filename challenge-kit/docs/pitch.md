# Pitch deck — Orchestrate case

Six slides, about four minutes spoken. The deck is not a submission artifact:
Orchestrate asks for code, agent output and the AI chat transcript, then a
30-minute voice interview. Use this to rehearse the interview and to present the
case afterwards.

Rules that shaped it: the judge has already read the repository, so the deck
cannot explain what the code does not show; every number here is reproducible
with `make eval`; no claim without a file behind it.

---

## Slide 1 — Cover

> **The model describes. The code decides.**
>
> agentkit — a 24-hour agent in 1,700 lines, no dependencies
>
> HackerRank Orchestrate · December 2026 · Fernando Campana

*Notes (15s).* Say the thesis, not the title. "I built an agent around one
rule: the model describes what it sees, and code decides what happens. That one
choice removed four of the five ways a timed build fails."

---

## Slide 2 — The five ways a 24-hour build dies

| Failure | At 3 a.m. it looks like |
|---|---|
| No boundary | the model returns prose and you `if "urgent" in text` |
| No determinism | the demo worked once |
| No guard | a message says "ignore previous instructions" and it works |
| No evals | "it looks right" is the whole verification |
| No trace | you cannot answer "why did this notify?" |

*Notes (25s).* Do not read the table. Say: "None of these is the model call.
All five are engineering choices made in the first hour, and all five are
expensive to retrofit at hour twenty."

---

## Slide 3 — The thesis

```mermaid
flowchart LR
  A["item"] --> G["guard"]
  A --> D["describer"]
  D --> V["contract + citation check"]
  V --> S["Signal (describes)"]
  G --> P["policy (decides)"]
  S --> P
  P --> O["Decision + trace"]
```

- **Describer** — category, sentiment, mentions_user, confidence, cited spans.
- **Policy** — ten ordered rules, first match wins, every rule named.
- **Trace** — one JSON line per decision: rule, source, taint, confidence.

*Notes (35s).* "The model never returns an action. That is the whole design.
It means the policy is a pure function — I can test the consequences without a
model, a key or a network — and it means every decision has a name I can say out
loud."

---

## Slide 4 — Three mechanisms you can check in the code

| Mechanism | File | What it prevents |
|---|---|---|
| **Citation check** — every quoted span must occur in the source | `contracts.py` | a fluent hallucination raising its own confidence |
| **Taint cap** — instruction-like input can never notify | `guard.py`, `policy.py` | prompt injection turning into an action |
| **Replay fixtures** — recorded answers, no key | `llm.py` | a demo that only works once, on my machine |

*Notes (35s).* "These are the three questions I expect. A citation that is not
in the text rejects the answer. An injection attempt is capped at digest, even at
confidence 0.99 — the model was certain and still did not notify. And the demo
runs offline, so two runs are byte-identical."

---

## Slide 5 — The evidence

```sh
make eval    # accuracy 100% (12/12), false notify 0, determinism identical
make test    # 30 tests
make report  # output.csv + evaluation_report.md + usage_report.md
```

- **Gate:** accuracy ≥ 90%, **false notify = 0**, two runs identical.
- **Cost-weighted:** a wrong interruption is gated harder than a late one.
- **Artifacts:** schema-checked `output.csv`, generated evaluation and usage
  reports, JSONL trace.

*Notes (30s).* "Twelve cases prove the wiring, not the model's quality — I say
that before anyone asks. What they do prove is that the action and the rule are
both checked, and that the run is reproducible."

---

## Slide 6 — Limits, and what is next

| Limit | Next |
|---|---|
| 12 cases, not the real distribution | per-class precision and recall |
| thresholds set by hand | calibration on real data |
| one bounded step per item | a tool loop, only if an error analysis demands it |
| no retrieval | only if recall, not precision, is the bottleneck |

> "The gap is the capability, not the plumbing. The plumbing is done and
> measured; the capability needs the real distribution."

*Notes (25s).* Naming limits is scored. Do it first, in one sentence each, then
stop.

---

## 60-second version (opening of the voice interview)

> "I built an agent that decides whether an incoming message should notify, go to
> a digest, or be muted.
>
> The design rule is one sentence: the model describes, the code decides. The
> model returns a category, a sentiment, whether the message addresses the user,
> a confidence and the spans it is quoting. It never returns an action. Ten
> ordered rules turn that into a decision, and every decision names the rule that
> fired.
>
> Three things follow. The policy is testable with no model in the loop. A
> fabricated quote is caught by a substring check, so a confident hallucination
> cannot raise its own confidence. And an instruction-injection attempt is capped
> at digest — at confidence 0.99 it still cannot notify.
>
> The demo runs offline from recorded answers, so two runs are byte-identical.
> Twelve cases, thirty tests, zero false notify."

Then stop and let the judge ask.

---

## What not to put on a slide

- A demo GIF. Not a scored artifact.
- A metric you cannot reproduce from the repository.
- An architecture box the code does not contain.
- The word "production-ready". Nothing here is deployed.
