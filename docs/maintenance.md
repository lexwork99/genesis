# Repository maintenance

## Development

From the repository root, use Dart 3.9 or later. Generate the example's code
before analyzing the workspace.

```sh
dart pub get
(cd example && dart run build_runner build && dart run genesis:doctor --check)
dart analyze
(cd genesis && dart test)
(cd generator && dart test)
```

GitHub Actions runs both test suites on Dart 3.9.0 and the stable SDK. The
coverage badge tracks runtime library coverage from stable SDK runs on `main`.
It shows a percentage after [Coveralls](https://coveralls.io/github/lexwork99/genesis?branch=main)
receives the first report for `main`.

### Generate API documentation

To generate the API reference from the checkout, run the following commands from
the repository root after `dart pub get`.

```sh
(cd genesis && dart doc)
(cd generator && dart doc)
```

Open `doc/api/index.html` inside the package you documented.

## Publishing

The root `pubspec.yaml` defines the unpublished `genesis_workspace` package.
Use `-C` from the repository root to select the package to validate or publish.

Release `genesis` and `genesis_generator` with the same version. Update both
package versions and changelogs, the generator's minimum `genesis` version,
and the dependency examples together.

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

Wait for the matching runtime version to become available on pub.dev, then
publish the generator.

```sh
dart pub -C generator publish
```
