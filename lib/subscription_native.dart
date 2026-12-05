class SubscriptionEngineException implements Exception {
  const SubscriptionEngineException(this.message);

  final String message;

  @override
  String toString() => message;
}
