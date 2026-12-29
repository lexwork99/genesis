part of 'init_builder.dart';

extension _GenesisAnnotationReader on GenesisBuilder {
  List<String> _readTaskTypeList(
    DartObject annotation, {
    required String fieldName,
    required String annotationName,
  }) {
    final fieldObject = annotation.getField(fieldName);
    if (fieldObject == null) {
      return const <String>[];
    }

    final values = fieldObject.toListValue();
    if (values == null || values.isEmpty) {
      return const <String>[];
    }

    final typeNames = <String>{};
    for (final value in values) {
      final type = value.toTypeValue();
      if (type == null) {
        throw InvalidGenerationSourceError(
          '$annotationName($fieldName: ...) must contain type literals only.',
        );
      }

      typeNames.add(
        _readProviderObjectTypeName(
          type: type,
          context: '$annotationName($fieldName: ...)',
        ),
      );
    }

    return typeNames.toList()..sort();
  }

  _GenesisTaskScheduleSpec _readTaskScheduleSpec(DartObject annotation) {
    final scheduleObject = annotation.getField('schedule');
    if (scheduleObject == null || scheduleObject.isNull) {
      return const _GenesisTaskScheduleSpec.immediate();
    }

    final typeName = scheduleObject.type?.element?.displayName;
    return switch (typeName) {
      'GenesisImmediateTaskSchedule' =>
        const _GenesisTaskScheduleSpec.immediate(),
      'GenesisDeferredTaskSchedule' => _GenesisTaskScheduleSpec.deferred(
        delayMs: _readRequiredIntField(
          scheduleObject,
          fieldName: 'delayMs',
          context: '@GenesisTask(schedule: GenesisTaskSchedule.deferred)',
        ),
      ),
      'GenesisIdleTaskSchedule' => const _GenesisTaskScheduleSpec.idle(),
      _ => throw InvalidGenerationSourceError(
        '@GenesisTask schedule must be GenesisTaskSchedule.immediate(), '
        'GenesisTaskSchedule.deferred(...), or GenesisTaskSchedule.idle().',
      ),
    };
  }

  int _readRequiredIntField(
    DartObject annotation, {
    required String fieldName,
    required String context,
  }) {
    final fieldObject = annotation.getField(fieldName);
    final value = fieldObject?.toIntValue();
    if (value == null) {
      throw InvalidGenerationSourceError(
        '$context $fieldName must be an int constant.',
      );
    }
    return value;
  }

  _GenesisConditionSpec _readConditionSpec(
    DartObject annotation, {
    required String annotationName,
  }) {
    final conditionObject = annotation.getField('condition');
    if (conditionObject == null || conditionObject.isNull) {
      return const _GenesisConditionSpec();
    }

    List<String> readEnumNames(String fieldName) {
      final values = conditionObject.getField(fieldName)?.toListValue();
      if (values == null || values.isEmpty) {
        return const <String>[];
      }

      final names = <String>[];
      for (final value in values) {
        final name = value.variable?.displayName;
        if (name == null || name.isEmpty) {
          throw InvalidGenerationSourceError(
            '$annotationName condition.$fieldName must contain enum constants only.',
          );
        }
        names.add(name);
      }
      return names..sort();
    }

    return _GenesisConditionSpec(
      platforms: readEnumNames('platforms'),
      modes: readEnumNames('modes'),
    );
  }

  ({String typeName, bool isAsync}) _readProviderReturnSpec(
    ExecutableElement element,
  ) {
    final returnType = element.returnType;
    final display = returnType.getDisplayString();
    if (display.endsWith('?')) {
      throw InvalidGenerationSourceError(
        '@GenesisProvider method ${element.displayName} return type must be '
        'non-nullable (T or Future<T>). Got $display.',
      );
    }
    if (display == 'void' ||
        display == 'dynamic' ||
        display == 'Future' ||
        display == 'Future<void>' ||
        display == 'FutureOr' ||
        display.startsWith('FutureOr<') ||
        returnType.isDartAsyncFutureOr) {
      throw InvalidGenerationSourceError(
        '@GenesisProvider method ${element.displayName} must return a '
        'concrete non-nullable object type T or Future<T>. Got $display.',
      );
    }

    if (returnType.isDartAsyncFuture || display.startsWith('Future<')) {
      if (returnType is! InterfaceType ||
          returnType.typeArguments.length != 1) {
        throw InvalidGenerationSourceError(
          '@GenesisProvider method ${element.displayName} must return a '
          'concrete non-nullable object type T or Future<T>. Got $display.',
        );
      }
      final typeName = _readProviderObjectTypeName(
        type: returnType.typeArguments.single,
        context: '@GenesisProvider method ${element.displayName} return type',
      );
      return (typeName: typeName, isAsync: true);
    }

    final typeName = _readProviderObjectTypeName(
      type: returnType,
      context: '@GenesisProvider method ${element.displayName} return type',
    );
    return (typeName: typeName, isAsync: false);
  }

