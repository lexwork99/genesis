part of 'init_builder.dart';

String _renderGenesisFile({
  required String packageId,
  required List<_GenesisProviderSpec> providers,
  required List<_GenesisMethodSpec> configure,
  required List<_GenesisMethodSpec> init,
  required List<_GenesisMethodSpec> execution,
  required List<String> dependencyPackageIds,
  required List<String> importedGenesisPackageIds,
}) {
  final buffer = StringBuffer()
    ..writeln(
      '// **************************************************************************',
    )
    ..writeln('// GenesisBuilder')
    ..writeln(
      '// **************************************************************************',
    )
    ..writeln()
    ..writeln('// GENERATED CODE - DO NOT MODIFY BY HAND')
    ..writeln(
      '// ignore_for_file: non_constant_identifier_names, unnecessary_lambdas, unused_element',
    )
    ..writeln()
    ..writeln('const _genesisPackageId = ${_stringLiteral(packageId)};')
    ..writeln(
      'const _genesisDependencies = <String>[${dependencyPackageIds.map(_stringLiteral).join(', ')}];',
    )
    ..writeln()
    ..writeln('bool _genesisBootstrapRegistered = false;')
    ..writeln('final bool _genesisBootstrap = _registerGenesisPackage();')
    ..writeln('bool _genesisEntrypointBootstrapped = false;')
    ..writeln();

  final bootstrapDependencyPackageIds = <String>[
    for (final dependencyPackageId in dependencyPackageIds)
      if (importedGenesisPackageIds.contains(dependencyPackageId))
        dependencyPackageId,
  ];

  _writeRegisterBootstrap(buffer, packageId: packageId);
  _writeDependencyBootstrapRunner(
    buffer,
    bootstrapDependencyPackageIds: bootstrapDependencyPackageIds,
  );
  _writeGenesisProviderRegistrars(buffer, providers);
  _writeGenesisWrappers(buffer, configure, init, execution);
  _writePackageManifest(buffer, providers, <_GenesisMethodSpec>[
    ...configure,
    ...init,
    ...execution,
  ], importedGenesisPackageIds);
  _writeProviderDescriptors(buffer, providers);
  _writeTaskDescriptors(buffer, <_GenesisMethodSpec>[
    ...configure,
    ...init,
    ...execution,
  ]);

  _writePhaseRunner(
    buffer: buffer,
    phase: _GenesisPhase.configure,
    callbacks: configure,
  );

  _writePhaseRunner(buffer: buffer, phase: _GenesisPhase.init, callbacks: init);

  _writePhaseRunner(
    buffer: buffer,
    phase: _GenesisPhase.execution,
    callbacks: execution,
  );

  buffer
    ..writeln('/// Convenience runner: configure, init, then execution.')
    ..writeln('Future<GenesisRunReport> runGenesis() async {')
    ..writeln('  return runGenesisExecution();')
    ..writeln('}');

  return buffer.toString();
}

String _renderGenesisGraphJson({
  required String packageId,
  required List<_GenesisProviderSpec> providers,
  required List<_GenesisMethodSpec> configure,
  required List<_GenesisMethodSpec> init,
  required List<_GenesisMethodSpec> execution,
  required List<String> dependencyPackageIds,
  required List<String> importedGenesisPackageIds,
}) {
  final tasks = <_GenesisMethodSpec>[...configure, ...init, ...execution];
  final manifest = <String, Object?>{
    'schema_version': 2,
    'package_id': packageId,
    'dependencies': dependencyPackageIds,
    'imported_dependencies': importedGenesisPackageIds,
    'providers': <Object?>[
      for (final provider in providers)
        <String, Object?>{
          'id': provider.id,
          'package_id': provider.packageId,
          'method_name': provider.methodName,
          'provides': provider.providedTypeName,
          'requires': provider.requiresTypeNames,
          'eager': provider.eager,
          'async': provider.isAsync,
          'condition': _conditionToJson(provider.conditionSpec),
        },
    ],
    'tasks': <Object?>[
      for (final task in tasks)
        <String, Object?>{
          'id': task.taskId,
          'package_id': task.packageId,
          'phase': _phaseWireName(task.phase),
          'method_name': task.methodName,
          'output': task.outputTypeName,
          'provides': task.providesTypeNames,
          'requires': task.requiresTypeNames,
          'parameters': task.parameterTypeNames.toList(),
          'condition': _conditionToJson(task.conditionSpec),
          'schedule': _scheduleToJson(task.scheduleSpec),
        },
    ],
  };
  return '${const JsonEncoder.withIndent('  ').convert(manifest)}\n';
}

