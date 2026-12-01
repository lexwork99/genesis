import 'package:genesis/genesis.dart';

class AppConfig {
  const AppConfig(this.locale);

  final String locale;
}

class MessageCatalog {
  const MessageCatalog(this.greeting);

  final String greeting;

  static Future<MessageCatalog> load(String locale) async {
    return MessageCatalog(locale == 'es' ? 'Hola' : 'Hello');
  }
}

Future<void> main() async {
  const packageId = 'example_app';
  genesisRegisterPackageTasks(
    packageId: packageId,
    providers: [
      GenesisProviderDescriptor(
        id: '$packageId::provider::appConfig',
        packageId: packageId,
        provides: AppConfig,
        register: () => genesisRegisterProvider(() => const AppConfig('en')),
      ),
    ],
    tasks: [
      GenesisTaskDescriptor.init(
        id: '$packageId::init::loadMessages',
        packageId: packageId,
        requires: [AppConfig],
        output: MessageCatalog,
        run: () => MessageCatalog.load(genesisReadProvider<AppConfig>().locale),
      ),
      GenesisTaskDescriptor.execution(
        id: '$packageId::execution::greet',
        packageId: packageId,
        requires: [MessageCatalog],
        run: () async {
          print(
            '${genesisReadProvider<MessageCatalog>().greeting} from Genesis!',
          );
          return null;
        },
      ),
    ],
  );

  await genesisRunExecution(packageId: packageId);
}
