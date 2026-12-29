part of 'genesis.dart';

final Logger _genesisLogger = Logger('Genesis');

void genesisLogTaskCompleted({
  required GenesisTaskDescriptor task,
  required Duration elapsed,
}) {
  _genesisLogger.info(
    '> Genesis task ${_taskPath(task)} completed in '
    '${elapsed.inMilliseconds} ms.',
  );
}

void genesisLogTaskReused({required GenesisTaskDescriptor task}) {
  _genesisLogger.info('> Genesis task ${_taskPath(task)} REUSED.');
}

void genesisLogTaskScheduled({required GenesisTaskDescriptor task}) {
  final schedule = task.schedule;
  final message = switch (schedule) {
    GenesisDeferredTaskSchedule(:final delayMs) =>
      '> Genesis task ${_taskPath(task)} scheduled with deferred after '
          '$delayMs ms.',
    GenesisIdleTaskSchedule() =>
      '> Genesis task ${_taskPath(task)} scheduled with idle.',
    GenesisImmediateTaskSchedule() =>
      '> Genesis task ${_taskPath(task)} scheduled with immediate.',
  };
  _genesisLogger.info(message);
}

void genesisLogScheduledTaskCompleted({
  required GenesisTaskDescriptor task,
  required Duration elapsed,
}) {
  _genesisLogger.info(
    '> Genesis scheduled task ${_taskPath(task)} completed in '
    '${elapsed.inMilliseconds} ms.',
  );
}

void genesisLogScheduledTaskFailed({
  required GenesisTaskDescriptor task,
  required Duration elapsed,
  required Object error,
  required StackTrace stackTrace,
}) {
  _genesisLogger.severe(
    '> Genesis scheduled task ${_taskPath(task)} FAILED after '
    '${elapsed.inMilliseconds} ms.',
    error,
    stackTrace,
  );
}

void genesisLogTaskFailed({
  required String taskPath,
  required Duration elapsed,
  required Object error,
  required StackTrace stackTrace,
}) {
  _genesisLogger.severe(
    '> Genesis task $taskPath FAILED after ${elapsed.inMilliseconds} ms.',
    error,
    stackTrace,
  );
}

void genesisLogProviderResolved({
  required String label,
  required Duration elapsed,
}) {
  _genesisLogger.info(
    '> Genesis provider $label resolved in ${elapsed.inMilliseconds} ms.',
  );
}

void genesisLogProviderFailed({
  required String label,
  required Duration elapsed,
  required Object error,
  required StackTrace stackTrace,
}) {
  _genesisLogger.severe(
    '> Genesis provider $label FAILED after ${elapsed.inMilliseconds} ms.',
    error,
    stackTrace,
  );
}

void genesisLogPhaseCompleted({
  required String packageId,
  required String phase,
  required int taskCount,
  required int skippedCount,
  required Duration elapsed,
}) {
  _genesisLogger.info(
    '> Genesis phase :$phase for $packageId completed in '
    '${elapsed.inMilliseconds} ms with $taskCount task(s), '
    '$skippedCount skipped.',
  );
}

void genesisLogStartupCompleted({
  required String packageId,
  required Duration elapsed,
}) {
  _genesisLogger.info(
    '> Genesis startup :$packageId completed in ${elapsed.inMilliseconds} ms.',
  );
}

String _taskPath(GenesisTaskDescriptor task) {
  return ':${task.packageId}:${_phaseName(task._phase)}:${task.displayName}';
}

void _startStartupStopwatchIfNeeded({required String packageId}) {
  _startupStopwatches.putIfAbsent(packageId, () => Stopwatch()..start());
}

void _logStartupElapsedOnce({required String packageId}) {
  if (!_startupElapsedLoggedPackages.add(packageId)) {
    return;
  }
  final stopwatch = _startupStopwatches[packageId];
  if (stopwatch == null) {
    return;
  }
  if (stopwatch.isRunning) {
    stopwatch.stop();
  }
  genesisLogStartupCompleted(packageId: packageId, elapsed: stopwatch.elapsed);
}

