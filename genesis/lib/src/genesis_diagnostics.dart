part of 'genesis.dart';

/// Builds a startup plan from registered descriptors without running tasks.
GenesisPlan genesisDescribePlan({
  required String packageId,
  GenesisRuntimeEnvironment? environment,
}) {
  environment ??= GenesisRuntimeEnvironment.current();
  final packageIds = _collectReachablePackageIds(packageId: packageId);
  _assertReachablePackagesRegistered(
    rootPackageId: packageId,
    packageIds: packageIds,
  );
  final providers =
      _collectProviders(packageIds)
          .where((provider) => environment!.allows(provider.condition))
          .map(
            (provider) => GenesisPlanProvider(
              id: provider.id,
              packageId: provider.packageId,
              methodName: provider.displayName,
              provides: provider.provides,
              eager: provider.eager,
              isAsync: provider.isAsync,
              condition: provider.condition,
              requires:
                  _providerManifestFor(provider)?.requires ?? const <Type>[],
            ),
          )
          .toList()
        ..sort((left, right) => left.id.compareTo(right.id));

  return GenesisPlan(
    rootPackageId: packageId,
    packageIds: packageIds,
    providers: List<GenesisPlanProvider>.unmodifiable(providers),
    configureBatches: _describePhaseBatches(
      rootPackageId: packageId,
      packageIds: packageIds,
      phase: _GenesisPhase.configure,
      environment: environment,
    ),
    initBatches: _describePhaseBatches(
      rootPackageId: packageId,
      packageIds: packageIds,
      phase: _GenesisPhase.init,
      environment: environment,
    ),
    executionBatches: _describePhaseBatches(
      rootPackageId: packageId,
      packageIds: packageIds,
      phase: _GenesisPhase.execution,
      environment: environment,
    ),
  );
}

List<GenesisPlanBatch> _describePhaseBatches({
  required String rootPackageId,
  required List<String> packageIds,
  required _GenesisPhase phase,
  required GenesisRuntimeEnvironment environment,
}) {
  final plan = _buildPhasePlan(
    rootPackageId: rootPackageId,
    packageIds: packageIds,
    phase: phase,
    environment: environment,
  );
  final pendingTaskIds = plan.taskIds.toSet();
  final completedTaskIds = <String>{};
  final batches = <GenesisPlanBatch>[];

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
      genesisOnDependencyCycle(
        packageId: rootPackageId,
        phase: _phaseName(phase),
      );
    }

    batches.add(
      GenesisPlanBatch(
        phase: _phaseName(phase),
        taskIds: List<String>.unmodifiable(readyTaskIds),
      ),
    );
    completedTaskIds.addAll(readyTaskIds);
    pendingTaskIds.removeAll(readyTaskIds);
  }

  return List<GenesisPlanBatch>.unmodifiable(batches);
}

GenesisProviderManifest? _providerManifestFor(
  GenesisProviderDescriptor provider,
) {
  final manifests =
      _packageManifests[provider.packageId]?.providers ??
      const <GenesisProviderManifest>[];
  for (final manifest in manifests) {
    if (manifest.id == provider.id) {
      return manifest;
    }
  }
  return null;
}
