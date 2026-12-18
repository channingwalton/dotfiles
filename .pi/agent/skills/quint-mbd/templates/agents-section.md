## Quint specs

The Quint specs in [quint/](quint/README.md) are the ground truth for the components that they model. Consider them for each change:

1. Before you change code, find the spec of the component. The "Source file" column of the table in `quint/README.md` names the files of each spec.
2. If the change adds, removes or changes a state, a transition, a guard or a rule of that component, change the spec first. Add an invariant or an observation for the new behaviour, and a scenario test in the `_test.qnt` file.
3. Run `QUINT_CHECK_COMMAND`, then change the code, and extend the replay driver so that it calls the new code paths.
4. Put each new behaviour in as a fault in the code, check that `QUINT_TRACE_TEST_COMMAND` fails, and revert the fault. Record the result in the Mutations table of `quint/README.md`.
5. If the change does not touch a spec, say why in the summary of the change, for example "the fingerprint is outside the model".
6. Run `QUINT_COVERAGE_COMMAND`. Each line of the code of a spec that the replay does not run must be closed, by the spec or by a rejected call of the replay driver, or be in `quint/coverage-exclusions.txt` with its reason. Before you report the change, name each fallible call, early return and new reader of the state in the changed code, and the spec action that reaches it.

Never change a spec to agree with code that is wrong. If the spec is wrong, stop and discuss it.