/// Registers providers and runs the configure phase for [packageId].
Future<GenesisRunReport> genesisRunConfigure({
  required String packageId,
  GenesisRuntimeEnvironment? environment,
}) async {
  final startedAt = DateTime.now();
  environment ??= GenesisRuntimeEnvironment.current();
  _activeRunEnvironment = environment;
  _startStartupStopwatchIfNeeded(packageId: packageId);
  final packageIds = _collectReachablePackageIds(packageId: packageId);
  _assertReachablePackagesRegistered(
    rootPackageId: packageId,
    packageIds: packageIds,
  );
  final providers = _registerProviders(
    packageIds: packageIds,
    environment: environment,
  );
  _providerRegistryFrozen = true;
  final phase = await _runPhase(
    packageId: packageId,
    phase: _GenesisPhase.configure,
    packageIds: packageIds,
    environment: environment,
  );
  return GenesisRunReport(
    rootPackageId: packageId,
    packageIds: List<String>.unmodifiable(packageIds),
    providers: List<GenesisProviderRunReport>.unmodifiable(providers),
    phases: <GenesisPhaseRunReport>[phase],
    startedAt: startedAt,
    finishedAt: DateTime.now(),
  );
}

/// Runs all three startup phases for [packageId], reusing successful work.
Future<GenesisRunReport> genesisRunExecution({
  required String packageId,
  GenesisRuntimeEnvironment? environment,
}) async {
  final startedAt = DateTime.now();
  environment ??= GenesisRuntimeEnvironment.current();
  _activeRunEnvironment = environment;
  _startStartupStopwatchIfNeeded(packageId: packageId);
  final configure = await genesisRunConfigure(
    packageId: packageId,
    environment: environment,
  );
  final init = await _runPhase(
    packageId: packageId,
    phase: _GenesisPhase.init,
    environment: environment,
  );
  final execution = await _runPhase(
    packageId: packageId,
    phase: _GenesisPhase.execution,
    environment: environment,
  );
  _logStartupElapsedOnce(packageId: packageId);
  return GenesisRunReport(
    rootPackageId: packageId,
    packageIds: configure.packageIds,
    providers: configure.providers,
    phases: <GenesisPhaseRunReport>[...configure.phases, init, execution],
    startedAt: startedAt,
    finishedAt: DateTime.now(),
  );
}

/// Runs configure and init for [packageId], reusing successful work.
Future<GenesisRunReport> genesisRunInit({
  required String packageId,
  GenesisRuntimeEnvironment? environment,
}) async {
  final startedAt = DateTime.now();
  environment ??= GenesisRuntimeEnvironment.current();
  _activeRunEnvironment = environment;
  _startStartupStopwatchIfNeeded(packageId: packageId);
  final configure = await genesisRunConfigure(
    packageId: packageId,
    environment: environment,
  );
  final init = await _runPhase(
    packageId: packageId,
    phase: _GenesisPhase.init,
    environment: environment,
  );
  return GenesisRunReport(
    rootPackageId: packageId,
    packageIds: configure.packageIds,
    providers: configure.providers,
    phases: <GenesisPhaseRunReport>[...configure.phases, init],
    startedAt: startedAt,
    finishedAt: DateTime.now(),
  );
}

