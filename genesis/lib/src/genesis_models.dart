part of 'genesis.dart';

abstract interface class GenesisDisposable {
  FutureOr<void> dispose();
}

/// The platform and build mode used to select tasks for a startup run.
class GenesisRuntimeEnvironment {
  const GenesisRuntimeEnvironment({
    required this.platform,
    required this.buildMode,
  });

  /// Optional runtime environment override for tests.
  ///
  /// Takes precedence over the active startup run's environment and host
  /// platform detection. Automatically cleared by [genesisResetForTest].
  static GenesisRuntimeEnvironment? debugOverride;

  /// Returns the active runtime environment: [debugOverride], the environment
  /// passed to the most recent startup run before [genesisResetForTest], or
  /// the detected host platform and build mode.
  factory GenesisRuntimeEnvironment.current() {
    return debugOverride ??
        _activeRunEnvironment ??
        GenesisRuntimeEnvironment(
          platform: _currentPlatform(),
          buildMode: _currentBuildMode,
        );
  }

  final GenesisPlatform platform;
  final GenesisBuildMode buildMode;

  /// Whether [condition] allows a task to run in this environment.
  bool allows(GenesisCondition condition) {
    final platforms = condition.platforms;
    if (platforms.isNotEmpty && !platforms.contains(platform)) {
      return false;
    }

    final modes = condition.modes;
    if (modes.isNotEmpty && !modes.contains(buildMode)) {
      return false;
    }

    return true;
  }
}

GenesisPlatform _currentPlatform() => switch (runtime.operatingSystem) {
  'android' => GenesisPlatform.android,
  'ios' => GenesisPlatform.ios,
  'ohos' => GenesisPlatform.ohos,
  'macos' => GenesisPlatform.macos,
  'windows' => GenesisPlatform.windows,
  'linux' => GenesisPlatform.linux,
  'web' => GenesisPlatform.web,
  'fuchsia' => throw GenesisUnsupportedPlatformException('fuchsia'),
  _ => throw GenesisUnsupportedPlatformException('unknown'),
};

const GenesisBuildMode _currentBuildMode =
    bool.fromEnvironment('dart.vm.product')
    ? GenesisBuildMode.release
    : bool.fromEnvironment('dart.vm.profile')
    ? GenesisBuildMode.profile
    : GenesisBuildMode.debug;

class GenesisPackageManifest {
  const GenesisPackageManifest({
    required this.packageId,
    this.dependencies = const <String>[],
    this.importedDependencies = const <String>[],
    this.providers = const <GenesisProviderManifest>[],
    this.tasks = const <GenesisTaskManifest>[],
  });

  final String packageId;
  final List<String> dependencies;
  final List<String> importedDependencies;
  final List<GenesisProviderManifest> providers;
  final List<GenesisTaskManifest> tasks;
}

class GenesisProviderManifest {
  const GenesisProviderManifest({
    required this.id,
    required this.packageId,
    required this.methodName,
    required this.provides,
    this.requires = const <Type>[],
    this.eager = false,
    this.isAsync = false,
    this.condition = const GenesisCondition(),
  });

  final String id;
  final String packageId;
  final String methodName;
  final Type provides;
  final List<Type> requires;
  final bool eager;
  final bool isAsync;
  final GenesisCondition condition;
}

class GenesisTaskManifest {
  const GenesisTaskManifest({
    required this.id,
    required this.packageId,
    required this.phase,
    required this.methodName,
    this.output,
    this.provides = const <Type>[],
    this.requires = const <Type>[],
    this.condition = const GenesisCondition(),
    this.schedule = const GenesisTaskSchedule.immediate(),
  });

  final String id;
  final String packageId;
  final String phase;
  final String methodName;
  final Type? output;
  final List<Type> provides;
  final List<Type> requires;
  final GenesisCondition condition;
  final GenesisTaskSchedule schedule;
}

/// The reachable providers and task batches for a startup graph.
class GenesisPlan {
  const GenesisPlan({
    required this.rootPackageId,
    required this.packageIds,
    required this.providers,
    required this.configureBatches,
    required this.initBatches,
    required this.executionBatches,
  });

