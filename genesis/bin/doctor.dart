import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  try {
    _run(args);
  } on FormatException catch (error) {
    stderr.writeln('Genesis doctor failed: ${error.message}');
    exitCode = 64;
  }
}

void _run(List<String> args) {
  final options = _DoctorOptions.parse(args);
  if (options.help) {
    stdout.writeln(_usage);
    return;
  }

  if (options.workspace) {
    _runWorkspace(options);
    return;
  }

  final packageDir = _resolvePackageDirectory(options);
  final graphFile = _genesisGraphFile(packageDir);
  if (!graphFile.existsSync()) {
    stderr.writeln(
      'Genesis doctor failed: ${graphFile.path} does not exist. '
      'Generate a Genesis graph before inspecting the plan.',
    );
    exitCode = 1;
    return;
  }

  final report = _GenesisDoctorReport.parse(graphFile.readAsStringSync());
  if (options.graph) {
    stdout.writeln(report.toMermaid());
    return;
  }

  if (options.check) {
    final result = report.check();
    if (options.json) {
      stdout.writeln(
        const JsonEncoder.withIndent('  ').convert(result.toJson()),
      );
    } else {
      stdout.writeln(result.describe());
    }
    if (!result.ok) {
      exitCode = 1;
    }
    return;
  }

  if (options.json) {
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(report.toJson()));
    return;
  }

  stdout.writeln(report.describe());
}

void _runWorkspace(_DoctorOptions options) {
  final workspaceDir = Directory(
    options.path ?? Directory.current.path,
  ).absolute;
  final reports = _readWorkspaceReports(workspaceDir);
  if (reports.isEmpty) {
    stderr.writeln(
      'Genesis doctor failed: no .dart_tool/genesis_graph.json files found '
      'under ${workspaceDir.path}. Generate Genesis graphs before inspecting '
      'the workspace.',
    );
    exitCode = 1;
    return;
  }

  final report = _WorkspaceDoctorReport(
    rootDirectory: workspaceDir.path,
    rootPackageId: options.rootPackageId,
    packages: reports,
  ).reachable();

  if (options.graph) {
    stdout.writeln(report.toMermaid());
    return;
  }

  if (options.check) {
    final result = report.check();
    if (options.json) {
      stdout.writeln(
        const JsonEncoder.withIndent('  ').convert(result.toJson()),
      );
    } else {
      stdout.writeln(result.describe());
    }
    if (!result.ok) {
      exitCode = 1;
    }
    return;
  }

  if (options.json) {
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(report.toJson()));
    return;
  }

  stdout.writeln(report.describe());
}

List<_GenesisDoctorReport> _readWorkspaceReports(Directory root) {
  final reports = <_GenesisDoctorReport>[];
  for (final packageDir in _findWorkspacePackageDirectories(root)) {
    if (!File('${packageDir.path}/lib/genesis.dart').existsSync()) {
      continue;
    }
    final graphFile = _genesisGraphFile(packageDir);
    if (!graphFile.existsSync()) {
      continue;
    }
    reports.add(_GenesisDoctorReport.parse(graphFile.readAsStringSync()));
  }
  reports.sort((left, right) => left.packageId.compareTo(right.packageId));
  return reports;
}