Map<String, Object?> _scheduleToJson(_GenesisTaskScheduleSpec schedule) {
  return <String, Object?>{'type': schedule.type, 'delay_ms': schedule.delayMs};
}

Map<String, Object?> _conditionToJson(_GenesisConditionSpec condition) {
  return <String, Object?>{
    'platforms': condition.platforms,
    'modes': condition.modes,
  };
}

void _writeRegisterBootstrap(StringBuffer buffer, {required String packageId}) {
  buffer
    ..writeln(
      '/// Planner bootstrap: registers local Genesis tasks for this package.',
    )
    ..writeln('bool _registerGenesisPackage() {')
    ..writeln(
      '  if (_genesisBootstrapRegistered && genesisIsPackageRegistered(_genesisPackageId)) {',
    )
    ..writeln('    return true;')
    ..writeln('  }')
    ..writeln('  genesisRegisterPackageTasks(')
    ..writeln('    packageId: _genesisPackageId,')
    ..writeln('    tasks: _genesisTaskDescriptors,')
    ..writeln('    providers: _genesisProviderDescriptors,')
    ..writeln('    dependencies: _genesisDependencies,')
    ..writeln('  );')
    ..writeln('  genesisRegisterPackageManifest(_genesisManifest);')
    ..writeln('  _genesisBootstrapRegistered = true;')
    ..writeln('  return true;')
    ..writeln('}')
    ..writeln()
    ..writeln('/// Public bootstrap entry: registers this package only.')
    ..writeln(
      'bool ${_bootstrapFunctionNameForPackageId(packageId)}() => _registerGenesisPackage();',
    )
    ..writeln();
}

void _writeDependencyBootstrapRunner(
  StringBuffer buffer, {
  required List<String> bootstrapDependencyPackageIds,
}) {
  buffer.writeln('void _bootstrapImportedGenesisDependencies() {');

  for (final dependencyPackageId in bootstrapDependencyPackageIds) {
    buffer.writeln(
      '  ${_bootstrapFunctionNameForPackageId(dependencyPackageId)}();',
    );
  }

  buffer
    ..writeln('}')
    ..writeln()
    ..writeln('void _bootstrapGenesisEntrypoint() {')
    ..writeln('  if (_genesisEntrypointBootstrapped) {')
    ..writeln('    return;')
    ..writeln('  }')
    ..writeln('  _registerGenesisPackage();')
    ..writeln('  _bootstrapImportedGenesisDependencies();')
    ..writeln('  _genesisEntrypointBootstrapped = true;')
    ..writeln('}')
    ..writeln();
}

String _bootstrapFunctionNameForPackageId(String packageId) {
  return 'bootstrapGenesisFor${_packageIdSuffix(packageId)}';
}

String _packageIdSuffix(String packageId) {
  final normalizedPackageId = packageId.replaceAll(
    RegExp(r'[^a-zA-Z0-9_]'),
    '_',
  );
  final nameParts = normalizedPackageId
      .split('_')
      .where((part) => part.isNotEmpty)
      .toList();

  var suffix = nameParts
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
      .join();

  if (suffix.isEmpty) {
    suffix = 'Package';
  } else if (RegExp(r'^[0-9]').hasMatch(suffix)) {
    suffix = 'Pkg$suffix';
  }

  return suffix;
}

