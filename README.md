# Genesis

Genesis orchestrates startup tasks in Dart and Flutter applications. It runs
configuration, initialization, and application startup in separate phases and
uses Dart types to order tasks and share startup values.

The runtime supports Android, iOS, macOS, Windows, Linux, Web, and OHOS with
an OHOS-enabled SDK. It requires Dart 3.8 or later and runs on the Dart SDK
without Flutter. The Doctor command runs on the Dart VM.

## Installation

```sh
dart pub add genesis
```

For a Flutter project, use `flutter pub add genesis`.

## Quick start

Register providers and tasks before running a startup phase. Each task declares
the types it needs in `requires`. A task can return an `output` value for other
tasks to read with `genesisReadProvider<T>()`.

```dart
import 'package:genesis/genesis.dart';

class AppConfig {
  const AppConfig(this.locale);

  final String locale;
}

class MessageCatalog {
  const MessageCatalog(this.greeting);

  final String greeting;

  static Future<MessageCatalog> load(String locale) async {
    return MessageCatalog(locale == 'es' ? 'Hola' : 'Hello');
  }
}

Future<void> main() async {
  const packageId = 'example_app';
  genesisRegisterPackageTasks(
    packageId: packageId,
    providers: [
      GenesisProviderDescriptor(
        id: '$packageId::provider::appConfig',
        packageId: packageId,
        provides: AppConfig,
        register: () => genesisRegisterProvider(() => const AppConfig('en')),
      ),
    ],
    tasks: [
      GenesisTaskDescriptor.init(
        id: '$packageId::init::loadMessages',
        packageId: packageId,
        requires: [AppConfig],
        output: MessageCatalog,
        run: () => MessageCatalog.load(genesisReadProvider<AppConfig>().locale),
      ),
      GenesisTaskDescriptor.execution(
        id: '$packageId::execution::greet',
        packageId: packageId,
        requires: [MessageCatalog],
        run: () async {
          print(
            '${genesisReadProvider<MessageCatalog>().greeting} from Genesis!',
          );
          return null;
        },
      ),
    ],
  );

  await genesisRunExecution(packageId: packageId);
}
```

Run the example from a checkout with `dart run example/main.dart`.

## Startup phases

| Phase | Entry point | Typical use |
| --- | --- | --- |
| Configure | `genesisRunConfigure` | Configure clients and wire adapters. |
| Init | `genesisRunInit` | Initialize shared services and storage. |
| Execution | `genesisRunExecution` | Start application workflows. |

Each entry point also runs its prerequisite phases. Tasks in the same phase can
run concurrently when their dependencies are ready. Successful work is reused
on subsequent calls. Calling a phase again after a failure retries failed work.

- Use `requires` for typed dependencies and `provides` for readiness tokens
  that do not carry a value. Use `output` when a task returns a value.
- Providers are lazy by default. Set `eager: true` to construct a provider at
  startup. Eager providers cannot depend on task outputs.
- Use `GenesisCondition` to select platforms or build modes. Make sure each
  selected task's dependencies are available in the same environment.
- Execution tasks without outputs can use `GenesisTaskSchedule.deferred` or
  `GenesisTaskSchedule.idle` to schedule background work. Idle scheduling
  yields to the Dart event loop.

For multi-package startup, register each package and pass its direct Genesis
package IDs in `dependencies`. Start the application by passing its package ID.
Use `genesisDescribePlan(packageId: ...)` to inspect the registered graph and
`GenesisRunReport.toJson()` to examine execution results.

## Annotations and Doctor

`@GenesisTask` and `@GenesisProvider` are available for use with compatible
code-generation tools. Install and run those tools separately to generate
registrations and the `.dart_tool/genesis_graph.json` file. The quick start
uses direct registration and runs without a generator.

When a compatible tool has produced a graph file, Doctor can check it or
render it as a Mermaid flowchart.

```sh
dart run genesis:doctor --help
dart run genesis:doctor --path . --check
dart run genesis:doctor --path . --graph
```

Use `--workspace --path <directory> --root <package-id>` to inspect graphs
reachable from one package across a directory tree. Add `--json` to get
machine-readable output with `--check`.

## Development

```sh
dart pub get
dart analyze
dart test
dart test --platform chrome test/runtime_environment_test.dart test/genesis_scheduler_test.dart
dart pub publish --dry-run
```

See [DESIGN.md](DESIGN.md) for planning, scheduling, and platform details.
