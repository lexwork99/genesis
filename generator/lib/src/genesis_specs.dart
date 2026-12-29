part of 'init_builder.dart';

class _GenesisBuildModel {
  const _GenesisBuildModel({
    required this.packageId,
    required this.providers,
    required this.configure,
    required this.init,
    required this.execution,
    required this.dependencyPackageIds,
    required this.importedGenesisPackageIds,
  });

  final String packageId;
  final List<_GenesisProviderSpec> providers;
  final List<_GenesisMethodSpec> configure;
  final List<_GenesisMethodSpec> init;
  final List<_GenesisMethodSpec> execution;
  final List<String> dependencyPackageIds;
  final List<String> importedGenesisPackageIds;
}

class _GenesisMethodSpec {
  _GenesisMethodSpec({
    required this.phase,
    required this.packageId,
    required this.expression,
    required this.methodName,
    required this.outputTypeName,
    required this.providesTypeNames,
    required this.requiresTypeNames,
    required this.parameterSpecs,
    required this.conditionSpec,
    required this.scheduleSpec,
  });

  final _GenesisPhase phase;
  final String packageId;
  final String expression;
  final String methodName;
  final String? outputTypeName;
  final List<String> providesTypeNames;
  final List<String> requiresTypeNames;
  final List<_GenesisParameterSpec> parameterSpecs;
  final _GenesisConditionSpec conditionSpec;
  final _GenesisTaskScheduleSpec scheduleSpec;
  String wrapperName = '';

  String get taskId => '$packageId::${_phaseWireName(phase)}::$methodName';

  Iterable<String> get allProvidedTypeNames sync* {
    final output = outputTypeName;
    if (output != null) {
      yield output;
    }
    yield* providesTypeNames;
  }

  Iterable<String> get parameterTypeNames sync* {
    for (final parameter in parameterSpecs) {
      yield parameter.typeName;
    }
  }
}

class _GenesisTaskScheduleSpec {
  const _GenesisTaskScheduleSpec.immediate() : type = 'immediate', delayMs = 0;

  const _GenesisTaskScheduleSpec.deferred({required this.delayMs})
    : type = 'deferred';

  const _GenesisTaskScheduleSpec.idle() : type = 'idle', delayMs = 0;

  final String type;
  final int delayMs;

  bool get isImmediate => type == 'immediate';
}

class _GenesisParameterSpec {
  const _GenesisParameterSpec({
    required this.typeName,
    required this.expression,
  });

  final String typeName;
  final String expression;
}

class _GenesisProviderSpec {
  _GenesisProviderSpec({
    required this.packageId,
    required this.expression,
    required this.methodName,
    required this.providedTypeName,
    required this.requiresTypeNames,
    required this.parameterSpecs,
    required this.eager,
    required this.isAsync,
    required this.conditionSpec,
  });

  final String packageId;
  final String expression;
  final String methodName;
  final String providedTypeName;
  final List<String> requiresTypeNames;
  final List<_GenesisParameterSpec> parameterSpecs;
  final bool eager;
  final bool isAsync;
  final _GenesisConditionSpec conditionSpec;
  String registrarName = '';

  String get id => '$packageId::provider::$methodName';
}

class _GenesisConditionSpec {
  const _GenesisConditionSpec({
    this.platforms = const <String>[],
    this.modes = const <String>[],
  });

  final List<String> platforms;
  final List<String> modes;
}
