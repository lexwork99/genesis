# Flutter startup with Genesis containers

## The container model

Docker Compose describes how backend services fit together. Genesis applies
that idea to app startup. In a Flutter app that uses code generation,
`lib/genesis.dart` is where the app brings container packages together and
supplies app-specific options.

A Genesis container is a reusable Dart package that defines how an SDK or
feature starts inside the Flutter app's process. Its tasks declare the Dart
types they need and can return initialized services for other tasks to use.
Genesis uses those declarations to order startup across packages. Put startup
wiring in a separate container package when multiple apps need to initialize
the same SDK or feature.

| Layer | Owns |
| --- | --- |
| SDK | Runtime API, service contracts, and resource lifecycle. |
| Genesis container | Typed startup options, initialization tasks, and callable startup capabilities. |
| Flutter app | Container selection, app-specific options and adapters, and dependencies passed to widgets. |
| Genesis | Container registration through generated bootstraps, task ordering, and passing typed outputs to dependent tasks. |

## Example workspace

The reading app selects two containers and supplies the adapter that connects
its bundled titles to the catalog SDK. The startup sequence follows from the
containers' phases and typed inputs.

1. In `configure`, the asset container makes a `GTextAssets` reader available.
2. In `init`, the catalog task receives `CatalogOptions`. Genesis calls the
   app's provider to build those options with the asset reader. The catalog
   container uses them to load the titles.
3. After `await runGenesis()`, the app passes the loaded titles to its first
   screen.

