import 'package:genesis/genesis.dart';

part 'genesis.g.dart';

/// The message printed by the startup task.
class Greeting {
  const Greeting(this.message);

  final String message;
}

@GenesisProvider()
Greeting _greeting() => const Greeting('Hello from Genesis!');

@GenesisTask(phase: GenesisTaskPhase.execution)
void _start(Greeting greeting) {
  print(greeting.message);
}
