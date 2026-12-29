## 2.3.0

- Release alongside `genesis` 2.3.0 and require `genesis: ^2.3.0`.
- Add `non_constant_identifier_names` to generated `ignore_for_file` headers so
  private `@GenesisProvider` return types produce zero analyzer warnings.

## 2.2.0

- Release alongside `genesis` 2.2.0 and require `genesis: ^2.2.0`.
- Support async `@GenesisProvider` functions returning `Future<T>` (rejecting
  `FutureOr<T>` and `eager: true` on async providers) and emit
  `genesisRegisterAsyncProvider` registrars.
- Support conditional `@GenesisProvider(condition: ...)` with per-environment
  verification across all `(platform, mode)` combinations and disambiguated
  registrar names when a package defines multiple conditional providers for the
  same type.
- Inject task and async provider parameters through
  `await genesisReadProviderAsync<T>()` so decoupled consumers work
  transparently with both sync and async providers, while statically rejecting
  sync providers that depend on active async providers.
- Emit provider `async` and `condition` metadata into `GenesisProviderManifest`,
  `GenesisProviderDescriptor`, and `.dart_tool/genesis_graph.json`.

## 2.1.0

- Release alongside `genesis` 2.1.0 and require `genesis: ^2.1.0`.

## 2.0.1

- Release alongside `genesis` 2.0.1 and require `genesis: ^2.0.1`.

## 2.0.0

- Generate typed startup registrations from `@GenesisTask` and
  `@GenesisProvider` in `lib/genesis.dart`.
- Validate provider dependencies, platform and build-mode conditions, and
  task scheduling during generation.
- Write the startup graph used by `genesis:doctor`.
