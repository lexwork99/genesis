import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

void main() {
  group('genesis doctor CLI', () {
    test('prints text and JSON summaries from generated graph', () async {
      final fixture = await _createFixture();

      final textResult = await _runDoctor(<String>['--path', fixture.path]);

      expect(textResult.exitCode, 0, reason: textResult.output);
      expect(textResult.stdout, contains('Genesis doctor for fixture_app'));
      expect(
        textResult.stdout,
        contains('fixture_app::provider::_options provides AppOptions eager'),
      );
      expect(
        textResult.stdout,
        contains('fixture_app::configure::_configure requires AppOptions'),
      );
      expect(textResult.stdout, contains('platforms=android'));

      final jsonResult = await _runDoctor(<String>[
        '--path',
        fixture.path,
        '--json',
      ]);

      expect(jsonResult.exitCode, 0, reason: jsonResult.output);
      final decoded = jsonDecode(jsonResult.stdout.toString());
      expect(decoded['package_id'], 'fixture_app');
      expect(decoded['dependencies'], <Object?>['fixture_dep']);
      expect(decoded['imported_dependencies'], <Object?>['fixture_dep']);
      expect(decoded['providers'], hasLength(1));
      expect(decoded['providers'].single['eager'], isTrue);
      expect(decoded['configure_tasks'], hasLength(1));
      expect(
        decoded['configure_tasks'].single['condition']['platforms'],
        <Object?>['android'],
      );
      expect(decoded['init_tasks'], isEmpty);
      expect(decoded['execution_tasks'], hasLength(1));
    });

    test('checks graph consistency and prints a Mermaid graph', () async {
      final fixture = await _createFixture();

      final checkResult = await _runDoctor(<String>[
        '--path',
        fixture.path,
        '--check',
      ]);

      expect(checkResult.exitCode, 0, reason: checkResult.output);
      expect(checkResult.stdout, contains('Genesis check for fixture_app: ok'));

      final checkJsonResult = await _runDoctor(<String>[
        '--path',
        fixture.path,
        '--check',
        '--json',
      ]);

      expect(checkJsonResult.exitCode, 0, reason: checkJsonResult.output);
      final decoded = jsonDecode(checkJsonResult.stdout.toString());
      expect(decoded['ok'], isTrue);
      expect(decoded['errors'], isEmpty);

      final graphResult = await _runDoctor(<String>[
        '--path',
        fixture.path,
        '--graph',
      ]);

      expect(graphResult.exitCode, 0, reason: graphResult.output);
      expect(graphResult.stdout, contains('flowchart TD'));
      expect(graphResult.stdout, contains('fixture_app::provider::_options'));
      expect(
        graphResult.stdout,
        contains('fixture_app::configure::_configure'),
      );
      expect(graphResult.stdout, contains('-->|"requires AppOptions"|'));
    });

    test('check fails on missing requirements', () async {
      final fixture = await _createFixture(
        taskRequires: const <String>['MissingOptions'],
      );

      final result = await _runDoctor(<String>[
        '--path',
        fixture.path,
        '--check',
        '--json',
      ]);

      expect(result.exitCode, 1, reason: result.output);
      final decoded = jsonDecode(result.stdout.toString());
      expect(decoded['ok'], isFalse);
      expect(decoded['errors'].single['code'], 'missing_requirement');
    });

    for (final dimension in ['platforms', 'modes']) {
      for (final overlap in [false, true]) {
        test('checks $dimension outputs with overlap=$overlap', () async {
          final fixture = await _createFixture();
          final graphFile = File(
            '${fixture.path}/.dart_tool/genesis_graph.json',
          );
          final graph =
              jsonDecode(graphFile.readAsStringSync()) as Map<String, dynamic>;
          final first = dimension == 'platforms' ? 'web' : 'debug';
          final second = overlap
              ? first
              : (dimension == 'platforms' ? 'android' : 'release');
          final tasks = graph['tasks'] as List<dynamic>;
          for (final (index, value) in [first, second].indexed) {
            tasks.add({
              'id': 'fixture_app::configure::_backend$index',
              'package_id': 'fixture_app',
              'phase': 'configure',
              'method_name': '_backend$index',
              'output': 'BackendReady',
              'provides': <String>[],
              'requires': <String>[],
              'parameters': <String>[],
              'condition': {
                'platforms': dimension == 'platforms' ? [value] : <String>[],
                'modes': dimension == 'modes' ? [value] : <String>[],
              },
              'schedule': _immediateSchedule(),
            });
          }
          _writeGenesisGraph(fixture, graph);
          final result = await _runDoctor([
            '--path',
            fixture.path,
            '--check',
            '--json',
          ]);
          expect(result.exitCode, overlap ? 1 : 0, reason: result.output);
          final decoded = jsonDecode(result.stdout.toString());
          expect(decoded['ok'], !overlap);
          if (overlap) {
            expect(decoded['errors'].single['code'], 'duplicate_provider');
          }
        });
      }
    }

    test('check rejects eager provider requiring task output', () async {
      final fixture = await _createEagerProviderTaskOutputFixture();

      final result = await _runDoctor(<String>[
        '--path',
        fixture.path,
        '--check',
        '--json',
      ]);

      expect(result.exitCode, 1, reason: result.output);
      final decoded = jsonDecode(result.stdout.toString());
      expect(decoded['ok'], isFalse);
      expect(
        decoded['errors'].single['code'],
        'eager_provider_task_output_requirement',
      );
      expect(
        decoded['errors'].single['message'],
        allOf(
          contains('fixture_app::provider::_featureOptions'),
          contains('DioReady'),
          contains('task output'),
        ),
      );
    });

    test('checks workspace reachable graph from root package', () async {
      final fixture = await _createWorkspaceFixture();

      final result = await _runDoctor(<String>[
        '--workspace',
        '--path',
        fixture.path,
        '--root',
        'fixture_app',
        '--check',
        '--json',
      ]);

      expect(result.exitCode, 0, reason: result.output);
      final decoded = jsonDecode(result.stdout.toString());
      expect(decoded['package_id'], 'workspace:fixture_app');
      expect(decoded['ok'], isTrue);
      expect(decoded['errors'], isEmpty);

      final graphResult = await _runDoctor(<String>[
        '--workspace',
        '--path',
        fixture.path,
        '--root',
        'fixture_app',
        '--graph',
      ]);

      expect(graphResult.exitCode, 0, reason: graphResult.output);
      expect(graphResult.stdout, contains('fixture_dep'));
      expect(graphResult.stdout, contains('fixture_app::configure::_use'));
    });

    test(
      'workspace check rejects configure requirement from later phase',
      () async {
        final fixture = await _createInvalidPhaseDependencyWorkspaceFixture();

        final result = await _runDoctor(<String>[
          '--workspace',
          '--path',
          fixture.path,
          '--root',
          'fixture_app',
          '--check',
          '--json',
        ]);

        expect(result.exitCode, 1, reason: result.output);
        final decoded = jsonDecode(result.stdout.toString());
        expect(decoded['ok'], isFalse);
        expect(decoded['errors'].single['code'], 'invalid_phase_requirement');
        expect(
          decoded['errors'].single['message'],
          allOf(
            contains('fixture_app::configure::_use'),
            contains('DepReady'),
            contains('fixture_dep::execution::_start'),
            contains('later phase outputs'),
          ),
        );
      },
    );

    test(
      'workspace check warns when provider wiring implies undeclared startup order',
      () async {
        final fixture =
            await _createImplicitProviderWiringDependencyWorkspaceFixture(
              declareDependency: false,
            );

        final result = await _runDoctor(<String>[
          '--workspace',
          '--path',
          fixture.path,
          '--root',
          'fixture_app',
          '--check',
          '--json',
        ]);

        expect(result.exitCode, 0, reason: result.output);
        final decoded = jsonDecode(result.stdout.toString());
        expect(decoded['ok'], isTrue);
        expect(decoded['errors'], isEmpty);
        expect(decoded['warnings'], hasLength(1));
        expect(
          decoded['warnings'].single['code'],
          'implicit_provider_wiring_dependency',
        );
        expect(
          decoded['warnings'].single['message'],
          allOf(
            contains('fixture_app::provider::_provideMetricsOptions'),
            contains('GenesisFixtureSessionRef'),
            contains('fixture_session'),
            contains('fixture_metrics'),
          ),
        );
      },
    );

    test(
      'workspace check accepts provider wiring with matching task dependency',
      () async {
        final fixture =
            await _createImplicitProviderWiringDependencyWorkspaceFixture(
              declareDependency: true,
            );

        final result = await _runDoctor(<String>[
          '--workspace',
          '--path',
          fixture.path,
          '--root',
          'fixture_app',
          '--check',
          '--json',
        ]);

        expect(result.exitCode, 0, reason: result.output);
        final decoded = jsonDecode(result.stdout.toString());
        expect(decoded['ok'], isTrue);
        expect(decoded['errors'], isEmpty);
        expect(decoded['warnings'], isEmpty);
      },
    );

    test(
      'accepts mutually exclusive conditional async and sync providers and reports async metadata',
      () async {
        final fixture = await _createFixture();
        final graphFile = File('${fixture.path}/.dart_tool/genesis_graph.json');
        final graph =
            jsonDecode(graphFile.readAsStringSync()) as Map<String, dynamic>;
        final providers = graph['providers'] as List<dynamic>;
        providers.addAll(<Object?>[
          <String, Object?>{
            'id': 'fixture_app::provider::_webStore',
            'package_id': 'fixture_app',
            'method_name': '_webStore',
            'provides': 'StoreBackend',
            'requires': <String>[],
            'eager': false,
            'async': true,
            'condition': <String, Object?>{
              'platforms': <String>['web'],
              'modes': <String>[],
            },
          },
          <String, Object?>{
            'id': 'fixture_app::provider::_nativeStore',
            'package_id': 'fixture_app',
            'method_name': '_nativeStore',
            'provides': 'StoreBackend',
            'requires': <String>[],
            'eager': false,
            'async': false,
            'condition': <String, Object?>{
              'platforms': <String>['android', 'ios'],
              'modes': <String>[],
            },
          },
          <String, Object?>{
            'id': 'fixture_app::provider::_androidSyncConsumer',
            'package_id': 'fixture_app',
            'method_name': '_androidSyncConsumer',
            'provides': 'AndroidCache',
            'requires': <String>['StoreBackend'],
            'eager': false,
            'async': false,
            'condition': <String, Object?>{
              'platforms': <String>['android'],
              'modes': <String>[],
            },
          },
        ]);
        _writeGenesisGraph(fixture, graph);

        final textResult = await _runDoctor(<String>['--path', fixture.path]);
        expect(textResult.exitCode, 0, reason: textResult.output);
        expect(
          textResult.stdout,
          contains(
            'fixture_app::provider::_webStore provides StoreBackend async when platforms=web',
          ),
        );

        final checkResult = await _runDoctor(<String>[
          '--path',
          fixture.path,
          '--check',
          '--json',
        ]);
        expect(checkResult.exitCode, 0, reason: checkResult.output);
        final decoded = jsonDecode(checkResult.stdout.toString());
        expect(decoded['ok'], isTrue);
        expect(decoded['errors'], isEmpty);
      },
    );

    test(
      'check rejects eager async provider and sync provider requiring async provider',
      () async {
        final fixture = await _createFixture();
        final graphFile = File('${fixture.path}/.dart_tool/genesis_graph.json');
        final graph =
            jsonDecode(graphFile.readAsStringSync()) as Map<String, dynamic>;
        final providers = graph['providers'] as List<dynamic>;
        providers.addAll(<Object?>[
          <String, Object?>{
            'id': 'fixture_app::provider::_asyncEager',
            'package_id': 'fixture_app',
            'method_name': '_asyncEager',
            'provides': 'AsyncBackend',
            'requires': <String>[],
            'eager': true,
            'async': true,
            'condition': <String, Object?>{
              'platforms': <String>[],
              'modes': <String>[],
            },
          },
          <String, Object?>{
            'id': 'fixture_app::provider::_syncConsumer',
            'package_id': 'fixture_app',
            'method_name': '_syncConsumer',
            'provides': 'SyncWrapper',
            'requires': <String>['AsyncBackend'],
            'eager': false,
            'async': false,
            'condition': <String, Object?>{
              'platforms': <String>[],
              'modes': <String>[],
            },
          },
        ]);
        _writeGenesisGraph(fixture, graph);

        final result = await _runDoctor(<String>[
          '--path',
          fixture.path,
          '--check',
          '--json',
        ]);
        expect(result.exitCode, 1, reason: result.output);
        final decoded = jsonDecode(result.stdout.toString());
        final codes = (decoded['errors'] as List<Object?>)
            .cast<Map<String, Object?>>()
            .map((error) => error['code'])
            .toList();
        expect(
          codes,
          containsAll(<String>[
            'async_provider_eager',
            'sync_provider_async_requirement',
          ]),
        );
      },
    );
  });
}