List<Directory> _findWorkspacePackageDirectories(Directory root) {
  final packages = <Directory>[];

  void visit(Directory directory) {
    final normalized = directory.path.replaceAll(r'\', '/');
    if (directory != root && _shouldSkipWorkspaceDirectory(normalized)) {
      return;
    }

    if (File('${directory.path}/pubspec.yaml').existsSync()) {
      packages.add(directory);
    }

    for (final entity in directory.listSync(followLinks: false)) {
      if (entity is Directory) {
        visit(entity);
      }
    }
  }

  visit(root);
  return packages;
}

bool _shouldSkipWorkspaceDirectory(String normalizedPath) {
  final name = normalizedPath.split('/').last;
  return name == '.dart_tool' ||
      name == '.git' ||
      name == '.symlinks' ||
      name == 'build' ||
      name == 'Pods';
}

const _usage = '''
Genesis doctor

Usage:
  dart run genesis:doctor [--path <package-dir>] [--package <package-id>] [--json] [--check] [--graph]
  dart run genesis:doctor --workspace [--path <workspace-dir>] [--root <package-id>] [--json] [--check] [--graph]

Options:
  --path      Package directory to inspect. Defaults to the current directory.
  --package   Package id to locate under the current workspace, ./<id>, or ./packages/<id>.
  --workspace Inspect every generated Genesis graph under a workspace.
  --root      Workspace root package id. With --workspace, limits checks to the reachable graph.
  --json      Print a machine-readable JSON summary. With --check, prints the check result.
  --check     Validate the generated graph and exit non-zero on errors.
  --graph     Print a Mermaid flowchart for providers and tasks.
  --help      Print this message.
''';

final class _DoctorOptions {
  const _DoctorOptions({
    this.path,
    this.packageId,
    this.rootPackageId,
    this.workspace = false,
    this.json = false,
    this.check = false,
    this.graph = false,
    this.help = false,
  });

  final String? path;
  final String? packageId;
  final String? rootPackageId;
  final bool workspace;
  final bool json;
  final bool check;
  final bool graph;
  final bool help;

  static _DoctorOptions parse(List<String> args) {
    String? path;
    String? packageId;
    String? rootPackageId;
    var workspace = false;
    var json = false;
    var check = false;
    var graph = false;
    var help = false;

    for (var index = 0; index < args.length; index++) {
      final arg = args[index];
      switch (arg) {
        case '--path':
          index++;
          if (index >= args.length) {
            throw const FormatException('--path requires a value.');
          }
          path = args[index];
          break;
        case '--package':
          index++;
          if (index >= args.length) {
            throw const FormatException('--package requires a value.');
          }
          packageId = args[index];
          break;
        case '--root':
          index++;
          if (index >= args.length) {
            throw const FormatException('--root requires a value.');
          }
          rootPackageId = args[index];
          break;
        case '--workspace':
          workspace = true;
          break;
        case '--json':
          json = true;
          break;
        case '--check':
          check = true;
          break;
        case '--graph':
          graph = true;
          break;
        case '--help':
        case '-h':
          help = true;
          break;
        default:
          throw FormatException('Unknown argument: $arg');
      }
    }

    return _DoctorOptions(
      path: path,
      packageId: packageId,
      rootPackageId: rootPackageId,
      workspace: workspace,
      json: json,
      check: check,
      graph: graph,
      help: help,
    );
  }
}

Directory _resolvePackageDirectory(_DoctorOptions options) {
  if (options.path case final path?) {
    return Directory(path).absolute;
  }

  if (options.packageId case final packageId?) {
    final cwd = Directory.current;
    final candidates = <Directory>[
      Directory('${cwd.path}/$packageId'),
      Directory('${cwd.path}/packages/$packageId'),
      if (cwd.path.endsWith(packageId)) cwd,
    ];
    for (final candidate in candidates) {
      if (File('${candidate.path}/pubspec.yaml').existsSync()) {
        return candidate.absolute;
      }
    }
    stderr.writeln(
      'Genesis doctor failed: package $packageId was not found under '
      '${cwd.path}, ${cwd.path}/$packageId, or ${cwd.path}/packages/$packageId.',
    );
    exit(1);
  }

  return Directory.current.absolute;
}

File _genesisGraphFile(Directory packageDir) {
  return File('${packageDir.path}/.dart_tool/genesis_graph.json');
}

final class _GenesisDoctorReport {
  const _GenesisDoctorReport({
    required this.schemaVersion,
    required this.packageId,
    required this.dependencies,
    required this.importedDependencies,
    required this.providers,
    required this.tasks,
  });

  final int schemaVersion;
  final String packageId;
  final List<String> dependencies;
  final List<String> importedDependencies;
  final List<_ProviderSummary> providers;
  final List<_TaskSummary> tasks;

  List<_TaskSummary> get configureTasks {
    return <_TaskSummary>[
      for (final task in tasks)
        if (task.phase == 'configure') task,
    ];
  }

  List<_TaskSummary> get initTasks {
    return <_TaskSummary>[
      for (final task in tasks)
        if (task.phase == 'init') task,
    ];
  }

  List<_TaskSummary> get executionTasks {
    return <_TaskSummary>[
      for (final task in tasks)
        if (task.phase == 'execution') task,
    ];
  }

  static _GenesisDoctorReport parse(String content) {
    final decoded = jsonDecode(content);
    if (decoded is! Map) {
      throw const FormatException('genesis_graph.json must be a JSON map.');
    }
    final json = decoded.map<String, Object?>(
      (key, value) => MapEntry(key.toString(), value),
    );

    return _GenesisDoctorReport(
      schemaVersion: _readInt(json, 'schema_version'),
      packageId: _readString(json, 'package_id'),
      dependencies: _readStringList(json, 'dependencies'),
      importedDependencies: _readStringList(json, 'imported_dependencies'),
      providers: <_ProviderSummary>[
        for (final rawProvider in _readMapList(json, 'providers'))
          _ProviderSummary.parse(rawProvider),
      ],
      tasks: <_TaskSummary>[
        for (final rawTask in _readMapList(json, 'tasks'))
          _TaskSummary.parse(rawTask),
      ],
    );
  }

  _CheckResult check() {
    final errors = <_DoctorIssue>[];
    final warnings = <_DoctorIssue>[];

    _checkManifestBasics(errors: errors, warnings: warnings, package: this);
    _checkProviderTaskGraph(
      errors: errors,
      warnings: warnings,
      providers: providers,
      tasks: tasks,
    );

    return _CheckResult(
      packageId: packageId,
      errors: errors,
      warnings: warnings,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'schema_version': schemaVersion,
      'package_id': packageId,
      'dependencies': dependencies,
      'imported_dependencies': importedDependencies,
      'providers': <Object?>[
        for (final provider in providers) provider.toJson(),
      ],
      'configure_tasks': <Object?>[
        for (final task in configureTasks) task.toJson(),
      ],
      'init_tasks': <Object?>[for (final task in initTasks) task.toJson()],
      'execution_tasks': <Object?>[
        for (final task in executionTasks) task.toJson(),
      ],
    };
  }

  String describe() {
    final buffer = StringBuffer()
      ..writeln('Genesis doctor for $packageId')
      ..writeln('dependencies: ${_joinOrNone(dependencies)}')
      ..writeln('imported dependencies: ${_joinOrNone(importedDependencies)}')
      ..writeln('providers:');
    if (providers.isEmpty) {
      buffer.writeln('- none');
    } else {
      for (final provider in providers) {
        final condition = provider.condition.isDefault
            ? ''
            : ' when ${provider.condition.describe()}';
        buffer.writeln(
          '- ${provider.id} provides ${provider.provides}'
          '${provider.isAsync ? ' async' : ''}'
          '${provider.eager ? ' eager' : ''}'
          '$condition',
        );
      }
    }

    void writeTasks(String title, List<_TaskSummary> taskList) {
      buffer.writeln('$title:');
      if (taskList.isEmpty) {
        buffer.writeln('- none');
        return;
      }
      for (final task in taskList) {
        final condition = task.condition.isDefault
            ? ''
            : ' when ${task.condition.describe()}';
        final schedule = task.schedule.describe();
        buffer.writeln(
          '- ${task.id} requires ${_joinOrNone(task.requires)}'
          '$condition$schedule',
        );
      }
    }

    writeTasks('configure', configureTasks);
    writeTasks('init', initTasks);
    writeTasks('execution', executionTasks);
    return buffer.toString();
  }

  String toMermaid() {
    final buffer = StringBuffer()
      ..writeln('flowchart TD')
      ..writeln('  classDef provider fill:#eef6ff,stroke:#3478f6;')
      ..writeln('  classDef task fill:#f6f6f6,stroke:#777;');
    final nodeIds = <String, String>{};

    String nodeId(String raw) {
      return nodeIds.putIfAbsent(
        raw,
        () =>
            'n${nodeIds.length}_${raw.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_')}',
      );
    }

    for (final provider in providers) {
      final id = nodeId(provider.id);
      final suffix = provider.isAsync ? ' (async)' : '';
      buffer
        ..writeln(
          '  $id["${_escapeMermaid('${provider.id}\\nprovides ${provider.provides}$suffix')}"]',
        )
        ..writeln('  class $id provider;');
    }

    for (final task in tasks) {
      final id = nodeId(task.id);
      buffer
        ..writeln('  $id["${_escapeMermaid('${task.id}\\n${task.phase}')}"]')
        ..writeln('  class $id task;');
    }

    final sourcesByType = _sourcesByType(providers: providers, tasks: tasks);

    for (final provider in providers) {
      for (final requiredType in provider.requires) {
        for (final source
            in sourcesByType[requiredType] ?? const <_ProviderSource>[]) {
          if (!provider.condition.overlaps(source.condition)) {
            continue;
          }
          buffer.writeln(
            '  ${nodeId(source.id)} -->|"requires $requiredType"| ${nodeId(provider.id)}',
          );
        }
      }
    }

    for (final task in tasks) {
      for (final requiredType in task.requires) {
        for (final source
            in sourcesByType[requiredType] ?? const <_ProviderSource>[]) {
          if (!task.condition.overlaps(source.condition)) {
            continue;
          }
          buffer.writeln(
            '  ${nodeId(source.id)} -->|"requires $requiredType"| ${nodeId(task.id)}',
          );
        }
      }
    }

    return buffer.toString();
  }
}

