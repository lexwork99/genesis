import 'dart:async';

import 'package:logging/logging.dart';

import 'annotation.dart';
import 'runtime_platform_stub.dart'
    if (dart.library.io) 'runtime_platform_io.dart'
    as runtime;

part 'genesis_models.dart';
part 'genesis_registry.dart';
part 'genesis_diagnostics.dart';
part 'genesis_runner.dart';
part 'genesis_planner.dart';

typedef GenesisTaskRunner = Future<Object?> Function();
typedef GenesisProviderRegistrar = void Function();
typedef GenesisProviderFactory<T extends Object> = T Function();
typedef GenesisAsyncProviderFactory<T extends Object> = Future<T> Function();
typedef GenesisIdleWaiter = FutureOr<void> Function();

enum _GenesisPhase { configure, init, execution }