Future<Directory> _createFixture({
  List<String> taskRequires = const <String>['AppOptions'],
}) async {
  final fixture = await Directory.systemTemp.createTemp('genesis_doctor_');
  addTearDown(() async {
    if (await fixture.exists()) {
      await fixture.delete(recursive: true);
    }
  });
  Directory('${fixture.path}/lib').createSync(recursive: true);
  _writeGenesisEntry(fixture);
  File('${fixture.path}/pubspec.yaml').writeAsStringSync('''
name: fixture_app
publish_to: none
environment:
  sdk: ">=3.8.0 <4.0.0"
''');
  _writeGenesisGraph(fixture, <String, Object?>{
    'schema_version': 2,
    'package_id': 'fixture_app',
    'dependencies': <String>['fixture_dep'],
    'imported_dependencies': <String>['fixture_dep'],
    'providers': <Object?>[
      <String, Object?>{
        'id': 'fixture_app::provider::_options',
        'package_id': 'fixture_app',
        'method_name': '_options',
        'provides': 'AppOptions',
        'requires': <String>[],
        'eager': true,
      },
    ],
    'tasks': <Object?>[
      <String, Object?>{
        'id': 'fixture_app::configure::_configure',
        'package_id': 'fixture_app',
        'phase': 'configure',
        'method_name': '_configure',
        'output': null,
        'provides': <String>[],
        'requires': taskRequires,
        'parameters': taskRequires,
        'condition': <String, Object?>{
          'platforms': <String>['android'],
          'modes': <String>[],
        },
        'schedule': _immediateSchedule(),
      },
      <String, Object?>{
        'id': 'fixture_app::execution::_start',
        'package_id': 'fixture_app',
        'phase': 'execution',
        'method_name': '_start',
        'output': null,
        'provides': <String>[],
        'requires': <String>[],
        'parameters': <String>[],
        'condition': <String, Object?>{
          'platforms': <String>[],
          'modes': <String>[],
        },
        'schedule': _immediateSchedule(),
      },
    ],
  });
  return fixture;
}