final class _WorkspaceDoctorReport {
  const _WorkspaceDoctorReport({
    required this.rootDirectory,
    required this.rootPackageId,
    required this.packages,
    this.missingRootPackageId,
    this.missingDependencyPackageIds = const <String>[],
  });

  final String rootDirectory;
  final String? rootPackageId;
  final List<_GenesisDoctorReport> packages;
  final String? missingRootPackageId;
  final List<String> missingDependencyPackageIds;

  _WorkspaceDoctorReport reachable() {
    final root = rootPackageId;
    if (root == null) {
      return this;
    }

    final packageById = <String, _GenesisDoctorReport>{
      for (final package in packages) package.packageId: package,
    };
    if (!packageById.containsKey(root)) {
      return _WorkspaceDoctorReport(
        rootDirectory: rootDirectory,
        rootPackageId: root,
        packages: const <_GenesisDoctorReport>[],
        missingRootPackageId: root,
      );
    }

    final reachablePackageIds = <String>{};
    final missingPackageIds = <String>{};

    void visit(String packageId) {
      if (!reachablePackageIds.add(packageId)) {
        return;
      }
      final package = packageById[packageId];
      if (package == null) {
        missingPackageIds.add(packageId);
        return;
      }
      for (final dependencyPackageId in package.dependencies) {
        visit(dependencyPackageId);
      }
    }

    visit(root);
    final reachablePackages = <_GenesisDoctorReport>[
      for (final packageId in reachablePackageIds)
        if (packageById[packageId] case final package?) package,
    ]..sort((left, right) => left.packageId.compareTo(right.packageId));

    return _WorkspaceDoctorReport(
      rootDirectory: rootDirectory,
      rootPackageId: root,
      packages: List<_GenesisDoctorReport>.unmodifiable(reachablePackages),
      missingDependencyPackageIds: missingPackageIds.toList()..sort(),
    );
  }

  _CheckResult check() {
    final errors = <_DoctorIssue>[];
    final warnings = <_DoctorIssue>[];
    if (missingRootPackageId case final packageId?) {
      errors.add(
        _DoctorIssue(
          code: 'missing_root',
          message: 'Workspace root package $packageId has no Genesis graph.',
        ),
      );
    }
    if (missingDependencyPackageIds.isNotEmpty) {
      errors.add(
        _DoctorIssue(
          code: 'missing_dependency_graph',
          message:
              'Reachable Genesis dependencies have no graph: '
              '${missingDependencyPackageIds.join(', ')}.',
        ),
      );
    }

    _checkDuplicateIds(
      errors: errors,
      label: 'package',
      values: <String>[for (final package in packages) package.packageId],
    );

    for (final package in packages) {
      _checkManifestBasics(
        errors: errors,
        warnings: warnings,
        package: package,
      );
    }

    final providers = <_ProviderSummary>[
      for (final package in packages) ...package.providers,
    ];
    final tasks = <_TaskSummary>[
      for (final package in packages) ...package.tasks,
    ];
    _checkProviderTaskGraph(
      errors: errors,
      warnings: warnings,
      providers: providers,
      tasks: tasks,
    );
    _checkImplicitProviderWiringDependencies(
      warnings: warnings,
      packages: packages,
    );

    return _CheckResult(
      packageId: rootPackageId == null
          ? 'workspace'
          : 'workspace:${rootPackageId!}',
      errors: errors,
      warnings: warnings,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'root_directory': rootDirectory,
      'root_package_id': rootPackageId,
      'package_count': packages.length,
      'packages': <Object?>[for (final package in packages) package.toJson()],
    };
  }

  String describe() {
    final buffer = StringBuffer()
      ..writeln(
        rootPackageId == null
            ? 'Genesis workspace doctor for $rootDirectory'
            : 'Genesis workspace doctor for $rootPackageId',
      )
      ..writeln('packages: ${packages.length}');
    if (packages.isEmpty) {
      buffer.writeln('- none');
    } else {
      for (final package in packages) {
        buffer.writeln(
          '- ${package.packageId}: '
          '${package.providers.length} providers, ${package.tasks.length} tasks',
        );
      }
    }
    return buffer.toString();
  }