  final String rootPackageId;
  final List<String> packageIds;
  final List<GenesisPlanProvider> providers;
  final List<GenesisPlanBatch> configureBatches;
  final List<GenesisPlanBatch> initBatches;
  final List<GenesisPlanBatch> executionBatches;

  String describe() {
    final buffer = StringBuffer()
      ..writeln('Genesis plan for $rootPackageId')
      ..writeln('packages: ${packageIds.join(', ')}')
      ..writeln('providers:');
    if (providers.isEmpty) {
      buffer.writeln('- none');
    } else {
      for (final provider in providers) {
        buffer.writeln('- ${provider.id} provides ${provider.provides}');
      }
    }

    void writeBatches(String phaseName, List<GenesisPlanBatch> batches) {
      buffer.writeln('$phaseName:');
      if (batches.isEmpty) {
        buffer.writeln('- none');
        return;
      }
      for (var index = 0; index < batches.length; index++) {
        buffer.writeln(
          '- batch ${index + 1}: ${batches[index].taskIds.join(', ')}',
        );
      }
    }

    writeBatches('configure', configureBatches);
    writeBatches('init', initBatches);
    writeBatches('execution', executionBatches);
    return buffer.toString();
  }
}

class GenesisPlanProvider {
  const GenesisPlanProvider({
    required this.id,
    required this.packageId,
    required this.methodName,
    required this.provides,
    this.requires = const <Type>[],
    this.eager = false,
    this.isAsync = false,
    this.condition = const GenesisCondition(),
  });

  final String id;
  final String packageId;
  final String methodName;
  final Type provides;
  final List<Type> requires;
  final bool eager;
  final bool isAsync;
  final GenesisCondition condition;
}

class GenesisPlanBatch {
  const GenesisPlanBatch({required this.phase, required this.taskIds});

  final String phase;
  final List<String> taskIds;
}

/// The providers and phases visited by a startup call.
class GenesisRunReport {
  const GenesisRunReport({
    required this.rootPackageId,
    required this.packageIds,
    required this.providers,
    required this.phases,
    required this.startedAt,
    required this.finishedAt,
  });

  final String rootPackageId;
  final List<String> packageIds;
  final List<GenesisProviderRunReport> providers;
  final List<GenesisPhaseRunReport> phases;
  final DateTime startedAt;
  final DateTime finishedAt;

  Duration get elapsed => finishedAt.difference(startedAt);

  List<GenesisTaskRunReport> get tasks {
    return <GenesisTaskRunReport>[for (final phase in phases) ...phase.tasks];
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'root_package_id': rootPackageId,
      'package_ids': packageIds,
      'elapsed_ms': elapsed.inMilliseconds,
      'providers': <Object?>[
        for (final provider in providers) provider.toJson(),
      ],
      'phases': <Object?>[for (final phase in phases) phase.toJson()],
    };
  }
}

class GenesisProviderRunReport {
  const GenesisProviderRunReport({
    required this.id,
    required this.packageId,
    required this.methodName,
    required this.provides,
    required this.eager,
    required this.registered,
    required this.constructed,
    required this.elapsed,
    this.isAsync = false,
  });

  final String id;
  final String packageId;
  final String methodName;
  final Type provides;
  final bool eager;
  final bool isAsync;
  final bool registered;
  final bool constructed;
  final Duration elapsed;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'package_id': packageId,
      'method_name': methodName,
      'provides': provides.toString(),
      'eager': eager,
      'async': isAsync,
      'registered': registered,
      'constructed': constructed,
      'elapsed_ms': elapsed.inMilliseconds,
    };
  }
}

class GenesisPhaseRunReport {
  const GenesisPhaseRunReport({
    required this.phase,
    required this.tasks,
    required this.skippedTaskIds,
    required this.elapsed,
  });

