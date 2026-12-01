import 'dart:convert';

import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:build/build.dart';
import 'package:dart_style/dart_style.dart';
import 'package:glob/glob.dart';
import 'package:genesis/genesis.dart' show GenesisPlatform, GenesisBuildMode;
import 'package:source_gen/source_gen.dart';
import 'package:yaml/yaml.dart';

part 'genesis_renderer.dart';
part 'genesis_graph_verifier.dart';
part 'genesis_dependency_reader.dart';
part 'genesis_annotation_reader.dart';
part 'genesis_spec_collector.dart';
part 'genesis_specs.dart';

const _genesisTaskChecker = TypeChecker.fromUrl(
  'package:genesis/src/annotation.dart#GenesisTask',
);
const _genesisProviderChecker = TypeChecker.fromUrl(
  'package:genesis/src/annotation.dart#GenesisProvider',
);

enum _GenesisPhase { configure, init, execution }

class GenesisBuilder implements Builder {
  @override
  Map<String, List<String>> get buildExtensions => const {
    'lib/genesis.dart': ['lib/genesis.genesis.g.part'],
  };

  @override
  Future<void> build(BuildStep buildStep) async {
    if (buildStep.inputId.path != 'lib/genesis.dart') {
      return;
    }

    final model = await _buildModel(buildStep);
    final output = _renderGenesisFile(
      packageId: model.packageId,
      providers: model.providers,
      configure: model.configure,
      init: model.init,
      execution: model.execution,
      dependencyPackageIds: model.dependencyPackageIds,
      importedGenesisPackageIds: model.importedGenesisPackageIds,
    );

    final outputAsset = AssetId(
      buildStep.inputId.package,
      'lib/genesis.genesis.g.part',
    );
    final library = await buildStep.inputLibrary;
    await buildStep.writeAsString(
      outputAsset,
      DartFormatter(
        languageVersion: library.languageVersion.effective,
      ).format(output),
    );
  }

  Future<_GenesisBuildModel> _buildModel(BuildStep buildStep) async {
    final packageId = await _readPackageId(buildStep);
    await _ensureAnnotationLocation(buildStep);

    final genesisAsset = buildStep.inputId;
    final genesisSource = await buildStep.readAsString(genesisAsset);
    _ensureGenesisPartDirective(genesisSource);

    final isLibrary = await buildStep.resolver.isLibrary(genesisAsset);
    if (!isLibrary) {
      throw InvalidGenerationSourceError('lib/genesis.dart must be a library.');
    }

    final library = await buildStep.resolver.libraryFor(genesisAsset);

    final methodSpecs = _collectGenesisMethodSpecs(
      library: library,
      packageId: packageId,
    );
    final providerSpecs = _collectGenesisProviderSpecs(
      library: library,
      packageId: packageId,
    );
    final configure = <_GenesisMethodSpec>[];
    final init = <_GenesisMethodSpec>[];
    final execution = <_GenesisMethodSpec>[];

    for (final spec in methodSpecs) {
      switch (spec.phase) {
        case _GenesisPhase.configure:
          configure.add(spec);
          break;
        case _GenesisPhase.init:
          init.add(spec);
          break;
        case _GenesisPhase.execution:
          execution.add(spec);
          break;
      }
    }

    void assignNames(List<_GenesisMethodSpec> list, String prefix) {
      for (var index = 0; index < list.length; index++) {
        list[index].wrapperName = '${prefix}Callback$index';
      }
    }

    assignNames(configure, 'genesisGeneratedConfigure');
    assignNames(init, 'genesisGeneratedInit');
    assignNames(execution, 'genesisGeneratedExecution');

    final dependencyPackageIds = await _readDependencyPackageIds(buildStep);
    final importedGenesisPackageIds = _readImportedGenesisPackageIds(
      genesisSource,
    );
    _ensureImportedGenesisDependencies(
      packageId: packageId,
      dependencyPackageIds: dependencyPackageIds,
      importedGenesisPackageIds: importedGenesisPackageIds,
    );
    await _verifyRootGraph(
      buildStep: buildStep,
      rootPackageId: packageId,
      rootMethods: methodSpecs,
      rootProviders: providerSpecs,
      rootDependencies: dependencyPackageIds,
    );
    return _GenesisBuildModel(
      packageId: packageId,
      providers: providerSpecs,
      configure: configure,
      init: init,
      execution: execution,
      dependencyPackageIds: dependencyPackageIds,
      importedGenesisPackageIds: importedGenesisPackageIds,
    );
  }