  String toMermaid() {
    final buffer = StringBuffer()
      ..writeln('flowchart TD')
      ..writeln('  classDef package fill:#fff7e6,stroke:#d99000;')
      ..writeln('  classDef provider fill:#eef6ff,stroke:#3478f6;')
      ..writeln('  classDef task fill:#f6f6f6,stroke:#777;');
    final nodeIds = <String, String>{};

    String nodeId(String raw) {
      return nodeIds.putIfAbsent(
        raw,
        () =>
            'n${nodeIds.length}_${raw.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_')}',
      );
    }

    for (final package in packages) {
      final packageNodeId = nodeId('package:${package.packageId}');
      buffer
        ..writeln('  $packageNodeId["${_escapeMermaid(package.packageId)}"]')
        ..writeln('  class $packageNodeId package;');
      for (final dependency in package.dependencies) {
        buffer.writeln(
          '  $packageNodeId -->|"depends_on"| ${nodeId('package:$dependency')}',
        );
      }
      for (final provider in package.providers) {
        final providerNodeId = nodeId(provider.id);
        final suffix = provider.isAsync ? ' (async)' : '';
        buffer
          ..writeln(
            '  $providerNodeId["${_escapeMermaid('${provider.id}\\nprovides ${provider.provides}$suffix')}"]',
          )
          ..writeln('  class $providerNodeId provider;')
          ..writeln('  $packageNodeId --> $providerNodeId;');
      }
      for (final task in package.tasks) {
        final taskNodeId = nodeId(task.id);
        buffer
          ..writeln(
            '  $taskNodeId["${_escapeMermaid('${task.id}\\n${task.phase}')}"]',
          )
          ..writeln('  class $taskNodeId task;')
          ..writeln('  $packageNodeId --> $taskNodeId;');
      }
    }

    return buffer.toString();
  }
}

final class _ProviderSummary {
  const _ProviderSummary({
    required this.id,
    required this.packageId,
    required this.methodName,
    required this.provides,
    required this.requires,
    required this.eager,
    this.isAsync = false,
    this.condition = const _ConditionSummary(
      platforms: <String>[],
      modes: <String>[],
    ),
  });

  final String id;
  final String packageId;
  final String methodName;
  final String provides;
  final List<String> requires;
  final bool eager;
  final bool isAsync;
  final _ConditionSummary condition;

  static _ProviderSummary parse(Map<String, Object?> json) {
    return _ProviderSummary(
      id: _readString(json, 'id'),
      packageId: _readString(json, 'package_id'),
      methodName: _readString(json, 'method_name'),
      provides: _readString(json, 'provides'),
      requires: _readStringList(json, 'requires'),
      eager: _readBool(json, 'eager'),
      isAsync: _readOptionalBool(json, 'async'),
      condition: _ConditionSummary.parse(_readOptionalMap(json, 'condition')),
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'package_id': packageId,
      'method_name': methodName,
      'provides': provides,
      'requires': requires,
      'eager': eager,
      'async': isAsync,
      'condition': condition.toJson(),
    };
  }
}

final class _TaskSummary {
  const _TaskSummary({
    required this.id,
    required this.packageId,
    required this.phase,
    required this.methodName,
    required this.output,
    required this.provides,
    required this.requires,
    required this.parameters,
    required this.condition,
    required this.schedule,
  });

  final String id;
  final String packageId;
  final String phase;
  final String methodName;
  final String? output;
  final List<String> provides;
  final List<String> requires;
  final List<String> parameters;
  final _ConditionSummary condition;
  final _TaskScheduleSummary schedule;

  bool get isScheduled => schedule.type != 'immediate';

  Iterable<String> get allProvidedTypes sync* {
    final outputType = output;
    if (outputType != null) {
      yield outputType;
    }
    yield* provides;
  }

  static _TaskSummary parse(Map<String, Object?> json) {
    return _TaskSummary(
      id: _readString(json, 'id'),
      packageId: _readString(json, 'package_id'),
      phase: _readString(json, 'phase'),
      methodName: _readString(json, 'method_name'),
      output: _readOptionalString(json, 'output'),
      provides: _readStringList(json, 'provides'),
      requires: _readStringList(json, 'requires'),
      parameters: _readOptionalStringList(json, 'parameters'),
      condition: _ConditionSummary.parse(_readMap(json, 'condition')),
      schedule: _TaskScheduleSummary.parse(_readMap(json, 'schedule')),
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'package_id': packageId,
      'phase': phase,
      'method_name': methodName,
      'output': output,
      'provides': provides,
      'requires': requires,
      'parameters': parameters,
      'condition': condition.toJson(),
      'schedule': schedule.toJson(),
    };
  }
}

final class _TaskScheduleSummary {
  const _TaskScheduleSummary({required this.type, required this.delayMs});

  final String type;
  final int delayMs;

  static _TaskScheduleSummary parse(Map<String, Object?> json) {
    return _TaskScheduleSummary(
      type: _readString(json, 'type'),
      delayMs: _readInt(json, 'delay_ms'),
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{'type': type, 'delay_ms': delayMs};
  }

  String describe() {
    return switch (type) {
      'immediate' => '',
      'deferred' => ' scheduled deferred after $delayMs ms',
      'idle' => ' scheduled idle',
      _ => ' scheduled $type',
    };
  }
}

final class _ConditionSummary {
  const _ConditionSummary({required this.platforms, required this.modes});

  final List<String> platforms;
  final List<String> modes;

  bool get isDefault => platforms.isEmpty && modes.isEmpty;

  static _ConditionSummary parse(Map<String, Object?> json) {
    return _ConditionSummary(
      platforms: _readOptionalStringList(json, 'platforms'),
      modes: _readOptionalStringList(json, 'modes'),
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{'platforms': platforms, 'modes': modes};
  }

  String describe() {
    final segments = <String>[
      if (platforms.isNotEmpty) 'platforms=${platforms.join('|')}',
      if (modes.isNotEmpty) 'modes=${modes.join('|')}',
    ];
    return segments.join(', ');
  }

  bool overlaps(_ConditionSummary other) {
    return intersect(other) != null;
  }

  _ConditionSummary? intersect(_ConditionSummary other) {
    final mergedPlatforms = _intersectDimension(platforms, other.platforms);
    if (mergedPlatforms == null) {
      return null;
    }
    final mergedModes = _intersectDimension(modes, other.modes);
    if (mergedModes == null) {
      return null;
    }
    return _ConditionSummary(platforms: mergedPlatforms, modes: mergedModes);
  }

  static List<String>? _intersectDimension(
    List<String> left,
    List<String> right,
  ) {
    if (left.isEmpty) {
      return right;
    }
    if (right.isEmpty) {
      return left;
    }
    final intersection = left.where(right.contains).toList();
    return intersection.isEmpty ? null : intersection;
  }

  bool includes(_ConditionSummary other) {
    return _allowsSet(platforms, other.platforms) &&
        _allowsSet(modes, other.modes);
  }

  static bool _allowsSet(List<String> consumer, List<String> provider) {
    if (provider.isEmpty) {
      return true;
    }
    if (consumer.isEmpty) {
      return false;
    }
    return provider.toSet().containsAll(consumer);
  }
}

final class _ProviderSource {
  const _ProviderSource._({
    required this.id,
    required this.kind,
    required this.condition,
    this.provider,
    this.task,
  });

