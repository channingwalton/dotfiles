# Notes for particular stacks

The workflows are the same for every language and build tool. These notes hold the facts that apply to one of them only. Read the sections that match the project, and ignore the others.

## sbt

- In sbt 2, put the body of each Quint task in `Def.uncached { ... }`, so that sbt does not cache it.
- Without `fork`, sbt runs the tests in its own process, and a test cannot see a new environment variable. Pass `QUINT_TRACES` as a system property.

## Scala

- Write the derivation of the ITF decoders once with `scala.deriving.Mirror`, because circe derives a different shape for sum types.

## Rust

- `#[serde(tag = "tag", content = "value")]` gives the ITF shape of a sum type, and the `itf` crate decodes the other encodings.
- For `quintCoverage`, use `cargo-llvm-cov` with the `llvm-tools-preview` component. Run `cargo llvm-cov clean --workspace`, then `cargo llvm-cov --lib --no-report -- <filter of the replay suites>`, then `cargo llvm-cov report --show-missing-lines`. The report gives absolute paths and line ranges, such as `src/a.rs: 12, 40-44`. The unit tests of a file start at its `mod tests {` line.
