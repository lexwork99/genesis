# genesis_generator

[![genesis version](https://img.shields.io/pub/v/genesis?label=genesis&style=flat-square)](https://pub.dev/packages/genesis)
[![genesis_generator version](https://img.shields.io/pub/v/genesis_generator?label=genesis_generator&style=flat-square)](https://pub.dev/packages/genesis_generator)
[![Pub likes](https://img.shields.io/pub/likes/genesis_generator)](https://pub.dev/packages/genesis_generator)
[![Test on multiple Dart SDKs](https://github.com/lexwork99/genesis/actions/workflows/test.yml/badge.svg?branch=main&event=push)](https://github.com/lexwork99/genesis/actions/workflows/test.yml)
[![Runtime coverage](https://coveralls.io/repos/github/lexwork99/genesis/badge.svg?branch=main)](https://coveralls.io/github/lexwork99/genesis?branch=main)

Generates typed startup registrations and diagnostic graphs for
[Genesis](https://github.com/lexwork99/genesis).
Use Dart 3.9 or later to run the generator.

## Installation

Add the [Genesis runtime](https://pub.dev/packages/genesis) to your application
and add the generator and `build_runner` as development dependencies.

```yaml
dependencies:
  genesis: ^2.2.0

dev_dependencies:
  build_runner: ^2.7.1
  genesis_generator: ^2.2.0
```

Run `dart pub get` in your app directory. For a Flutter app, run
`flutter pub get` instead.

## Usage

### Define and generate startup tasks

In `lib/genesis.dart`, declare typed providers and annotated startup tasks.
The generator uses each task parameter's type to find the value it needs.

```dart
import 'package:genesis/genesis.dart';

part 'genesis.g.dart';

/// The message printed by the startup task.
class Greeting {
  const Greeting(this.message);

  final String message;
}

@GenesisProvider()
Greeting _greeting() => const Greeting('Hello from Genesis!');

@GenesisTask(phase: GenesisTaskPhase.execution)
void _start(Greeting greeting) {
  print(greeting.message);
}
```

Generate from the application package directory.

```sh
dart run build_runner build
```

Use `dart run build_runner watch` to regenerate as you edit. The builder writes
`lib/genesis.g.dart` and `.dart_tool/genesis_graph.json`.

### Run and validate startup

In `bin/main.dart`, import the application's startup library and await
`runGenesis()`. Replace `genesis_example` with your application's package name.

```dart
import 'package:genesis_example/genesis.dart';

Future<void> main() async {
  await runGenesis();
}
```

Run the application and validate its startup graph from the same package.

```sh
dart run bin/main.dart
dart run genesis:doctor --check
```

See the [runnable example](https://github.com/lexwork99/genesis/tree/main/example)
for the workspace setup, annotated tasks, and application entry point.

## Generated registrations

- Typed provider registrars for `@GenesisProvider` functions.
- Task descriptors for configure, init, and execution.
- A `GenesisPackageManifest` used by runtime diagnostics.
- Bootstrap functions for directly imported Genesis dependencies.

`@GenesisProvider` functions may return a concrete type `T` (sync lazy
provider) or `Future<T>` (async lazy provider with single-flight caching and
retry on failure). `@GenesisProvider` and `@GenesisTask(phase: ...)` methods
may use required positional provider object parameters. The generator injects
task and async provider parameters with `await genesisReadProviderAsync<T>()`,
keeps sync provider parameters synchronous with `genesisReadProvider<T>()`, and
statically rejects any sync provider that depends on an active async provider.
`@GenesisTask(requires: ...)` records order-only dependencies, and
`@GenesisTask(provides: ...)` records readiness tokens that do not require a
function return value.

`@GenesisProvider(eager: true)` (sync only) and `GenesisCondition` values on
both providers and tasks are emitted into descriptors and graph metadata so
runtime planning and doctor output stay aligned. Mutually exclusive providers
and task outputs can share a type.

The builder checks that `lib/genesis.dart` imports each direct Genesis
dependency. It checks for duplicate type sources, provider cycles, and invalid
phase dependencies after applying task conditions for each platform and build
mode. Mutually exclusive task outputs can share a type. Run Doctor on the
resulting graph to check for missing dependencies.

## Documentation

- [Code generation guide](https://github.com/lexwork99/genesis/blob/main/docs/code-generation.md) covers Flutter and multi-package integration.
- [Flutter container guide](https://github.com/lexwork99/genesis/blob/main/docs/flutter-containers.md) shows generation across an app and its reusable containers.
- [Doctor guide](https://github.com/lexwork99/genesis/blob/main/docs/doctor.md) covers graph checks and diagrams.
- [Generator API reference](https://pub.dev/documentation/genesis_generator/latest/) documents the builders.
- [GitHub repository](https://github.com/lexwork99/genesis) contains the source code and contribution instructions.