Future<Directory> _createEagerProviderTaskOutputFixture() async {
  final fixture = await Directory.systemTemp.createTemp(
    'genesis_doctor_eager_output_',
  );
  addTearDown(() async {
    if (await fixture.exists()) {
      await fixture.delete(recursive: true);
    }
  });
  Directory('${fixture.path}/lib').createSync(recursive: true);
  _writeGenesisEntry(fixture);
  File('${fixture.path}/pubspec.yaml').writeAsStringSync('''
name: fixture_app
publish_to: none
environment:
  sdk: ">=3.8.0 <4.0.0"
''');
  _writeGenesisGraph(fixture, <String, Object?>{
    'schema_version': 2,
    'package_id': 'fixture_app',
    'dependencies': <String>[],
    'imported_dependencies': <String>[],
    'providers': <Object?>[
      <String, Object?>{
        'id': 'fixture_app::provider::_featureOptions',
        'package_id': 'fixture_app',
        'method_name': '_featureOptions',
        'provides': 'FeatureOptions',
        'requires': <String>['DioReady'],
        'eager': true,
      },
    ],
    'tasks': <Object?>[
      <String, Object?>{
        'id': 'fixture_app::configure::_configureDio',
        'package_id': 'fixture_app',
        'phase': 'configure',
        'method_name': '_configureDio',
        'output': 'DioReady',
        'provides': <String>[],
        'requires': <String>[],
        'parameters': <String>[],
        'condition': <String, Object?>{
          'platforms': <String>[],
          'modes': <String>[],
        },
        'schedule': _immediateSchedule(),
      },
    ],
  });
  return fixture;
}