  factory _ProviderSource.provider(_ProviderSummary provider) {
    return _ProviderSource._(
      id: provider.id,
      kind: _ProviderSourceKind.provider,
      condition: provider.condition,
      provider: provider,
    );
  }

  factory _ProviderSource.taskOutput(_TaskSummary task) {
    return _ProviderSource._(
      id: task.id,
      kind: _ProviderSourceKind.taskOutput,
      condition: task.condition,
      task: task,
    );
  }

  factory _ProviderSource.taskToken(_TaskSummary task) {
    return _ProviderSource._(
      id: task.id,
      kind: _ProviderSourceKind.taskToken,
      condition: task.condition,
      task: task,
    );
  }

  final String id;
  final _ProviderSourceKind kind;
  final _ConditionSummary condition;
  final _ProviderSummary? provider;
  final _TaskSummary? task;

  bool get isTaskOutput => kind == _ProviderSourceKind.taskOutput;

  bool get isReadinessToken => kind == _ProviderSourceKind.taskToken;
}

enum _ProviderSourceKind { provider, taskOutput, taskToken }

final class _CheckResult {
  const _CheckResult({
    required this.packageId,
    required this.errors,
    required this.warnings,
  });

  final String packageId;
  final List<_DoctorIssue> errors;
  final List<_DoctorIssue> warnings;

  bool get ok => errors.isEmpty;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'package_id': packageId,
      'ok': ok,
      'errors': <Object?>[for (final error in errors) error.toJson()],
      'warnings': <Object?>[for (final warning in warnings) warning.toJson()],
    };
  }

  String describe() {
    final buffer = StringBuffer()
      ..writeln('Genesis check for $packageId: ${ok ? 'ok' : 'failed'}');
    if (errors.isNotEmpty) {
      buffer.writeln('errors:');
      for (final error in errors) {
        buffer.writeln('- ${error.code}: ${error.message}');
      }
    }
    if (warnings.isNotEmpty) {
      buffer.writeln('warnings:');
      for (final warning in warnings) {
        buffer.writeln('- ${warning.code}: ${warning.message}');
      }
    }
    return buffer.toString();
  }
}

final class _DoctorIssue {
  const _DoctorIssue({required this.code, required this.message});

  final String code;
  final String message;

  Map<String, Object?> toJson() {
    return <String, Object?>{'code': code, 'message': message};
  }
}

