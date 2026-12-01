import 'genesis.dart';

const String genesisTestAppPackageId = 'test_app';

GenesisProviderDescriptor genesisTestProvider<T extends Object>(
  String name,
  T Function() factory, {
  String packageId = genesisTestAppPackageId,
}) {
  return GenesisProviderDescriptor(
    id: '$packageId::provider::$name',
    packageId: packageId,
    methodName: name,
    provides: T,
    register: () => genesisRegisterProvider<T>(factory),
  );
}

void genesisRegisterTestApp({
  String packageId = genesisTestAppPackageId,
  required List<String> dependencies,
  List<GenesisTaskDescriptor> tasks = const <GenesisTaskDescriptor>[],
  List<GenesisProviderDescriptor> providers =
      const <GenesisProviderDescriptor>[],
}) {
  genesisRegisterPackageTasks(
    packageId: packageId,
    dependencies: dependencies,
    tasks: tasks,
    providers: providers,
  );
}
