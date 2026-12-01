# Doctor

Doctor inspects `.dart_tool/genesis_graph.json` written by `genesis_generator`.
Run `dart run build_runner build` in the package before running Doctor.

## Inspect a package

From an application package such as [`example/`](../example/), run the command
that matches the output you need.

```sh
dart run genesis:doctor --path .
dart run genesis:doctor --path . --check
dart run genesis:doctor --path . --check --json
dart run genesis:doctor --path . --graph
```

The first command prints a startup summary. `--check` exits with a nonzero
status if graph validation fails, which makes it suitable for CI. Add `--json`
for a machine-readable summary or check result. `--graph` prints a Mermaid
flowchart of providers, tasks, and their dependencies.

## Workspace checks

Generate the graph in each participating package. From an application package,
point Doctor at the directory containing those packages and pass the app's
package name to `--root`. The following command checks the graph reachable from
`genesis_example` when run in this repository's `example/` directory.

```sh
dart run genesis:doctor --workspace --path .. --root genesis_example --check
```

Run `dart run genesis:doctor --help` for the full option list.