  final String phase;
  final List<GenesisTaskRunReport> tasks;
  final List<String> skippedTaskIds;
  final Duration elapsed;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'phase': phase,
      'elapsed_ms': elapsed.inMilliseconds,
      'tasks': <Object?>[for (final task in tasks) task.toJson()],
      'skipped_task_ids': skippedTaskIds,
    };
  }
}

class GenesisTaskRunReport {
  const GenesisTaskRunReport({
    required this.id,
    required this.packageId,
    required this.phase,
    required this.methodName,
    required this.elapsed,
    required this.reused,
    this.schedule = const GenesisTaskSchedule.immediate(),
    this.scheduled = false,
  });

  final String id;
  final String packageId;
  final String phase;
  final String methodName;
  final Duration elapsed;
  final bool reused;
  final GenesisTaskSchedule schedule;
  final bool scheduled;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'package_id': packageId,
      'phase': phase,
      'method_name': methodName,
      'elapsed_ms': elapsed.inMilliseconds,
      'reused': reused,
      'scheduled': scheduled,
      'schedule': _scheduleToJson(schedule),
    };
  }
}

Map<String, Object?> _scheduleToJson(GenesisTaskSchedule schedule) {
  return switch (schedule) {
    GenesisImmediateTaskSchedule() => const <String, Object?>{
      'type': 'immediate',
      'delay_ms': 0,
    },
    GenesisDeferredTaskSchedule(:final delayMs) => <String, Object?>{
      'type': 'deferred',
      'delay_ms': delayMs,
    },
    GenesisIdleTaskSchedule() => const <String, Object?>{
      'type': 'idle',
      'delay_ms': 0,
    },
  };
}

class GenesisPhaseException implements Exception {
  const GenesisPhaseException({
    required this.packageId,
    required this.phase,
    required this.methodName,
    required this.cause,
  });

  final String packageId;
  final String phase;
  final String methodName;
  final Object cause;

  @override
  String toString() {
    return 'GenesisPhaseException('
        'package=$packageId, '
        'phase=$phase, '
        'method=$methodName, '
        'cause=$cause'
        ')';
  }
}

sealed class GenesisException implements Exception {
  const GenesisException(this.message);

  final String message;

  @override
  String toString() => '$runtimeType($message)';
}

class GenesisRegistrationException extends GenesisException {
  const GenesisRegistrationException(super.message);
}

class GenesisUnsupportedPlatformException extends GenesisException {
  GenesisUnsupportedPlatformException(String operatingSystem)
    : super('Unsupported platform: $operatingSystem.');
}

class GenesisDependencyException extends GenesisException {
  const GenesisDependencyException(super.message);
}

class GenesisDuplicateTaskException extends GenesisDependencyException {
  GenesisDuplicateTaskException({
    required String taskId,
    String? firstPackageId,
    String? secondPackageId,
  }) : super(
         firstPackageId == null || secondPackageId == null
             ? 'Duplicate Genesis task id: $taskId.'
             : 'Duplicate Genesis task id: $taskId '
                   '($firstPackageId, $secondPackageId).',
       );
}

class GenesisDuplicateProviderException extends GenesisDependencyException {
  GenesisDuplicateProviderException({
    required String typeName,
    required String firstProviderId,
    required String secondProviderId,
  }) : super(
         'Duplicate Genesis provider for $typeName: '
         '$firstProviderId and $secondProviderId.',
       );
}

class GenesisMissingProviderException extends GenesisDependencyException {
  GenesisMissingProviderException({required Type type, String? consumerId})
    : super(
        consumerId == null
            ? '$type is not registered. '
                  'Declare a reachable @GenesisProvider or task output before '
                  'reading it.'
            : 'Genesis task $consumerId requires $type, '
                  'but no reachable provider or task output provides it.',
      );
}

class GenesisAsyncProviderException extends GenesisDependencyException {
  GenesisAsyncProviderException({required Type type, String? consumerId})
    : super(
        consumerId == null
            ? '$type is provided by an async @GenesisProvider. '
                  'Read it with genesisReadProviderAsync<$type>() instead of '
                  'genesisReadProvider<$type>().'
            : 'Sync Genesis provider $consumerId requires $type, '
                  'which is provided by an async @GenesisProvider. '
                  'Return Future<...> from $consumerId to consume async '
                  'providers.',
      );
}