void _checkProviderTaskGraph({
  required List<_DoctorIssue> errors,
  required List<_DoctorIssue> warnings,
  required List<_ProviderSummary> providers,
  required List<_TaskSummary> tasks,
}) {
  _checkDuplicateIds(
    errors: errors,
    label: 'provider',
    values: <String>[for (final provider in providers) provider.id],
  );
  _checkDuplicateIds(
    errors: errors,
    label: 'task',
    values: <String>[for (final task in tasks) task.id],
  );

  final sourcesByType = _sourcesByType(
    providers: providers,
    tasks: tasks,
    errors: errors,
  );

  for (final provider in providers) {
    if (provider.isAsync && provider.eager) {
      errors.add(
        _DoctorIssue(
          code: 'async_provider_eager',
          message:
              'Async Genesis provider ${provider.id} must not be eager. '
              'Use @GenesisTask for eager async startup work.',
        ),
      );
    }
    for (final requiredType in provider.requires) {
      final matching = _overlappingSources(
        sourcesByType[requiredType],
        provider.condition,
      );
      if (matching.isEmpty) {
        errors.add(
          _DoctorIssue(
            code: 'missing_provider_requirement',
            message:
                'Genesis provider ${provider.id} requires $requiredType, '
                'but no reachable provider or task output provides it.',
          ),
        );
      }
    }
    if (provider.eager) {
      for (final requiredType in provider.requires) {
        if (_requirementUsesTaskOutput(
          requiredType: requiredType,
          activeCondition: provider.condition,
          sourcesByType: sourcesByType,
        )) {
          errors.add(
            _DoctorIssue(
              code: 'eager_provider_task_output_requirement',
              message:
                  'Eager Genesis provider ${provider.id} requires '
                  '$requiredType, which depends on a task output. Eager '
                  'providers are constructed before tasks run and cannot '
                  'consume task outputs.',
            ),
          );
        }
      }
    }
    if (!provider.isAsync) {
      for (final requiredType in provider.requires) {
        final asyncType = _findAsyncProviderRequirement(
          requiredType: requiredType,
          activeCondition: provider.condition,
          sourcesByType: sourcesByType,
        );
        if (asyncType != null) {
          errors.add(
            _DoctorIssue(
              code: 'sync_provider_async_requirement',
              message:
                  'Sync Genesis provider ${provider.id} requires $asyncType, '
                  'which is provided by an async @GenesisProvider. Return '
                  'Future<...> from ${provider.id} to consume async providers.',
            ),
          );
        }
      }
    }
  }

  for (final task in tasks) {
    if (!const <String>{
      'immediate',
      'deferred',
      'idle',
    }.contains(task.schedule.type)) {
      errors.add(
        _DoctorIssue(
          code: 'invalid_task_schedule',
          message:
              'Genesis task ${task.id} has invalid schedule '
              '${task.schedule.type}.',
        ),
      );
    }
    if (task.schedule.type == 'deferred' && task.schedule.delayMs < 0) {
      errors.add(
        _DoctorIssue(
          code: 'invalid_task_schedule',
          message:
              'Genesis task ${task.id} has invalid deferred delay_ms '
              '${task.schedule.delayMs}. delay_ms must be >= 0.',
        ),
      );
    }
    if (task.schedule.type != 'deferred' && task.schedule.delayMs != 0) {
      errors.add(
        _DoctorIssue(
          code: 'invalid_task_schedule',
          message:
              'Genesis task ${task.id} has delay_ms ${task.schedule.delayMs}, '
              'but only deferred schedules may set delay_ms.',
        ),
      );
    }
    if (task.isScheduled && task.phase != 'execution') {
      errors.add(
        _DoctorIssue(
          code: 'invalid_task_schedule',
          message:
              'Genesis scheduled task ${task.id} must use execution phase.',
        ),
      );
    }
    if (task.isScheduled && (task.output != null || task.provides.isNotEmpty)) {
      errors.add(
        _DoctorIssue(
          code: 'invalid_task_schedule',
          message:
              'Genesis scheduled task ${task.id} must not provide task outputs '
              'or readiness tokens.',
        ),
      );
    }

    final parameterTypes = task.parameters.toSet();
    for (final parameterType in task.parameters) {
      final matching = _overlappingSources(
        sourcesByType[parameterType],
        task.condition,
      );
      if (matching.isEmpty) {
        errors.add(
          _DoctorIssue(
            code: 'missing_requirement',
            message:
                'Genesis task ${task.id} requires $parameterType, '
                'but no reachable provider or task output provides it.',
          ),
        );
        continue;
      }
      if (matching.any((source) => source.isReadinessToken)) {
        errors.add(
          _DoctorIssue(
            code: 'readiness_token_injected',
            message:
                'Genesis task ${task.id} has parameter $parameterType, but '
                'that type is only a readiness token. Use requires for '
                'order-only dependencies, or return a real task output.',
          ),
        );
      }
      _checkTaskRequirementPhase(
        errors: errors,
        task: task,
        requiredType: parameterType,
        activeCondition: task.condition,
        sourcesByType: sourcesByType,
      );
    }
    for (final requiredType in task.requires) {
      if (parameterTypes.contains(requiredType)) {
        continue;
      }
      final matching = _overlappingSources(
        sourcesByType[requiredType],
        task.condition,
      );
      if (matching.isEmpty) {
        errors.add(
          _DoctorIssue(
            code: 'missing_requirement',
            message:
                'Genesis task ${task.id} requires $requiredType, '
                'but no reachable provider or task output provides it.',
          ),
        );
        continue;
      }
      _checkTaskRequirementPhase(
        errors: errors,
        task: task,
        requiredType: requiredType,
        activeCondition: task.condition,
        sourcesByType: sourcesByType,
      );
    }
  }
}

void _checkTaskRequirementPhase({
  required List<_DoctorIssue> errors,
  required _TaskSummary task,
  required String requiredType,
  required _ConditionSummary activeCondition,
  required Map<String, List<_ProviderSource>> sourcesByType,
  Set<String>? visited,
}) {
  final sources = sourcesByType[requiredType];
  if (sources == null || sources.isEmpty) {
    return;
  }

  for (final source in sources) {
    final narrowed = activeCondition.intersect(source.condition);
    if (narrowed == null) {
      continue;
    }

    final sourceTask = source.task;
    if (sourceTask != null) {
      if (_phaseIndex(sourceTask.phase) > _phaseIndex(task.phase)) {
        errors.add(
          _DoctorIssue(
            code: 'invalid_phase_requirement',
            message:
                'Genesis ${task.phase} task ${task.id} requires $requiredType, '
                'but it is provided by ${sourceTask.phase} task '
                '${sourceTask.id}. Tasks must not depend on later phase outputs.',
          ),
        );
      }
      continue;
    }

    final provider = source.provider;
    if (provider == null) {
      continue;
    }
    visited ??= <String>{};
    if (!visited.add(provider.id)) {
      continue;
    }
    for (final nestedType in provider.requires) {
      _checkTaskRequirementPhase(
        errors: errors,
        task: task,
        requiredType: nestedType,
        activeCondition: narrowed,
        sourcesByType: sourcesByType,
        visited: visited,
      );
    }
    visited.remove(provider.id);
  }
}

Map<String, List<_ProviderSource>> _sourcesByType({
  required List<_ProviderSummary> providers,
  required List<_TaskSummary> tasks,
  List<_DoctorIssue>? errors,
}) {
  final sourcesByType = <String, List<_ProviderSource>>{};

  void addSource(String typeName, _ProviderSource source) {
    final sources = sourcesByType.putIfAbsent(typeName, () => []);
    for (final existing in sources) {
      if (!existing.condition.overlaps(source.condition)) {
        continue;
      }
      errors?.add(
        _DoctorIssue(
          code: 'duplicate_provider',
          message:
              'Duplicate Genesis provider for $typeName: '
              '${existing.id} and ${source.id}.',
        ),
      );
      return;
    }
    sources.add(source);
  }

  for (final provider in providers) {
    addSource(provider.provides, _ProviderSource.provider(provider));
  }
  for (final task in tasks) {
    if (task.isScheduled) {
      continue;
    }
    final output = task.output;
    if (output != null) {
      addSource(output, _ProviderSource.taskOutput(task));
    }
    for (final providedType in task.provides) {
      addSource(providedType, _ProviderSource.taskToken(task));
    }
  }

  return sourcesByType;
}

List<_ProviderSource> _overlappingSources(
  List<_ProviderSource>? sources,
  _ConditionSummary condition,
) {
  if (sources == null || sources.isEmpty) {
    return const <_ProviderSource>[];
  }
  return <_ProviderSource>[
    for (final source in sources)
      if (source.condition.overlaps(condition)) source,
  ];
}