Future<Directory> _createWorkspaceFixture() async {
  final workspace = await Directory.systemTemp.createTemp('genesis_workspace_');
  addTearDown(() async {
    if (await workspace.exists()) {
      await workspace.delete(recursive: true);
    }
  });
  final app = Directory('${workspace.path}/fixture_app/lib')
    ..createSync(recursive: true);
  final dep = Directory('${workspace.path}/packages/fixture_dep/lib')
    ..createSync(recursive: true);
  _writeGenesisEntry(app.parent);
  _writeGenesisEntry(dep.parent);
  File('${app.parent.path}/pubspec.yaml').writeAsStringSync('''
name: fixture_app
publish_to: none
environment:
  sdk: ">=3.8.0 <4.0.0"
''');
  File('${dep.parent.path}/pubspec.yaml').writeAsStringSync('''
name: fixture_dep
publish_to: none
environment:
  sdk: ">=3.8.0 <4.0.0"
''');

  _writeGenesisGraph(app.parent, <String, Object?>{
    'schema_version': 2,
    'package_id': 'fixture_app',
    'dependencies': <String>['fixture_dep'],
    'imported_dependencies': <String>['fixture_dep'],
    'providers': <Object?>[],
    'tasks': <Object?>[
      <String, Object?>{
        'id': 'fixture_app::configure::_use',
        'package_id': 'fixture_app',
        'phase': 'configure',
        'method_name': '_use',
        'output': null,
        'provides': <String>[],
        'requires': <String>['DepOptions'],
        'parameters': <String>['DepOptions'],
        'condition': <String, Object?>{
          'platforms': <String>[],
          'modes': <String>[],
        },
        'schedule': _immediateSchedule(),
      },
    ],
  });
  _writeGenesisGraph(dep.parent, <String, Object?>{
    'schema_version': 2,
    'package_id': 'fixture_dep',
    'dependencies': <String>[],
    'imported_dependencies': <String>[],
    'providers': <Object?>[
      <String, Object?>{
        'id': 'fixture_dep::provider::_options',
        'package_id': 'fixture_dep',
        'method_name': '_options',
        'provides': 'DepOptions',
        'requires': <String>[],
        'eager': false,
      },
    ],
    'tasks': <Object?>[],
  });
  return workspace;
}

