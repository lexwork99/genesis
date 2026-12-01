# Generated startup example

The [Genesis example project](https://github.com/lexwork99/genesis/tree/main/example)
contains the dependency setup, annotated startup functions, and a Dart entry
point you can run from a checkout.

From the repository root, run the following commands to generate and execute
its startup task and check the resulting graph.

```sh
cd example
dart pub get
dart run build_runner build
dart run bin/main.dart
dart run genesis:doctor --path . --check
```