bool _requirementUsesTaskOutput({
  required String requiredType,
  required _ConditionSummary activeCondition,
  required Map<String, List<_ProviderSource>> sourcesByType,
  Set<String>? visited,
}) {
  final sources = sourcesByType[requiredType];
  if (sources == null || sources.isEmpty) {
    return false;
  }

  for (final source in sources) {
    final narrowed = activeCondition.intersect(source.condition);
    if (narrowed == null) {
      continue;
    }
    if (source.isTaskOutput) {
      return true;
    }

    final provider = source.provider;
    if (provider == null) {
      continue;
    }
    visited ??= <String>{};
    if (!visited.add(provider.id)) {
      continue;
    }
    for (final nestedType in provider.requires) {
      if (_requirementUsesTaskOutput(
        requiredType: nestedType,
        activeCondition: narrowed,
        sourcesByType: sourcesByType,
        visited: visited,
      )) {
        return true;
      }
    }
    visited.remove(provider.id);
  }
  return false;
}

String? _findAsyncProviderRequirement({
  required String requiredType,
  required _ConditionSummary activeCondition,
  required Map<String, List<_ProviderSource>> sourcesByType,
  Set<String>? visited,
}) {
  final sources = sourcesByType[requiredType];
  if (sources == null || sources.isEmpty) {
    return null;
  }

  for (final source in sources) {
    final narrowed = activeCondition.intersect(source.condition);
    if (narrowed == null) {
      continue;
    }
    final provider = source.provider;
    if (provider == null) {
      continue;
    }
    if (provider.isAsync) {
      return requiredType;
    }
    visited ??= <String>{};
    if (!visited.add(provider.id)) {
      continue;
    }
    for (final nestedType in provider.requires) {
      final asyncType = _findAsyncProviderRequirement(
        requiredType: nestedType,
        activeCondition: narrowed,
        sourcesByType: sourcesByType,
        visited: visited,
      );
      if (asyncType != null) {
        return asyncType;
      }
    }
    visited.remove(provider.id);
  }
  return null;
}

void _checkImplicitProviderWiringDependencies({
  required List<_DoctorIssue> warnings,
  required List<_GenesisDoctorReport> packages,
}) {
  final packageIds = <String>{
    for (final package in packages) package.packageId,
  };
  final providers = <_ProviderSummary>[
    for (final package in packages) ...package.providers,
  ];
  final tasks = <_TaskSummary>[
    for (final package in packages) ...package.tasks,
  ];
  final providerByType = <String, _ProviderSummary>{};
  for (final provider in providers) {
    providerByType.putIfAbsent(provider.provides, () => provider);
  }

  final tasksByRequiredType = <String, List<_TaskSummary>>{};
  for (final task in tasks) {
    for (final requiredType in task.requires) {
      tasksByRequiredType
          .putIfAbsent(requiredType, () => <_TaskSummary>[])
          .add(task);
    }
  }

  bool hasTypedReadinessDependency({
    required String packageId,
    required String phase,
    required String requiredType,
  }) {
    return tasks.any((task) {
      return task.packageId == packageId &&
          task.phase == phase &&
          task.requires.contains(requiredType);
    });
  }

  final warned = <String>{};
  for (final task in tasks) {
    for (final requiredType in task.requires) {
      final provider = providerByType[requiredType];
      if (provider == null || provider.requires.isEmpty) {
        continue;
      }

      for (final providerRequiredType in provider.requires) {
        final dependencyPackageId = _inferProviderRequirementPackageId(
          typeName: providerRequiredType,
          providerByType: providerByType,
          tasksByRequiredType: tasksByRequiredType,
          packageIds: packageIds,
        );
        if (dependencyPackageId == null ||
            dependencyPackageId == task.packageId ||
            !packageIds.contains(dependencyPackageId) ||
            hasTypedReadinessDependency(
              packageId: task.packageId,
              phase: task.phase,
              requiredType: providerRequiredType,
            )) {
          continue;
        }

        final key = <String>[
          provider.id,
          task.packageId,
          task.phase,
          dependencyPackageId,
          providerRequiredType,
        ].join('|');
        if (!warned.add(key)) {
          continue;
        }

        warnings.add(
          _DoctorIssue(
            code: 'implicit_provider_wiring_dependency',
            message:
                'Genesis provider ${provider.id} provides ${provider.provides} '
                'for ${task.phase} task ${task.id}, but it requires '
                '$providerRequiredType, which appears to come from '
                '$dependencyPackageId. Provider requirements do not create '
                'startup order; add a ${task.phase} task dependency, '
                'preferably requires: <Type>[$providerRequiredType], when '
                '$dependencyPackageId must be initialized first.',
          ),
        );
      }
    }
  }
}

String? _inferProviderRequirementPackageId({
  required String typeName,
  required Map<String, _ProviderSummary> providerByType,
  required Map<String, List<_TaskSummary>> tasksByRequiredType,
  required Set<String> packageIds,
}) {
  final provider = providerByType[typeName];
  if (provider == null) {
    return null;
  }

  final consumerPackageIds = <String>{
    for (final task
        in tasksByRequiredType[provider.provides] ?? const <_TaskSummary>[])
      task.packageId,
  };
  if (consumerPackageIds.length == 1) {
    return consumerPackageIds.single;
  }

  return _inferPackageIdFromTypeName(typeName, packageIds);
}

String? _inferPackageIdFromTypeName(String typeName, Set<String> packageIds) {
  final capabilityName = _capabilityNameFromTypeName(typeName);
  if (capabilityName == null) {
    return null;
  }

  final typeWords = _camelCaseWords(capabilityName);
  if (typeWords.isEmpty) {
    return null;
  }

  String? prefixMatch;
  for (final packageId in packageIds) {
    final packageWords = _packageCapabilityWords(packageId);
    if (packageWords.isEmpty) {
      continue;
    }
    if (_sameWords(typeWords, packageWords)) {
      return packageId;
    }
    if (prefixMatch == null && _startsWithWords(typeWords, packageWords)) {
      prefixMatch = packageId;
    }
  }
  return prefixMatch;
}

