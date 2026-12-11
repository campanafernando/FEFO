# <Challenge name> — <one-line description of the agent>

<One paragraph: what the agent decides, for whom, and the single design
decision that makes it defensible. Keep it under 80 words.>

## Run it

No dependencies, no key, no network.

```sh
make demo    # every case, decision and rule
make eval    # score + gate, exits non-zero on failure
make test    # unit tests
make report  # output.csv + evaluation_report.md + usage_report.md
```

## The decision

<The one sentence. Example: "The model describes, the code decides.">

```mermaid
flowchart LR
  A["input"] --> G["guard"]
  A --> D["describer"]
  D --> V["contract validation"]
  V --> S["Signal"]
  G --> P["policy"]
  S --> P
  P --> O["Decision + trace"]
```

- **Describer** — <what the model is allowed to say>
- **Policy** — <n> ordered rules, first match wins, every rule named
- **Trace** — one JSON line per decision: rule, source, confidence, evidence

## Results

| Metric | Value |
|---|---|
| Cases | <n> |
| Accuracy | <%> |
| False notify | <n> |
| Determinism | <identical / not checked> |

<One sentence about what these numbers do not prove.>

## Limits

- <limit 1>
- <limit 2>
- <limit 3>

## Layout

| Path | What |
|---|---|
| `agentkit/contracts.py` | typed boundary: what the model may say, what the code decides |
| `agentkit/policy.py` | the ordered rules — **the file that changes per problem** |
| `agentkit/evals.py` | labelled cases, score, gate |
| `agentkit/artifacts.py` | `output.csv` + the two reports |
| `cases/` | inputs and expected decisions |
| `fixtures/` | saved describer answers, so the demo is offline |
| `DECISIONS.md` | every fork, the alternative rejected, and the cost |
