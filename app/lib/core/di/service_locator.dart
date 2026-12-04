import '../../features/chat/data/chat_repository_impl.dart';
import '../../features/chat/presentation/chat_controller.dart';
import '../../features/contacts/data/contact_repository_impl.dart';
import '../../features/contacts/presentation/contacts_controller.dart';
import '../../features/mesh/data/mesh_repository_impl.dart';
import '../../features/mesh/presentation/mesh_controller.dart';
import '../../features/onboarding/data/identity_repository_impl.dart';
import '../../features/onboarding/presentation/onboarding_controller.dart';
import '../../features/settings/data/settings_repository_impl.dart';
import '../../features/settings/presentation/settings_controller.dart';
import '../../infrastructure/api/api_client.dart';
import '../../infrastructure/api/endpoints/directory_api.dart';
import '../../infrastructure/ble/ble_platform.dart';
import '../../infrastructure/db/app_database.dart';
import '../../infrastructure/db/daos/message_dao.dart';
import '../../infrastructure/db/daos/relay_queue_dao.dart';
import '../../infrastructure/db/daos/seen_packet_dao.dart';
import '../config/env.dart';
import '../utils/logger.dart';

/// Dependency injection container composing infrastructure, repositories, and controllers.
class ServiceLocator {
  ServiceLocator._({
    required this.logger,
    required this.database,
    required this.blePlatform,
    required this.apiClient,
    required this.onboardingController,
    required this.contactsController,
    required this.meshController,
    required this.chatController,
    required this.settingsController,
  });

  final AppLogger logger;
  final AppDatabase database;
  final BlePlatform blePlatform;
  final ApiClient apiClient;
  final OnboardingController onboardingController;
  final ContactsController contactsController;
  final MeshController meshController;
  final ChatController chatController;
  final SettingsController settingsController;

  static Future<ServiceLocator> bootstrap({
    bool inMemoryDb = false,
    bool forceSimulation = false,
  }) async {
    final logger = AppLogger();
    final database = await AppDatabase.open(inMemory: inMemoryDb);
    final blePlatform = BlePlatform(forceSimulation: forceSimulation);
    final apiClient = ApiClient(baseUrl: AppEnv.current.defaultBackendUrl);
    final directoryApi = DirectoryApi(apiClient);

    final seenDao = SeenPacketDao(database);
    final relayDao = RelayQueueDao(database);
    final messageDao = MessageDao(database);

    final identityRepo = IdentityRepositoryImpl(
      database: database,
      directoryApi: directoryApi,
    );
    final contactRepo = ContactRepositoryImpl(
      database: database,
      directoryApi: directoryApi,
    );
    final meshRepo = MeshRepositoryImpl(
      blePlatform: blePlatform,
      relayQueueDao: relayDao,
      seenPacketDao: seenDao,
    );
    final chatRepo = ChatRepositoryImpl(messageDao);
    final settingsRepo = SettingsRepositoryImpl(
      database: database,
      apiClient: apiClient,
    );

    final settingsController = SettingsController(settingsRepo);
    await settingsController.load();

    final meshController = MeshController(
      repository: meshRepo,
      logger: logger,
    );
    await meshController.setDutyProfile(settingsController.settings.dutyProfile);

    final onboardingController = OnboardingController(
      repository: identityRepo,
      requestBlePermissions: blePlatform.requestPermissions,
    );
    await onboardingController.initialize();

    final contactsController = ContactsController(contactRepo);
    await contactsController.loadContacts();

    final chatController = ChatController(
      repository: chatRepo,
      incomingMessages: meshController.deliveredMessages,
      onSendBroadcast: (text) => meshController.sendMeshBroadcast(text: text),
      onSendDm: (plaintext, pk) => meshController.sendEncryptedDirectMessage(
        plaintext: plaintext,
        recipientX25519PublicKey: pk,
      ),
      onSendRawHello: meshController.sendPhase1HelloBeacon,
    );
    await chatController.loadHistory();

    if (onboardingController.identity != null) {
      await meshController.attachIdentity(onboardingController.identity!);
      if (settingsController.settings.foregroundServiceEnabled) {
        await meshController.setForegroundService(true);
      }
    }

    onboardingController.addListener(() {
      final id = onboardingController.identity;
      if (id != null) {
        meshController.attachIdentity(id);
      }
    });

    return ServiceLocator._(
      logger: logger,
      database: database,
      blePlatform: blePlatform,
      apiClient: apiClient,
      onboardingController: onboardingController,
      contactsController: contactsController,
      meshController: meshController,
      chatController: chatController,
      settingsController: settingsController,
    );
  }

  Future<void> dispose() async {
    await meshController.detach();
    meshController.dispose();
    chatController.dispose();
    onboardingController.dispose();
    contactsController.dispose();
    settingsController.dispose();
    await blePlatform.dispose();
    apiClient.dispose();
    await database.close();
  }
}
