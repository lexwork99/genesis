part of 'genesis.dart';

_PhasePlan _buildPhasePlan({
  required String rootPackageId,
  required List<String> packageIds,
  required _GenesisPhase phase,
  required GenesisRuntimeEnvironment environment,
}) {
  final allTasks = _collectTasks(packageIds);
  _assertValidTaskDescriptors(allTasks);
  final allProviders = _collectProviders(packageIds);
  final allTaskById = <String, GenesisTaskDescriptor>{};
  for (final task in allTasks) {
    final existing = allTaskById[task.id];
    if (existing != null) {
      throw GenesisDuplicateTaskException(
        taskId: task.id,
        firstPackageId: existing.packageId,
        secondPackageId: task.packageId,
      );
    }
    allTaskById[task.id] = task;
  }

  final allowedTasks = allTasks
      .where((task) => environment.allows(task.condition))
      .toList();
  final allowedProviders = allProviders
      .where((provider) => environment.allows(provider.condition))
      .toList();
  _assertValidProviderDescriptors(allowedProviders);
  _collectProviderSources(providers: allowedProviders);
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

  final phaseTasks = allowedTasks.where((task) => task._phase == phase).toList()
    ..sort((left, right) => left.id.compareTo(right.id));
  final phaseTaskById = <String, GenesisTaskDescriptor>{
    for (final task in phaseTasks) task.id: task,
  };

  final edges = <String, Set<String>>{
    for (final task in phaseTasks) task.id: <String>{},
  };

  for (final task in phaseTasks) {
    final taskEdges = edges[task.id]!;

    for (final requiredType in task.requires.toSet()) {
      _addTypeRequirementEdges(
        rootPackageId: rootPackageId,
        phase: phase,
        consumerTask: task,
        requiredType: requiredType,
        sourceByType: typeSourceByType,
        edges: edges,
      );
    }
    taskEdges.remove(task.id);
  }

  _assertNoTaskCycle(packageId: rootPackageId, phase: phase, edges: edges);

  return _PhasePlan(taskById: phaseTaskById, edges: edges);
}

List<GenesisTaskDescriptor> _collectTasks(List<String> packageIds) {
  return <GenesisTaskDescriptor>[
    for (final packageId in packageIds)
      ..._packageTasks[packageId] ?? const <GenesisTaskDescriptor>[],
  ];
}

List<GenesisProviderDescriptor> _collectProviders(List<String> packageIds) {
  return <GenesisProviderDescriptor>[
    for (final packageId in packageIds)
      ..._packageProviders[packageId] ?? const <GenesisProviderDescriptor>[],
  ];
}

Map<Type, _ProviderSource> _collectProviderSources({
  required List<GenesisProviderDescriptor> providers,
}) {
  final providerByType = <Type, _ProviderSource>{};

  void addProvider(Type type, _ProviderSource source) {
    final existing = providerByType[type];
    if (existing != null) {
      throw GenesisDuplicateProviderException(
        typeName: type.toString(),
        firstProviderId: existing.id,
        secondProviderId: source.id,
      );
    }
    providerByType[type] = source;
  }

  for (final provider in providers) {
    addProvider(provider.provides, _ProviderSource.provider(provider));
  }

  return providerByType;
}

Map<Type, _TypeSource> _collectTypeSources({
  required List<GenesisProviderDescriptor> providers,
  required List<GenesisTaskDescriptor> tasks,
}) {
  final sourceByType = <Type, _TypeSource>{};

  void addSource(Type type, _TypeSource source) {
    final existing = sourceByType[type];
    if (existing != null) {
      throw GenesisDuplicateProviderException(
        typeName: type.toString(),
        firstProviderId: existing.id,
        secondProviderId: source.id,
      );
    }
    sourceByType[type] = source;
  }

  for (final provider in providers) {
    addSource(provider.provides, _TypeSource.provider(provider));
  }

  for (final task in tasks) {
    for (final providedType in task.providedTypes) {
      addSource(providedType, _TypeSource.task(task));
    }
  }

  return sourceByType;
}

