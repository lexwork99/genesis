## 2.3.0

- Track the active run `environment` passed to `genesisRunConfigure`,
  `genesisRunInit`, and `genesisRunExecution` so lazy `@GenesisProvider`
  factories calling `GenesisRuntimeEnvironment.current()` observe the run's
  platform and build mode even when materialized after the phase completes.
- Add `GenesisRuntimeEnvironment.debugOverride` for isolated tests. Both the
  active run environment and `debugOverride` are cleared by
  `genesisResetForTest()`.

## 2.2.0

- Support async on-demand `@GenesisProvider` factories returning `Future<T>`
  with single-flight caching, retry on failure, runtime cycle detection, and
  Gradle-style lifecycle logging.
- Add `genesisRegisterAsyncProvider`, `genesisReadProviderAsync`,
  `GenesisAsyncProviderFactory`, `GenesisAsyncProviderException`, and
  `genesisTestAsyncProvider`.
- Strictly reject synchronous `genesisReadProvider<T>()` reads of async
  providers (even after resolution) and reject sync providers that depend
  directly or transitively on active async providers.
- Add optional `condition` (`GenesisCondition`) support on `@GenesisProvider`
  so mutually exclusive platform or build-mode providers (including mixed Web
  async and Native sync implementations) can provide the same type.
- Extend `genesis:doctor` to parse provider `async` and `condition` metadata
  and validate `async_provider_eager`, `sync_provider_async_requirement`, and
  mutually exclusive conditional providers.

## 2.1.0

- Add `genesisConfigureIdleWaiter` and `GenesisIdleWaiter` so runtimes such as
  Flutter can defer `GenesisTaskSchedule.idle()` tasks until after the first
  frame renders while keeping `genesis` pure Dart.
- Cancel pending scheduled tasks from previous runs and reset the configured
  idle waiter during `genesisResetForTest()`.

## 2.0.1

- Compare manual Flutter startup with container-based startup through
  `runGenesis()` and show how to defer consent-dependent tasks.

## 2.0.0

- Initial public release of the Genesis startup runtime and annotation API.
- Plan and run startup tasks with typed dependencies across configure, init,
  and execution phases.
- Support lazy and eager providers, platform and build-mode conditions, and
  deferred execution tasks.
- Include the `genesis:doctor` CLI for validation and visualization of startup
  graph files.