A second app can supply a `CatalogSource` that loads titles from its own API
and reuse the catalog container's initialization task. After generating the
startup graph for each package, run [Doctor in CI](doctor.md#workspace-checks)
to catch missing startup dependencies before launching Flutter.

```text
reading_workspace/
├── pubspec.yaml
├── app/
│   ├── pubspec.yaml
│   ├── assets/titles.txt
│   └── lib/
│       ├── main.dart
│       ├── genesis.dart
│       ├── genesis.g.dart                    # generated
│       └── startup/catalog.dart
└── packages/
    ├── catalog_sdk/
    │   ├── pubspec.yaml
    │   └── lib/catalog_sdk.dart
    ├── catalog_genesis_container/
    │   ├── pubspec.yaml
    │   ├── lib/genesis.dart
    │   └── lib/genesis.g.dart                # generated
    └── text_assets_genesis_container/
        ├── pubspec.yaml
        ├── lib/genesis.dart
        └── lib/genesis.g.dart                # generated
```

To run the example on Web, create a Flutter platform scaffold from the workspace
root before adding the example files.

```sh
flutter create --empty --platforms=web --no-pub --project-name reading_app app
```

In the root `pubspec.yaml`, list all four packages. Set `resolution: workspace`
in each member to share the root dependency resolution.

```yaml
name: reading_workspace
publish_to: none
environment:
  sdk: ^3.9.0
workspace:
  - app
  - packages/catalog_sdk
  - packages/catalog_genesis_container
  - packages/text_assets_genesis_container
```

Use the following package names and dependencies in the member manifests. Set
`version: 0.1.0`, `publish_to: none`, and `environment: {sdk: ^3.9.0}` in each
example manifest. Use `^0.1.0` for the dependencies on the three local example
packages. Use the [quick start](../README.md#install-the-runtime-and-generator)
for the Genesis and `build_runner` constraints. Declare Flutter as
`flutter: {sdk: flutter}`. If you scaffolded the app, keep its lint dependency
when adding the entries below.

| Member | `name` | `dependencies` | `dev_dependencies` |
| --- | --- | --- | --- |
| `app` | `reading_app` | `flutter`, `genesis`, `catalog_sdk`, `catalog_genesis_container`, `text_assets_genesis_container` | `build_runner`, `genesis_generator` |
| `packages/catalog_sdk` | `catalog_sdk` | None | None |
| `packages/catalog_genesis_container` | `catalog_genesis_container` | `genesis`, `catalog_sdk` | `build_runner`, `genesis_generator` |
| `packages/text_assets_genesis_container` | `text_assets_genesis_container` | `flutter`, `genesis` | `build_runner`, `genesis_generator` |

Add `assets/titles.txt` in the app with one title per line, for example
`The Secret Garden` and `Treasure Island`. Register it in `app/pubspec.yaml`
under `flutter`.

```yaml
flutter:
  assets:
    - assets/titles.txt
```

## Define the SDK and its containers

`packages/catalog_sdk/lib/catalog_sdk.dart` defines the runtime API and the
source contract. The SDK can also be initialized directly by a caller in Dart.

```dart
/// Loads the titles used to initialize a catalog.
abstract interface class CatalogSource {
  Future<List<String>> loadTitles();
}

/// A catalog populated from a caller-supplied source.
final class Catalog {
  late List<String> _titles;

  /// The titles available after [initialize] completes.
  List<String> get titles => _titles;

  /// Loads and stores an immutable list of titles.
  Future<void> initialize(CatalogSource source) async {
    _titles = List<String>.unmodifiable(await source.loadTitles());
  }
}
```

`packages/text_assets_genesis_container/lib/genesis.dart` binds Flutter's asset
bundle in `configure`. The reader performs I/O when called, after the app has
initialized the Flutter binding.

```dart
import 'package:flutter/services.dart';
import 'package:genesis/genesis.dart';

part 'genesis.g.dart';

/// Reads bundled text for startup tasks.
abstract interface class GTextAssets {
  Future<String> loadText(String path);
}

@GenesisTask(phase: GenesisTaskPhase.configure)
GTextAssets _bindTextAssets() => _BundleTextAssets(rootBundle);

final class _BundleTextAssets implements GTextAssets {
  const _BundleTextAssets(this._bundle);

  final AssetBundle _bundle;

  @override
  Future<String> loadText(String path) => _bundle.loadString(path);
}
```

`packages/catalog_genesis_container/lib/genesis.dart` takes a catalog and a
source through typed options. Its `init` task awaits the SDK before publishing
`GCatalog`. The container's diagnostic task can run in the background because
the UI only needs the loaded titles.

```dart
import 'dart:developer' as developer;

import 'package:catalog_sdk/catalog_sdk.dart';
import 'package:genesis/genesis.dart';

part 'genesis.g.dart';

/// Supplies the app's catalog instance and its source.
final class CatalogOptions {
  const CatalogOptions({required this.catalog, required this.source});

  final Catalog catalog;
  final CatalogSource source;
}

/// Exposes the size of an initialized catalog to startup tasks.
abstract interface class GCatalog {
  int get titleCount;
}

@GenesisTask(phase: GenesisTaskPhase.init)
Future<GCatalog> _initializeCatalog(CatalogOptions options) async {
  await options.catalog.initialize(options.source);
  return _CatalogCapability(options.catalog);
}

@GenesisTask(
  phase: GenesisTaskPhase.execution,
  schedule: GenesisTaskSchedule.deferred(delayMs: 500),
)
void _reportCatalogSize(GCatalog catalog) {
  developer.log('Loaded ${catalog.titleCount} titles.', name: 'catalog');
}

final class _CatalogCapability implements GCatalog {
  const _CatalogCapability(this._catalog);

  final Catalog _catalog;

  @override
  int get titleCount => _catalog.titles.length;
}
```

Use typed parameters for values a task needs. When it only needs to wait for
another task, declare `requires`. For a task that only signals completion, use
`provides` with a readiness token. A task that returns a callable capability
publishes it only after initialization succeeds.

## Compose the app

`app/lib/genesis.dart` imports both containers and keeps their generated
bootstrap functions in scope. App-owned options live in `lib/startup/` parts
as the composition grows.

```dart
import 'package:catalog_genesis_container/genesis.dart'
    show CatalogOptions, bootstrapGenesisForCatalogGenesisContainer;
import 'package:catalog_sdk/catalog_sdk.dart';
import 'package:genesis/genesis.dart';
import 'package:text_assets_genesis_container/genesis.dart'
    show GTextAssets, bootstrapGenesisForTextAssetsGenesisContainer;

part 'genesis.g.dart';
part 'startup/catalog.dart';
```

In `app/lib/startup/catalog.dart`, a lazy provider builds the source and
passes it directly through the SDK contract. The asset read happens in the
container's `init` task when the SDK calls the source. Genesis follows
`CatalogOptions` through its provider to the `GTextAssets` configure output.
The catalog container can accept any `CatalogSource` through the same options.

```dart
part of '../genesis.dart';

@GenesisProvider()
Catalog _catalog() => Catalog();

@GenesisProvider()
CatalogOptions _catalogOptions(Catalog catalog, GTextAssets assets) {
  return CatalogOptions(catalog: catalog, source: _BundledTitles(assets));
}

final class _BundledTitles implements CatalogSource {
  const _BundledTitles(this._assets);

  final GTextAssets _assets;

  @override
  Future<List<String>> loadTitles() async {
    final text = await _assets.loadText('assets/titles.txt');
    return text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }
}
```

`app/lib/main.dart` awaits the critical startup work, reads the initialized SDK
instance at the composition root, and passes its data to the widget tree.

```dart
import 'package:catalog_sdk/catalog_sdk.dart';
import 'package:flutter/widgets.dart';
import 'package:genesis/genesis.dart';

import 'genesis.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await runGenesis();
  final catalog = genesisReadProvider<Catalog>();
  runApp(ReadingApp(titles: catalog.titles));
}

class ReadingApp extends StatelessWidget {
  const ReadingApp({required this.titles, super.key});

  final List<String> titles;

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      color: const Color(0xFFFFFFFF),
      textStyle: const TextStyle(color: Color(0xFF202020), fontSize: 18),
      builder: (context, child) => ColoredBox(
        color: const Color(0xFFFFFFFF),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [for (final title in titles) Text(title)],
          ),
        ),
      ),
    );
  }
}
```

### Phase boundaries

- Keep `configure` and eager providers safe to run before any consent gate.
  For a consent-gated app, await `runGenesisConfigure()`, show an app shell
  that can render without gated services, and call `runGenesisExecution()`
  after consent. That call runs `init` before `execution` and reuses successful
  configure work. Add app-specific startup workflows to `execution`.
- Use deferred execution for optional work that can finish independently of
  the first screen. If work must begin following a Flutter frame, let the app
  trigger it from a post-frame callback. A Genesis delay has no frame timing
  guarantee.
- Keep ongoing runtime access on SDK APIs delivered through the app's normal
  dependency flow. For resources with a shorter lifetime than the app, have
  the app or feature scope that owns the resource call its SDK cleanup API.

## Generate and validate

From the workspace root, resolve dependencies and build each container before
the app. To try this against a local Genesis checkout, use a root
`pubspec_overrides.yaml` with `dependency_overrides` path entries pointing to the
checkout's `genesis/` and `generator/` packages.

```sh
flutter pub get
(cd packages/text_assets_genesis_container && dart run build_runner build)
(cd packages/catalog_genesis_container && dart run build_runner build)
(cd app && dart run build_runner build)
(cd app && dart run genesis:doctor --workspace --path .. --root reading_app --check)
(cd app && flutter analyze)
```

With the Web scaffold in place, run `flutter run -d chrome` from `app/`. The
first screen lists the two bundled titles.

See [multi-package startup](code-generation.md#multi-package-startup) for
registration rules and [Doctor](doctor.md#workspace-checks) for graph checks.
