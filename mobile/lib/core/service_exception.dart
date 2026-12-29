class ServiceException implements Exception {
  const ServiceException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() =>
      statusCode != null ? 'ServiceException($statusCode): $message' : message;
}
