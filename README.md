# Genesis

Genesis is a modular startup framework for Dart and Flutter. The name means
“origin” or “beginning”. It reflects the framework's job of bringing an app's
modules together and getting their services ready to use.

For mobile apps, Genesis draws on the way Docker Compose assembles backend
services. Each Genesis container is a Dart package that bundles an SDK or
feature's startup logic and runs inside the app's process.

## Why use Genesis containers?

- **Reuse initialization across apps.** Put an SDK's startup tasks in a
  container once. Each app selects that container and supplies its own
  configuration and adapters.
- **Let Genesis order startup.** Declare typed inputs in `lib/genesis.dart`
  and call the generated `runGenesis()`. Genesis runs tasks in dependency
  order through `configure`, `init`, and `execution`.
  Tasks in the same phase can run concurrently once their inputs are ready.
- **Check startup wiring in CI.** Code generation catches provider cycles and
  invalid phase dependencies. [Doctor](docs/doctor.md) can check for missing
  dependencies across packages and export a Mermaid graph.

In the [Flutter container example](docs/flutter-containers.md#example-workspace),
Genesis connects an asset reader to a catalog initializer. The app supplies
an adapter for bundled titles. Another app can supply its own catalog source
and reuse the same initializer.

Billbook, a personal expense tracking and budgeting app for Android and iOS,
uses Genesis in production to initialize its app modules.
[Billbook website](https://billbook.net.cn/)

| Package | Role | Minimum Dart SDK |
| --- | --- | --- |
| [`genesis`](genesis/) | Runtime, annotations, and Doctor CLI | 3.8 |
| [`genesis_generator`](generator/) | Code generation and startup graph validation | 3.9 |

## Usage

### Install the runtime and generator

Once both packages are available on pub.dev, add them to your application's
`pubspec.yaml`. Use `dart pub get` or `flutter pub get` to resolve them. You can
try the [repository example](#examples) from a checkout using the local packages.

```yaml
dependencies:
  genesis: ^2.0.0

dev_dependencies:
  build_runner: ^2.7.1
  genesis_generator: ^2.0.0
```

For manual registration, install `genesis` alone and follow the
[runtime guide](genesis/README.md).

### Define and generate startup tasks

In `lib/genesis.dart`, declare the provider and the task that consumes it.
Genesis uses the `Greeting` parameter type to link and inject the value.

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

From your application package, generate `lib/genesis.g.dart` and the startup
graph that Doctor reads.

```sh
dart run build_runner build
```

Run `dart run build_runner watch` to regenerate as you edit.

### Start the application

From `bin/main.dart`, import the application's startup library and await the
runner. Replace `genesis_example` with your application's package name.

```dart
import 'package:genesis_example/genesis.dart';

Future<void> main() async {
  await runGenesis();
}
```

Run `dart run bin/main.dart` to print `Hello from Genesis!`. Use
`dart run genesis:doctor --check` to validate the generated startup graph.

## Examples

| Example | What it shows |
| --- | --- |
| [Generated startup](example/) | A runnable Dart application with annotated tasks, code generation, and Doctor. |
| [Manual registration](genesis/example/main.dart) | A configuration provider, an init task that returns a typed value, and an execution task that consumes it. |
| [Flutter integration](docs/code-generation.md#flutter-integration) | How to initialize the Flutter binding and run Genesis from `lib/main.dart`. |

## Documentation

- [Code generation guide](docs/code-generation.md) covers phases, dependency injection, and multi-package startup.
- [Flutter container guide](docs/flutter-containers.md) shows how to compose reusable startup packages and deliver initialized services to the app.
- [Doctor guide](docs/doctor.md) covers graph validation, JSON output, and Mermaid diagrams.
- [Design notes](DESIGN.md) cover scheduling and diagnostics in Chinese.
- [API reference](docs/README.md#api-reference) links to the package API docs and shows how to generate them locally.

## Development

From the repository root, use Dart 3.9 or later. Generate the example's code
before analyzing the workspace.

```sh
dart pub get
(cd example && dart run build_runner build)
dart analyze
(cd genesis && dart test)
(cd generator && dart test)
```

## Publishing

The root `pubspec.yaml` defines `genesis_workspace` with `publish_to: none`.
Running `dart pub publish --dry-run` at the repository root validates that
workspace pubspec and reports missing release metadata. Use `-C` to select
one of the two release packages.

### Validate both packages

Run these commands from the repository root. Each command validates one
package and lists the files it would upload.

```sh
dart pub -C genesis publish --dry-run
dart pub -C generator publish --dry-run
```

### Publish in dependency order

Publish the runtime first.

```sh
dart pub -C genesis publish
```

Wait for the runtime version allowed by `generator/pubspec.yaml` to become
available on pub.dev, then publish the generator.

```sh
dart pub -C generator publish
```