String? _capabilityNameFromTypeName(String typeName) {
  if (typeName.startsWith('Genesis') && typeName.endsWith('Ref')) {
    return typeName.substring('Genesis'.length, typeName.length - 'Ref'.length);
  }
  if (typeName.endsWith('ModuleOptions')) {
    return typeName.substring(0, typeName.length - 'ModuleOptions'.length);
  }
  return null;
}

List<String> _camelCaseWords(String value) {
  return RegExp(
    r'[A-Z]+(?=[A-Z][a-z]|$)|[A-Z]?[a-z]+|[0-9]+',
  ).allMatches(value).map((match) => match.group(0)!.toLowerCase()).toList();
}

List<String> _packageCapabilityWords(String packageId) {
  final words = packageId
      .split('_')
      .where((word) => word.isNotEmpty)
      .map((word) => word.toLowerCase())
      .toList();
  return words.firstOrNull == 'flutter' ? words.sublist(1) : words;
}

bool _sameWords(List<String> left, List<String> right) {
  return left.length == right.length &&
      List.generate(
        left.length,
        (index) => left[index] == right[index],
      ).every((same) => same);
}

bool _startsWithWords(List<String> value, List<String> prefix) {
  return value.length >= prefix.length &&
      List.generate(
        prefix.length,
        (index) => value[index] == prefix[index],
      ).every((same) => same);
}

void _checkManifestBasics({
  required List<_DoctorIssue> errors,
  required List<_DoctorIssue> warnings,
  required _GenesisDoctorReport package,
}) {
  if (package.schemaVersion != 2) {
    errors.add(
      _DoctorIssue(
        code: 'unsupported_schema',
        message:
            'Unsupported Genesis graph schema version '
            '${package.schemaVersion} in ${package.packageId}.',
      ),
    );
  }

  final dependencySet = package.dependencies.toSet();
  final importedDependencySet = package.importedDependencies.toSet();
  final missingImports = dependencySet.difference(importedDependencySet);
  if (missingImports.isNotEmpty) {
    errors.add(
      _DoctorIssue(
        code: 'missing_import',
        message:
            'Package ${package.packageId} must import direct Genesis '
            'dependencies in lib/genesis.dart: ${_sortedJoin(missingImports)}.',
      ),
    );
  }

  final extraImports = importedDependencySet.difference(dependencySet);
  if (extraImports.isNotEmpty) {
    warnings.add(
      _DoctorIssue(
        code: 'unused_import',
        message:
            'Package ${package.packageId} imports Genesis packages that are '
            'not direct dependencies: ${_sortedJoin(extraImports)}.',
      ),
    );
  }
}

void _checkDuplicateIds({
  required List<_DoctorIssue> errors,
  required String label,
  required List<String> values,
}) {
  final seen = <String>{};
  for (final value in values) {
    if (seen.add(value)) {
      continue;
    }
    errors.add(
      _DoctorIssue(
        code: 'duplicate_${label}_id',
        message: 'Duplicate Genesis $label id: $value.',
      ),
    );
  }
}

int _readInt(Map<String, Object?> json, String key) {
  final raw = json[key];
  if (raw is int) {
    return raw;
  }
  throw FormatException('$key must be an int.');
}

String _readString(Map<String, Object?> json, String key) {
  final raw = json[key];
  if (raw is String) {
    return raw;
  }
  throw FormatException('$key must be a string.');
}

String? _readOptionalString(Map<String, Object?> json, String key) {
  final raw = json[key];
  if (raw == null) {
    return null;
  }
  if (raw is String) {
    return raw;
  }
  throw FormatException('$key must be a string or null.');
}

List<String> _readOptionalStringList(Map<String, Object?> json, String key) {
  final raw = json[key];
  if (raw == null) {
    return const <String>[];
  }
  return _asStringList(raw, key);
}

bool _readBool(Map<String, Object?> json, String key) {
  final raw = json[key];
  if (raw is bool) {
    return raw;
  }
  throw FormatException('$key must be a bool.');
}

bool _readOptionalBool(Map<String, Object?> json, String key) {
  final raw = json[key];
  if (raw == null) {
    return false;
  }
  if (raw is bool) {
    return raw;
  }
  throw FormatException('$key must be a bool or null.');
}

Map<String, Object?> _readMap(Map<String, Object?> json, String key) {
  final raw = json[key];
  if (raw is Map<String, Object?>) {
    return raw;
  }
  if (raw is Map) {
    return raw.map<String, Object?>(
      (key, value) => MapEntry(key.toString(), value),
    );
  }
  throw FormatException('$key must be a JSON map.');
}

Map<String, Object?> _readOptionalMap(Map<String, Object?> json, String key) {
  final raw = json[key];
  if (raw == null) {
    return const <String, Object?>{};
  }
  return _readMap(json, key);
}

List<Map<String, Object?>> _readMapList(Map<String, Object?> json, String key) {
  final raw = json[key];
  if (raw is! List) {
    throw FormatException('$key must be a list.');
  }
  return <Map<String, Object?>>[
    for (final item in raw)
      if (item is Map<String, Object?>)
        item
      else if (item is Map)
        item.map<String, Object?>(
          (key, value) => MapEntry(key.toString(), value),
        )
      else
        throw FormatException('$key must contain JSON maps.'),
  ];
}

List<String> _readStringList(Map<String, Object?> json, String key) {
  return _asStringList(json[key], key);
}

List<String> _asStringList(Object? raw, String key) {
  if (raw is! List) {
    throw FormatException('$key must be a list.');
  }
  return <String>[
    for (final value in raw)
      if (value is String)
        value
      else
        throw FormatException('$key must contain strings.'),
  ];
}

String _joinOrNone(List<String> values) {
  return values.isEmpty ? 'none' : values.join(', ');
}

String _sortedJoin(Set<String> values) {
  return (values.toList()..sort()).join(', ');
}

String _escapeMermaid(String value) {
  return value.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
}

int _phaseIndex(String phase) {
  return switch (phase) {
    'configure' => 0,
    'init' => 1,
    'execution' => 2,
    _ => throw FormatException('Unsupported Genesis phase: $phase.'),
  };
}