Future<Directory> _createInvalidPhaseDependencyWorkspaceFixture() async {
  final workspace = await Directory.systemTemp.createTemp(
    'genesis_workspace_invalid_phase_',
  );
  addTearDown(() async {
    if (await workspace.exists()) {
      await workspace.delete(recursive: true);
    }
  });
  final app = Directory('${workspace.path}/fixture_app/lib')
    ..createSync(recursive: true);
  final dep = Directory('${workspace.path}/packages/fixture_dep/lib')
    ..createSync(recursive: true);
  _writeGenesisEntry(app.parent);
  _writeGenesisEntry(dep.parent);
  File('${app.parent.path}/pubspec.yaml').writeAsStringSync('''
name: fixture_app
publish_to: none
environment:
  sdk: ">=3.8.0 <4.0.0"
''');
  File('${dep.parent.path}/pubspec.yaml').writeAsStringSync('''
name: fixture_dep
publish_to: none
environment:
  sdk: ">=3.8.0 <4.0.0"
''');

  _writeGenesisGraph(app.parent, <String, Object?>{
    'schema_version': 2,
    'package_id': 'fixture_app',
    'dependencies': <String>['fixture_dep'],
    'imported_dependencies': <String>['fixture_dep'],
    'providers': <Object?>[],
    'tasks': <Object?>[
      <String, Object?>{
        'id': 'fixture_app::configure::_use',
        'package_id': 'fixture_app',
        'phase': 'configure',
        'method_name': '_use',
        'output': null,
        'provides': <String>[],
        'requires': <String>['DepReady'],
        'parameters': <String>[],
        'condition': <String, Object?>{
          'platforms': <String>[],
          'modes': <String>[],
        },
        'schedule': _immediateSchedule(),
      },
    ],
  });
  _writeGenesisGraph(dep.parent, <String, Object?>{
    'schema_version': 2,
    'package_id': 'fixture_dep',
    'dependencies': <String>[],
    'imported_dependencies': <String>[],
    'providers': <Object?>[],
    'tasks': <Object?>[
      <String, Object?>{
        'id': 'fixture_dep::execution::_start',
        'package_id': 'fixture_dep',
        'phase': 'execution',
        'method_name': '_start',
        'output': null,
        'provides': <String>['DepReady'],
        'requires': <String>[],
        'parameters': <String>[],
        'condition': <String, Object?>{
          'platforms': <String>[],
          'modes': <String>[],
        },
        'schedule': _immediateSchedule(),
      },
    ],
  });
  return workspace;
}

