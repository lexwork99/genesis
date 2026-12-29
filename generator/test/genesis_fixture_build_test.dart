import 'dart:convert';

import 'package:test/test.dart';

import 'fixture_harness.dart';

void main() {
  group('Genesis builder fixtures', () {
    test(
      'generates Web conditions in descriptors and graph metadata',
      () async {
        final fixture = await createGenesisFixture(
          importDependencyGenesis: true,
          appGenesisSource: '''
import 'package:genesis/genesis.dart';
import 'package:fixture_dep/genesis.dart';

part 'genesis.g.dart';

@GenesisTask(
  phase: GenesisTaskPhase.init,
  condition: GenesisCondition(platforms: [GenesisPlatform.web]),
)
void _initBrowser() {}
''',
        );

        final result = await fixture.runBuild();
        expect(result.exitCode, 0, reason: result.output);
        expect(
          fixture.file('lib/genesis.g.dart').readAsStringSync(),
          contains('platforms: <GenesisPlatform>[GenesisPlatform.web]'),
        );
        final graph = jsonDecode(
          fixture.file('.dart_tool/genesis_graph.json').readAsStringSync(),
        );
        expect(graph['tasks'].single['condition']['platforms'], ['web']);
      },
    );

    for (final overlap in [false, true]) {
      test('validates conditional outputs with overlap=$overlap', () async {
        final fixture = await createGenesisFixture(
          importDependencyGenesis: true,
          appGenesisSource:
              '''
import 'package:genesis/genesis.dart';
import 'package:fixture_dep/genesis.dart';

part 'genesis.g.dart';

@GenesisTask(
  phase: GenesisTaskPhase.configure,
  condition: GenesisCondition(platforms: [GenesisPlatform.web]),
)
_Ready _web() => _Ready();

@GenesisTask(
  phase: GenesisTaskPhase.configure,
  condition: GenesisCondition(platforms: [GenesisPlatform.${overlap ? 'web' : 'android'}]),
)
_Ready _native() => _Ready();

@GenesisTask(phase: GenesisTaskPhase.configure)
void _consume(_Ready ready) {}

class _Ready {}
''',
        );
        final result = await fixture.runBuild();
        expect(result.exitCode, overlap ? isNot(0) : 0, reason: result.output);
        if (overlap) {
          expect(
            result.output,
            contains('Duplicate Genesis provider for _Ready'),
          );
        }
      });
    }

    test('generates eager providers, conditions, and sidecar graph', () async {
      final fixture = await createGenesisFixture(importDependencyGenesis: true);

      final result = await fixture.runBuild();

      expect(result.exitCode, 0, reason: result.output);

      final generated = fixture.file('lib/genesis.g.dart');
      expect(generated.existsSync(), isTrue);
      final content = generated.readAsStringSync();

      expect(content, contains('bootstrapGenesisForFixtureDep();'));
      expect(content, contains('GenesisTaskDescriptor.configure('));
      expect(content, contains('GenesisTaskDescriptor.execution('));
      expect(
        content,
        contains('const _genesisManifest = GenesisPackageManifest('),
      );
      expect(
        content,
        contains('genesisRegisterPackageManifest(_genesisManifest);'),
      );
      expect(content, contains('Future<GenesisRunReport> runGenesis()'));
      expect(content, contains('eager: true,'));
      expect(
        content,
        matches(
          RegExp(
            r'condition: GenesisCondition\(\s*'
            r'platforms: <GenesisPlatform>\[GenesisPlatform.android\],\s*'
            r'modes: <GenesisBuildMode>\[GenesisBuildMode.debug\],?\s*\),',
          ),
        ),
      );
      expect(
        content,
        contains(
          'await genesisReadProviderAsync<_AppOptions>(type: _AppOptions)',
        ),
      );

      final graph = fixture.file('.dart_tool/genesis_graph.json');
      expect(graph.existsSync(), isTrue);
      final decoded = jsonDecode(graph.readAsStringSync());

      expect(decoded['schema_version'], 2);
      expect(decoded['package_id'], 'fixture_app');
      expect(decoded['dependencies'], <Object?>['fixture_dep']);
      expect(decoded['imported_dependencies'], <Object?>['fixture_dep']);
      expect(decoded['providers'], hasLength(1));
      expect(decoded['providers'].single['provides'], '_AppOptions');
      expect(decoded['providers'].single['eager'], isTrue);
      expect(decoded['tasks'], hasLength(2));
      expect(decoded['tasks'].first['condition']['platforms'], <Object?>[
        'android',
      ]);
      expect(decoded['tasks'].first['output'], isNull);
      expect(decoded['tasks'].first['provides'], <Object?>[]);
      expect(decoded['tasks'].first['parameters'], <Object?>['_AppOptions']);
    });

    test('allows mutually exclusive build-mode outputs', () async {
      final fixture = await createGenesisFixture(
        importDependencyGenesis: true,
        appGenesisSource: '''
import 'package:genesis/genesis.dart';
import 'package:fixture_dep/genesis.dart';

part 'genesis.g.dart';

@GenesisTask(
  phase: GenesisTaskPhase.configure,
  condition: GenesisCondition(modes: [GenesisBuildMode.debug]),
)
_Ready _debug() => _Ready();

@GenesisTask(
  phase: GenesisTaskPhase.configure,
  condition: GenesisCondition(modes: [GenesisBuildMode.profile, GenesisBuildMode.release]),
)
_Ready _production() => _Ready();

class _Ready {}
''',
      );
      final result = await fixture.runBuild();
      expect(result.exitCode, 0, reason: result.output);
    });

    test('fails when a direct genesis dependency is not imported', () async {
      final fixture = await createGenesisFixture(
        importDependencyGenesis: false,
      );

      final result = await fixture.runBuild();

      expect(result.exitCode, isNot(0), reason: result.output);
      expect(
        result.output,
        allOf(
          contains('must import every direct genesis dependency'),
          contains('fixture_dep'),
        ),
      );
    });

    test('fails when providers form a dependency cycle', () async {
      final fixture = await createGenesisFixture(
        importDependencyGenesis: true,
        appGenesisSource: '''
import 'package:genesis/genesis.dart';
import 'package:fixture_dep/genesis.dart';

part 'genesis.g.dart';

@GenesisProvider()
_First _first(_Second second) => _First();

@GenesisProvider()
_Second _second(_First first) => _Second();

class _First {}
class _Second {}
''',
      );

      final result = await fixture.runBuild();

      expect(result.exitCode, isNot(0), reason: result.output);
      expect(
        result.output,
        allOf(
          contains('Circular Genesis provider dependency detected'),
          contains('fixture_app::provider::_first'),
          contains('fixture_app::provider::_second'),
        ),
      );
    });

    test('fails when eager provider requires task output', () async {
      final fixture = await createGenesisFixture(
        importDependencyGenesis: true,
        appGenesisSource: '''
import 'package:genesis/genesis.dart';
import 'package:fixture_dep/genesis.dart';

part 'genesis.g.dart';

@GenesisProvider(eager: true)
_Feature _feature(_Ready ready) => _Feature();

@GenesisTask(phase: GenesisTaskPhase.configure)
_Ready _ready() => _Ready();

class _Feature {}
class _Ready {}
''',
      );

      final result = await fixture.runBuild();

      expect(result.exitCode, isNot(0), reason: result.output);
      expect(
        result.output,
        allOf(
          contains('Eager Genesis provider fixture_app::provider::_feature'),
          contains('_Ready'),
          contains('task output'),
        ),
      );
    });

    test('records typed readiness requirements in sidecar graph', () async {
      final fixture = await createGenesisFixture(
        importDependencyGenesis: true,
        dependencyGenesisSource: '''
import 'package:genesis/genesis.dart';

part 'genesis.g.dart';

@GenesisTask(
  phase: GenesisTaskPhase.configure,
  provides: <Type>[DepReady],
)
void _configureDep() {}

final class DepReady {}
''',
        appGenesisSource: '''
import 'package:genesis/genesis.dart';
import 'package:fixture_dep/genesis.dart';

part 'genesis.g.dart';

@GenesisTask(
  phase: GenesisTaskPhase.configure,
  requires: <Type>[DepReady],
)
void _configure() {}
''',
      );

      final result = await fixture.runBuild();

      expect(result.exitCode, 0, reason: result.output);

      final graph = fixture.file('.dart_tool/genesis_graph.json');
      final decoded = jsonDecode(graph.readAsStringSync());
      final tasks = decoded['tasks'] as List<Object?>;
      final configure = tasks.cast<Map<String, Object?>>().singleWhere(
        (task) => task['id'] == 'fixture_app::configure::_configure',
      );
      expect(configure['requires'], <Object?>['DepReady']);
      expect(configure['parameters'], <Object?>[]);
      expect(
        decoded.keys,
        everyElement(isNot(endsWith('_${'dependency'}_overrides'))),
      );
    });

    test('generates deferred task metadata', () async {
      final fixture = await createGenesisFixture(
        importDependencyGenesis: true,
        appGenesisSource: '''
import 'package:genesis/genesis.dart';
import 'package:fixture_dep/genesis.dart';

part 'genesis.g.dart';

@GenesisTask(
  phase: GenesisTaskPhase.init,
  provides: <Type>[_Ready],
)
void _initReady() {}

@GenesisTask(
  phase: GenesisTaskPhase.execution,
  requires: <Type>[_Ready],
  schedule: GenesisTaskSchedule.deferred(delayMs: 3000),
)
Future<void> _syncLater() async {}

@GenesisTask(
  phase: GenesisTaskPhase.execution,
  schedule: GenesisTaskSchedule.idle(),
)
Future<void> _syncIdle() async {}

final class _Ready {}
''',
      );

      final result = await fixture.runBuild();

      expect(result.exitCode, 0, reason: result.output);

      final generated = fixture.file('lib/genesis.g.dart').readAsStringSync();
      expect(
        generated,
        contains('schedule: GenesisTaskSchedule.deferred(delayMs: 3000),'),
      );
      expect(generated, contains('schedule: GenesisTaskSchedule.idle(),'));

      final graph = fixture.file('.dart_tool/genesis_graph.json');
      final decoded = jsonDecode(graph.readAsStringSync());
      final tasks = decoded['tasks'] as List<Object?>;
      final syncTask = tasks.cast<Map<String, Object?>>().singleWhere(
        (task) => task['id'] == 'fixture_app::execution::_syncLater',
      );
      expect(syncTask['schedule'], <String, Object?>{
        'type': 'deferred',
        'delay_ms': 3000,
      });
      expect(syncTask['provides'], <Object?>[]);
      expect(syncTask['output'], isNull);
      expect(syncTask.containsKey('defer'), isFalse);

      final idleTask = tasks.cast<Map<String, Object?>>().singleWhere(
        (task) => task['id'] == 'fixture_app::execution::_syncIdle',
      );
      expect(idleTask['schedule'], <String, Object?>{
        'type': 'idle',
        'delay_ms': 0,
      });
    });

    test('fails when deferred task returns output', () async {
      final fixture = await createGenesisFixture(
        importDependencyGenesis: true,
        appGenesisSource: '''
import 'package:genesis/genesis.dart';
import 'package:fixture_dep/genesis.dart';

part 'genesis.g.dart';

@GenesisTask(
  phase: GenesisTaskPhase.execution,
  schedule: GenesisTaskSchedule.deferred(),
)
_Ready _syncLater() => _Ready();

final class _Ready {}
''',
      );

      final result = await fixture.runBuild();

      expect(result.exitCode, isNot(0), reason: result.output);
      expect(
        result.output,
        allOf(
          contains('Genesis scheduled task _syncLater'),
          contains('must not return a task output'),
        ),
      );
    });

    test('fails when configure task requires later phase token', () async {
      final fixture = await createGenesisFixture(
        importDependencyGenesis: true,
        dependencyGenesisSource: '''
import 'package:genesis/genesis.dart';

part 'genesis.g.dart';

@GenesisTask(
  phase: GenesisTaskPhase.execution,
  provides: <Type>[DepReady],
)
void _startDep() {}

final class DepReady {}
''',
        appGenesisSource: '''
import 'package:genesis/genesis.dart';
import 'package:fixture_dep/genesis.dart';

part 'genesis.g.dart';

@GenesisTask(
  phase: GenesisTaskPhase.configure,
  requires: <Type>[DepReady],
)
void _configure() {}
''',
      );

      final result = await fixture.runBuild();

      expect(result.exitCode, isNot(0), reason: result.output);
      expect(
        result.output,
        allOf(
          contains('requires DepReady'),
          contains('provided by execution task'),
          contains('Tasks must not depend on later phase outputs'),
        ),
      );
    });

    test(
      'generates async providers and mutually exclusive conditional providers',
      () async {
        final fixture = await createGenesisFixture(
          importDependencyGenesis: true,
          appGenesisSource: '''
import 'package:genesis/genesis.dart';
import 'package:fixture_dep/genesis.dart';

part 'genesis.g.dart';

@GenesisProvider(
  condition: GenesisCondition(platforms: <GenesisPlatform>[GenesisPlatform.web]),
)
Future<_Store> _provideWebStore() async => _Store();

@GenesisProvider(
  condition: GenesisCondition(
    platforms: <GenesisPlatform>[
      GenesisPlatform.android,
      GenesisPlatform.ios,
      GenesisPlatform.ohos,
      GenesisPlatform.macos,
      GenesisPlatform.windows,
      GenesisPlatform.linux,
    ],
  ),
)
_Store _provideNativeStore() => _Store();

@GenesisProvider()
Future<_Repo> _provideRepo(_Store store) async => _Repo(store);

@GenesisTask(phase: GenesisTaskPhase.init)
Future<void> _init(_Repo repo) async {}

final class _Store {}

final class _Repo {
  const _Repo(this.store);

  final _Store store;
}
''',
        );

        final result = await fixture.runBuild();

        expect(result.exitCode, 0, reason: result.output);

        final generated = fixture.file('lib/genesis.g.dart').readAsStringSync();
        expect(generated, contains('genesisGenerated_StoreProviderRegistrar0'));
        expect(generated, contains('genesisGenerated_StoreProviderRegistrar1'));
        expect(generated, contains('genesisRegisterAsyncProvider<_Store>('));
        expect(generated, contains("label: ':fixture_app:_provideWebStore'"));
        expect(generated, contains('genesisRegisterProvider<_Store>('));
        expect(
          generated,
          contains('await genesisReadProviderAsync<_Store>(type: _Store)'),
        );
        expect(
          generated,
          contains('await genesisReadProviderAsync<_Repo>(type: _Repo)'),
        );

        final decoded = jsonDecode(
          fixture.file('.dart_tool/genesis_graph.json').readAsStringSync(),
        );
        final providers = (decoded['providers'] as List<Object?>)
            .cast<Map<String, Object?>>();
        final webProvider = providers.singleWhere(
          (provider) => provider['method_name'] == '_provideWebStore',
        );
        expect(webProvider['async'], isTrue);
        expect(webProvider['condition'], <String, Object?>{
          'platforms': <String>['web'],
          'modes': <String>[],
        });
        final nativeProvider = providers.singleWhere(
          (provider) => provider['method_name'] == '_provideNativeStore',
        );
        expect(nativeProvider['async'], isFalse);
      },
    );

    test('fails when async provider returns FutureOr or sets eager', () async {
      final futureOrFixture = await createGenesisFixture(
        importDependencyGenesis: true,
        appGenesisSource: '''
import 'dart:async';
import 'package:genesis/genesis.dart';
import 'package:fixture_dep/genesis.dart';

part 'genesis.g.dart';

@GenesisProvider()
FutureOr<_Store> _provideStore() => _Store();

final class _Store {}
''',
      );
      final futureOrResult = await futureOrFixture.runBuild();
      expect(futureOrResult.exitCode, isNot(0), reason: futureOrResult.output);
      expect(futureOrResult.output, contains('T or Future<T>'));

      final eagerFixture = await createGenesisFixture(
        importDependencyGenesis: true,
        appGenesisSource: '''
import 'package:genesis/genesis.dart';
import 'package:fixture_dep/genesis.dart';

part 'genesis.g.dart';

@GenesisProvider(eager: true)
Future<_Store> _provideStore() async => _Store();

final class _Store {}
''',
      );
      final eagerResult = await eagerFixture.runBuild();
      expect(eagerResult.exitCode, isNot(0), reason: eagerResult.output);
      expect(eagerResult.output, contains('must not set eager: true'));
    });

    test('fails when sync provider requires async provider', () async {
      final fixture = await createGenesisFixture(
        importDependencyGenesis: true,
        appGenesisSource: '''
import 'package:genesis/genesis.dart';
import 'package:fixture_dep/genesis.dart';

part 'genesis.g.dart';

@GenesisProvider()
Future<_Store> _provideStore() async => _Store();

@GenesisProvider()
_Repo _provideRepo(_Store store) => _Repo(store);

final class _Store {}

final class _Repo {
  const _Repo(this.store);

  final _Store store;
}
''',
      );

      final result = await fixture.runBuild();

      expect(result.exitCode, isNot(0), reason: result.output);
      expect(
        result.output,
        allOf(
          contains('Sync Genesis provider fixture_app::provider::_provideRepo'),
          contains('_Store'),
          contains('async @GenesisProvider'),
        ),
      );
    });
  }, timeout: const Timeout(Duration(minutes: 10)));
}
