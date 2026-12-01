import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:test/test.dart';

final class GenesisFixture {
  const GenesisFixture(this.directory);

  final Directory directory;

  String get path => directory.path;

  File file(String relativePath) => File('$path/$relativePath');

  Future<ProcessResult> runBuild() {
    return Process.run(Platform.resolvedExecutable, <String>[
      'run',
      'build_runner',
      'build',
    ], workingDirectory: path);
  }
}

Future<GenesisFixture> createGenesisFixture({
  required bool importDependencyGenesis,
  String? appGenesisSource,
  String? dependencyGenesisSource,
}) async {
  final fixture = await Directory.systemTemp.createTemp('genesis_fixture_');
  addTearDown(() async {
    if (await fixture.exists()) {
      await fixture.delete(recursive: true);
    }
  });
  final dependency = Directory('${fixture.path}/fixture_dep')
    ..createSync(recursive: true);
  Directory('${fixture.path}/lib').createSync(recursive: true);
  Directory('${dependency.path}/lib').createSync(recursive: true);

  final genesisPath = await _packagePath('package:genesis/genesis.dart');
  final generatorPath = await _packagePath(
    'package:genesis_generator/genesis_generator.dart',
  );

  File('${fixture.path}/pubspec.yaml').writeAsStringSync('''
name: fixture_app
publish_to: none
environment:
  sdk: ^3.9.0
dependencies:
  genesis: ^2.0.0
  fixture_dep:
    path: fixture_dep
dev_dependencies:
  build_runner: ^2.7.1
  genesis_generator:
    path: ${jsonEncode(generatorPath)}
dependency_overrides:
  genesis:
    path: ${jsonEncode(genesisPath)}
''');

  File('${dependency.path}/pubspec.yaml').writeAsStringSync('''
name: fixture_dep
publish_to: none
environment:
  sdk: ^3.9.0
dependencies:
  genesis: ^2.0.0
''');

  File('${dependency.path}/lib/genesis.dart').writeAsStringSync(
    dependencyGenesisSource ??
        '''
import 'package:genesis/genesis.dart';

part 'genesis.g.dart';
''',
  );

  File('${dependency.path}/lib/genesis.g.dart').writeAsStringSync('''
part of 'genesis.dart';

bool bootstrapGenesisForFixtureDep() => true;
''');

  File('${fixture.path}/lib/genesis.dart').writeAsStringSync(
    appGenesisSource ??
        _defaultAppGenesisSource(
          importDependencyGenesis: importDependencyGenesis,
        ),
  );

  await _runPubGet(fixture);
  return GenesisFixture(fixture);
}

String _defaultAppGenesisSource({required bool importDependencyGenesis}) {
  return '''
import 'package:genesis/genesis.dart';
${importDependencyGenesis ? "import 'package:fixture_dep/genesis.dart';" : ''}

part 'genesis.g.dart';

@GenesisProvider(eager: true)
_AppOptions _appOptions() => _AppOptions();

@GenesisTask(
  phase: GenesisTaskPhase.configure,
  condition: GenesisCondition(
    platforms: <GenesisPlatform>[GenesisPlatform.android],
    modes: <GenesisBuildMode>[GenesisBuildMode.debug],
  ),
)
void _configure(_AppOptions options) {}

@GenesisTask(phase: GenesisTaskPhase.execution)
void _start() {}

class _AppOptions {}
''';
}

Future<void> _runPubGet(Directory fixture) async {
  final result = await Process.run(Platform.resolvedExecutable, <String>[
    'pub',
    'get',
    '--offline',
  ], workingDirectory: fixture.path);
  expect(result.exitCode, 0, reason: outputFor(result));
}

Future<String> _packagePath(String packageUri) async {
  final uri = await Isolate.resolvePackageUri(Uri.parse(packageUri));
  return File.fromUri(uri!).parent.parent.path;
}

String outputFor(ProcessResult result) {
  return '${result.stdout}\n${result.stderr}';
}

extension ProcessResultOutput on ProcessResult {
  String get output => outputFor(this);
}