  Future<void> _ensureAnnotationLocation(BuildStep buildStep) async {
    await for (final asset in buildStep.findAssets(Glob('lib/**.dart'))) {
      if (_shouldSkip(asset.path)) {
        continue;
      }
      final isLibrary = await buildStep.resolver.isLibrary(asset);
      if (!isLibrary) {
        continue;
      }

      final library = await buildStep.resolver.libraryFor(asset);
      var hasGenesisMethod = false;
      var hasGenesisProvider = false;

      for (final function in library.topLevelFunctions) {
        if (_hasGenesisTaskAnnotation(function)) {
          hasGenesisMethod = true;
        }
        if (_genesisProviderChecker.hasAnnotationOfExact(function)) {
          hasGenesisProvider = true;
        }
        if (hasGenesisMethod || hasGenesisProvider) {
          break;
        }
      }

      if (!hasGenesisMethod || !hasGenesisProvider) {
        for (final classElement in library.classes) {
          for (final method in classElement.methods) {
            if (_hasGenesisTaskAnnotation(method)) {
              hasGenesisMethod = true;
            }
            if (_genesisProviderChecker.hasAnnotationOfExact(method)) {
              hasGenesisProvider = true;
            }
            if (hasGenesisMethod && hasGenesisProvider) {
              break;
            }
          }
          if (hasGenesisMethod && hasGenesisProvider) {
            break;
          }
        }
      }

      if ((hasGenesisMethod || hasGenesisProvider) &&
          asset.path != 'lib/genesis.dart') {
        throw InvalidGenerationSourceError(
          'Annotated genesis declarations are only allowed in lib/genesis.dart. '
          'Found annotations in ${asset.path}.',
        );
      }
    }
  }

  bool _shouldSkip(String path) {
    return path.endsWith('.g.dart') ||
        path.endsWith('.freezed.dart') ||
        path.endsWith('.gr.dart');
  }

  bool _hasGenesisTaskAnnotation(ExecutableElement element) {
    return _genesisTaskChecker.hasAnnotationOfExact(element);
  }

  void _ensureGenesisPartDirective(String source) {
    final partDirective = RegExp(r'''part\s+['"]genesis\.g\.dart['"]\s*;''');
    if (!partDirective.hasMatch(source)) {
      throw InvalidGenerationSourceError(
        'lib/genesis.dart must declare part "genesis.g.dart".',
      );
    }
  }
}

class GenesisGraphBuilder extends GenesisBuilder {
  @override
  Map<String, List<String>> get buildExtensions => const {
    'lib/genesis.dart': ['.dart_tool/genesis_graph.json'],
  };

  @override
  Future<void> build(BuildStep buildStep) async {
    if (buildStep.inputId.path != 'lib/genesis.dart') {
      return;
    }

    final model = await _buildModel(buildStep);
    final output = _renderGenesisGraphJson(
      packageId: model.packageId,
      providers: model.providers,
      configure: model.configure,
      init: model.init,
      execution: model.execution,
      dependencyPackageIds: model.dependencyPackageIds,
      importedGenesisPackageIds: model.importedGenesisPackageIds,
    );
    final outputAsset = AssetId(
      buildStep.inputId.package,
      '.dart_tool/genesis_graph.json',
    );
    await buildStep.writeAsString(outputAsset, output);
  }
}
