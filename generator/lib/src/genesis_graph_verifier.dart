part of 'init_builder.dart';

extension _GenesisGraphVerifier on GenesisBuilder {
  Future<void> _verifyRootGraph({
    required BuildStep buildStep,
    required String rootPackageId,
    required List<_GenesisMethodSpec> rootMethods,
    required List<_GenesisProviderSpec> rootProviders,
    required List<String> rootDependencies,
  }) async {
    final snapshots = <String, _PackageGraphSnapshot>{};
    snapshots[rootPackageId] = _PackageGraphSnapshot(
      packageId: rootPackageId,
      dependencies: rootDependencies,
      methods: rootMethods,
      providers: rootProviders,
    );

    Future<void> visit(String packageId) async {
      if (snapshots.containsKey(packageId)) {
        return;
      }
      final snapshot = await _readPackageGraphSnapshot(
        buildStep: buildStep,
        packageId: packageId,
      );
      snapshots[packageId] = snapshot;
      for (final dependencyPackageId in snapshot.dependencies) {
        await visit(dependencyPackageId);
      }
    }

    for (final dependencyPackageId in rootDependencies) {
      await visit(dependencyPackageId);
    }

    // Runtime planning filters conditions before resolving type sources. Verify
    // the same active graph for every supported environment so mutually
    // exclusive platform backends can expose the same capability safely.
    for (final platform in GenesisPlatform.values) {
      for (final mode in GenesisBuildMode.values) {
        bool matches(_GenesisConditionSpec condition) {
          return (condition.platforms.isEmpty ||
                  condition.platforms.contains(platform.name)) &&
              (condition.modes.isEmpty || condition.modes.contains(mode.name));
        }

        _verifyProviderGraph([
          for (final snapshot in snapshots.values)
            _PackageGraphSnapshot(
              packageId: snapshot.packageId,
              dependencies: snapshot.dependencies,
              providers: snapshot.providers
                  .where((provider) => matches(provider.conditionSpec))
                  .toList(),
              methods: snapshot.methods
                  .where((method) => matches(method.conditionSpec))
                  .toList(),
            ),
        ]);
      }
    }
  }

  Future<_PackageGraphSnapshot> _readPackageGraphSnapshot({
    required BuildStep buildStep,
    required String packageId,
  }) async {
    final genesisAsset = AssetId(packageId, 'lib/genesis.dart');
    final dependencies = await _readDependencyPackageIds(
      buildStep,
      packageId: packageId,
    );
    if (!await buildStep.canRead(genesisAsset)) {
      return _PackageGraphSnapshot(
        packageId: packageId,
        dependencies: dependencies,
        methods: const <_GenesisMethodSpec>[],
        providers: const <_GenesisProviderSpec>[],
      );
    }

    final isLibrary = await buildStep.resolver.isLibrary(genesisAsset);
    if (!isLibrary) {
      return _PackageGraphSnapshot(
        packageId: packageId,
        dependencies: dependencies,
        methods: const <_GenesisMethodSpec>[],
        providers: const <_GenesisProviderSpec>[],
      );
    }

    final library = await buildStep.resolver.libraryFor(genesisAsset);
    return _PackageGraphSnapshot(
      packageId: packageId,
      dependencies: dependencies,
      methods: _collectGenesisMethodSpecs(
        library: library,
        packageId: packageId,
      ),
      providers: _collectGenesisProviderSpecs(
        library: library,
        packageId: packageId,
      ),
    );
  }

