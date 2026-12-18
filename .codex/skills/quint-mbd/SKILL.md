---
name: quint-mbd
description: "Choose how to verify a requirement. Explore designs in Quint, check a protocol, connect a model to real behaviour, or use simpler tests. Review existing evidence or implement requirements."
disable-model-invocation: true
argument-hint: "[scope | docs/NNN.md]"
---

# Quint model-based development

Choose the method from the claim. A class with state can need only property tests. A pure function may participate in a protocol whose safety depends on the order of events.

## Before choosing a tool

1. **Claim.** Write the property in one sentence using terms a user of the system understands. Give an execution or input that would refute it and the decision this would change. Clarify ambiguity that changes the answer. No prior incident is needed.
2. **Parties.** Who can act independently? Which effects can persist, arrive late or remain invisible? What assumptions restrict those choices?
3. **Method.** Use [DECISIONS.md](DECISIONS.md) to compare direct tests, a temporary experiment and a lasting model. Ask what the cheapest credible alternative misses. If the model adds no useful distinction, use the alternative.
4. **Challenge.** For a model, show the important cases are reachable and a deliberately broken rule can be detected. Weaken assumptions. Try a failure sequence derived from the requirement independently of the design.
5. **Evidence.** State exactly what was simulated, checked to a bound or proved, and under which assumptions. Choose how to check the real system separately. Record the reason for or against replay.
6. **Exit.** Stop refining when the question is answered. Retire the experiment or name the rule, evidence and changes that justify maintaining it.

Record these decisions in the project's verification matrix or a small table. Reuse existing evidence. Apply the process per claim, including interactions across components.

## Route the work

- **Review or setup** for a scope or repository. Inventory claims and existing evidence. For a review only, report gaps and stop. For design work follow [DECISIONS.md](DECISIONS.md). For conventional checks use the project's test workflow. For replay setup only, read [SETUP.md](SETUP.md).
- **Implement requirements** for a document or a request for the next document. Follow [SPEC-TO-CODE.md](SPEC-TO-CODE.md) for the selected methods. Without an argument start with a review.
- Use quint:quint-modeling and quint:quint-lang for models, and quint:quint-verification to plan verification. Read [PATTERNS.md](PATTERNS.md) and [REPLAY.md](REPLAY.md) for replay conventions only when replay is selected.

## Project safeguards

- Preserve existing checks. An explicit project obligation remains until changed by agreement. Apply project policy for build tasks, coverage, reports and approval.
- Change production code only to implement requested requirements or to test a fault temporarily. Revert each deliberate fault immediately. Do not change intended behaviour to make a check pass.
- When scripting file operations use `command cp -f` and `command mv -f`. Prefer a temporary file and rename for portable edits.
- Leave the commit to the user.
