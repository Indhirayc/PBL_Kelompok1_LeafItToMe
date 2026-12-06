class NetworkException implements Exception {
  const NetworkException(this.message, {this.isTimeout = false});

  final String message;
  final bool isTimeout;
}

class ServerException implements Exception {
  const ServerException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;
}

class ConfigurationException implements Exception {
  const ConfigurationException(this.message);

  final String message;
}