Future<Directory> _createImplicitProviderWiringDependencyWorkspaceFixture({
  required bool declareDependency,
}) async {
  final workspace = await Directory.systemTemp.createTemp(
    'genesis_workspace_provider_wiring_',
  );
  addTearDown(() async {
    if (await workspace.exists()) {
      await workspace.delete(recursive: true);
    }
  });
  final app = Directory('${workspace.path}/fixture_app/lib')
    ..createSync(recursive: true);
  final metrics = Directory('${workspace.path}/packages/fixture_metrics/lib')
    ..createSync(recursive: true);
  final session = Directory('${workspace.path}/packages/fixture_session/lib')
    ..createSync(recursive: true);
  _writeGenesisEntry(app.parent);
  _writeGenesisEntry(metrics.parent);
  _writeGenesisEntry(session.parent);

  File('${app.parent.path}/pubspec.yaml').writeAsStringSync('''
name: fixture_app
publish_to: none
environment:
  sdk: ">=3.8.0 <4.0.0"
''');
  File('${metrics.parent.path}/pubspec.yaml').writeAsStringSync('''
name: fixture_metrics
publish_to: none
environment:
  sdk: ">=3.8.0 <4.0.0"
''');
  File('${session.parent.path}/pubspec.yaml').writeAsStringSync('''
name: fixture_session
publish_to: none
environment:
  sdk: ">=3.8.0 <4.0.0"
''');

  _writeGenesisGraph(app.parent, <String, Object?>{
    'schema_version': 2,
    'package_id': 'fixture_app',
    'dependencies': <String>['fixture_metrics', 'fixture_session'],
    'imported_dependencies': <String>['fixture_metrics', 'fixture_session'],
    'providers': <Object?>[
      <String, Object?>{
        'id': 'fixture_app::provider::_provideMetricsOptions',
        'package_id': 'fixture_app',
        'method_name': '_provideMetricsOptions',
        'provides': 'MetricsOptions',
        'requires': <String>['GenesisFixtureSessionRef'],
        'eager': false,
      },
      <String, Object?>{
        'id': 'fixture_app::provider::_provideFixtureSessionRef',
        'package_id': 'fixture_app',
        'method_name': '_provideFixtureSessionRef',
        'provides': 'GenesisFixtureSessionRef',
        'requires': <String>[],
        'eager': false,
      },
    ],
    'tasks': <Object?>[],
  });
  _writeGenesisGraph(metrics.parent, <String, Object?>{
    'schema_version': 2,
    'package_id': 'fixture_metrics',
    'dependencies': <String>[],
    'imported_dependencies': <String>[],
    'providers': <Object?>[],
    'tasks': <Object?>[
      <String, Object?>{
        'id': 'fixture_metrics::execution::_initMetrics',
        'package_id': 'fixture_metrics',
        'phase': 'execution',
        'method_name': '_initMetrics',
        'output': null,
        'provides': <String>[],
        'requires': <String>[
          'MetricsOptions',
          if (declareDependency) 'GenesisFixtureSessionRef',
        ],
        'parameters': <String>['MetricsOptions'],
        'condition': <String, Object?>{
          'platforms': <String>[],
          'modes': <String>[],
        },
        'schedule': _immediateSchedule(),
      },
    ],
  });
  _writeGenesisGraph(session.parent, <String, Object?>{
    'schema_version': 2,
    'package_id': 'fixture_session',
    'dependencies': <String>[],
    'imported_dependencies': <String>[],
    'providers': <Object?>[],
    'tasks': <Object?>[
      <String, Object?>{
        'id': 'fixture_session::execution::_initSession',
        'package_id': 'fixture_session',
        'phase': 'execution',
        'method_name': '_initSession',
        'output': null,
        'provides': <String>[],
        'requires': <String>[],
        'parameters': <String>[],
        'condition': <String, Object?>{
          'platforms': <String>[],
          'modes': <String>[],
        },
        'schedule': _immediateSchedule(),
      },
    ],
  });
  return workspace;
}

void _writeGenesisEntry(Directory packageDir) {
  final lib = Directory('${packageDir.path}/lib')..createSync(recursive: true);
  File('${lib.path}/genesis.dart').writeAsStringSync('// test fixture\n');
}

void _writeGenesisGraph(Directory packageDir, Map<String, Object?> graph) {
  final dartTool = Directory('${packageDir.path}/.dart_tool')
    ..createSync(recursive: true);
  File(
    '${dartTool.path}/genesis_graph.json',
  ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(graph));
}

Map<String, Object?> _immediateSchedule() {
  return <String, Object?>{'type': 'immediate', 'delay_ms': 0};
}

Future<ProcessResult> _runDoctor(List<String> args) {
  return Process.run(Platform.resolvedExecutable, <String>[
    'run',
    'genesis:doctor',
    ...args,
  ]);
}

String _outputFor(ProcessResult result) {
  return '${result.stdout}\n${result.stderr}';
}

extension on ProcessResult {
  String get output => _outputFor(this);
}
