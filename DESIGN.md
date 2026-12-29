# Genesis 设计

手动注册见 [运行时文档](genesis/README.md)，注解生成见 [示例项目](example/)，诊断命令见 [Doctor 指南](docs/doctor.md)。

Genesis 用 Dart 类型表达跨 package 的启动依赖，以阶段屏障控制任务可以执行的
时机。运行期业务服务由宿主应用和各 package 自己持有。

### 核心概念

#### Provider

Provider 提供 typed object，适合静态配置和轻量 app wiring。

Provider 特性：

- 启动阶段前注册 factory。
- 默认 lazy singleton。
- `eager: true` 可提前构造，用于配置 fail-fast。
- 返回类型是 provider key。
- Provider 可以读取其它 provider 或已完成的 task output。
- 运行时根据 `GenesisProviderManifest.requires` 解析 lazy provider 的依赖。
  Eager provider 不能直接或间接依赖 task output。

#### Task

Task 表达启动 side effect。

Task 特性：

- 必须声明 phase。
- Task 可以用 `genesisReadProvider<T>()` 读取 provider 或 task output。
- 非 void 返回值会注册为 typed output。
- `requires` 表达 order-only dependency。
- `provides` 表达无对象的 readiness token。
- `schedule` 表达 task 的执行策略。
- 同阶段无依赖 task 可并发执行。

#### Phase

Genesis 固定三阶段：

```text
configure -> init -> execution
```

- `configure`: 启动前安全配置。
- `init`: package/container 初始化。
- `execution`: app-owned 业务启动任务。

阶段是屏障：后一阶段必须等待前一阶段完成。

#### Reachable Package

`genesisRegisterPackageTasks(dependencies: ...)` 声明从当前 package 可达的直接
依赖。同阶段 task 的顺序由 typed graph 决定。

### 注册

启动前，宿主用 `genesisRegisterPackageTasks` 注册每个可达 package 的任务和
provider。需要解析 provider 的传递依赖时，用 `genesisRegisterPackageManifest`
提供对应的 `GenesisProviderManifest`。

`genesisRunConfigure` 会注册可达的 provider factory，随后冻结 provider 注册表
并执行 configure 阶段。`genesisRunInit` 和 `genesisRunExecution` 会先完成各自的
前置阶段。兼容的代码生成工具可以从 `@GenesisTask` 和 `@GenesisProvider` 生成
这些注册调用。

### 建图

runtime planner 收集 reachable packages 的 provider/task descriptors。

图节点：

- provider source
- task source
- readiness token

图边来源：

- task descriptor 的 `requires`。
- provider manifest 的 `requires`。
- task output。
- `provides`。

不作为图边：

- import 顺序。
- pubspec dependency 顺序。
- package name 排序。
- 方法源码顺序。
- provider 构造副作用。

### 校验

planner/doctor 会 fail-fast：

- 缺失 provider/task output。
- 重复 provider 类型。
- 重复 task output/provides 类型。
- task 自依赖。
- 循环依赖。
- configure task 依赖 init/execution output。
- eager provider 依赖 task output。
- reachable package 未注册。

### 执行

runtime 按 phase 执行：

1. `configure`
2. `init`
3. `execution`

每个 phase 内：

1. 计算当前 ready task。
2. 按 task id 排序，保证 plan/report 稳定。
3. 同一 ready batch 并发执行。
4. batch 完成后进入下一批。

因此同阶段计划顺序稳定，但同一 batch 内的完成顺序不承诺稳定。需要严格先后
时必须显式建边。

scheduled task 仍进入 execution phase 的 typed graph。它的依赖满足后，runtime 只负责安排后台执行并立即返回 scheduled report，不等待 task body
完成。后台 body 成功或失败只通过 `package:logging` 记录，不改变 startup 结果。
scheduled task 不能提供 output 或 readiness token。

schedule 策略：

- `GenesisTaskSchedule.immediate()`：默认值，阻塞当前 phase。
- `GenesisTaskSchedule.deferred(delayMs: ...)`：延迟后台执行。
- `GenesisTaskSchedule.idle()`：默认纯 Dart event-loop handoff；宿主（如 Flutter）可通过 `genesisConfigureIdleWaiter` 注入首帧后空闲等待器，使所有 `idle()` 任务在首帧渲染完成后再触发。

task 以 `task.id` 为 key 缓存执行 Future。同一进程内重复进入同一个 task 时，会
等待已有 Future 并在 report 中标记 `reused: true`，不会再次调用 task body。
失败的 task/phase Future 会从缓存移除；后续显式进入阶段时重试失败任务，同时保留
成功依赖的缓存。scheduled task 的调度成功与后台执行结果仍保持上述独立边界。

### 诊断

`genesisDescribePlan` 从已注册的 descriptor 计算任务批次。运行时使用
`package:logging` 的 `Genesis` logger 记录阶段、任务和耗时。`GenesisRunReport`
也可以序列化为 JSON，其中耗时字段为 `elapsed_ms`。

`genesis:doctor` 读取 `.dart_tool/genesis_graph.json`，支持单包和跨目录检查。
`--check` 在规则校验失败时返回非零退出码，`--graph` 输出 Mermaid 图。

### 平台识别

`GenesisRuntimeEnvironment.current()` 通过条件导入获取平台。原生环境读取
`dart:io` 的 `Platform.operatingSystem`，浏览器识别为 `GenesisPlatform.web`。
构建模式来自 Dart 编译常量。Doctor 的 `dart:io` 只用于 CLI，浏览器可单独编译
`package:genesis/genesis.dart`。

平台条件只控制任务执行。涉及平台专用 API 时，宿主仍需用条件导入隔离代码。
