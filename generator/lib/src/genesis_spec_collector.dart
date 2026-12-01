part of 'init_builder.dart';

extension _GenesisSpecCollector on GenesisBuilder {
  DartObject? _firstGenesisTaskAnnotation(ExecutableElement element) {
    return _genesisTaskChecker.firstAnnotationOfExact(element);
  }

  _GenesisPhase _readAnnotatedPhase(
    DartObject annotation, {
    required String methodName,
  }) {
    final phaseName = annotation.getField('phase')?.variable?.displayName;
    return switch (phaseName) {
      'configure' => _GenesisPhase.configure,
      'init' => _GenesisPhase.init,
      'execution' => _GenesisPhase.execution,
      _ => throw InvalidGenerationSourceError(
        '@GenesisTask method $methodName must set phase to '
        'GenesisTaskPhase.configure, GenesisTaskPhase.init, or '
        'GenesisTaskPhase.execution.',
      ),
    };
  }

  String _annotationNameForTaskPhase(_GenesisPhase phase) {
    return '@GenesisTask(phase: GenesisTaskPhase.${phase.name})';
  }

  List<_GenesisMethodSpec> _collectGenesisMethodSpecs({
    required LibraryElement library,
    required String packageId,
  }) {
    final specs = <_GenesisMethodSpec>[];

    _GenesisMethodSpec createSpec({
      required ExecutableElement element,
      required _GenesisPhase phase,
      required String expression,
      required String methodName,
      required DartObject annotation,
    }) {
      final parameterSpecs = _readGenesisParameterSpecs(element);
      final conditionSpec = _readConditionSpec(
        annotation,
        annotationName: _annotationNameForTaskPhase(phase),
      );
      final scheduleSpec = _readTaskScheduleSpec(annotation);
      final outputTypeName = _readGenesisTaskOutputTypeName(element);
      final providesTypeNames = _readTaskTypeList(
        annotation,
        fieldName: 'provides',
        annotationName: '@GenesisTask',
      );
      final requiresTypeNames = <String>{
        for (final parameter in parameterSpecs) parameter.typeName,
        ..._readTaskTypeList(
          annotation,
          fieldName: 'requires',
          annotationName: '@GenesisTask',
        ),
      }.toList()..sort();

      if (outputTypeName != null &&
          providesTypeNames.contains(outputTypeName)) {
        throw InvalidGenerationSourceError(
          'Genesis task ${element.displayName} provides $outputTypeName both '
          'as return output and @GenesisTask(provides: ...).',
        );
      }
      if (scheduleSpec.delayMs < 0) {
        throw InvalidGenerationSourceError(
          'Genesis task ${element.displayName} has invalid deferred delayMs '
          '${scheduleSpec.delayMs}. '
          'delayMs must be >= 0.',
        );
      }
      if (!scheduleSpec.isImmediate && phase != _GenesisPhase.execution) {
        throw InvalidGenerationSourceError(
          'Genesis scheduled task ${element.displayName} must use '
          'GenesisTaskPhase.execution.',
        );
      }
      if (!scheduleSpec.isImmediate && outputTypeName != null) {
        throw InvalidGenerationSourceError(
          'Genesis scheduled task ${element.displayName} must not return a '
          'task output.',
        );
      }
      if (!scheduleSpec.isImmediate && providesTypeNames.isNotEmpty) {
        throw InvalidGenerationSourceError(
          'Genesis scheduled task ${element.displayName} must not use '
          '@GenesisTask(provides: ...).',
        );
      }

      return _GenesisMethodSpec(
        packageId: packageId,
        phase: phase,
        expression: expression,
        methodName: methodName,
        outputTypeName: outputTypeName,
        providesTypeNames: providesTypeNames,
        requiresTypeNames: requiresTypeNames,
        parameterSpecs: parameterSpecs,
        conditionSpec: conditionSpec,
        scheduleSpec: scheduleSpec,
      );
    }

    for (final function in library.topLevelFunctions) {
      final annotation = _firstGenesisTaskAnnotation(function);
      if (annotation == null) {
        continue;
      }
      final phase = _readAnnotatedPhase(
        annotation,
        methodName: function.displayName,
      );
      _validateGenesisMethodSignature(function);
      _ensurePrivate(
        function,
        function.displayName,
        annotationName: _annotationNameForTaskPhase(phase),
      );

      specs.add(
        createSpec(
          element: function,
          phase: phase,
          expression: function.displayName,
          methodName: function.displayName,
          annotation: annotation,
        ),
      );
    }

    for (final classElement in library.classes) {
      for (final method in classElement.methods) {
        final annotation = _firstGenesisTaskAnnotation(method);
        if (annotation == null) {
          continue;
        }
        final phase = _readAnnotatedPhase(
          annotation,
          methodName: method.displayName,
        );
        if (!method.isStatic) {
          throw InvalidGenerationSourceError(
            '${_annotationNameForTaskPhase(phase)} method must be top-level or static.',
          );
        }
        _validateGenesisMethodSignature(method);
        _ensurePrivate(
          method,
          '${classElement.displayName}.${method.displayName}',
          annotationName: _annotationNameForTaskPhase(phase),
        );

        final expression = '${classElement.displayName}.${method.displayName}';
        specs.add(
          createSpec(
            element: method,
            phase: phase,
            expression: expression,
            methodName: expression,
            annotation: annotation,
          ),
        );
      }
    }

    return specs;
  }

