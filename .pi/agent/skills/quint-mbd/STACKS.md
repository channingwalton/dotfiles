# Notes for particular stacks

The workflows are the same for every language and build tool. These notes hold the facts that apply to one of them only. Read the sections that match the project, and ignore the others.

## sbt

- In sbt 2, put the body of each Quint task in `Def.uncached { ... }`, so that sbt does not cache it.
- Without `fork`, sbt runs the tests in its own process, and a test cannot see a new environment variable. Pass `QUINT_TRACES` as a system property.

## Scala

- Write the derivation of the ITF decoders once with `scala.deriving.Mirror`, because circe derives a different shape for sum types.

## Rust

- `#[serde(tag = "tag", content = "value")]` gives the ITF shape of a sum type, and the `itf` crate decodes the other encodings.
