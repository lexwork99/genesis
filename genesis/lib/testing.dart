import 'genesis.dart';

const String genesisTestAppPackageId = 'test_app';

GenesisProviderDescriptor genesisTestProvider<T extends Object>(
  String name,
  T Function() factory, {
  String packageId = genesisTestAppPackageId,
  GenesisCondition condition = const GenesisCondition(),
}) {
  return GenesisProviderDescriptor(
    id: '$packageId::provider::$name',
    packageId: packageId,
    methodName: name,
    provides: T,
    condition: condition,
    register: () => genesisRegisterProvider<T>(factory),
  );
}

GenesisProviderDescriptor genesisTestAsyncProvider<T extends Object>(
  String name,
  Future<T> Function() factory, {
  String packageId = genesisTestAppPackageId,
  GenesisCondition condition = const GenesisCondition(),
}) {
  return GenesisProviderDescriptor(
    id: '$packageId::provider::$name',
    packageId: packageId,
    methodName: name,
    provides: T,
    isAsync: true,
    condition: condition,
    register: () =>
        genesisRegisterAsyncProvider<T>(factory, label: ':$packageId:$name'),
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
