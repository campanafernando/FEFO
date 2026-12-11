# Defence — 30 minutes with an AI judge

The judge has already read the repository. It is not asking "what did you
build"; it is testing whether you understand it. Answer in that order:
**what, why, what it costs, what is next.**

---

## 0:00–2:00 — the pitch, memorised

> "I built a small agent for one job: decide whether an incoming message should
> notify, go to a digest, or be muted.
>
> The design rule is one sentence: **the model describes, the code decides.** The
> model returns a category, a sentiment, whether the message addresses the user,
> a confidence, and the spans it is quoting. It never returns an action. An
> ordered, deterministic policy maps that signal to a decision.
>
> Three things follow from it. The policy is testable with no model in the loop.
> Every decision names the rule that fired, so the trace answers 'why did this
> notify'. And a fluent hallucination cannot raise its own confidence, because
> every quoted span is checked against the source text.
>
> The demo runs offline from saved answers, so every decision is identical between runs."

Stop. Let the judge ask.

---

## 2:00–8:00 — the demo path

Run in this order. Say one sentence before each command, not after.

```sh
make demo     # 12 cases, decision and rule per line
make eval     # accuracy, false notify, determinism, gate
make test     # 56 tests
```

> "`demo` is replay: saved answers, no key, no network. `eval` is the
> gate — it fails if accuracy drops below 90%, if there is a single false
> notify, or if two runs differ. `test` covers the policy order, the citation
> check, the taint cap and the fallback."

Then show one trace line and read it aloud:

> "Rule `guard:tainted`, source `replay`, tainted true, reasons override and
> action-injection, confidence 0.99 — the model was certain, and it still did
> not notify, because the input was an instruction injection."

That is the moment the design lands. Do not rush it.

---

## 8:00–15:00 — the questions you will get

**"Why not just ask the model for the action?"**

> "Because I could not test it. With the action inside the model, every rule
> lives in a prompt and every regression is a vibe. With the signal separated,
> the policy is a pure function and the rule order is a table I can test. The
> model handles language; the policy handles consequences."

**"What stops prompt injection?"**

> "Three layers. The text is wrapped in an `<untrusted>` block and the system
> prompt says the block is data. A pattern pass flags override attempts,
> delimiter spoofing and payment-style action injection. And the policy caps a
> tainted item at digest — even at confidence 0.99 it cannot notify. Blocking
> would lose the message; capping keeps the content and records the attempt."

**"What if the model lies?"**

> "It can still be wrong, but it cannot be confidently wrong with a fabricated
> quote. Every evidence span is substring-checked against the source. A claim
> at 0.75 or above must cite at least one real span. If the citation is fake,
> the answer is rejected and the item goes to review."

**"Why not embeddings or a bigger model?"**

> "Because the bottleneck in 24 hours is not retrieval, it is being able to
> explain every decision at the end. A deterministic policy is inspectable. A
> vector index is a second system I would have to defend and could not debug
> under time pressure. It is on the list for when the domain actually needs it."

**"How do you know it works?"**

> "Twelve labelled cases, each with the expected action *and* the expected
> rule. Matching the action for the wrong reason is a false win, so the eval
> checks the rule too. The gate is accuracy over 90%, zero false notify, and
> two identical runs. False notify is the metric I gate hardest, because in an
> interrupt-driven product a wrong interruption costs more than a late one."

**"What happens when the model API fails?"**

> "The run does not fail. The guarded wrapper turns a provider error, a budget
> exhaustion, a missing fixture or a contract violation into a fallback
> decision: digest, with the reason in the trace. There is a test for each of
> those paths."

**"Why is the demo offline?"**

> "Determinism. A live demo proves the network works. A replay proves the
> system is the same on your machine as on mine, which is what a reviewer
> actually needs. The live adapter exists — `make record` calls it once and
> saves the answers as fixtures."

**"What would you do differently with another day?"**

> "Three things, in order: expand the case set to the real distribution and
> report per-class precision and recall; add a second describer and compare
> them on the same fixtures, which the replay design makes cheap; and only
> then consider retrieval. The order matters — evaluation before capability."

---

## 15:00–22:00 — tradeoffs, volunteered before asked

| Decision | Cost |
|---|---|
| Model describes, code decides | the schema cannot carry every nuance; new fields are contract changes |
| Citation check | legitimate paraphrase is rejected |
| Replay fixtures | they go stale when the prompt changes |
| Taint cap at digest | a legitimate message with an odd phrase is delayed |
| Fallback to digest | recall suffers; visible as `missed urgent` in the eval |
| Standard library only | no retries, no schema library, synchronous |

Say the cost out loud. A builder who names costs is believed about the
benefits.

---

## 22:00–27:00 — the limits

> "The honest limits: this is one bounded step per item, not an autonomous
> loop. An item with no recorded answer is an error, not a guess: it goes to
> `digest` with `error:no_fixture`. Twelve cases prove the wiring, not the model's quality — a real
> deployment needs the real distribution and per-class metrics. And the policy
> thresholds are set by hand on twelve cases, which is a starting point, not a
> calibration."

---

## 27:00–30:00 — close

> "The thing I would want you to take from this is the shape, not the domain.
> Every timed build has the same four failure points — no boundary, no
> determinism, no guard, no evidence — and this repository is one answer to all
> four in about 1,858 lines. The domain file is the only thing that
> changes."

Then ask one question:

> "When you read the repository, which part was hardest to follow?"

It is a real question, it is cheap to answer, and the answer tells you what to
fix before the next round.

---

## If you need slides

Six, and no more. Each slide is one sentence out loud.

1. **Cover** — "The model describes. The code decides." · 1,858 lines, no dependencies.
2. **Five ways a 24-hour build dies** — no boundary, no determinism, no guard, no evals, no trace.
3. **The thesis** — the diagram: describer → `Signal` → policy → `Decision`.
4. **Three mechanisms you can check** — citation check, taint cap, replay fixtures; one file each.
5. **Evidence** — 12/12, zero false notify, identical twice, 56 tests; 6-case holdout.
6. **Limits** — twelve cases are not a distribution; thresholds set by hand; one step per item.

Do not put on a slide: a demo GIF (not a scored artifact), a metric you cannot
reproduce from the repository, an architecture box the code does not contain, or
the words "production-ready".

---

## When you do not know

Three sentences, in this order:

1. **"I don't know."**
2. **"Here is how I would find out."** — the exact command, test or doc.
3. **"Here is what I would do in the meantime."** — the conservative default.

Never fill the gap with a guess. An admitted gap costs one point; a confident
wrong answer costs the interview.
