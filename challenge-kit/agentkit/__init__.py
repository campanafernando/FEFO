"""agentkit — the smallest honest agent skeleton for a 24-hour challenge.

The kit exists because the hard part of a timed build is not the model call.
It is the five things that decide whether the result survives a judge:

1. a typed boundary between what the model says and what the code does;
2. a deterministic policy that can be tested without a model;
3. a guard for untrusted input, because every item the agent reads is data;
4. an eval harness with labelled cases and a cost-weighted score;
5. replayable model output, so the demo runs offline and identically twice.

Swap ``policy.py`` and ``contracts.py`` for the challenge domain and keep the
rest. Everything here is standard library only; there is nothing to install.
"""

__version__ = "0.1.0"