  String? _readGenesisTaskOutputTypeName(ExecutableElement element) {
    final returnType = element.returnType;
    final unwrappedType = _unwrapTaskReturnType(returnType);
    if (unwrappedType == null) {
      return null;
    }
    return _readProviderObjectTypeName(
      type: unwrappedType,
      context: 'Genesis task method ${element.displayName} return type',
    );
  }

  DartType? _unwrapTaskReturnType(DartType type) {
    final returnType = type.getDisplayString();
    if (returnType == 'void' ||
        returnType == 'Future<void>' ||
        returnType == 'FutureOr<void>') {
      return null;
    }

    if (returnType == 'Future' || returnType == 'FutureOr') {
      throw InvalidGenerationSourceError(
        'Genesis task method must return void, Future<void>, FutureOr<void>, '
        'or a concrete task output type. Got $returnType.',
      );
    }

    if (returnType.startsWith('Future<') ||
        returnType.startsWith('FutureOr<')) {
      if (type is! InterfaceType) {
        throw InvalidGenerationSourceError(
          'Genesis task method must return a concrete task output type. '
          'Got $returnType.',
        );
      }
      final typeArguments = type.typeArguments;
      if (typeArguments.length == 1) {
        return typeArguments.single;
      }
      throw InvalidGenerationSourceError(
        'Genesis task method must return a concrete task output type. '
        'Got $returnType.',
      );
    }

    return type;
  }

  void _validateGenesisMethodSignature(ExecutableElement element) {
    _readGenesisTaskOutputTypeName(element);
  }

  List<_GenesisParameterSpec> _readGenesisParameterSpecs(
    ExecutableElement element,
  ) {
    return _readProviderParameterSpecs(
      element,
      annotationName: 'Genesis task',
      useAsyncRead: true,
    );
  }

  List<_GenesisParameterSpec> _readProviderParameterSpecs(
    ExecutableElement element, {
    required String annotationName,
    required bool useAsyncRead,
  }) {
    final specs = <_GenesisParameterSpec>[];
    for (final parameter in element.formalParameters) {
      if (!parameter.isRequiredPositional) {
        throw InvalidGenerationSourceError(
          '$annotationName parameters must be required positional parameters. '
          'Found ${parameter.displayName} in ${element.displayName}.',
        );
      }

      final type = parameter.type;
      final typeName = _readProviderObjectTypeName(
        type: type,
        context:
            '$annotationName parameter ${parameter.displayName} in '
            '${element.displayName}',
      );
      specs.add(
        _GenesisParameterSpec(
          typeName: typeName,
          expression: useAsyncRead
              ? 'await genesisReadProviderAsync<$typeName>(type: $typeName)'
              : 'genesisReadProvider<$typeName>(type: $typeName)',
        ),
      );
    }
    return specs;
  }

  String _readProviderObjectTypeName({
    required DartType type,
    required String context,
  }) {
    final typeName = type.getDisplayString();
    if (typeName == 'void' ||
        typeName == 'dynamic' ||
        typeName == 'Object' ||
        typeName == 'Object?' ||
        typeName == 'Null' ||
        typeName == 'Never' ||
        typeName == 'Future' ||
        typeName.startsWith('Future<') ||
        typeName == 'FutureOr' ||
        typeName.startsWith('FutureOr<')) {
      throw InvalidGenerationSourceError(
        '$context must be a synchronous, non-nullable, concrete object type. '
        'Got $typeName.',
      );
    }
    if (typeName.endsWith('?')) {
      throw InvalidGenerationSourceError(
        '$context must be non-nullable. Got $typeName.',
      );
    }
    if (typeName.contains('<')) {
      throw InvalidGenerationSourceError(
        '$context must be a named provider object type, not a generic type. '
        'Wrap generic values in a typed config object. Got $typeName.',
      );
    }

    final typeElement = type.element;
    if (typeElement == null) {
      throw InvalidGenerationSourceError(
        '$context must reference a concrete provider object type. Got $typeName.',
      );
    }
    return typeElement.displayName;
  }

  void _ensurePrivate(
    Element element,
    String name, {
    required String annotationName,
  }) {
    if (!element.isPrivate) {
      throw InvalidGenerationSourceError(
        '$annotationName method must be private: $name.',
      );
    }
  }
}
