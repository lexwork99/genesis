# Genesis

[![genesis version](https://img.shields.io/pub/v/genesis?label=genesis&style=flat-square)](https://pub.dev/packages/genesis)
[![genesis_generator version](https://img.shields.io/pub/v/genesis_generator?label=genesis_generator&style=flat-square)](https://pub.dev/packages/genesis_generator)
[![Pub likes](https://img.shields.io/pub/likes/genesis)](https://pub.dev/packages/genesis)
[![Test on multiple Dart SDKs](https://github.com/lexwork99/genesis/actions/workflows/test.yml/badge.svg?branch=main&event=push)](https://github.com/lexwork99/genesis/actions/workflows/test.yml)
[![Runtime coverage](https://coveralls.io/repos/github/lexwork99/genesis/badge.svg?branch=main)](https://coveralls.io/github/lexwork99/genesis?branch=main)

Genesis is a modular startup framework for Dart and Flutter. The name means
“origin” or “beginning”. Genesis brings an app's modules together and gets
their services ready to use.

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

[Billbook](https://billbook.net.cn/), a personal expense tracking and budgeting
app for Android and iOS, uses Genesis in its production startup flow.

| Package | Role | Minimum Dart SDK |
| --- | --- | --- |
| [`genesis`](https://pub.dev/packages/genesis) | Runtime, annotations, and Doctor CLI | 3.8 |
| [`genesis_generator`](https://pub.dev/packages/genesis_generator) | Code generation and startup graph validation | 3.9 |

## Before and after Genesis

These Flutter examples use generic task names to illustrate the startup
structure used by Billbook.

### Before Genesis

`main.dart` calls each initializer and wires the dependencies by hand.

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final settings = await openLocalSettings();
  final api = await createApiClient(settings);
  await loadFeatureFlags(api);
  await initializeMonitoring();
  await initializeSignIn(api);
  await initializePayments();
  await initializePush();
  await startAppServices();

  runApp(const MyApp());
}
```

### With Genesis

When all startup tasks can run at launch, `main.dart` has one startup call.

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await runGenesis();
  runApp(const MyApp());
}
```

`lib/genesis.dart` selects the container packages and includes app-specific
configuration and tasks by feature. Each container owns its initialization
logic and can be reused by another app.

```text
app/lib/
├── main.dart
├── genesis.dart
├── genesis.g.dart             # generated
└── genesis/
    ├── feature_flags.dart
    └── app_services.dart
packages/
├── settings_container/
├── api_container/
├── monitoring_container/
├── sign_in_container/
├── payments_container/
└── push_container/
```

`runGenesis()` runs `configure`, `init`, and `execution`. Genesis resolves
dependencies across packages. For example, the API client can consume local
settings, and the feature flags task can consume the API client. Independent
tasks in the same phase can run together.

### When startup requires privacy consent

Keep `configure` limited to work the app can do before consent, such as
loading local settings for the app shell. Place SDK initialization that requires
consent in `init` and workflows that depend on it in `execution`.

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await bootstrapWithConsent();
  runApp(const MyApp());
}

Future<void> bootstrapWithConsent() async {
  final hasConsent = await PrivacyConsent.isGranted();
  await runGenesisConfigure();

  if (hasConsent) {
    await runGenesisExecution();
  } else {
    await PrivacyConsent.runWhenGranted(runGenesisExecution);
  }
}
```

`PrivacyConsent` represents the app's consent flow. `runWhenGranted()`
registers the callback and returns while consent is pending, so the shell can
render. Once the user agrees, the callback runs `init` and `execution`, reusing
the completed `configure` work. With saved consent, those phases run before
`runApp()`.

See the [Flutter container guide](docs/flutter-containers.md) for a complete workspace example.

## Usage

### Install the runtime and generator

Add `genesis` as an application dependency. Add the generator and
`build_runner` as development dependencies. This setup requires Dart 3.9 or
later.

```yaml
dependencies:
  genesis: ^2.0.1

dev_dependencies:
  build_runner: ^2.7.1
  genesis_generator: ^2.0.1
```

Run `dart pub get` in your app directory. For a Flutter app, run
`flutter pub get` instead.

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

Run `dart run bin/main.dart` to print `Hello from Genesis!`. In a Flutter app,
[initialize the Flutter binding and await Genesis before calling `runApp()`](docs/code-generation.md#flutter-integration).

### Validate the startup graph

Run Doctor after code generation. Use `--check` in CI and `--graph` to print
Mermaid source for the task graph.

```sh
dart run genesis:doctor --check
dart run genesis:doctor --graph
```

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
- [API reference](docs/README.md#api-reference) links to the API docs for both packages.