String _stringLiteral(String value) {
  final escaped = value
      .replaceAll(r'\', r'\\')
      .replaceAll("'", r"\'")
      .replaceAll(r'$', r'\$')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\r')
      .replaceAll('\t', r'\t');
  return "'$escaped'";
}

void _writeGenesisProviderRegistrars(
  StringBuffer buffer,
  List<_GenesisProviderSpec> providers,
) {
  for (final provider in providers) {
    final arguments = provider.parameterSpecs
        .map((parameter) => parameter.expression)
        .join(', ');
    buffer
      ..writeln(
        '/// Generated registrar for `@GenesisProvider` method `${provider.methodName}` in `lib/genesis.dart`.',
      )
      ..writeln('void ${provider.registrarName}() {');
    if (provider.isAsync) {
      final factory = arguments.isEmpty
          ? provider.expression
          : '() async => ${provider.expression}($arguments)';
      final label = _stringLiteral(
        ':${provider.packageId}:${provider.methodName}',
      );
      buffer.writeln(
        '  genesisRegisterAsyncProvider<${provider.providedTypeName}>($factory, type: ${provider.providedTypeName}, label: $label);',
      );
    } else {
      final factory = arguments.isEmpty
          ? provider.expression
          : '() => ${provider.expression}($arguments)';
      buffer.writeln(
        '  genesisRegisterProvider<${provider.providedTypeName}>($factory, type: ${provider.providedTypeName});',
      );
    }
    buffer
      ..writeln('}')
      ..writeln();
  }
}

void _writePackageManifest(
  StringBuffer buffer,
  List<_GenesisProviderSpec> providers,
  List<_GenesisMethodSpec> tasks,
  List<String> importedGenesisPackageIds,
) {
  buffer
    ..writeln('const _genesisManifest = GenesisPackageManifest(')
    ..writeln('  packageId: _genesisPackageId,')
    ..writeln('  dependencies: _genesisDependencies,')
    ..writeln(
      '  importedDependencies: <String>[${importedGenesisPackageIds.map(_stringLiteral).join(', ')}],',
    )
    ..writeln('  providers: <GenesisProviderManifest>[');
  for (final provider in providers) {
    buffer
      ..writeln('    GenesisProviderManifest(')
      ..writeln('      id: ${_stringLiteral(provider.id)},')
      ..writeln('      packageId: _genesisPackageId,')
      ..writeln('      methodName: ${_stringLiteral(provider.methodName)},')
      ..writeln('      provides: ${provider.providedTypeName},')
      ..writeln(
        '      requires: ${_renderTypeList(provider.requiresTypeNames)},',
      )
      ..writeln('      eager: ${provider.eager},')
      ..writeln('      isAsync: ${provider.isAsync},')
      ..writeln('      condition: ${_renderCondition(provider.conditionSpec)},')
      ..writeln('    ),');
  }
  buffer
    ..writeln('  ],')
    ..writeln('  tasks: <GenesisTaskManifest>[');
  for (final task in tasks) {
    buffer
      ..writeln('    GenesisTaskManifest(')
      ..writeln('      id: ${_stringLiteral(task.taskId)},')
      ..writeln('      packageId: _genesisPackageId,')
      ..writeln('      phase: ${_stringLiteral(_phaseWireName(task.phase))},')
      ..writeln('      methodName: ${_stringLiteral(task.methodName)},')
      ..writeln('      output: ${task.outputTypeName ?? 'null'},')
      ..writeln('      provides: ${_renderTypeList(task.providesTypeNames)},')
      ..writeln('      requires: ${_renderTypeList(task.requiresTypeNames)},')
      ..writeln('      condition: ${_renderCondition(task.conditionSpec)},')
      ..writeln('      schedule: ${_renderSchedule(task.scheduleSpec)},')
      ..writeln('    ),');
  }
  buffer
    ..writeln('  ],')
    ..writeln(');')
    ..writeln();
}

void _writeGenesisWrappers(
  StringBuffer buffer,
  List<_GenesisMethodSpec> configure,
  List<_GenesisMethodSpec> init,
  List<_GenesisMethodSpec> execution,
) {
  void writeWrapper(_GenesisMethodSpec spec) {
    final arguments = spec.parameterSpecs
        .map((parameter) => parameter.expression)
        .join(', ');
    final hasParams = spec.parameterSpecs.isNotEmpty;
    final signature = spec.outputTypeName == null
        ? hasParams
              ? '''
Future<Object?> ${spec.wrapperName}() async {
  await Future<void>.sync(() async => ${spec.expression}($arguments));
  return null;
}'''
              : '''
Future<Object?> ${spec.wrapperName}() async {
  await Future<void>.sync(() => ${spec.expression}());
  return null;
}'''
        : hasParams
        ? 'Future<Object?> ${spec.wrapperName}() async => ${spec.expression}($arguments);'
        : 'Future<Object?> ${spec.wrapperName}() => Future<Object?>.sync(() => ${spec.expression}());';

    _writeGenesisWrapper(
      buffer: buffer,
      annotationName: _renderedAnnotationNameForPhase(spec.phase),
      methodName: spec.methodName,
      signature: signature,
    );
  }

  for (final spec in configure) {
    writeWrapper(spec);
  }

  for (final spec in init) {
    writeWrapper(spec);
  }

  for (final spec in execution) {
    writeWrapper(spec);
  }
}

void _writeGenesisWrapper({
  required StringBuffer buffer,
  required String annotationName,
  required String methodName,
  required String signature,
}) {
  buffer
    ..writeln(
      '/// Generated wrapper for `$annotationName` method `$methodName` in `lib/genesis.dart`.',
    )
    ..writeln(signature)
    ..writeln();
}

void _writeProviderDescriptors(
  StringBuffer buffer,
  List<_GenesisProviderSpec> specs,
) {
  buffer.writeln(
    'const _genesisProviderDescriptors = <GenesisProviderDescriptor>[',
  );
  for (final spec in specs) {
    buffer
      ..writeln('  GenesisProviderDescriptor(')
      ..writeln('    id: ${_stringLiteral(spec.id)},')
      ..writeln('    packageId: _genesisPackageId,')
      ..writeln('    methodName: ${_stringLiteral(spec.methodName)},')
      ..writeln('    provides: ${spec.providedTypeName},')
      ..writeln('    register: ${spec.registrarName},')
      ..writeln('    eager: ${spec.eager},')
      ..writeln('    isAsync: ${spec.isAsync},')
      ..writeln('    condition: ${_renderCondition(spec.conditionSpec)},')
      ..writeln('  ),');
  }
  buffer
    ..writeln('];')
    ..writeln();
}

void _writeTaskDescriptors(
  StringBuffer buffer,
  List<_GenesisMethodSpec> specs,
) {
  buffer.writeln('const _genesisTaskDescriptors = <GenesisTaskDescriptor>[');
  for (final spec in specs) {
    buffer
      ..writeln('  GenesisTaskDescriptor.${spec.phase.name}(')
      ..writeln('    id: ${_stringLiteral(spec.taskId)},')
      ..writeln('    packageId: _genesisPackageId,')
      ..writeln('    methodName: ${_stringLiteral(spec.methodName)},')
      ..writeln('    run: ${spec.wrapperName},')
      ..writeln('    output: ${spec.outputTypeName ?? 'null'},')
      ..writeln('    provides: ${_renderTypeList(spec.providesTypeNames)},')
      ..writeln('    requires: ${_renderTypeList(spec.requiresTypeNames)},')
      ..writeln('    condition: ${_renderCondition(spec.conditionSpec)},')
      ..writeln('    schedule: ${_renderSchedule(spec.scheduleSpec)},')
      ..writeln('  ),');
  }
  buffer
    ..writeln('];')
    ..writeln();
}

String _renderTypeList(List<String> typeNames) {
  if (typeNames.isEmpty) {
    return '<Type>[]';
  }
  return '<Type>[${typeNames.join(', ')}]';
}

String _renderCondition(_GenesisConditionSpec condition) {
  if (condition.platforms.isEmpty && condition.modes.isEmpty) {
    return 'GenesisCondition()';
  }

  final arguments = <String>[];
  if (condition.platforms.isNotEmpty) {
    arguments.add(
      'platforms: <GenesisPlatform>[${condition.platforms.map((name) => 'GenesisPlatform.$name').join(', ')}]',
    );
  }
  if (condition.modes.isNotEmpty) {
    arguments.add(
      'modes: <GenesisBuildMode>[${condition.modes.map((name) => 'GenesisBuildMode.$name').join(', ')}]',
    );
  }
  return 'GenesisCondition(${arguments.join(', ')})';
}

String _renderSchedule(_GenesisTaskScheduleSpec schedule) {
  return switch (schedule.type) {
    'immediate' => 'GenesisTaskSchedule.immediate()',
    'deferred' => 'GenesisTaskSchedule.deferred(delayMs: ${schedule.delayMs})',
    'idle' => 'GenesisTaskSchedule.idle()',
    _ => throw StateError('Unsupported Genesis schedule: ${schedule.type}.'),
  };
}

void _writePhaseRunner({
  required StringBuffer buffer,
  required _GenesisPhase phase,
  required List<_GenesisMethodSpec> callbacks,
}) {
  final phaseName = _phaseWireName(phase);
  final functionName = switch (phase) {
    _GenesisPhase.configure => 'runGenesisConfigure',
    _GenesisPhase.init => 'runGenesisInit',
    _GenesisPhase.execution => 'runGenesisExecution',
  };
  final runtimeMethodName = switch (phase) {
    _GenesisPhase.configure => 'genesisRunConfigure',
    _GenesisPhase.init => 'genesisRunInit',
    _GenesisPhase.execution => 'genesisRunExecution',
  };

  buffer
    ..writeln('/// Planner entry for Genesis `$phaseName` phase.')
    ..writeln('/// Local phase tasks:');

  if (callbacks.isEmpty) {
    buffer.writeln('/// - none');
  } else {
    for (final callback in callbacks) {
      buffer.writeln('/// - `${callback.methodName}`');
    }
  }

  buffer
    ..writeln('Future<GenesisRunReport> $functionName() async {')
    ..writeln('  _bootstrapGenesisEntrypoint();')
    ..writeln('  return $runtimeMethodName(packageId: _genesisPackageId);')
    ..writeln('}')
    ..writeln();
}

String _renderedAnnotationNameForPhase(_GenesisPhase phase) {
  return '@GenesisTask(phase: GenesisTaskPhase.${phase.name})';
}

String _phaseWireName(_GenesisPhase phase) {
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