  void _verifyProviderGraph(List<_PackageGraphSnapshot> snapshots) {
    final sourceByTypeName = <String, _GraphTypeSource>{};
    final providerByTypeName = <String, _GenesisProviderSpec>{};

    void addSource(String typeName, _GraphTypeSource source) {
      final existing = sourceByTypeName[typeName];
      if (existing != null) {
        throw InvalidGenerationSourceError(
          'Duplicate Genesis provider for $typeName: '
          '${existing.id} and ${source.id}.',
        );
      }
      sourceByTypeName[typeName] = source;
    }

    for (final snapshot in snapshots) {
      for (final provider in snapshot.providers) {
        providerByTypeName[provider.providedTypeName] = provider;
        addSource(
          provider.providedTypeName,
          _GraphTypeSource.provider(provider),
        );
      }
      for (final method in snapshot.methods) {
        if (method.outputTypeName case final outputTypeName?) {
          addSource(outputTypeName, _GraphTypeSource.taskOutput(method));
        }
        for (final providedTypeName in method.providesTypeNames) {
          addSource(providedTypeName, _GraphTypeSource.taskToken(method));
        }
      }
    }

    for (final snapshot in snapshots) {
      for (final provider in snapshot.providers) {
        if (provider.isAsync && provider.eager) {
          throw InvalidGenerationSourceError(
            'Async Genesis provider ${provider.id} must not be eager. '
            'Use @GenesisTask for eager async startup work.',
          );
        }
        if (provider.eager) {
          for (final requiredTypeName in provider.requiresTypeNames) {
            if (_requirementUsesTaskOutput(
              requiredTypeName: requiredTypeName,
              sourceByTypeName: sourceByTypeName,
              providerByTypeName: providerByTypeName,
            )) {
              throw InvalidGenerationSourceError(
                'Eager Genesis provider ${provider.id} requires '
                '$requiredTypeName, which depends on a task output. Eager '
                'providers are constructed before tasks run and cannot '
                'consume task outputs.',
              );
            }
          }
        }
        if (!provider.isAsync) {
          for (final requiredTypeName in provider.requiresTypeNames) {
            final asyncTypeName = _findAsyncProviderRequirement(
              requiredTypeName: requiredTypeName,
              providerByTypeName: providerByTypeName,
            );
            if (asyncTypeName != null) {
              throw InvalidGenerationSourceError(
                'Sync Genesis provider ${provider.id} requires $asyncTypeName, '
                'which is provided by an async @GenesisProvider. Return '
                'Future<...> from ${provider.id} to consume async providers.',
              );
            }
          }
        }
      }

      for (final method in snapshot.methods) {
        for (final parameterTypeName in method.parameterTypeNames) {
          final source = sourceByTypeName[parameterTypeName];
          if (source == null) {
            continue;
          }
          if (source.isReadinessToken) {
            throw InvalidGenerationSourceError(
              'Genesis task ${method.taskId} has parameter $parameterTypeName, '
              'but that type is only a readiness token. Use '
              '@GenesisTask(requires: [$parameterTypeName]) for order-only '
              'dependencies, or return a real task output.',
            );
          }
          _verifyTaskRequirementPhase(
            method: method,
            requiredTypeName: parameterTypeName,
            sourceByTypeName: sourceByTypeName,
            providerByTypeName: providerByTypeName,
          );
        }
        for (final requiredTypeName in method.requiresTypeNames) {
          final source = sourceByTypeName[requiredTypeName];
          if (source == null) {
            continue;
          }
          _verifyTaskRequirementPhase(
            method: method,
            requiredTypeName: requiredTypeName,
            sourceByTypeName: sourceByTypeName,
            providerByTypeName: providerByTypeName,
          );
        }
      }
    }

    _assertNoProviderCycle(snapshots, providerByTypeName);
  }

  void _verifyTaskRequirementPhase({
    required _GenesisMethodSpec method,
    required String requiredTypeName,
    required Map<String, _GraphTypeSource> sourceByTypeName,
    required Map<String, _GenesisProviderSpec> providerByTypeName,
    Set<String>? visited,
  }) {
    final source = sourceByTypeName[requiredTypeName];
    if (source == null) {
      return;
    }

    final sourceMethod = source.method;
    if (sourceMethod != null) {
      if (_phaseIndex(sourceMethod.phase) > _phaseIndex(method.phase)) {
        throw InvalidGenerationSourceError(
          'Genesis ${_phaseWireName(method.phase)} task ${method.taskId} '
          'requires $requiredTypeName, but it is provided by '
          '${_phaseWireName(sourceMethod.phase)} task ${sourceMethod.taskId}. '
          'Tasks must not depend on later phase outputs.',
        );
      }
      return;
    }

    final provider = providerByTypeName[requiredTypeName];
    if (provider == null) {
      return;
    }
    visited ??= <String>{};
    if (!visited.add(requiredTypeName)) {
      return;
    }
    for (final nestedTypeName in provider.requiresTypeNames) {
      _verifyTaskRequirementPhase(
        method: method,
        requiredTypeName: nestedTypeName,
        sourceByTypeName: sourceByTypeName,
        providerByTypeName: providerByTypeName,
        visited: visited,
      );
    }
  }

