part of 'init_builder.dart';

Future<String> _readPackageId(BuildStep buildStep) async {
  final pubspecAsset = AssetId(buildStep.inputId.package, 'pubspec.yaml');
  if (!await buildStep.canRead(pubspecAsset)) {
    throw InvalidGenerationSourceError(
      'pubspec.yaml not found for package ${buildStep.inputId.package}.',
    );
  }

  final content = await buildStep.readAsString(pubspecAsset);
  final yaml = loadYaml(content);
  final name = (yaml is YamlMap ? yaml['name'] : null)?.toString().trim();
  if (name == null || name.isEmpty) {
    throw InvalidGenerationSourceError(
      'pubspec.yaml:name is required for package ${buildStep.inputId.package}.',
    );
  }
  return name;
}

Future<List<String>> _readDependencyPackageIds(
  BuildStep buildStep, {
  String? packageId,
}) async {
  packageId ??= buildStep.inputId.package;
  final declaredDependencyIds = <String>{
    ...await _readPubspecDependencyIds(buildStep, packageId: packageId),
    ...await _readFlutterPluginDependencyIds(buildStep, packageId: packageId),
  };

  declaredDependencyIds.remove(packageId);
  declaredDependencyIds.remove('flutter');
  declaredDependencyIds.remove('genesis');

  final dependencyIds = <String>[];
  for (final dependencyId in declaredDependencyIds) {
    if (await _hasGenesisEntry(buildStep, dependencyId)) {
      dependencyIds.add(dependencyId);
    }
  }

  dependencyIds.sort();
  return dependencyIds;
}

List<String> _readImportedGenesisPackageIds(String source) {
  final importPattern = RegExp(
    'import\\s+[\'"]package:([^/\'"]+)/genesis\\.dart[\'"]',
  );
  final importedPackageIds = <String>{
    for (final match in importPattern.allMatches(source))
      if (match.group(1) case final packageId? when packageId.isNotEmpty)
        if (packageId != 'genesis') packageId,
  }.toList()..sort();
  return importedPackageIds;
}

Future<bool> _hasGenesisEntry(BuildStep buildStep, String packageId) async {
  final genesisAsset = AssetId(packageId, 'lib/genesis.dart');
  return buildStep.canRead(genesisAsset);
}

void _ensureImportedGenesisDependencies({
  required String packageId,
  required List<String> dependencyPackageIds,
  required List<String> importedGenesisPackageIds,
}) {
  final missingPackageIds = <String>[
    for (final dependencyPackageId in dependencyPackageIds)
      if (!importedGenesisPackageIds.contains(dependencyPackageId))
        dependencyPackageId,
  ];
  if (missingPackageIds.isEmpty) {
    return;
  }

  throw InvalidGenerationSourceError(
    'lib/genesis.dart in $packageId must import every direct genesis dependency. '
    'Missing imports: ${missingPackageIds.join(', ')}.',
  );
}

Future<Set<String>> _readPubspecDependencyIds(
  BuildStep buildStep, {
  required String packageId,
}) async {
  final pubspecAsset = AssetId(packageId, 'pubspec.yaml');
  if (!await buildStep.canRead(pubspecAsset)) {
    return const <String>{};
  }

  final content = await buildStep.readAsString(pubspecAsset);
  final yaml = loadYaml(content);
  if (yaml is! YamlMap) {
    return const <String>{};
  }

  final dependencyIds = <String>{};
  final deps = yaml['dependencies'];
  if (deps is YamlMap) {
    for (final key in deps.keys) {
      dependencyIds.add(key.toString());
    }
  }
  return dependencyIds;
}

Future<Set<String>> _readFlutterPluginDependencyIds(
  BuildStep buildStep, {
  required String packageId,
}) async {
  final pluginDepsAsset = AssetId(packageId, '.flutter-plugins-dependencies');
  if (!await buildStep.canRead(pluginDepsAsset)) {
    return const <String>{};
  }

  try {
    final content = await buildStep.readAsString(pluginDepsAsset);
    final decoded = jsonDecode(content);
    if (decoded is! Map<String, dynamic>) {
      return const <String>{};
    }
    final dependencyGraph = decoded['dependencyGraph'];
    if (dependencyGraph is! List) {
      return const <String>{};
    }

    final dependencies = <String>{};
    for (final node in dependencyGraph) {
      if (node is! Map) {
        continue;
      }
      final name = node['name']?.toString();
      if (name != packageId) {
        continue;
      }

      final rawDependencies = node['dependencies'];
      if (rawDependencies is! List) {
        continue;
      }

      for (final dependency in rawDependencies) {
        dependencies.add(dependency.toString());
      }
      break;
    }

    return dependencies;
  } catch (_) {
    return const <String>{};
  }
}
