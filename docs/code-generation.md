# Code generation

Start with the [quick start](../README.md#usage) or the
[runnable example](../example/). Declare startup functions in `lib/genesis.dart`
and include `part 'genesis.g.dart';`. Run `dart run build_runner build` from the
package directory to generate the Dart part and `.dart_tool/genesis_graph.json`.

## Providers and tasks

A `@GenesisProvider()` function returns either a concrete type `T` (synchronous
lazy provider) or `Future<T>` (asynchronous lazy provider with single-flight
caching and retry on failure), keyed by `T`. The runtime constructs the value
on first use. Set `eager: true` on synchronous providers to construct them
before tasks run. Eager providers can depend on other synchronous providers.
Providers also accept an optional `condition: GenesisCondition(...)` so
mutually exclusive platform or build-mode implementations (including Web async
and Native sync) can provide the same type.

`@GenesisProvider()` and `@GenesisTask()` functions can take required positional
parameters. Genesis injects task and async provider parameters with
`await genesisReadProviderAsync<T>()` and keeps synchronous provider parameters
synchronous with `genesisReadProvider<T>()`. Synchronous providers cannot depend
on active async providers. A task's non-void return value becomes a typed
output. Use `requires` for an ordering dependency without a parameter (for an
async provider, `requires` preserves transitive task ordering without
materializing the provider) and `provides` for a readiness token without a
return value.

## Startup phases

| Phase | Generated runner | Typical use |
| --- | --- | --- |
| `configure` | `runGenesisConfigure()` | Configure clients and wire adapters. |
| `init` | `runGenesisInit()` | Initialize shared services and storage. |
| `execution` | `runGenesisExecution()` | Start application workflows. |

Each runner waits for its prerequisite phases. `runGenesis()` runs all three.
Within each phase, tasks can run concurrently as their dependencies become
ready. Use `GenesisCondition` to select platforms and build modes. A task's
required types must be available whenever its condition matches.

## Flutter integration

Use `flutter pub get` to resolve your app's dependencies and
`dart run build_runner build` to generate the runner. From `lib/main.dart`,
initialize the Flutter binding before running startup tasks that use plugins.
For an app that waits for startup before displaying the first screen, call
`runApp` after `runGenesis()` completes. In this snippet, `MyApp` is the widget
defined in your application.

```dart
import 'package:flutter/widgets.dart';

import 'genesis.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await runGenesis();
  runApp(const MyApp());
}
```

If your app schedules background startup work with `GenesisTaskSchedule.idle()`,
register a post-first-frame waiter via `genesisConfigureIdleWaiter` (either
before `runGenesis()` or inside a `configure` task) so idle tasks wait until
Flutter finishes rendering its first frame instead of competing with `runApp()`.

Use conditional imports for platform-specific code when targeting Web. A
`GenesisCondition` filters task execution after the app has compiled.

For a multi-package Flutter app, see the
[Flutter container guide](flutter-containers.md) for SDK boundaries, app-owned
options, and phase entry points.

## Multi-package startup

For each package that declares Genesis providers or tasks, generate its own
`lib/genesis.g.dart`. In the consuming package's `lib/genesis.dart`, import
`package:<dependency>/genesis.dart` for each direct Genesis dependency declared
in `pubspec.yaml`. Keep the generated bootstrap function in scope without an
import prefix. For example, an import for `feature` can use
`show bootstrapGenesisForFeature` plus any types the consuming package uses.
The generated runner calls those bootstrap functions when the application starts.

Generation checks for duplicate type sources, provider cycles, and invalid
phase dependencies across the reachable packages. It evaluates each platform
and build mode separately. After generating each package, run
[Doctor in workspace mode](doctor.md#workspace-checks) to check the reachable
graph for issues such as missing dependencies.
