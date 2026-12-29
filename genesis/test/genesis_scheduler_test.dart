import 'dart:async';

import 'package:genesis/genesis.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

void main() {
  setUp(genesisResetForTest);
  tearDown(genesisResetForTest);

  group('Genesis task scheduler', () {
    for (final phase in ['configure', 'init']) {
      test(
        'retries a failed $phase task while retaining successful dependencies',
        () async {
          var prepares = 0;
          var attempts = 0;
          var executions = 0;
          var fail = true;
          const error = FormatException('Temporary startup failure');
          final stack = StackTrace.fromString('startup task failure');
          Future<Object?> run() async {
            attempts++;
            if (fail) Error.throwWithStackTrace(error, stack);
            return null;
          }

          genesisRegisterPackageTasks(
            packageId: 'app',
            tasks: [
              GenesisTaskDescriptor.configure(
                id: 'app::configure::prepare',
                packageId: 'app',
                methodName: 'prepare',
                provides: const [ReadyToken],
                run: () async {
                  prepares++;
                  return null;
                },
              ),
              if (phase == 'configure')
                GenesisTaskDescriptor.configure(
                  id: 'app::configure::retry',
                  packageId: 'app',
                  methodName: 'retry',
                  requires: const [ReadyToken],
                  run: run,
                )
              else
                GenesisTaskDescriptor.init(
                  id: 'app::init::retry',
                  packageId: 'app',
                  methodName: 'retry',
                  requires: const [ReadyToken],
                  run: run,
                ),
              GenesisTaskDescriptor.execution(
                id: 'app::execution::start',
                packageId: 'app',
                methodName: 'start',
                run: () async {
                  executions++;
                  return null;
                },
              ),
            ],
          );

          await expectLater(
            genesisRunExecution(packageId: 'app'),
            throwsA(
              isA<GenesisPhaseException>().having(
                (exception) => exception.cause,
                'cause',
                same(error),
              ),
            ),
          );
          expect(prepares, 1);
          expect(attempts, 1);
          expect(executions, 0);
          fail = false;

          await genesisRunExecution(packageId: 'app');
          await genesisRunExecution(packageId: 'app');

          expect(prepares, 1);
          expect(attempts, 2);
          expect(executions, 1);
        },
      );
    }

    test(
      'resolves typed options independently from app package id order',
      () async {
        for (final appPackageId in <String>['aaa_app', 'zzz_app']) {
          await genesisResetForTest();
          final events = <String>[];

          genesisRegisterPackageTasks(
            packageId: 'feature',
            tasks: <GenesisTaskDescriptor>[
              _task(
                id: 'feature::configure::init',
                packageId: 'feature',
                phaseName: 'configure',
                requires: const <Type>[DemoOptions],
                events: events,
              ),
            ],
          );
          genesisRegisterPackageTasks(
            packageId: appPackageId,
            dependencies: const <String>['feature'],
            tasks: const <GenesisTaskDescriptor>[],
            providers: <GenesisProviderDescriptor>[
              _provider(
                id: '$appPackageId::provider::options',
                packageId: appPackageId,
                provides: const <Type>[DemoOptions],
                events: events,
              ),
            ],
          );

          await genesisRunConfigure(packageId: appPackageId);

          expect(events, <String>[
            '$appPackageId::provider::options',
            'feature::configure::init',
          ]);
        }
      },
    );

    test('returns run report for providers and executed tasks', () async {
      final events = <String>[];
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: <GenesisTaskDescriptor>[
          _task(
            id: 'app::configure::prepare',
            packageId: 'app',
            phaseName: 'configure',
            requires: const <Type>[DemoOptions],
            events: events,
          ),
        ],
        providers: <GenesisProviderDescriptor>[
          _provider(
            id: 'app::provider::options',
            packageId: 'app',
            methodName: '_options',
            provides: const <Type>[DemoOptions],
            events: events,
          ),
        ],
      );

      final report = await genesisRunConfigure(packageId: 'app');

      expect(report.rootPackageId, 'app');
      expect(report.packageIds, <String>['app']);
      expect(report.providers, hasLength(1));
      expect(report.providers.single.id, 'app::provider::options');
      expect(report.providers.single.methodName, '_options');
      expect(report.providers.single.registered, isTrue);
      expect(report.providers.single.constructed, isFalse);
      expect(report.phases, hasLength(1));
      expect(report.phases.single.phase, 'configure');
      expect(report.phases.single.skippedTaskIds, isEmpty);
      expect(report.tasks.single.id, 'app::configure::prepare');
      expect(report.tasks.single.phase, 'configure');
      expect(report.tasks.single.reused, isFalse);
      expect(report.toJson()['root_package_id'], 'app');
    });

    test(
      'reports reused configure tasks when execution ensures them',
      () async {
        final previousRootLevel = Logger.root.level;
        Logger.root.level = Level.ALL;
        final records = <LogRecord>[];
        final subscription = Logger.root.onRecord.listen(records.add);
        addTearDown(() async {
          await subscription.cancel();
          Logger.root.level = previousRootLevel;
        });

        final events = <String>[];
        genesisRegisterPackageTasks(
          packageId: 'app',
          tasks: <GenesisTaskDescriptor>[
            _task(
              id: 'app::configure::prepare',
              packageId: 'app',
              phaseName: 'configure',
              events: events,
            ),
            _task(
              id: 'app::execution::start',
              packageId: 'app',
              phaseName: 'execution',
              events: events,
            ),
          ],
        );

        await genesisRunConfigure(packageId: 'app');
        final report = await genesisRunExecution(packageId: 'app');

        expect(events, <String>[
          'app::configure::prepare',
          'app::execution::start',
        ]);
        expect(report.phases.map((phase) => phase.phase), <String>[
          'configure',
          'init',
          'execution',
        ]);
        expect(report.phases.first.tasks.single.reused, isTrue);
        expect(report.phases.last.tasks.single.reused, isFalse);

        final messages = records
            .where((record) => record.loggerName == 'Genesis')
            .map((record) => record.message)
            .toList();
        expect(
          messages,
          isNot(
            contains(
              startsWith('> Genesis phase :configure for app REUSED in '),
            ),
          ),
        );
        expect(
          messages,
          isNot(contains('> Genesis task :app:configure:_prepare REUSED.')),
        );
      },
    );

    test(
      'logs Gradle-style task, phase, and startup elapsed messages',
      () async {
        final previousRootLevel = Logger.root.level;
        Logger.root.level = Level.ALL;
        final records = <LogRecord>[];
        final subscription = Logger.root.onRecord.listen(records.add);
        addTearDown(() async {
          await subscription.cancel();
          Logger.root.level = previousRootLevel;
        });

        genesisRegisterPackageTasks(
          packageId: 'app',
          tasks: <GenesisTaskDescriptor>[
            _task(
              id: 'app::configure::prepare',
              packageId: 'app',
              phaseName: 'configure',
              methodName: '_prepare',
            ),
            _task(
              id: 'app::execution::start',
              packageId: 'app',
              phaseName: 'execution',
              methodName: '_start',
            ),
          ],
        );

        await genesisRunExecution(packageId: 'app');

        final messages = records
            .where((record) => record.loggerName == 'Genesis')
            .map((record) => record.message)
            .toList();
        expect(
          messages,
          contains(
            startsWith('> Genesis task :app:configure:_prepare completed in '),
          ),
        );
        expect(
          messages,
          contains(
            startsWith('> Genesis phase :configure for app completed in '),
          ),
        );
        expect(
          messages,
          contains(startsWith('> Genesis phase :init for app completed in ')),
        );
        expect(
          messages,
          contains(startsWith('> Genesis startup :app completed in ')),
        );
      },
    );

    test(
      'does not log reused phase noise before failed task messages',
      () async {
        final previousRootLevel = Logger.root.level;
        Logger.root.level = Level.ALL;
        final records = <LogRecord>[];
        final subscription = Logger.root.onRecord.listen(records.add);
        addTearDown(() async {
          await subscription.cancel();
          Logger.root.level = previousRootLevel;
        });

        genesisRegisterPackageTasks(
          packageId: 'app',
          tasks: <GenesisTaskDescriptor>[
            _task(
              id: 'app::configure::prepare',
              packageId: 'app',
              phaseName: 'configure',
              methodName: '_prepare',
            ),
            GenesisTaskDescriptor.execution(
              id: 'app::execution::fail',
              packageId: 'app',
              methodName: '_fail',
              run: () async => throw StateError('boom'),
            ),
          ],
        );

        await genesisRunConfigure(packageId: 'app');
        await expectLater(
          genesisRunExecution(packageId: 'app'),
          throwsA(isA<GenesisPhaseException>()),
        );

        final messages = records
            .where((record) => record.loggerName == 'Genesis')
            .map((record) => record.message)
            .toList();
        expect(
          messages,
          isNot(
            contains(
              startsWith('> Genesis phase :configure for app REUSED in '),
            ),
          ),
        );
        expect(
          messages,
          contains(
            startsWith('> Genesis task :app:execution:_fail FAILED after '),
          ),
        );
      },
    );

    test('schedules deferred task without blocking startup', () async {
      final events = <String>[];
      final completed = Completer<void>();
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: <GenesisTaskDescriptor>[
          _task(
            id: 'app::init::ready',
            packageId: 'app',
            phaseName: 'init',
            events: events,
            provides: const <Type>[ReadyToken],
          ),
          _task(
            id: 'app::execution::sync',
            packageId: 'app',
            phaseName: 'execution',
            requires: const <Type>[ReadyToken],
            events: events,
            schedule: const GenesisTaskSchedule.deferred(),
            onRun: completed.complete,
          ),
        ],
      );

      final report = await genesisRunExecution(packageId: 'app');

      expect(events, <String>['app::init::ready']);
      final task = report.phases.last.tasks.single;
      expect(task.id, 'app::execution::sync');
      expect(task.schedule, isA<GenesisDeferredTaskSchedule>());
      expect(task.scheduled, isTrue);
      expect(task.toJson(), containsPair('scheduled', true));
      expect(
        task.toJson(),
        containsPair('schedule', <String, Object?>{
          'type': 'deferred',
          'delay_ms': 0,
        }),
      );

      await completed.future.timeout(const Duration(seconds: 1));
      expect(events, <String>['app::init::ready', 'app::execution::sync']);
    });

    test('schedules idle task without blocking startup', () async {
      final completed = Completer<void>();
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: <GenesisTaskDescriptor>[
          GenesisTaskDescriptor.execution(
            id: 'app::execution::idle',
            packageId: 'app',
            methodName: '_idle',
            schedule: const GenesisTaskSchedule.idle(),
            run: () async {
              completed.complete();
              return null;
            },
          ),
        ],
      );

      final report = await genesisRunExecution(packageId: 'app');

      final task = report.phases.last.tasks.single;
      expect(task.schedule, isA<GenesisIdleTaskSchedule>());
      expect(task.scheduled, isTrue);
      expect(
        task.toJson(),
        containsPair('schedule', <String, Object?>{
          'type': 'idle',
          'delay_ms': 0,
        }),
      );
      await completed.future.timeout(const Duration(seconds: 1));
    });

    test(
      'waits for configured idle waiter after execution returns without affecting deferred tasks',
      () async {
        final waiterEntered = Completer<void>();
        final releaseWaiter = Completer<void>();
        final idleRan = Completer<void>();
        final deferredRan = Completer<void>();
        final events = <String>[];

        genesisConfigureIdleWaiter(() async {
          events.add('waiter:start');
          if (!waiterEntered.isCompleted) {
            waiterEntered.complete();
          }
          await releaseWaiter.future;
          events.add('waiter:end');
        });

        genesisRegisterPackageTasks(
          packageId: 'app',
          tasks: <GenesisTaskDescriptor>[
            GenesisTaskDescriptor.execution(
              id: 'app::execution::idle',
              packageId: 'app',
              methodName: '_idle',
              schedule: const GenesisTaskSchedule.idle(),
              run: () async {
                events.add('idle');
                idleRan.complete();
                return null;
              },
            ),
            GenesisTaskDescriptor.execution(
              id: 'app::execution::deferred',
              packageId: 'app',
              methodName: '_deferred',
              schedule: const GenesisTaskSchedule.deferred(),
              run: () async {
                events.add('deferred');
                deferredRan.complete();
                return null;
              },
            ),
          ],
        );

        await genesisRunExecution(packageId: 'app');
        events.add('after:execution');

        await waiterEntered.future.timeout(const Duration(seconds: 1));
        await deferredRan.future.timeout(const Duration(seconds: 1));
        expect(idleRan.isCompleted, isFalse);
        expect(
          events.indexOf('after:execution'),
          lessThan(events.indexOf('waiter:start')),
        );

        releaseWaiter.complete();
        await idleRan.future.timeout(const Duration(seconds: 1));
        expect(events.indexOf('waiter:end'), lessThan(events.indexOf('idle')));
      },
    );

    test(
      'clears custom idle waiter on null or reset and cancels stale pending tasks',
      () async {
        final waiterEntered = Completer<void>();
        final releaseWaiter = Completer<void>();
        var staleRuns = 0;

        genesisConfigureIdleWaiter(() async {
          if (!waiterEntered.isCompleted) {
            waiterEntered.complete();
          }
          await releaseWaiter.future;
        });

        genesisRegisterPackageTasks(
          packageId: 'app',
          tasks: <GenesisTaskDescriptor>[
            GenesisTaskDescriptor.execution(
              id: 'app::execution::stale',
              packageId: 'app',
              methodName: '_stale',
              schedule: const GenesisTaskSchedule.idle(),
              run: () async {
                staleRuns++;
                return null;
              },
            ),
          ],
        );

        await genesisRunExecution(packageId: 'app');
        await waiterEntered.future.timeout(const Duration(seconds: 1));

        await genesisResetForTest();
        releaseWaiter.complete();
        await Future<void>.delayed(Duration.zero);
        expect(staleRuns, 0);

        // After reset, default Dart event-loop idle scheduling applies.
        final freshRan = Completer<void>();
        genesisRegisterPackageTasks(
          packageId: 'app',
          tasks: <GenesisTaskDescriptor>[
            GenesisTaskDescriptor.execution(
              id: 'app::execution::fresh',
              packageId: 'app',
              methodName: '_fresh',
              schedule: const GenesisTaskSchedule.idle(),
              run: () async {
                freshRan.complete();
                return null;
              },
            ),
          ],
        );

        await genesisRunExecution(packageId: 'app');
        await freshRan.future.timeout(const Duration(seconds: 1));

        // Explicit null also restores default behavior.
        await genesisResetForTest();
        var customCalls = 0;
        genesisConfigureIdleWaiter(() {
          customCalls++;
        });
        genesisConfigureIdleWaiter(null);
        final restoredRan = Completer<void>();
        genesisRegisterPackageTasks(
          packageId: 'app',
          tasks: <GenesisTaskDescriptor>[
            GenesisTaskDescriptor.execution(
              id: 'app::execution::restored',
              packageId: 'app',
              methodName: '_restored',
              schedule: const GenesisTaskSchedule.idle(),
              run: () async {
                restoredRan.complete();
                return null;
              },
            ),
          ],
        );
        await genesisRunExecution(packageId: 'app');
        await restoredRan.future.timeout(const Duration(seconds: 1));
        expect(customCalls, 0);
      },
    );

    test('logs custom idle waiter failure without failing startup', () async {
      final previousRootLevel = Logger.root.level;
      Logger.root.level = Level.ALL;
      final failedLog = Completer<LogRecord>();
      final subscription = Logger.root.onRecord.listen((record) {
        if (record.message.contains('Genesis scheduled task') &&
            record.message.contains('FAILED') &&
            !failedLog.isCompleted) {
          failedLog.complete(record);
        }
      });
      addTearDown(() async {
        await subscription.cancel();
        Logger.root.level = previousRootLevel;
      });

      var ran = false;
      genesisConfigureIdleWaiter(() async => throw StateError('waiter boom'));
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: <GenesisTaskDescriptor>[
          GenesisTaskDescriptor.execution(
            id: 'app::execution::idle',
            packageId: 'app',
            methodName: '_idle',
            schedule: const GenesisTaskSchedule.idle(),
            run: () async {
              ran = true;
              return null;
            },
          ),
        ],
      );

      await genesisRunExecution(packageId: 'app');

      final record = await failedLog.future.timeout(const Duration(seconds: 1));
      expect(record.level, Level.SEVERE);
      expect(record.message, contains(':app:execution:_idle FAILED after '));
      expect(ran, isFalse);
    });

    test('does not schedule deferred task more than once', () async {
      var runCount = 0;
      final completed = Completer<void>();
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: <GenesisTaskDescriptor>[
          GenesisTaskDescriptor.execution(
            id: 'app::execution::sync',
            packageId: 'app',
            methodName: '_sync',
            schedule: const GenesisTaskSchedule.deferred(delayMs: 1),
            run: () async {
              runCount++;
              completed.complete();
              return null;
            },
          ),
        ],
      );

      final first = await genesisRunExecution(packageId: 'app');
      final second = await genesisRunExecution(packageId: 'app');

      expect(first.phases.last.tasks.single.scheduled, isTrue);
      expect(second.phases.last.tasks.single.reused, isTrue);
      expect(second.phases.last.tasks.single.scheduled, isFalse);

      await completed.future.timeout(const Duration(seconds: 1));
      expect(runCount, 1);
    });

    test('logs deferred task failure without failing startup', () async {
      final previousRootLevel = Logger.root.level;
      Logger.root.level = Level.ALL;
      final failedLog = Completer<LogRecord>();
      final subscription = Logger.root.onRecord.listen((record) {
        if (record.message.contains('Genesis scheduled task') &&
            record.message.contains('FAILED')) {
          failedLog.complete(record);
        }
      });
      addTearDown(() async {
        await subscription.cancel();
        Logger.root.level = previousRootLevel;
      });

      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: <GenesisTaskDescriptor>[
          GenesisTaskDescriptor.execution(
            id: 'app::execution::sync',
            packageId: 'app',
            methodName: '_sync',
            schedule: const GenesisTaskSchedule.deferred(),
            run: () async => throw StateError('background boom'),
          ),
        ],
      );

      await genesisRunExecution(packageId: 'app');

      final record = await failedLog.future.timeout(const Duration(seconds: 1));
      expect(record.level, Level.SEVERE);
      expect(record.message, contains(':app:execution:_sync FAILED after '));
    });

    test('rejects invalid deferred descriptors', () async {
      Future<void> register(GenesisTaskDescriptor task) async {
        await genesisResetForTest();
        genesisRegisterPackageTasks(
          packageId: 'app',
          tasks: <GenesisTaskDescriptor>[task],
        );
      }

      await register(
        GenesisTaskDescriptor.init(
          id: 'app::init::deferred',
          packageId: 'app',
          schedule: const GenesisTaskSchedule.deferred(),
          run: () async => null,
        ),
      );
      await expectLater(
        genesisRunInit(packageId: 'app'),
        throwsA(
          isA<GenesisDependencyException>().having(
            (error) => error.toString(),
            'message',
            contains('must use execution phase'),
          ),
        ),
      );

      await register(
        GenesisTaskDescriptor.execution(
          id: 'app::execution::output',
          packageId: 'app',
          output: ReadyToken,
          schedule: const GenesisTaskSchedule.deferred(),
          run: () async => ReadyToken(),
        ),
      );
      await expectLater(
        genesisRunExecution(packageId: 'app'),
        throwsA(
          isA<GenesisDependencyException>().having(
            (error) => error.toString(),
            'message',
            contains('must not provide task outputs'),
          ),
        ),
      );

      await register(
        GenesisTaskDescriptor.execution(
          id: 'app::execution::delay',
          packageId: 'app',
          schedule: const GenesisTaskSchedule.deferred(delayMs: -1),
          run: () async => null,
        ),
      );
      await expectLater(
        genesisRunExecution(packageId: 'app'),
        throwsA(
          isA<GenesisDependencyException>().having(
            (error) => error.toString(),
            'message',
            contains('delayMs must be >= 0'),
          ),
        ),
      );
    });

    test('reads provider objects lazily as singletons', () {
      var createCount = 0;
      genesisRegisterProvider<ArbitraryObject>(() {
        createCount++;
        return ArbitraryObject();
      }, type: ArbitraryObject);

      expect(createCount, 0);

      final first = genesisReadProvider<ArbitraryObject>(type: ArbitraryObject);
      final second = genesisReadProvider<ArbitraryObject>(
        type: ArbitraryObject,
      );

      expect(identical(first, second), isTrue);
      expect(createCount, 1);
    });

    test('constructs eager providers before configure tasks', () async {
      final events = <String>[];
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: <GenesisTaskDescriptor>[
          _task(
            id: 'app::configure::consumer',
            packageId: 'app',
            phaseName: 'configure',
            requires: const <Type>[EagerOptions],
            events: events,
          ),
        ],
        providers: <GenesisProviderDescriptor>[
          _provider(
            id: 'app::provider::eager',
            packageId: 'app',
            provides: const <Type>[EagerOptions],
            eager: true,
            register: () {
              events.add('register eager');
              genesisRegisterProvider<EagerOptions>(() {
                events.add('create eager');
                return EagerOptions();
              }, type: EagerOptions);
            },
          ),
        ],
      );

      await genesisRunConfigure(packageId: 'app');

      expect(events, <String>[
        'register eager',
        'create eager',
        'app::configure::consumer',
      ]);
    });

    test('keeps non-eager providers lazy until first read', () async {
      final events = <String>[];
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: const <GenesisTaskDescriptor>[],
        providers: <GenesisProviderDescriptor>[
          _provider(
            id: 'app::provider::lazy',
            packageId: 'app',
            provides: const <Type>[LazyOptions],
            register: () {
              events.add('register lazy');
              genesisRegisterProvider<LazyOptions>(() {
                events.add('create lazy');
                return LazyOptions();
              }, type: LazyOptions);
            },
          ),
        ],
      );

      await genesisRunConfigure(packageId: 'app');

      expect(events, <String>['register lazy']);

      genesisReadProvider<LazyOptions>(type: LazyOptions);

      expect(events, <String>['register lazy', 'create lazy']);
    });

    test('disposes provider instances when resetting test runtime', () async {
      final events = <String>[];
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: const <GenesisTaskDescriptor>[],
        providers: <GenesisProviderDescriptor>[
          _provider(
            id: 'app::provider::disposable',
            packageId: 'app',
            provides: const <Type>[DisposableOptions],
            eager: true,
            register: () {
              genesisRegisterProvider<DisposableOptions>(
                () => DisposableOptions(events),
                type: DisposableOptions,
              );
            },
          ),
        ],
      );

      await genesisRunConfigure(packageId: 'app');
      await genesisResetForTest();

      expect(events, <String>['dispose']);
    });

    test(
      'awaits async provider disposal when resetting test runtime',
      () async {
        final events = <String>[];
        genesisRegisterPackageTasks(
          packageId: 'app',
          tasks: const <GenesisTaskDescriptor>[],
          providers: <GenesisProviderDescriptor>[
            _provider(
              id: 'app::provider::asyncDisposable',
              packageId: 'app',
              provides: const <Type>[AsyncDisposableOptions],
              eager: true,
              register: () {
                genesisRegisterProvider<AsyncDisposableOptions>(
                  () => AsyncDisposableOptions(events),
                  type: AsyncDisposableOptions,
                );
              },
            ),
          ],
        );

        await genesisRunConfigure(packageId: 'app');
        await genesisResetForTest();

        expect(events, <String>['dispose start', 'dispose end']);
      },
    );

    test('fails fast when a required provider is missing', () async {
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: <GenesisTaskDescriptor>[
          _task(
            id: 'app::configure::consumer',
            packageId: 'app',
            phaseName: 'configure',
            requires: const <Type>[MissingOptions],
          ),
        ],
      );

      await expectLater(
        genesisRunConfigure(packageId: 'app'),
        throwsA(
          isA<GenesisMissingProviderException>().having(
            (error) => error.toString(),
            'message',
            allOf(
              contains('app::configure::consumer'),
              contains('MissingOptions'),
            ),
          ),
        ),
      );
    });

    test('orders same-phase tasks through readiness tokens', () async {
      final events = <String>[];
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: <GenesisTaskDescriptor>[
          _task(
            id: 'app::init::consumer',
            packageId: 'app',
            phaseName: 'init',
            requires: const <Type>[ReadyToken],
            events: events,
          ),
          _task(
            id: 'app::init::producer',
            packageId: 'app',
            phaseName: 'init',
            provides: const <Type>[ReadyToken],
            events: events,
          ),
        ],
      );

      await genesisRunInit(packageId: 'app');

      expect(events, <String>['app::init::producer', 'app::init::consumer']);
    });

    test('runs only tasks matching the runtime condition', () async {
      final events = <String>[];
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: <GenesisTaskDescriptor>[
          _task(
            id: 'app::configure::android',
            packageId: 'app',
            phaseName: 'configure',
            condition: const GenesisCondition(
              platforms: <GenesisPlatform>[GenesisPlatform.android],
            ),
            events: events,
          ),
          _task(
            id: 'app::configure::ios',
            packageId: 'app',
            phaseName: 'configure',
            condition: const GenesisCondition(
              platforms: <GenesisPlatform>[GenesisPlatform.ios],
            ),
            events: events,
          ),
        ],
      );

      await genesisRunConfigure(
        packageId: 'app',
        environment: const GenesisRuntimeEnvironment(
          platform: GenesisPlatform.android,
          buildMode: GenesisBuildMode.debug,
        ),
      );

      expect(events, <String>['app::configure::android']);
    });

    for (final platform in GenesisPlatform.values) {
      test('orders tasks for ${platform.name} runtime conditions', () async {
        final events = <String>[];
        genesisRegisterPackageTasks(
          packageId: 'app',
          tasks: <GenesisTaskDescriptor>[
            _task(
              id: 'app::configure::platform',
              packageId: 'app',
              phaseName: 'configure',
              condition: GenesisCondition(
                platforms: <GenesisPlatform>[platform],
              ),
              provides: const [ReadyToken],
              events: events,
            ),
            _task(
              id: 'app::init::consumer',
              packageId: 'app',
              phaseName: 'init',
              requires: const [ReadyToken],
              events: events,
            ),
          ],
        );

        await genesisRunInit(
          packageId: 'app',
          environment: GenesisRuntimeEnvironment(
            platform: platform,
            buildMode: GenesisBuildMode.debug,
          ),
        );

        expect(events, <String>[
          'app::configure::platform',
          'app::init::consumer',
        ]);
      });
    }

    test(
      'rejects a dependency filtered out on Web before running init',
      () async {
        final events = <String>[];
        genesisRegisterPackageTasks(
          packageId: 'app',
          tasks: [
            _task(
              id: 'app::configure::native',
              packageId: 'app',
              phaseName: 'configure',
              condition: const GenesisCondition(
                platforms: [GenesisPlatform.android, GenesisPlatform.ios],
              ),
              provides: const [ReadyToken],
              events: events,
            ),
            _task(
              id: 'app::init::consumer',
              packageId: 'app',
              phaseName: 'init',
              requires: const [ReadyToken],
              events: events,
            ),
          ],
        );

        await expectLater(
          genesisRunInit(
            packageId: 'app',
            environment: const GenesisRuntimeEnvironment(
              platform: GenesisPlatform.web,
              buildMode: GenesisBuildMode.release,
            ),
          ),
          throwsA(
            isA<GenesisMissingProviderException>().having(
              (error) => error.message,
              'message',
              allOf(contains('ReadyToken'), contains('app::init::consumer')),
            ),
          ),
        );
        expect(events, isEmpty);
      },
    );

    test('fails fast when multiple providers expose the same type', () async {
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: const <GenesisTaskDescriptor>[],
        providers: <GenesisProviderDescriptor>[
          _provider(
            id: 'app::provider::first',
            packageId: 'app',
            provides: const <Type>[DuplicateOptions],
          ),
          _provider(
            id: 'app::provider::second',
            packageId: 'app',
            provides: const <Type>[DuplicateOptions],
          ),
        ],
      );

      await expectLater(
        genesisRunConfigure(packageId: 'app'),
        throwsA(
          isA<GenesisDuplicateProviderException>().having(
            (error) => error.toString(),
            'message',
            allOf(
              contains('DuplicateOptions'),
              contains('app::provider::first'),
              contains('app::provider::second'),
            ),
          ),
        ),
      );
    });

    test('fails fast when reachable package is not bootstrapped', () async {
      genesisRegisterPackageTasks(
        packageId: 'app',
        dependencies: const <String>['feature'],
        tasks: const <GenesisTaskDescriptor>[],
      );

      await expectLater(
        genesisRunConfigure(packageId: 'app'),
        throwsA(
          isA<GenesisUnregisteredPackageException>().having(
            (error) => error.toString(),
            'message',
            allOf(contains('app'), contains('feature')),
          ),
        ),
      );
    });

    test('rejects typed requirements from later phase outputs', () async {
      genesisRegisterPackageTasks(
        packageId: 'feature',
        tasks: <GenesisTaskDescriptor>[
          _task(
            id: 'feature::execution::ready',
            packageId: 'feature',
            phaseName: 'execution',
            provides: const <Type>[ReadyToken],
          ),
        ],
      );
      genesisRegisterPackageTasks(
        packageId: 'app',
        dependencies: const <String>['feature'],
        tasks: <GenesisTaskDescriptor>[
          _task(
            id: 'app::configure::prepare',
            packageId: 'app',
            phaseName: 'configure',
            requires: const <Type>[ReadyToken],
          ),
        ],
      );

      await expectLater(
        genesisRunConfigure(packageId: 'app'),
        throwsA(
          isA<GenesisDependencyException>().having(
            (error) => error.toString(),
            'message',
            allOf(
              contains('app::configure::prepare'),
              contains('ReadyToken'),
              contains('feature::execution::ready'),
              contains('later phase outputs'),
            ),
          ),
        ),
      );
    });

    test(
      'freezes provider object registration when configure starts',
      () async {
        genesisRegisterPackageTasks(packageId: 'app', tasks: const []);

        await genesisRunConfigure(packageId: 'app');

        expect(
          () => genesisAssertProviderRegistrationAllowed(FreezeOptions),
          throwsA(
            isA<GenesisProviderRegistryFrozenException>().having(
              (error) => error.toString(),
              'message',
              contains('FreezeOptions'),
            ),
          ),
        );
      },
    );

    test('describes reachable provider and task batches without running', () {
      final events = <String>[];
      genesisRegisterPackageTasks(
        packageId: 'feature',
        tasks: <GenesisTaskDescriptor>[
          _task(
            id: 'feature::configure::configure',
            packageId: 'feature',
            phaseName: 'configure',
            requires: const <Type>[DemoOptions],
            events: events,
          ),
          _task(
            id: 'feature::execution::start',
            packageId: 'feature',
            phaseName: 'execution',
            events: events,
          ),
        ],
      );
      genesisRegisterPackageManifest(
        const GenesisPackageManifest(
          packageId: 'feature',
          tasks: <GenesisTaskManifest>[
            GenesisTaskManifest(
              id: 'feature::configure::configure',
              packageId: 'feature',
              phase: 'configure',
              methodName: '_configureFeature',
              requires: <Type>[DemoOptions],
            ),
            GenesisTaskManifest(
              id: 'feature::execution::start',
              packageId: 'feature',
              phase: 'execution',
              methodName: '_startFeature',
            ),
          ],
        ),
      );
      genesisRegisterPackageTasks(
        packageId: 'app',
        dependencies: const <String>['feature'],
        tasks: <GenesisTaskDescriptor>[
          _task(
            id: 'app::configure::prepare',
            packageId: 'app',
            phaseName: 'configure',
            events: events,
          ),
        ],
        providers: <GenesisProviderDescriptor>[
          _provider(
            id: 'app::provider::dependency',
            packageId: 'app',
            methodName: '_providerDependency',
            provides: const <Type>[ProviderDependency],
            events: events,
          ),
          _provider(
            id: 'app::provider::options',
            packageId: 'app',
            methodName: '_demoOptions',
            provides: const <Type>[DemoOptions],
            events: events,
          ),
        ],
      );
      genesisRegisterPackageManifest(
        const GenesisPackageManifest(
          packageId: 'app',
          dependencies: <String>['feature'],
          importedDependencies: <String>['feature'],
          providers: <GenesisProviderManifest>[
            GenesisProviderManifest(
              id: 'app::provider::dependency',
              packageId: 'app',
              methodName: '_providerDependency',
              provides: ProviderDependency,
            ),
            GenesisProviderManifest(
              id: 'app::provider::options',
              packageId: 'app',
              methodName: '_demoOptions',
              provides: DemoOptions,
              requires: <Type>[ProviderDependency],
            ),
          ],
          tasks: <GenesisTaskManifest>[
            GenesisTaskManifest(
              id: 'app::configure::prepare',
              packageId: 'app',
              phase: 'configure',
              methodName: '_prepare',
            ),
          ],
        ),
      );

      final plan = genesisDescribePlan(packageId: 'app');

      expect(events, isEmpty);
      expect(plan.rootPackageId, 'app');
      expect(plan.packageIds, <String>['app', 'feature']);
      expect(plan.providers, hasLength(2));
      final optionsProvider = plan.providers.singleWhere(
        (provider) => provider.id == 'app::provider::options',
      );
      expect(optionsProvider.methodName, '_demoOptions');
      expect(optionsProvider.provides, DemoOptions);
      expect(optionsProvider.requires, <Type>[ProviderDependency]);
      expect(
        plan.configureBatches.map((batch) => batch.taskIds).toList(),
        <List<String>>[
          <String>['app::configure::prepare', 'feature::configure::configure'],
        ],
      );
      expect(
        plan.executionBatches.map((batch) => batch.taskIds).toList(),
        <List<String>>[
          <String>['feature::execution::start'],
        ],
      );
      expect(
        plan.describe(),
        allOf(
          contains('Genesis plan for app'),
          contains('app::provider::dependency provides ProviderDependency'),
          contains('app::provider::options provides DemoOptions'),
          contains('feature::configure::configure'),
        ),
      );
    });

    test('injects task output into provider dependencies', () async {
      final events = <String>[];
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: <GenesisTaskDescriptor>[
          _task(
            id: 'app::configure::dio',
            packageId: 'app',
            phaseName: 'configure',
            output: DioReady,
            outputFactory: DioReady.new,
            events: events,
          ),
          _task(
            id: 'app::configure::feature',
            packageId: 'app',
            phaseName: 'configure',
            requires: const <Type>[FeatureOptions],
            readRequirements: true,
            events: events,
          ),
        ],
        providers: <GenesisProviderDescriptor>[
          _provider(
            id: 'app::provider::featureOptions',
            packageId: 'app',
            provides: const <Type>[FeatureOptions],
            events: events,
            register: () {
              genesisRegisterProvider<FeatureOptions>(() {
                events.add('create FeatureOptions');
                return FeatureOptions(
                  genesisReadProvider<DioReady>(type: DioReady),
                );
              }, type: FeatureOptions);
            },
          ),
        ],
      );
      genesisRegisterPackageManifest(
        const GenesisPackageManifest(
          packageId: 'app',
          providers: <GenesisProviderManifest>[
            GenesisProviderManifest(
              id: 'app::provider::featureOptions',
              packageId: 'app',
              methodName: '_featureOptions',
              provides: FeatureOptions,
              requires: <Type>[DioReady],
            ),
          ],
        ),
      );

      await genesisRunConfigure(packageId: 'app');

      expect(events, <String>[
        'app::provider::featureOptions',
        'app::configure::dio',
        'create FeatureOptions',
        'app::configure::feature',
      ]);
    });

    test('fails fast when provider and task expose the same type', () async {
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: <GenesisTaskDescriptor>[
          _task(
            id: 'app::configure::duplicate',
            packageId: 'app',
            phaseName: 'configure',
            output: DuplicateOptions,
            outputFactory: DuplicateOptions.new,
          ),
        ],
        providers: <GenesisProviderDescriptor>[
          _provider(
            id: 'app::provider::duplicate',
            packageId: 'app',
            provides: const <Type>[DuplicateOptions],
          ),
        ],
      );

      await expectLater(
        genesisRunConfigure(packageId: 'app'),
        throwsA(
          isA<GenesisDuplicateProviderException>().having(
            (error) => error.toString(),
            'message',
            allOf(
              contains('DuplicateOptions'),
              contains('app::provider::duplicate'),
              contains('app::configure::duplicate'),
            ),
          ),
        ),
      );
    });

    test('fails fast when eager provider requires task output', () async {
      final events = <String>[];
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: <GenesisTaskDescriptor>[
          _task(
            id: 'app::configure::dio',
            packageId: 'app',
            phaseName: 'configure',
            output: DioReady,
            outputFactory: DioReady.new,
          ),
        ],
        providers: <GenesisProviderDescriptor>[
          _provider(
            id: 'app::provider::featureOptions',
            packageId: 'app',
            provides: const <Type>[FeatureOptions],
            eager: true,
            register: () {
              events.add('register eager feature');
              genesisRegisterProvider<FeatureOptions>(() {
                events.add('create eager feature');
                return FeatureOptions(
                  genesisReadProvider<DioReady>(type: DioReady),
                );
              }, type: FeatureOptions);
            },
          ),
        ],
      );
      genesisRegisterPackageManifest(
        const GenesisPackageManifest(
          packageId: 'app',
          providers: <GenesisProviderManifest>[
            GenesisProviderManifest(
              id: 'app::provider::featureOptions',
              packageId: 'app',
              methodName: '_featureOptions',
              provides: FeatureOptions,
              requires: <Type>[DioReady],
              eager: true,
            ),
          ],
        ),
      );

      await expectLater(
        genesisRunConfigure(packageId: 'app'),
        throwsA(
          isA<GenesisDependencyException>().having(
            (error) => error.toString(),
            'message',
            allOf(
              contains('app::provider::featureOptions'),
              contains('DioReady'),
              contains('task output'),
            ),
          ),
        ),
      );
      expect(events, isEmpty);
    });

    test('describes only task batches allowed by the environment', () {
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: <GenesisTaskDescriptor>[
          _task(
            id: 'app::configure::android',
            packageId: 'app',
            phaseName: 'configure',
            condition: const GenesisCondition(
              platforms: <GenesisPlatform>[GenesisPlatform.android],
            ),
          ),
          _task(
            id: 'app::configure::ios',
            packageId: 'app',
            phaseName: 'configure',
            condition: const GenesisCondition(
              platforms: <GenesisPlatform>[GenesisPlatform.ios],
            ),
          ),
        ],
      );

      final plan = genesisDescribePlan(
        packageId: 'app',
        environment: const GenesisRuntimeEnvironment(
          platform: GenesisPlatform.ios,
          buildMode: GenesisBuildMode.debug,
        ),
      );

      expect(
        plan.configureBatches.map((batch) => batch.taskIds).toList(),
        <List<String>>[
          <String>['app::configure::ios'],
        ],
      );
    });

    test(
      'async provider shares single in-flight call, caches success, and logs resolution',
      () async {
        final previousRootLevel = Logger.root.level;
        Logger.root.level = Level.ALL;
        final logs = <LogRecord>[];
        final subscription = Logger.root.onRecord.listen(logs.add);
        addTearDown(() async {
          await subscription.cancel();
          Logger.root.level = previousRootLevel;
        });

        var createCount = 0;
        final completer = Completer<AsyncService>();
        genesisRegisterAsyncProvider<AsyncService>(
          () {
            createCount++;
            return completer.future;
          },
          type: AsyncService,
          label: ':app:_provideAsyncService',
        );

        final firstFuture = genesisReadProviderAsync<AsyncService>(
          type: AsyncService,
        );
        final secondFuture = genesisReadProviderAsync<AsyncService>(
          type: AsyncService,
        );

        expect(createCount, 1);

        final instance = AsyncService('v1');
        completer.complete(instance);

        final results = await Future.wait<AsyncService>([
          firstFuture,
          secondFuture,
        ]);
        expect(identical(results[0], instance), isTrue);
        expect(identical(results[1], instance), isTrue);

        final cached = await genesisReadProviderAsync<AsyncService>(
          type: AsyncService,
        );
        expect(identical(cached, instance), isTrue);
        expect(createCount, 1);
        expect(
          logs.any(
            (record) =>
                record.level == Level.INFO &&
                record.message.contains(
                  '> Genesis provider :app:_provideAsyncService resolved in ',
                ),
          ),
          isTrue,
        );
      },
    );

    test(
      'async provider retries after async or sync failure and preserves stack trace',
      () async {
        final previousRootLevel = Logger.root.level;
        Logger.root.level = Level.ALL;
        final logs = <LogRecord>[];
        final subscription = Logger.root.onRecord.listen(logs.add);
        addTearDown(() async {
          await subscription.cancel();
          Logger.root.level = previousRootLevel;
        });

        var attempts = 0;
        genesisRegisterAsyncProvider<AsyncService>(
          () {
            attempts++;
            if (attempts == 1) {
              throw StateError('sync boom');
            }
            if (attempts == 2) {
              return Future<AsyncService>.error(StateError('async boom'));
            }
            return Future<AsyncService>.value(AsyncService('recovered'));
          },
          type: AsyncService,
          label: ':app:_provideAsyncService',
        );

        await expectLater(
          genesisReadProviderAsync<AsyncService>(type: AsyncService),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              'sync boom',
            ),
          ),
        );
        await expectLater(
          genesisReadProviderAsync<AsyncService>(type: AsyncService),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              'async boom',
            ),
          ),
        );

        final recovered = await genesisReadProviderAsync<AsyncService>(
          type: AsyncService,
        );
        expect(recovered.tag, 'recovered');
        expect(attempts, 3);
        expect(
          logs.where(
            (record) =>
                record.level == Level.SEVERE &&
                record.message.contains(
                  '> Genesis provider :app:_provideAsyncService FAILED after ',
                ),
          ),
          hasLength(2),
        );
      },
    );

    test(
      'genesisReadProvider strictly rejects async providers before and after resolution',
      () async {
        genesisRegisterAsyncProvider<AsyncService>(
          () async => AsyncService('ready'),
          type: AsyncService,
        );

        expect(
          () => genesisReadProvider<AsyncService>(type: AsyncService),
          throwsA(isA<GenesisAsyncProviderException>()),
        );

        final resolved = await genesisReadProviderAsync<AsyncService>(
          type: AsyncService,
        );
        expect(resolved.tag, 'ready');

        expect(
          () => genesisReadProvider<AsyncService>(type: AsyncService),
          throwsA(isA<GenesisAsyncProviderException>()),
        );
      },
    );

    test(
      'genesisReadProviderAsync uniformly reads sync providers, async providers, and task outputs',
      () async {
        genesisRegisterProvider<LazyOptions>(
          LazyOptions.new,
          type: LazyOptions,
        );
        genesisRegisterAsyncProvider<AsyncService>(
          () async => AsyncService('async'),
          type: AsyncService,
        );
        final dio = DioReady();
        genesisRegisterTaskOutput<DioReady>(dio, type: DioReady);

        final syncValue = await genesisReadProviderAsync<LazyOptions>(
          type: LazyOptions,
        );
        final asyncValue = await genesisReadProviderAsync<AsyncService>(
          type: AsyncService,
        );
        final taskOutput = await genesisReadProviderAsync<DioReady>(
          type: DioReady,
        );

        expect(syncValue, isA<LazyOptions>());
        expect(asyncValue.tag, 'async');
        expect(identical(taskOutput, dio), isTrue);
      },
    );

    test('detects circular async provider dependencies at runtime', () async {
      genesisRegisterAsyncProvider<AsyncCycleA>(
        () async => AsyncCycleA(
          await genesisReadProviderAsync<AsyncCycleB>(type: AsyncCycleB),
        ),
        type: AsyncCycleA,
      );
      genesisRegisterAsyncProvider<AsyncCycleB>(
        () async => AsyncCycleB(
          await genesisReadProviderAsync<AsyncCycleA>(type: AsyncCycleA),
        ),
        type: AsyncCycleB,
      );

      await expectLater(
        genesisReadProviderAsync<AsyncCycleA>(type: AsyncCycleA),
        throwsA(isA<GenesisDependencyCycleException>()),
      );
    });

    test(
      'discards stale in-flight async provider result and disposes late disposable after reset',
      () async {
        final events = <String>[];
        final completer = Completer<AsyncDisposableOptions>();
        genesisRegisterAsyncProvider<AsyncDisposableOptions>(
          () => completer.future,
          type: AsyncDisposableOptions,
          label: ':app:_provideDisposable',
        );

        final pending = genesisReadProviderAsync<AsyncDisposableOptions>(
          type: AsyncDisposableOptions,
        );

        await genesisResetForTest();

        completer.complete(AsyncDisposableOptions(events));
        await pending;
        await Future<void>.delayed(Duration.zero);

        expect(events, <String>['dispose start', 'dispose end']);
      },
    );

    test('rejects async provider with eager: true', () async {
      genesisRegisterPackageTasks(
        packageId: 'app',
        tasks: const <GenesisTaskDescriptor>[],
        providers: <GenesisProviderDescriptor>[
          _provider(
            id: 'app::provider::asyncEager',
            packageId: 'app',
            provides: const <Type>[AsyncService],
            eager: true,
            isAsync: true,
          ),
        ],
      );

      await expectLater(
        genesisRunConfigure(packageId: 'app'),
        throwsA(
          isA<GenesisDependencyException>().having(
            (error) => error.message,
            'message',
            contains('must not be eager'),
          ),
        ),
      );
    });

    test(
      'rejects sync provider depending directly or transitively on active async provider',
      () async {
        genesisRegisterPackageTasks(
          packageId: 'app',
          tasks: const <GenesisTaskDescriptor>[],
          providers: <GenesisProviderDescriptor>[
            _provider(
              id: 'app::provider::asyncLeaf',
              packageId: 'app',
              provides: const <Type>[AsyncService],
              isAsync: true,
            ),
            _provider(
              id: 'app::provider::syncMid',
              packageId: 'app',
              provides: const <Type>[LazyOptions],
            ),
            _provider(
              id: 'app::provider::syncTop',
              packageId: 'app',
              provides: const <Type>[DemoOptions],
            ),
          ],
        );
        genesisRegisterPackageManifest(
          const GenesisPackageManifest(
            packageId: 'app',
            providers: <GenesisProviderManifest>[
              GenesisProviderManifest(
                id: 'app::provider::asyncLeaf',
                packageId: 'app',
                methodName: '_asyncLeaf',
                provides: AsyncService,
                isAsync: true,
              ),
              GenesisProviderManifest(
                id: 'app::provider::syncMid',
                packageId: 'app',
                methodName: '_syncMid',
                provides: LazyOptions,
                requires: <Type>[AsyncService],
              ),
              GenesisProviderManifest(
                id: 'app::provider::syncTop',
                packageId: 'app',
                methodName: '_syncTop',
                provides: DemoOptions,
                requires: <Type>[LazyOptions],
              ),
            ],
          ),
        );

        await expectLater(
          genesisRunConfigure(packageId: 'app'),
          throwsA(
            isA<GenesisAsyncProviderException>().having(
              (error) => error.message,
              'message',
              allOf(
                contains('AsyncService'),
                contains('app::provider::syncMid'),
              ),
            ),
          ),
        );
      },
    );

    test(
      'supports mutually exclusive conditional providers mixing web async and native sync',
      () async {
        final events = <String>[];
        genesisRegisterPackageTasks(
          packageId: 'app',
          tasks: const <GenesisTaskDescriptor>[],
          providers: <GenesisProviderDescriptor>[
            _provider(
              id: 'app::provider::webService',
              packageId: 'app',
              provides: const <Type>[AsyncService],
              isAsync: true,
              condition: const GenesisCondition(
                platforms: <GenesisPlatform>[GenesisPlatform.web],
              ),
              register: () {
                events.add('register web');
                genesisRegisterAsyncProvider<AsyncService>(
                  () async => AsyncService('web'),
                  type: AsyncService,
                );
              },
            ),
            _provider(
              id: 'app::provider::nativeService',
              packageId: 'app',
              provides: const <Type>[AsyncService],
              condition: const GenesisCondition(
                platforms: <GenesisPlatform>[
                  GenesisPlatform.android,
                  GenesisPlatform.ios,
                ],
              ),
              register: () {
                events.add('register native');
                genesisRegisterProvider<AsyncService>(
                  () => AsyncService('native'),
                  type: AsyncService,
                );
              },
            ),
          ],
        );

        final webPlan = genesisDescribePlan(
          packageId: 'app',
          environment: const GenesisRuntimeEnvironment(
            platform: GenesisPlatform.web,
            buildMode: GenesisBuildMode.debug,
          ),
        );
        expect(webPlan.providers.single.id, 'app::provider::webService');
        expect(webPlan.providers.single.isAsync, isTrue);

        final webReport = await genesisRunConfigure(
          packageId: 'app',
          environment: const GenesisRuntimeEnvironment(
            platform: GenesisPlatform.web,
            buildMode: GenesisBuildMode.debug,
          ),
        );
        expect(webReport.providers.single.isAsync, isTrue);
        expect(events, <String>['register web']);
        expect(
          (await genesisReadProviderAsync<AsyncService>(
            type: AsyncService,
          )).tag,
          'web',
        );

        await genesisResetForTest();
        events.clear();

        genesisRegisterPackageTasks(
          packageId: 'app',
          tasks: const <GenesisTaskDescriptor>[],
          providers: <GenesisProviderDescriptor>[
            _provider(
              id: 'app::provider::webService',
              packageId: 'app',
              provides: const <Type>[AsyncService],
              isAsync: true,
              condition: const GenesisCondition(
                platforms: <GenesisPlatform>[GenesisPlatform.web],
              ),
              register: () {
                events.add('register web');
                genesisRegisterAsyncProvider<AsyncService>(
                  () async => AsyncService('web'),
                  type: AsyncService,
                );
              },
            ),
            _provider(
              id: 'app::provider::nativeService',
              packageId: 'app',
              provides: const <Type>[AsyncService],
              condition: const GenesisCondition(
                platforms: <GenesisPlatform>[
                  GenesisPlatform.android,
                  GenesisPlatform.ios,
                ],
              ),
              register: () {
                events.add('register native');
                genesisRegisterProvider<AsyncService>(
                  () => AsyncService('native'),
                  type: AsyncService,
                );
              },
            ),
          ],
        );

        final androidReport = await genesisRunConfigure(
          packageId: 'app',
          environment: const GenesisRuntimeEnvironment(
            platform: GenesisPlatform.android,
            buildMode: GenesisBuildMode.debug,
          ),
        );
        expect(androidReport.providers.single.isAsync, isFalse);
        expect(events, <String>['register native']);
        expect(
          genesisReadProvider<AsyncService>(type: AsyncService).tag,
          'native',
        );
      },
    );

    test(
      'requires on async provider preserves transitive task ordering without materializing provider',
      () async {
        final events = <String>[];
        genesisRegisterPackageTasks(
          packageId: 'app',
          tasks: <GenesisTaskDescriptor>[
            _task(
              id: 'app::configure::dio',
              packageId: 'app',
              phaseName: 'configure',
              output: DioReady,
              outputFactory: DioReady.new,
              events: events,
            ),
            _task(
              id: 'app::configure::consumer',
              packageId: 'app',
              phaseName: 'configure',
              requires: const <Type>[AsyncService],
              events: events,
            ),
          ],
          providers: <GenesisProviderDescriptor>[
            _provider(
              id: 'app::provider::asyncService',
              packageId: 'app',
              provides: const <Type>[AsyncService],
              isAsync: true,
              register: () {
                genesisRegisterAsyncProvider<AsyncService>(() async {
                  events.add('create AsyncService');
                  return AsyncService('lazy');
                }, type: AsyncService);
              },
            ),
          ],
        );
        genesisRegisterPackageManifest(
          const GenesisPackageManifest(
            packageId: 'app',
            providers: <GenesisProviderManifest>[
              GenesisProviderManifest(
                id: 'app::provider::asyncService',
                packageId: 'app',
                methodName: '_asyncService',
                provides: AsyncService,
                requires: <Type>[DioReady],
                isAsync: true,
              ),
            ],
          ),
        );

        await genesisRunConfigure(packageId: 'app');

        expect(events, <String>[
          'app::configure::dio',
          'app::configure::consumer',
        ]);
      },
    );
  });
}