Future<GenesisPhaseRunReport> _runPhase({
  required String packageId,
  required _GenesisPhase phase,
  required GenesisRuntimeEnvironment environment,
  List<String>? packageIds,
}) async {
  final stopwatch = Stopwatch()..start();
  packageIds ??= _collectReachablePackageIds(packageId: packageId);
  final phaseKey = _phaseCacheKey(
    packageId: packageId,
    phase: phase,
    environment: environment,
    packageIds: packageIds,
  );
  final existing = _phaseFutures[phaseKey];
  if (existing != null) {
    final report = await existing;
    stopwatch.stop();
    return _reusePhaseReport(report: report, elapsed: stopwatch.elapsed);
  }

  final future = _runPhaseOnce(
    packageId: packageId,
    phase: phase,
    environment: environment,
    packageIds: packageIds,
    stopwatch: stopwatch,
  );
  _phaseFutures[phaseKey] = future;
  try {
    return await future;
  } catch (_) {
    // A later startup attempt must retry failed work, while successful tasks
    // remain cached. Do not remove a newer run created after a test reset.
    if (identical(_phaseFutures[phaseKey], future)) {
      _phaseFutures.remove(phaseKey);
    }
    rethrow;
  }
}

Future<GenesisPhaseRunReport> _runPhaseOnce({
  required String packageId,
  required _GenesisPhase phase,
  required GenesisRuntimeEnvironment environment,
  required List<String> packageIds,
  required Stopwatch stopwatch,
}) async {
  final plan = _buildPhasePlan(
    rootPackageId: packageId,
    packageIds: packageIds,
    phase: phase,
    environment: environment,
  );
  final pendingTaskIds = plan.taskIds.toSet();
  final completedTaskIds = <String>{};
  final reports = <GenesisTaskRunReport>[];

  while (pendingTaskIds.isNotEmpty) {
    final readyTaskIds =
        pendingTaskIds
            .where(
              (taskId) =>
                  plan.dependenciesFor(taskId).every(completedTaskIds.contains),
            )
            .toList()
          ..sort();

    if (readyTaskIds.isEmpty) {
      genesisOnDependencyCycle(packageId: packageId, phase: _phaseName(phase));
    }

    reports.addAll(
      await Future.wait(<Future<GenesisTaskRunReport>>[
        for (final taskId in readyTaskIds) _ensureTask(plan.taskById[taskId]!),
      ]),
    );

    completedTaskIds.addAll(readyTaskIds);
    pendingTaskIds.removeAll(readyTaskIds);
  }

  stopwatch.stop();
  final skippedTaskIds = <String>[
    for (final task in _collectTasks(packageIds))
      if (task._phase == phase &&
          !environment.allows(task.condition) &&
          !completedTaskIds.contains(task.id))
        task.id,
  ]..sort();
  final phaseName = _phaseName(phase);
  final isReusedPhase =
      reports.isNotEmpty && reports.every((report) => report.reused);
  if (!isReusedPhase) {
    genesisLogPhaseCompleted(
      packageId: packageId,
      phase: phaseName,
      taskCount: reports.length,
      skippedCount: skippedTaskIds.length,
      elapsed: stopwatch.elapsed,
    );
  }
  return GenesisPhaseRunReport(
    phase: phaseName,
    tasks: List<GenesisTaskRunReport>.unmodifiable(reports),
    skippedTaskIds: List<String>.unmodifiable(skippedTaskIds),
    elapsed: stopwatch.elapsed,
  );
}

String _phaseCacheKey({
  required String packageId,
  required _GenesisPhase phase,
  required GenesisRuntimeEnvironment environment,
  required List<String> packageIds,
}) {
  return [
    packageId,
    _phaseName(phase),
    environment.platform.name,
    environment.buildMode.name,
    ...packageIds,
  ].join('::');
}

GenesisPhaseRunReport _reusePhaseReport({
  required GenesisPhaseRunReport report,
  required Duration elapsed,
}) {
  final tasks = <GenesisTaskRunReport>[
    for (final task in report.tasks)
      GenesisTaskRunReport(
        id: task.id,
        packageId: task.packageId,
        phase: task.phase,
        methodName: task.methodName,
        elapsed: Duration.zero,
        reused: true,
        schedule: task.schedule,
      ),
  ];
  return GenesisPhaseRunReport(
    phase: report.phase,
    tasks: List<GenesisTaskRunReport>.unmodifiable(tasks),
    skippedTaskIds: report.skippedTaskIds,
    elapsed: elapsed,
  );
}

