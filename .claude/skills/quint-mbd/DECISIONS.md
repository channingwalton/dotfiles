# Choose the evidence for each rule

## Compare methods

Start from the requirement before looking at implementation fields. Is the uncertainty in individual values, the sequence of events, or the policy itself? Could a simpler test distinguish the competing behaviours?

| Claim or question | First method to consider |
| --- | --- |
| One input determines one result | Examples, generated properties or fuzzing over values and boundaries |
| One caller chooses a sequence of local operations | Stateful property tests with a simple independent reference |
| Correctness depends on interleavings, partial knowledge, delayed effects, recovery, or a global history | A small Quint model of the protocol |
| Candidate policies allow different histories | A design experiment comparing them against the same properties and assumptions |
| An external dependency actually behaves as assumed | A contract check, integration test, operational control or monitor |

These are starting points. A sequential algorithm can warrant model checking if a subtle progress claim requires exploring every permitted choice. Investigate invisible external effects, durable versus volatile state, waits between a read and its dependent write, and history constraints such as ordering and quotas. When direct tests suffice despite these risks, name the substitute check and why it covers the risk.

**Editor.** Generate edit sequences to test whether undo followed by redo restores the document. Two stacks alone give little reason to use Quint. Add a second writer who edits during undo and the question becomes which concurrent changes must survive.

**Rolling upgrade.** A table may test every pair of reader and writer versions. It cannot establish that every reachable reader can parse every record it receives. A new writer can persist a record before an operator rolls back to an old reader. Compare deployment policies with two versions and one durable record. Stopping new writes alone leaves that record behind.

## Define the abstraction

List actors, what they know, what they can change and what survives a failure. Allow independent behaviour, then restrict it with named assumptions. Derive adversarial histories from the requirement and assumptions alone, before reading the proposed solution where possible. Include another reader's examples when available. Treat any relevant history the model cannot express as a gap.

Keep the smallest domains that preserve conflicting choices and identities. Merge two states only if their difference cannot affect the claim under a possible continuation. Split actions where another actor can observe or intervene, or a failure could leave a different outcome. Justify hidden waits. Remove detail that changes neither the possible outcomes nor the ability to observe a violation.

## Challenge the model

1. State safety and progress separately. Identify fairness and environmental premises. Exercise a successful history and witness each critical precondition. If it is unreachable, investigate vacuity. Reaching it does not prove the property.
2. Simulate for quick feedback. Break a rule and require the intended failure, then restore it. Weaken each material environmental assumption separately, predict the effect and check it. A property that survives may need fewer assumptions. Save counterexamples and identify untested premises.
3. Prioritise `quint verify` for consequential decisions, rare event orders or a claim requiring stronger evidence. Check the chosen policy against the property that decided it. Reduce irrelevant state first. Consider TLC for finite exploration and temporal properties, bounded symbolic checking for a fixed depth, and induction for a stronger safety claim.
4. Record instance, assumptions, command, backend, time and result. For sampling report runs, steps and seed. For bounded checking report the bound. For exhaustive exploration name the finite instance. For proof state the exact theorem and premises. A timeout or unavailable tool leaves a gap. A step bound alone cannot establish eventual progress. Keep that claim open until checked with appropriate fairness assumptions.

## Link the model to reality

Decide the link separately for each claim. Document who owns each assumption and how it is checked. Name missing checks explicitly. Verification of a model alone establishes no implementation claim.

- **Experiment.** Define the decision and exit evidence up front. Keep the model outside automated replay discovery, for example in `quint/experiments/` when discovery is top-level. Record the date, alternatives, findings, counterexamples, assumptions and last model revision. Turn failing histories into real regression tests when implementing the decision. Show failure before the fix where possible. Retire or promote the experiment in that change. In design-only work record pending implementation evidence.
- **Lasting contract.** A stable rule spanning services, people or operational procedures can outlive a particular implementation. Maintain the model with repeatable checks, owners and change triggers. Connect it to deployment checks, monitors, trace-derived scenarios or other named evidence. Justify why replay adds little or cannot control the relevant choices. For the upgrade example, check the rollout gate and test rollback with an existing new-format record.
- **Replay.** Prefer ongoing replay when changes to intricate state transitions can break observable behaviour across calls and the real boundary can be driven. Name the inputs, observations, controllable choices and substitutions. Use the project's replay acceptance checks. Identify any remaining model-only claims.

## Check the boundary between models

For each choice left unconstrained by a model, name the caller or environment that decides it and link the actual check of that decision. For each interaction between maintained models:

- Map caller operations to accepted and rejected actions of the callee. Identify events in the reverse direction that reset or invalidate caller state.
- Share event types where possible and handle each case explicitly. Otherwise document the mapping and check it for omissions.
- Exercise at least one scenario through the real caller and callee. Mutate the caller, for example by skipping a reset or passing a stale ID. Require a named test to detect the fault and revert it immediately.
- If a failure sequence still cannot be expressed, try a small joint design experiment.

## Stop or change course

Stop when the decision is made or further refinement adds no relevant actor, ordering or property. If each new failure requires another literal value, move that part to generated tests. Revisit the boundary when evidence contradicts an assumption, a new actor can intervene, or misses repeat.

Before retiring a maintained model, map each property and scenario to replacement evidence. Reproduce prior misses, rerun relevant mutations against the replacements and update all references. Preserve existing checks until the replacements support the claims or the project explicitly accepts the gaps.
