# Genesis example

This Dart application declares a `Greeting` provider and a startup task in
[`lib/genesis.dart`](lib/genesis.dart). The generated runner injects the provider
into the task when [`bin/main.dart`](bin/main.dart) starts the application.

From the repository root, run the following commands with Dart 3.9 or later.
The workspace resolves both Genesis packages from the checkout.

```sh
cd example
dart pub get
dart run build_runner build
dart run bin/main.dart
dart run genesis:doctor --path . --check
```

The application prints `Hello from Genesis!`. The build writes
`lib/genesis.g.dart` and `.dart_tool/genesis_graph.json`. Run the build again
when you change a provider or task declaration.

See the [code generation guide](../docs/code-generation.md) for Flutter and
multi-package setup.