void _addTypeRequirementEdges({
  required String rootPackageId,
  required _GenesisPhase phase,
  required GenesisTaskDescriptor consumerTask,
  required Type requiredType,
  required Map<Type, _TypeSource> sourceByType,
  required Map<String, Set<String>> edges,
  Set<Type>? resolvingProviderTypes,
}) {
  final source = sourceByType[requiredType];
  if (source == null) {
    throw GenesisMissingProviderException(
      type: requiredType,
      consumerId: consumerTask.id,
    );
  }

  final sourceTask = source.task;
  if (sourceTask != null) {
    if (sourceTask.id == consumerTask.id) {
      genesisOnDependencyCycle(
        packageId: rootPackageId,
        phase: _phaseName(phase),
        details:
            'Task ${consumerTask.id} cannot consume its own output $requiredType.',
      );
    }
    final consumerPhaseIndex = _phaseIndex(phase);
    final sourcePhaseIndex = _phaseIndex(sourceTask._phase);
    if (sourcePhaseIndex > consumerPhaseIndex) {
      throw GenesisDependencyException(
        'Genesis ${_phaseName(phase)} task ${consumerTask.id} requires '
        '$requiredType, but it is provided by ${_phaseName(sourceTask._phase)} '
        'task ${sourceTask.id}. Tasks must not depend on later phase outputs.',
      );
    }
    if (sourcePhaseIndex == consumerPhaseIndex) {
      edges[consumerTask.id]!.add(sourceTask.id);
    }
    return;
  }

  final provider = source.provider;
  if (provider == null) {
    return;
  }

  resolvingProviderTypes ??= <Type>{};
  if (!resolvingProviderTypes.add(requiredType)) {
    genesisOnDependencyCycle(
      packageId: rootPackageId,
      phase: _phaseName(phase),
      details: 'Provider dependency cycle contains $requiredType.',
    );
  }

  final providerManifest = _providerManifestFor(provider);
  for (final providerRequiredType
      in providerManifest?.requires.toSet() ?? const <Type>{}) {
    _addTypeRequirementEdges(
      rootPackageId: rootPackageId,
      phase: phase,
      consumerTask: consumerTask,
      requiredType: providerRequiredType,
      sourceByType: sourceByType,
      edges: edges,
      resolvingProviderTypes: resolvingProviderTypes,
    );
  }
  resolvingProviderTypes.remove(requiredType);
}

void _assertValidProviderDescriptors(
  List<GenesisProviderDescriptor> providers,
) {
  for (final provider in providers) {
    if (provider.isAsync && provider.eager) {
      throw GenesisDependencyException(
        'Async Genesis provider ${provider.id} must not be eager. '
        'Use @GenesisTask for eager async startup work.',
      );
    }
  }
}

void _assertNoSyncProviderAsyncRequirements({
  required List<GenesisProviderDescriptor> providers,
  required Map<Type, _TypeSource> sourceByType,
}) {
  for (final provider in providers) {
    if (provider.isAsync) {
      continue;
    }
    final manifest = _providerManifestFor(provider);
    if (manifest == null) {
      continue;
    }
    for (final requiredType in manifest.requires.toSet()) {
      final asyncType = _findAsyncProviderRequirement(
        requiredType: requiredType,
        sourceByType: sourceByType,
      );
      if (asyncType != null) {
        throw GenesisAsyncProviderException(
          type: asyncType,
          consumerId: provider.id,
        );
      }
    }
  }
}

Type? _findAsyncProviderRequirement({
  required Type requiredType,
  required Map<Type, _TypeSource> sourceByType,
  Set<Type>? visited,
}) {
  final source = sourceByType[requiredType];
  final provider = source?.provider;
  if (provider == null) {
    return null;
  }
  if (provider.isAsync) {
    return requiredType;
  }
  visited ??= <Type>{};
  if (!visited.add(requiredType)) {
    return null;
  }
  final manifest = _providerManifestFor(provider);
  for (final nestedType in manifest?.requires.toSet() ?? const <Type>{}) {
    final asyncType = _findAsyncProviderRequirement(
      requiredType: nestedType,
      sourceByType: sourceByType,
      visited: visited,
    );
    if (asyncType != null) {
      return asyncType;
    }
  }
  return null;
}

void _assertNoEagerProviderTaskOutputRequirements({
  required List<GenesisProviderDescriptor> providers,
  required Map<Type, _TypeSource> sourceByType,
}) {
  for (final provider in providers) {
    if (!provider.eager) {
      continue;
    }
    final manifest = _providerManifestFor(provider);
    if (manifest == null) {
      continue;
    }
    for (final requiredType in manifest.requires.toSet()) {
      if (_requirementUsesTaskOutput(
        requiredType: requiredType,
        sourceByType: sourceByType,
      )) {
        throw GenesisDependencyException(
          'Eager Genesis provider ${provider.id} requires $requiredType, '
          'which depends on a task output. Eager providers are constructed '
          'before tasks run and cannot consume task outputs.',
        );
      }
    }
  }
}