GenesisProviderDescriptor _provider({
  required String id,
  required String packageId,
  required List<Type> provides,
  String? methodName,
  List<String>? events,
  bool eager = false,
  bool isAsync = false,
  GenesisCondition condition = const GenesisCondition(),
  GenesisProviderRegistrar? register,
}) {
  return GenesisProviderDescriptor(
    id: id,
    packageId: packageId,
    methodName: methodName,
    provides: provides.single,
    eager: eager,
    isAsync: isAsync,
    condition: condition,
    register: () {
      events?.add(id);
      register?.call();
    },
  );
}

GenesisTaskDescriptor _task({
  required String id,
  required String packageId,
  required String phaseName,
  String? methodName,
  List<Type> requires = const <Type>[],
  GenesisCondition condition = const GenesisCondition(),
  List<String>? events,
  Type? output,
  List<Type> provides = const <Type>[],
  Object Function()? outputFactory,
  bool readRequirements = false,
  GenesisTaskSchedule schedule = const GenesisTaskSchedule.immediate(),
  void Function()? onRun,
}) {
  Future<Object?> run() async {
    if (readRequirements) {
      for (final requiredType in requires) {
        genesisReadProvider<Object>(type: requiredType);
      }
    }
    events?.add(id);
    onRun?.call();
    return outputFactory?.call();
  }

  return switch (phaseName) {
    'configure' => GenesisTaskDescriptor.configure(
      id: id,
      packageId: packageId,
      methodName: methodName,
      requires: requires,
      output: output,
      provides: provides,
      condition: condition,
      schedule: schedule,
      run: run,
    ),
    'init' => GenesisTaskDescriptor.init(
      id: id,
      packageId: packageId,
      methodName: methodName,
      requires: requires,
      output: output,
      provides: provides,
      condition: condition,
      schedule: schedule,
      run: run,
    ),
    'execution' => GenesisTaskDescriptor.execution(
      id: id,
      packageId: packageId,
      methodName: methodName,
      requires: requires,
      output: output,
      provides: provides,
      condition: condition,
      schedule: schedule,
      run: run,
    ),
    _ => throw ArgumentError.value(
      phaseName,
      'phaseName',
      'Unsupported Genesis phase',
    ),
  };
}

final class DemoOptions {}

final class ArbitraryObject {}

final class MissingOptions {}

final class DuplicateOptions {}

final class FreezeOptions {}

final class EagerOptions {}

final class LazyOptions {}

final class DisposableOptions implements GenesisDisposable {
  DisposableOptions(this.events);

  final List<String> events;

  @override
  void dispose() {
    events.add('dispose');
  }
}

final class AsyncDisposableOptions implements GenesisDisposable {
  AsyncDisposableOptions(this.events);

  final List<String> events;

  @override
  Future<void> dispose() async {
    events.add('dispose start');
    await Future<void>.delayed(Duration.zero);
    events.add('dispose end');
  }
}

final class ProviderDependency {}

final class DioReady {}

final class ReadyToken {}

final class FeatureOptions {
  const FeatureOptions(this.dio);

  final DioReady dio;
}

final class AsyncService {
  const AsyncService(this.tag);

  final String tag;
}

final class AsyncCycleA {
  const AsyncCycleA(this.b);

  final AsyncCycleB b;
}

final class AsyncCycleB {
  const AsyncCycleB(this.a);

  final AsyncCycleA a;
}
