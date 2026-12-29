part of 'genesis.dart';

final Map<String, List<GenesisTaskDescriptor>> _packageTasks =
    <String, List<GenesisTaskDescriptor>>{};
final Map<String, List<GenesisProviderDescriptor>> _packageProviders =
    <String, List<GenesisProviderDescriptor>>{};
final Map<String, GenesisPackageManifest> _packageManifests =
    <String, GenesisPackageManifest>{};
final Map<String, List<String>> _packageReachabilityDependencies =
    <String, List<String>>{};
final Map<String, Future<GenesisTaskRunReport>> _taskFutures =
    <String, Future<GenesisTaskRunReport>>{};
final Map<String, Future<GenesisPhaseRunReport>> _phaseFutures =
    <String, Future<GenesisPhaseRunReport>>{};
final Set<String> _registeredProviderIds = <String>{};
final Map<String, Stopwatch> _startupStopwatches = <String, Stopwatch>{};
final Set<String> _startupElapsedLoggedPackages = <String>{};
final Map<Type, GenesisProviderFactory<Object>> _providerFactories =
    <Type, GenesisProviderFactory<Object>>{};
final Map<Type, Object> _providerInstances = <Type, Object>{};
final Map<Type, Object> _taskOutputInstances = <Type, Object>{};

bool _providerRegistryFrozen = false;
GenesisIdleWaiter? _idleWaiter;
int _runtimeGeneration = 0;

/// Configures the waiter invoked before running `GenesisTaskSchedule.idle()`
/// tasks.
///
/// Genesis always yields to the Dart event loop first so callers such as
/// Flutter's `runApp()` can attach and schedule the first frame after
/// `genesisRunExecution()` completes. When a custom [waiter] is registered,
/// Genesis awaits it before invoking each idle task body.
///
/// Pass `null` to restore the default Dart event-loop behavior.
void genesisConfigureIdleWaiter(GenesisIdleWaiter? waiter) {
  _idleWaiter = waiter;
}

/// Registers startup descriptors and direct Genesis dependencies for a package.
/// Call this for each reachable package before running a startup phase.
void genesisRegisterPackageTasks({
  required String packageId,
  required List<GenesisTaskDescriptor> tasks,
  List<GenesisProviderDescriptor> providers =
      const <GenesisProviderDescriptor>[],
  List<String> dependencies = const <String>[],
}) {
  _packageReachabilityDependencies[packageId] = _normalizeDependencies(
    packageId: packageId,
    dependencies: dependencies,
  );

  final seenTaskIds = <String>{};
  for (final task in tasks) {
    if (task.packageId != packageId) {
      throw GenesisRegistrationException(
        'Genesis task ${task.id} belongs to ${task.packageId}, '
        'but was registered by $packageId.',
      );
    }
    if (!seenTaskIds.add(task.id)) {
      throw GenesisDuplicateTaskException(taskId: task.id);
    }
  }

  final seenProviderIds = <String>{};
  for (final provider in providers) {
    if (provider.packageId != packageId) {
      throw GenesisRegistrationException(
        'Genesis provider ${provider.id} belongs to ${provider.packageId}, '
        'but was registered by $packageId.',
      );
    }
    if (!seenProviderIds.add(provider.id)) {
      throw GenesisRegistrationException(
        'Duplicate Genesis provider id in $packageId: ${provider.id}.',
      );
    }
  }

  _packageTasks[packageId] = List<GenesisTaskDescriptor>.unmodifiable(
    tasks.toList()..sort((left, right) => left.id.compareTo(right.id)),
  );
  _packageProviders[packageId] = List<GenesisProviderDescriptor>.unmodifiable(
    providers.toList()..sort((left, right) => left.id.compareTo(right.id)),
  );
}

/// Records metadata used to trace a package’s provider dependencies.
void genesisRegisterPackageManifest(GenesisPackageManifest manifest) {
  if (_packageManifests.containsKey(manifest.packageId)) {
    return;
  }
  _packageManifests[manifest.packageId] = manifest;
}

bool genesisIsPackageRegistered(String packageId) {
  return _packageTasks.containsKey(packageId);
}

void genesisAssertProviderRegistrationAllowed(Type objectType) {
  if (!_providerRegistryFrozen) {
    return;
  }
  throw GenesisProviderRegistryFrozenException(objectType);
}

/// Installs a factory for a startup value. The value is cached on first read.
void genesisRegisterProvider<T extends Object>(
  GenesisProviderFactory<T> provider, {
  Type? type,
}) {
  final objectType = type ?? T;
  genesisAssertProviderRegistrationAllowed(objectType);
  _providerFactories[objectType] = () => provider();
  _providerInstances.remove(objectType);
}

/// Reads a provider value or completed task output by type.
T genesisReadProvider<T extends Object>({Type? type}) {
  final objectType = type ?? T;
  final existing = _providerInstances[objectType];
  if (existing != null) {
    return existing as T;
  }

  final taskOutput = _taskOutputInstances[objectType];
  if (taskOutput != null) {
    return taskOutput as T;
  }

  final provider = _providerFactories[objectType];
  if (provider == null) {
    throw GenesisMissingProviderException(type: objectType);
  }

  final value = provider();
  _providerInstances[objectType] = value;
  return value as T;
}

void genesisRegisterTaskOutput<T extends Object>(T value, {Type? type}) {
  final objectType = type ?? T;
  _taskOutputInstances[objectType] = value;
}

Future<void> genesisResetForTest() async {
  _runtimeGeneration++;
  _idleWaiter = null;
  await genesisDisposeProviderInstances();
  _packageTasks.clear();
  _packageProviders.clear();
  _packageManifests.clear();
  _packageReachabilityDependencies.clear();
  _taskFutures.clear();
  _phaseFutures.clear();
  _registeredProviderIds.clear();
  _startupStopwatches.clear();
  _startupElapsedLoggedPackages.clear();
  _providerFactories.clear();
  _providerInstances.clear();
  _taskOutputInstances.clear();
  _providerRegistryFrozen = false;
}

Future<void> genesisDisposeProviderInstances() async {
  final instances = <Object>[
    ..._providerInstances.values,
    ..._taskOutputInstances.values,
  ].reversed;
  for (final instance in instances) {
    if (instance is GenesisDisposable) {
      await instance.dispose();
    }
  }
  _providerInstances.clear();
  _taskOutputInstances.clear();
}
