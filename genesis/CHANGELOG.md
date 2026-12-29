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
