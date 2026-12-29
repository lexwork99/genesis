/// Metadata for a startup function consumed by compatible code generators.
class GenesisTask {
  const GenesisTask({
    required this.phase,
    this.requires = const <Type>[],
    this.provides = const <Type>[],
    this.condition = const GenesisCondition(),
    this.schedule = const GenesisTaskSchedule.immediate(),
  });

  /// When the task is allowed to run in the app startup lifecycle.
  final GenesisTaskPhase phase;

  /// Typed readiness dependencies used only for startup ordering.
  ///
  /// Use function parameters when the task needs the actual object value.
  /// Use [requires] when the task only needs another provider/task output to
  /// have completed.
  final List<Type> requires;

  /// Typed readiness tokens provided by this task.
  ///
  /// These tokens do not require the annotated function to return a value. A
  /// non-void task return type is also provided automatically as a typed output.
  final List<Type> provides;

  /// Runtime condition that controls whether this task participates in the
  /// current startup plan.
  final GenesisCondition condition;

  /// Startup execution policy for this task.
  final GenesisTaskSchedule schedule;
}

/// The three phases of the Genesis startup lifecycle.
enum GenesisTaskPhase { configure, init, execution }

/// Determines when an execution task runs.
sealed class GenesisTaskSchedule {
  const GenesisTaskSchedule();

  const factory GenesisTaskSchedule.immediate() = GenesisImmediateTaskSchedule;

  const factory GenesisTaskSchedule.deferred({int delayMs}) =
      GenesisDeferredTaskSchedule;

  const factory GenesisTaskSchedule.idle() = GenesisIdleTaskSchedule;
}

final class GenesisImmediateTaskSchedule extends GenesisTaskSchedule {
  const GenesisImmediateTaskSchedule();
}

final class GenesisDeferredTaskSchedule extends GenesisTaskSchedule {
  const GenesisDeferredTaskSchedule({this.delayMs = 0});

  final int delayMs;
}

final class GenesisIdleTaskSchedule extends GenesisTaskSchedule {
  const GenesisIdleTaskSchedule();
}

/// Metadata for a function that supplies a typed startup value.
class GenesisProvider {
  const GenesisProvider({
    this.eager = false,
    this.condition = const GenesisCondition(),
  });

  /// Whether this provider should be constructed before tasks run.
  ///
  /// Providers remain lazy by default. Use eager providers when invalid config
  /// should fail at startup instead of on first task access. Async providers
  /// returning `Future<T>` cannot be eager; use `@GenesisTask` for eager async
  /// startup work.
  final bool eager;

  /// Runtime condition that controls whether this provider participates in the
  /// current startup plan.
  final GenesisCondition condition;
}

/// Limits a startup task to selected platforms or build modes.
class GenesisCondition {
  const GenesisCondition({
    this.platforms = const <GenesisPlatform>[],
    this.modes = const <GenesisBuildMode>[],
  });

  /// Empty means every supported platform.
  final List<GenesisPlatform> platforms;

  /// Empty means every build mode.
  final List<GenesisBuildMode> modes;
}

/// Runtime platforms supported by Genesis.
enum GenesisPlatform { android, ios, ohos, macos, windows, linux, web }

/// Build modes available to startup conditions.
enum GenesisBuildMode { debug, profile, release }