  bool _requirementUsesTaskOutput({
    required String requiredTypeName,
    required Map<String, _GraphTypeSource> sourceByTypeName,
    required Map<String, _GenesisProviderSpec> providerByTypeName,
    Set<String>? visited,
  }) {
    final source = sourceByTypeName[requiredTypeName];
    if (source == null) {
      return false;
    }
    if (source.isTaskOutput) {
      return true;
    }

    final provider = providerByTypeName[requiredTypeName];
    if (provider == null) {
      return false;
    }
    visited ??= <String>{};
    if (!visited.add(requiredTypeName)) {
      return false;
    }
    for (final nestedTypeName in provider.requiresTypeNames) {
      if (_requirementUsesTaskOutput(
        requiredTypeName: nestedTypeName,
        sourceByTypeName: sourceByTypeName,
        providerByTypeName: providerByTypeName,
        visited: visited,
      )) {
        return true;
      }
    }
    return false;
  }

  String? _findAsyncProviderRequirement({
    required String requiredTypeName,
    required Map<String, _GenesisProviderSpec> providerByTypeName,
    Set<String>? visited,
  }) {
    final provider = providerByTypeName[requiredTypeName];
    if (provider == null) {
      return null;
    }
    if (provider.isAsync) {
      return requiredTypeName;
    }
    visited ??= <String>{};
    if (!visited.add(requiredTypeName)) {
      return null;
    }
    for (final nestedTypeName in provider.requiresTypeNames) {
      final asyncTypeName = _findAsyncProviderRequirement(
        requiredTypeName: nestedTypeName,
        providerByTypeName: providerByTypeName,
        visited: visited,
      );
      if (asyncTypeName != null) {
        return asyncTypeName;
      }
    }
    return null;
  }

  void _assertNoProviderCycle(
    List<_PackageGraphSnapshot> snapshots,
    Map<String, _GenesisProviderSpec> providerByTypeName,
  ) {
    final edges = <String, Set<String>>{};
    for (final snapshot in snapshots) {
      for (final provider in snapshot.providers) {
        final providerEdges = <String>{};
        for (final requiredTypeName in provider.requiresTypeNames) {
          final source = providerByTypeName[requiredTypeName];
          if (source != null) {
            providerEdges.add(source.id);
          }
        }
        edges[provider.id] = providerEdges;
      }
    }

    final visited = <String>{};
    final stack = <String>[];

    bool visit(String providerId) {
      if (visited.contains(providerId)) {
        return false;
      }
      final stackIndex = stack.indexOf(providerId);
      if (stackIndex >= 0) {
        final cycle = <String>[...stack.sublist(stackIndex), providerId];
        throw InvalidGenerationSourceError(
          'Circular Genesis provider dependency detected: ${cycle.join(' -> ')}.',
        );
      }

      stack.add(providerId);
      for (final dependencyProviderId
          in edges[providerId] ?? const <String>{}) {
        visit(dependencyProviderId);
      }
      stack.removeLast();
      visited.add(providerId);
      return false;
    }

    for (final providerId in edges.keys) {
      visit(providerId);
    }
  }
}

class _PackageGraphSnapshot {
  const _PackageGraphSnapshot({
    required this.packageId,
    required this.dependencies,
    required this.methods,
    required this.providers,
  });

  final String packageId;
  final List<String> dependencies;
  final List<_GenesisMethodSpec> methods;
  final List<_GenesisProviderSpec> providers;
}

final class _GraphTypeSource {
  const _GraphTypeSource._({required this.id, required this.kind, this.method});

  factory _GraphTypeSource.provider(_GenesisProviderSpec provider) {
    return _GraphTypeSource._(
      id: provider.id,
      kind: _GraphTypeSourceKind.provider,
    );
  }

  factory _GraphTypeSource.taskOutput(_GenesisMethodSpec method) {
    return _GraphTypeSource._(
      id: method.taskId,
      kind: _GraphTypeSourceKind.taskOutput,
      method: method,
    );
  }

  factory _GraphTypeSource.taskToken(_GenesisMethodSpec method) {
    return _GraphTypeSource._(
      id: method.taskId,
      kind: _GraphTypeSourceKind.taskToken,
      method: method,
    );
  }

  final String id;
  final _GraphTypeSourceKind kind;
  final _GenesisMethodSpec? method;

  bool get isTaskOutput => kind == _GraphTypeSourceKind.taskOutput;

  bool get isReadinessToken => kind == _GraphTypeSourceKind.taskToken;
}

enum _GraphTypeSourceKind { provider, taskOutput, taskToken }