bool _requirementUsesTaskOutput({
  required Type requiredType,
  required Map<Type, _TypeSource> sourceByType,
  Set<Type>? visited,
}) {
  final source = sourceByType[requiredType];
  if (source == null) {
    return false;
  }
  if (source.task != null) {
    return true;
  }

  final provider = source.provider;
  if (provider == null) {
    return false;
  }
  visited ??= <Type>{};
  if (!visited.add(requiredType)) {
    return false;
  }
  final manifest = _providerManifestFor(provider);
  for (final providerRequiredType
      in manifest?.requires.toSet() ?? const <Type>{}) {
    if (_requirementUsesTaskOutput(
      requiredType: providerRequiredType,
      sourceByType: sourceByType,
      visited: visited,
    )) {
      return true;
    }
  }
  return false;
}

List<String> _collectReachablePackageIds({required String packageId}) {
  final visited = <String>{};
  final stack = <String>[packageId];

  while (stack.isNotEmpty) {
    final currentPackageId = stack.removeLast();
    if (!visited.add(currentPackageId)) {
      continue;
    }
    final dependencies =
        _packageReachabilityDependencies[currentPackageId] ?? const <String>[];
    for (final dependencyPackageId in dependencies) {
      stack.add(dependencyPackageId);
    }
  }

  return visited.toList()..sort();
}

void _assertReachablePackagesRegistered({
  required String rootPackageId,
  required List<String> packageIds,
}) {
  final missingPackageIds = <String>[
    for (final packageId in packageIds)
      if (!_packageTasks.containsKey(packageId)) packageId,
  ];
  if (missingPackageIds.isEmpty) {
    return;
  }

  throw GenesisUnregisteredPackageException(
    rootPackageId: rootPackageId,
    missingPackageIds: missingPackageIds,
  );
}

List<String> _normalizeDependencies({
  required String packageId,
  required List<String> dependencies,
}) {
  return <String>{
    for (final dependency in dependencies)
      if (dependency != packageId) dependency,
  }.toList()..sort();
}

void _assertNoTaskCycle({
  required String packageId,
  required _GenesisPhase phase,
  required Map<String, Set<String>> edges,
}) {
  final visited = <String>{};
  final stack = <String>[];
  List<String>? cycle;

  bool visit(String taskId) {
    if (visited.contains(taskId)) {
      return false;
    }

    final stackIndex = stack.indexOf(taskId);
    if (stackIndex >= 0) {
      cycle = <String>[...stack.sublist(stackIndex), taskId];
      return true;
    }

    stack.add(taskId);
    for (final dependencyTaskId in edges[taskId] ?? const <String>{}) {
      if (visit(dependencyTaskId)) {
        return true;
      }
    }

    stack.removeLast();
    visited.add(taskId);
    return false;
  }

  for (final taskId in edges.keys) {
    if (visit(taskId)) {
      genesisOnDependencyCycle(
        packageId: packageId,
        phase: _phaseName(phase),
        details: cycle == null ? null : 'Cycle: ${cycle!.join(' -> ')}.',
      );
    }
  }
}

String _phaseName(_GenesisPhase phase) {
  return switch (phase) {
    _GenesisPhase.configure => 'configure',
    _GenesisPhase.init => 'init',
    _GenesisPhase.execution => 'execution',
  };
}

int _phaseIndex(_GenesisPhase phase) {
  return switch (phase) {
    _GenesisPhase.configure => 0,
    _GenesisPhase.init => 1,
    _GenesisPhase.execution => 2,
  };
}

final class _ProviderSource {
  const _ProviderSource._({required this.id});

  factory _ProviderSource.provider(GenesisProviderDescriptor provider) {
    return _ProviderSource._(id: provider.id);
  }

  final String id;
}

final class _TypeSource {
  const _TypeSource._({required this.id, this.provider, this.task});

  factory _TypeSource.provider(GenesisProviderDescriptor provider) {
    return _TypeSource._(id: provider.id, provider: provider);
  }

  factory _TypeSource.task(GenesisTaskDescriptor task) {
    return _TypeSource._(id: task.id, task: task);
  }

  final String id;
  final GenesisProviderDescriptor? provider;
  final GenesisTaskDescriptor? task;
}

final class _PhasePlan {
  const _PhasePlan({required this.taskById, required this.edges});

  final Map<String, GenesisTaskDescriptor> taskById;
  final Map<String, Set<String>> edges;

  Iterable<String> get taskIds => taskById.keys;

  Set<String> dependenciesFor(String taskId) {
    return edges[taskId] ?? const <String>{};
  }
}
