import 'package:genesis/genesis.dart';
import 'package:test/test.dart';

void main() {
  test('detects the current runtime without native-only APIs', () {
    final environment = GenesisRuntimeEnvironment.current();
    const isWeb = bool.fromEnvironment('dart.library.js_interop');

    expect(
      environment.platform,
      isWeb ? GenesisPlatform.web : isNot(GenesisPlatform.web),
    );
    expect(environment.buildMode, GenesisBuildMode.debug);
  });

  for (final platform in GenesisPlatform.values) {
    test('filters conditions for ${platform.name}', () {
      final environment = GenesisRuntimeEnvironment(
        platform: platform,
        buildMode: GenesisBuildMode.release,
      );

      expect(environment.allows(const GenesisCondition()), isTrue);
      for (final candidate in GenesisPlatform.values) {
        expect(
          environment.allows(GenesisCondition(platforms: [candidate])),
          candidate == platform,
        );
      }
      expect(
        environment.allows(
          GenesisCondition(
            platforms: [platform],
            modes: const [GenesisBuildMode.debug],
          ),
        ),
        isFalse,
      );
    });
  }
}
