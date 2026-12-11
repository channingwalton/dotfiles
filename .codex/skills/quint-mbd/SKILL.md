---
name: quint-mbd
description: "Model-based development with Quint: build the specs, check them by simulation, and replay their traces on the real code from the commit check. Set up the checks for the stateful components of a repository, or take a requirements doc (docs/NNN.md) from spec to working code."
disable-model-invocation: true
argument-hint: "[scope | docs/NNN.md]"
---

# Quint model-based development

Each spec is an executable Quint model of one component, and the code follows its spec. Random runs of the spec replay on the real code, so that the build fails when the code and its spec disagree. This skill has two workflows:

- **Setup** ([SETUP.md](SETUP.md)): build a spec for each stateful component that exists, and add the check scripts, the trace replay, the build tasks, the report and the documentation. When the checks exist, extend them.
- **Spec to code** ([SPEC-TO-CODE.md](SPEC-TO-CODE.md)): take a requirements doc to a spec, then to code that agrees with the spec. This workflow needs the checks that setup makes.

## Choose the workflow

Choose from the argument of the command:

- A requirements doc, such as `docs/002.md`, or a request for the next doc: do spec to code.
- A scope, such as a folder or a list of components, or a request for specs only or to examine the checks: do setup.
- No argument: if the project has no Quint checks, do setup. Otherwise, ask the user which workflow to do.

Then read the file of that workflow, and do its steps.

## Rules for both workflows

- Use the quint:quint-modeling skill to build each spec, and the quint:quint-lang skill for syntax and the command-line tool.
- The property is the conformance of the code to its spec. So model each detail of the code that quint:quint-modeling hides by default: the concrete data structure, the lock, the statements of a concurrent method, and the queries. Use `observation` definitions in place of its `--witnesses` checks, because the check scripts read the counts that `quint run` gives for them. [PATTERNS.md](PATTERNS.md) has the conventions.
- Check with `quint run`. Exhaustive model checking (`quint verify`) is outside this work.
- A green build is evidence only for the specs and traces it actually ran. Use the acceptance checks in [SETUP.md](SETUP.md#phase-5-build-integration) for existing and new build tasks.
- Change the production code only to implement a requirements doc, never to make it testable. The one other change is a mutation (a fault put in on purpose to test a check). Revert each mutation at once.
- Use `command cp -f` and `command mv -f` (not `cp` and `mv`) when you script file operations. To change a file in a script, write a temporary file and move it over the original, because `sed -i` differs between BSD and GNU.
- Leave the commit to the user.
