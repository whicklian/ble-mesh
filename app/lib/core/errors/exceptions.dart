/// Low-level infrastructure exceptions mapped to domain failures at boundaries.
class BlePlatformException implements Exception {
  const BlePlatformException(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => 'BlePlatformException($code): $message';
}

class ApiHttpException implements Exception {
  const ApiHttpException(this.statusCode, this.message);
  final int statusCode;
  final String message;

  @override
  String toString() => 'ApiHttpException($statusCode): $message';
}

class DatabaseMigrationException implements Exception {
  const DatabaseMigrationException(this.message);
  final String message;

  @override
  String toString() => 'DatabaseMigrationException: $message';
}
