/// Domain failure types returned cleanly via [Result].
sealed class Failure {
  const Failure(this.message, [this.cause]);
  final String message;
  final Object? cause;

  @override
  String toString() => '$runtimeType: $message';
}

class BleFailure extends Failure {
  const BleFailure(super.message, [super.cause]);
}

class CryptoFailure extends Failure {
  const CryptoFailure(super.message, [super.cause]);
}

class StorageFailure extends Failure {
  const StorageFailure(super.message, [super.cause]);
}

class NetworkFailure extends Failure {
  const NetworkFailure(super.message, [super.cause]);
}

class ValidationFailure extends Failure {
  const ValidationFailure(super.message, [super.cause]);
}