List<GenesisProviderRunReport> _registerProviders({
  required List<String> packageIds,
  required GenesisRuntimeEnvironment environment,
}) {
  final allowedProviders = _collectProviders(
    packageIds,
  ).where((provider) => environment.allows(provider.condition)).toList();
  _assertValidProviderDescriptors(allowedProviders);
  _collectProviderSources(providers: allowedProviders);
  final allowedTasks = _collectTasks(
    packageIds,
  ).where((task) => environment.allows(task.condition)).toList();
  final typeSourceByType = _collectTypeSources(
    providers: allowedProviders,
    tasks: allowedTasks,
  );
  _assertNoEagerProviderTaskOutputRequirements(
    providers: allowedProviders,
    sourceByType: typeSourceByType,
  );
  _assertNoSyncProviderAsyncRequirements(
    providers: allowedProviders,
    sourceByType: typeSourceByType,
  );
  final reports = <GenesisProviderRunReport>[];

  for (final provider in allowedProviders) {
    if (!_registeredProviderIds.add(provider.id)) {
      reports.add(
        GenesisProviderRunReport(
          id: provider.id,
          packageId: provider.packageId,
          methodName: provider.displayName,
          provides: provider.provides,
          eager: provider.eager,
          isAsync: provider.isAsync,
          registered: false,
          constructed: false,
          elapsed: Duration.zero,
        ),
      );
      continue;
    }

    final stopwatch = Stopwatch()..start();
    var constructed = false;
    try {
      provider.register();
      if (provider.eager) {
        genesisReadProvider<Object>(type: provider.provides);
        constructed = true;
      }
    } catch (error, stackTrace) {
      genesisOnPhaseFailed(
        packageId: provider.packageId,
        phase: 'providers',
        methodName: provider.displayName,
        error: error,
        stackTrace: stackTrace,
      );
    }
    stopwatch.stop();
    reports.add(
      GenesisProviderRunReport(
        id: provider.id,
        packageId: provider.packageId,
        methodName: provider.displayName,
        provides: provider.provides,
        eager: provider.eager,
        isAsync: provider.isAsync,
        registered: true,
        constructed: constructed,
        elapsed: stopwatch.elapsed,
      ),
    );
  }
  return List<GenesisProviderRunReport>.unmodifiable(reports);
}

Future<GenesisTaskRunReport> _ensureTask(GenesisTaskDescriptor task) async {
  final inFlight = _taskFutures[task.id];
  if (inFlight != null) {
    await inFlight;
    genesisLogTaskReused(task: task);
    return GenesisTaskRunReport(
      id: task.id,
      packageId: task.packageId,
      phase: _phaseName(task._phase),
      methodName: task.displayName,
      elapsed: Duration.zero,
      reused: true,
      schedule: task.schedule,
    );
  }

  final future = Future<GenesisTaskRunReport>.sync(() async {
    final stopwatch = Stopwatch()..start();
    try {
      if (task.isScheduled) {
        _scheduleTask(task);
        stopwatch.stop();
        genesisLogTaskScheduled(task: task);
        return GenesisTaskRunReport(
          id: task.id,
          packageId: task.packageId,
          phase: _phaseName(task._phase),
          methodName: task.displayName,
          elapsed: stopwatch.elapsed,
          reused: false,
          schedule: task.schedule,
          scheduled: true,
        );
      }

      final output = await task.run();
      if (task.output case final outputType?) {
        if (output == null) {
          throw StateError(
            'Genesis task ${task.id} declares output $outputType but returned null.',
          );
        }
        genesisRegisterTaskOutput<Object>(output, type: outputType);
      }
      stopwatch.stop();
      genesisLogTaskCompleted(task: task, elapsed: stopwatch.elapsed);
      return GenesisTaskRunReport(
        id: task.id,
        packageId: task.packageId,
        phase: _phaseName(task._phase),
        methodName: task.displayName,
        elapsed: stopwatch.elapsed,
        reused: false,
      );
    } catch (error, stackTrace) {
      if (stopwatch.isRunning) {
        stopwatch.stop();
      }
      return genesisOnPhaseFailed(
        packageId: task.packageId,
        phase: _phaseName(task._phase),
        methodName: task.displayName,
        taskPath: _taskPath(task),
        elapsed: stopwatch.elapsed,
        error: error,
        stackTrace: stackTrace,
      );
    }
  });

  _taskFutures[task.id] = future;
  try {
    return await future;
  } catch (_) {
    if (identical(_taskFutures[task.id], future)) {
      _taskFutures.remove(task.id);
    }
    rethrow;
  }
}

