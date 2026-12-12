/// Reports whether browser storage persistence is granted.
/// Always `true` on native platforms (Android, Linux).
Future<bool> requestPersistentStorage() async => true;

Future<bool> isStoragePersistent() async => true;