class GenesisDependencyCycleException extends GenesisDependencyException {
  GenesisDependencyCycleException({
    required String packageId,
    required String phase,
    String? details,
  }) : super(
         'Circular Genesis dependency detected while running $phase for '
         '$packageId.${details == null ? '' : ' $details'}',
       );
}

class GenesisUnregisteredPackageException extends GenesisDependencyException {
  GenesisUnregisteredPackageException({
    required String rootPackageId,
    required List<String> missingPackageIds,
  }) : super(
         'Genesis root $rootPackageId has unregistered reachable packages: '
         '${missingPackageIds.join(', ')}. '
         'Import each package genesis.dart entry before running Genesis.',
       );
}

class GenesisProviderRegistryFrozenException
    extends GenesisRegistrationException {
  GenesisProviderRegistryFrozenException(Type objectType)
    : super(
        'Cannot register $objectType after Genesis configure has started. '
        'Move registration into a generated @GenesisProvider.',
      );
}

/// Registers a task, its phase, and the types it consumes or makes available.
class GenesisTaskDescriptor {
  const GenesisTaskDescriptor.configure({
    required this.id,
    required this.packageId,
    required this.run,
    this.methodName,
    this.output,
    this.provides = const <Type>[],
    this.requires = const <Type>[],
    this.condition = const GenesisCondition(),
    this.schedule = const GenesisTaskSchedule.immediate(),
  }) : _phase = _GenesisPhase.configure;

  const GenesisTaskDescriptor.init({
    required this.id,
    required this.packageId,
    required this.run,
    this.methodName,
    this.output,
    this.provides = const <Type>[],
    this.requires = const <Type>[],
    this.condition = const GenesisCondition(),
    this.schedule = const GenesisTaskSchedule.immediate(),
  }) : _phase = _GenesisPhase.init;

  const GenesisTaskDescriptor.execution({
    required this.id,
    required this.packageId,
    required this.run,
    this.methodName,
    this.output,
    this.provides = const <Type>[],
    this.requires = const <Type>[],
    this.condition = const GenesisCondition(),
    this.schedule = const GenesisTaskSchedule.immediate(),
  }) : _phase = _GenesisPhase.execution;

  final String id;
  final String packageId;
  final _GenesisPhase _phase;
  final GenesisTaskRunner run;
  final String? methodName;
  final Type? output;
  final List<Type> provides;
  final List<Type> requires;
  final GenesisCondition condition;
  final GenesisTaskSchedule schedule;

  bool get isScheduled => schedule is! GenesisImmediateTaskSchedule;

  Duration get scheduleDelay {
    return switch (schedule) {
      GenesisImmediateTaskSchedule() => Duration.zero,
      GenesisDeferredTaskSchedule(:final delayMs) => Duration(
        milliseconds: delayMs,
      ),
      GenesisIdleTaskSchedule() => Duration.zero,
    };
  }

  String get scheduleName {
    return switch (schedule) {
      GenesisImmediateTaskSchedule() => 'immediate',
      GenesisDeferredTaskSchedule() => 'deferred',
      GenesisIdleTaskSchedule() => 'idle',
    };
  }

  String get displayName => methodName ?? id;

  Iterable<Type> get providedTypes sync* {
    if (output case final outputType?) {
      yield outputType;
    }
    yield* provides;
  }
}

/// Registers a provider factory for a type used during startup.
class GenesisProviderDescriptor {
  const GenesisProviderDescriptor({
    required this.id,
    required this.packageId,
    required this.provides,
    required this.register,
    this.methodName,
    this.eager = false,
    this.isAsync = false,
    this.condition = const GenesisCondition(),
  });

  final String id;
  final String packageId;
  final Type provides;
  final GenesisProviderRegistrar register;
  final String? methodName;
  final bool eager;
  final bool isAsync;
  final GenesisCondition condition;

  String get displayName => methodName ?? id;
}