Never genesisOnDependencyCycle({
  required String packageId,
  required String phase,
  String? details,
}) {
  throw GenesisDependencyCycleException(
    packageId: packageId,
    phase: phase,
    details: details,
  );
}

Never genesisOnPhaseFailed({
  required String packageId,
  required String phase,
  required String methodName,
  String? taskPath,
  Duration? elapsed,
  required Object error,
  required StackTrace stackTrace,
}) {
  final exception = GenesisPhaseException(
    packageId: packageId,
    phase: phase,
    methodName: methodName,
    cause: error,
  );
  if (taskPath != null && elapsed != null) {
    genesisLogTaskFailed(
      taskPath: taskPath,
      elapsed: elapsed,
      error: exception,
      stackTrace: stackTrace,
    );
  } else {
    _genesisLogger.severe(
      '> Genesis phase :$phase for $packageId failed while running '
      '$methodName.',
      exception,
      stackTrace,
    );
  }
  Error.throwWithStackTrace(exception, stackTrace);
}

void _assertValidTaskDescriptors(List<GenesisTaskDescriptor> tasks) {
  for (final task in tasks) {
    switch (task.schedule) {
      case GenesisDeferredTaskSchedule(:final delayMs) when delayMs < 0:
        throw GenesisDependencyException(
          'Genesis task ${task.id} has invalid deferred delayMs $delayMs. '
          'delayMs must be >= 0.',
        );
      case GenesisImmediateTaskSchedule():
      case GenesisDeferredTaskSchedule():
      case GenesisIdleTaskSchedule():
    }
    if (!task.isScheduled) {
      continue;
    }
    if (task._phase != _GenesisPhase.execution) {
      throw GenesisDependencyException(
        'Genesis scheduled task ${task.id} must use execution phase.',
      );
    }
    if (task.output != null || task.provides.isNotEmpty) {
      throw GenesisDependencyException(
        'Genesis scheduled task ${task.id} must not provide task outputs or '
        'readiness tokens.',
      );
    }
  }
}

void _scheduleTask(GenesisTaskDescriptor task) {
  unawaited(_runScheduledTask(task, generation: _runtimeGeneration));
}

Future<void> _runScheduledTask(
  GenesisTaskDescriptor task, {
  required int generation,
}) async {
  await Future<void>.delayed(task.scheduleDelay);
  if (generation != _runtimeGeneration) {
    return;
  }

  final stopwatch = Stopwatch();
  try {
    if (task.schedule is GenesisIdleTaskSchedule) {
      final idleWaiter = _idleWaiter;
      if (idleWaiter != null) {
        await idleWaiter();
        if (generation != _runtimeGeneration) {
          return;
        }
      }
    }
    stopwatch.start();
    await task.run();
    stopwatch.stop();
    genesisLogScheduledTaskCompleted(task: task, elapsed: stopwatch.elapsed);
  } catch (error, stackTrace) {
    if (stopwatch.isRunning) {
      stopwatch.stop();
    }
    genesisLogScheduledTaskFailed(
      task: task,
      elapsed: stopwatch.elapsed,
      error: error,
      stackTrace: stackTrace,
    );
  }
}
