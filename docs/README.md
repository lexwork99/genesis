# Genesis documentation

- [Quick start](../README.md#usage) shows how to install Genesis, annotate startup functions, and run the generated code.
- [Code generation](code-generation.md) covers provider injection, phases, Flutter integration, and multi-package startup.
- [Flutter containers](flutter-containers.md) shows a Flutter app, a reusable SDK, and their Genesis container packages.
- [Doctor](doctor.md) shows how to validate and visualize a startup graph.
- [Runtime guide](../genesis/README.md) covers manual registration and scheduling.
- [Design notes](../DESIGN.md) describe the planner, runtime, and platform detection in Chinese.

## API reference

After publication, see the [runtime API reference](https://pub.dev/documentation/genesis/latest/)
and the [generator API reference](https://pub.dev/documentation/genesis_generator/latest/).

To generate the API reference from the checkout, run the following commands from
the repository root after `dart pub get`.

```sh
(cd genesis && dart doc)
(cd generator && dart doc)
```

Open `doc/api/index.html` inside the package you documented.