  List<_GenesisProviderSpec> _collectGenesisProviderSpecs({
    required LibraryElement library,
    required String packageId,
  }) {
    final specs = <_GenesisProviderSpec>[];

    _GenesisProviderSpec createSpec({
      required ExecutableElement element,
      required String expression,
      required String methodName,
      required DartObject annotation,
    }) {
      _validateGenesisProviderSignature(element);
      _ensurePrivate(element, methodName, annotationName: '@GenesisProvider');
      final providedTypeName = _readProviderTypeName(element);
      final parameterSpecs = _readProviderParameterSpecs(
        element,
        annotationName: '@GenesisProvider',
      );
      final eager = annotation.getField('eager')?.toBoolValue() ?? false;

      return _GenesisProviderSpec(
        packageId: packageId,
        expression: expression,
        methodName: methodName,
        providedTypeName: providedTypeName,
        requiresTypeNames: <String>[
          for (final parameter in parameterSpecs) parameter.typeName,
        ]..sort(),
        parameterSpecs: parameterSpecs,
        eager: eager,
      );
    }

    for (final function in library.topLevelFunctions) {
      final annotation = _genesisProviderChecker.firstAnnotationOfExact(
        function,
      );
      if (annotation == null) {
        continue;
      }

      specs.add(
        createSpec(
          element: function,
          expression: function.displayName,
          methodName: function.displayName,
          annotation: annotation,
        ),
      );
    }

    for (final classElement in library.classes) {
      for (final method in classElement.methods) {
        final annotation = _genesisProviderChecker.firstAnnotationOfExact(
          method,
        );
        if (annotation == null) {
          continue;
        }
        if (!method.isStatic) {
          throw InvalidGenerationSourceError(
            '@GenesisProvider method must be top-level or static.',
          );
        }

        final expression = '${classElement.displayName}.${method.displayName}';
        specs.add(
          createSpec(
            element: method,
            expression: expression,
            methodName: expression,
            annotation: annotation,
          ),
        );
      }
    }

    final seenProvidedTypes = <String, _GenesisProviderSpec>{};
    for (final spec in specs) {
      final existing = seenProvidedTypes[spec.providedTypeName];
      if (existing != null) {
        throw InvalidGenerationSourceError(
          'Duplicate @GenesisProvider for ${spec.providedTypeName}: '
          '${existing.methodName} and ${spec.methodName}.',
        );
      }
      seenProvidedTypes[spec.providedTypeName] = spec;
    }

    specs.sort((left, right) => left.id.compareTo(right.id));
    return specs;
  }
}
