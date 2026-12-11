# Decisions, and what each one costs

An architecture note that only lists benefits is marketing. Each decision below
names the price paid for it.

## ADR-1 — The model describes; the code decides

**Decision.** A model call returns a `Signal` (category, sentiment,
mentions_user, confidence, evidence). It never returns an action. An ordered
policy maps `Signal` to `Decision`.

**Why.** Two reasons, both practical:

- *Testability.* The policy is a pure function. The rule order can be tested
  with no model, no network and no fixtures. Seven of the 30 tests are about the
  policy, not the model.
- *Explainability.* "This notified because rule `policy:vip` fired" is a
  sentence a reviewer can check. "The model said so" is not.

**Cost.** The model cannot express nuance it sees but the schema does not
carry. When that happens the fix is a new field on `Signal`, which is a small
contract change — not a new prompt.

## ADR-2 — Evidence must be quoted, and the quote is checked

**Decision.** Every `Signal` may carry spans. A span that does not occur in the
source text rejects the whole answer. A claim at `confidence >= 0.75` must cite
at least one span.

**Why.** It converts an unfalsifiable claim into a checkable one. A model that
invents a quote is caught by a substring test, in microseconds, before the
decision is made.

**Cost.** Legitimate paraphrase is rejected. A model that summarises instead of
quoting loses its answer. The prompt says "copy verbatim", and the failure mode
is a `guard:rejected` line — visible in the trace, not silent.

## ADR-3 — Replay fixtures instead of a live call in the demo

**Decision.** `demo` and `eval` read `fixtures/replay.json`, keyed by item id. A
live call happens only in `record`, explicitly.

**Why.** Determinism is the difference between a demo and a claim. The same
input produces the same decision on any machine, offline, with no key and no
rate limit. It also makes the eval gate meaningful in CI.

**Cost.** Fixtures go stale when the prompt changes. `make record` re-creates
them, and the fixtures are reviewable JSON — which is better than an opaque
cache.

## ADR-4 — Tainted input is capped at `digest`, not blocked

**Decision.** Text that matches an injection pattern still gets classified, but
its action can never be `notify`. It goes to `digest`, with the reason in the
trace.

**Why.** Blocking loses the message and hides the attempt. Capping preserves
the content for the human, records the attempt, and removes the attacker's only
goal — causing an action.

**Cost.** A legitimate message that happens to contain a phrase like "ignore
previous" is delayed by one digest cycle. That is the cheaper error, and the
patterns are narrow for exactly this reason.

## ADR-5 — Fallback goes to human review, never to notify

**Decision.** Budget exhaustion, a missing fixture, a provider error and a
contract rejection all produce `digest`.

**Why.** In an interrupt-driven product the two errors are not symmetric. A
missed notification is noticed late; a wrong notification is noticed
immediately and costs trust. The policy is biased accordingly, deliberately.

**Cost.** Recall suffers. The eval reports `missed urgent` separately so the
bias is visible and tunable rather than hidden.

## ADR-6 — Standard library only

**Decision.** No dependencies. `urllib` for HTTP, `unittest` for tests,
`dataclasses` for the contract.

**Why.** A judge clones the repository and runs it. Every dependency is a
chance for that to fail. It also keeps the whole kit readable in one sitting.

**Cost.** No retries library, no schema library, no async. The kit is
synchronous and boring; that is acceptable for a bounded step per item and it
is the right trade at this size.

## What is deliberately missing

| Missing | Why it is missing | When it would be added |
|---|---|---|
| Semantic retrieval | the reference domain needs none | when items are documents, not messages |
| A retry/backoff policy on the adapter | the guarded wrapper already fails safe | when the challenge requires throughput |
| A web UI | the trace and the CLI are the product | if a judge needs a visual |
| Multi-step tool loops | a 24-hour build cannot debug an unbounded loop | after the single step is proven |
