import 'package:genesis/genesis.dart';
import 'package:genesis/testing.dart';
import 'package:test/test.dart';

void main() {
  tearDown(genesisResetForTest);

  test('detects the current runtime without native-only APIs', () {
    final environment = GenesisRuntimeEnvironment.current();
    const isWeb = bool.fromEnvironment('dart.library.js_interop');

    expect(
      environment.platform,
      isWeb ? GenesisPlatform.web : isNot(GenesisPlatform.web),
    );
    expect(environment.buildMode, GenesisBuildMode.debug);
  });

  test(
    'debugOverride overrides current environment and resets on genesisResetForTest',
    () async {
      const override = GenesisRuntimeEnvironment(
        platform: GenesisPlatform.ohos,
        buildMode: GenesisBuildMode.release,
      );
      GenesisRuntimeEnvironment.debugOverride = override;
      expect(
        GenesisRuntimeEnvironment.current().platform,
        GenesisPlatform.ohos,
      );
      expect(
        GenesisRuntimeEnvironment.current().buildMode,
        GenesisBuildMode.release,
      );

      await genesisResetForTest();
      expect(GenesisRuntimeEnvironment.debugOverride, isNull);
      expect(
        GenesisRuntimeEnvironment.current().buildMode,
        GenesisBuildMode.debug,
      );
    },
  );

  test(
    'startup runs propagate explicit environment to lazy providers until reset',
    () async {
      GenesisPlatform? observedPlatform;
      genesisRegisterTestApp(
        dependencies: const <String>[],
        providers: [
          genesisTestProvider<String>('platform', () {
            observedPlatform = GenesisRuntimeEnvironment.current().platform;
            return observedPlatform!.name;
          }),
        ],
      );

      await genesisRunConfigure(
        packageId: genesisTestAppPackageId,
        environment: const GenesisRuntimeEnvironment(
          platform: GenesisPlatform.ios,
          buildMode: GenesisBuildMode.profile,
        ),
      );

      expect(observedPlatform, isNull);
      expect(genesisReadProvider<String>(), 'ios');
      expect(observedPlatform, GenesisPlatform.ios);
      expect(
        GenesisRuntimeEnvironment.current().buildMode,
        GenesisBuildMode.profile,
      );

      await genesisResetForTest();
      expect(
        GenesisRuntimeEnvironment.current().buildMode,
        GenesisBuildMode.debug,
      );
    },
  );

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
