// Copyright © 2026 wizeshi

/// Connection status reported by the Discord Social SDK client.
enum DiscordClientStatus {
  disconnected(0),
  connecting(1),
  connected(2),
  ready(3),
  reconnecting(4),
  disconnecting(5),
  httpWait(6);

  const DiscordClientStatus(this.value);
  final int value;

  static DiscordClientStatus fromValue(int value) {
    return DiscordClientStatus.values.firstWhere(
      (e) => e.value == value,
      orElse: () => DiscordClientStatus.disconnected,
    );
  }
}

/// Connection error reported alongside [DiscordClientStatus].
enum DiscordClientError {
  none(0),
  connectionFailed(1),
  unexpectedClose(2),
  connectionCanceled(3);

  const DiscordClientError(this.value);
  final int value;

  static DiscordClientError fromValue(int value) {
    return DiscordClientError.values.firstWhere(
      (e) => e.value == value,
      orElse: () => DiscordClientError.none,
    );
  }
}

/// Error category returned on async Discord SDK operations (`ClientResult::Type`).
enum DiscordErrorType {
  none(0),
  networkError(1),
  httpError(2),
  clientNotReady(3),
  disabled(4),
  clientDestroyed(5),
  validationError(6),
  aborted(7),
  authorizationFailed(8),
  rpcError(9);

  const DiscordErrorType(this.value);
  final int value;

  static DiscordErrorType fromValue(int value) {
    return DiscordErrorType.values.firstWhere(
      (e) => e.value == value,
      orElse: () => DiscordErrorType.none,
    );
  }
}

/// Severity level for internal Discord SDK logs.
enum DiscordLogSeverity {
  verbose(1),
  info(2),
  warning(3),
  error(4),
  none(5);

  const DiscordLogSeverity(this.value);
  final int value;

  static DiscordLogSeverity fromValue(int value) {
    return DiscordLogSeverity.values.firstWhere(
      (e) => e.value == value,
      orElse: () => DiscordLogSeverity.info,
    );
  }
}

/// Status transition event emitted by [DiscordClient].
class DiscordStatusEvent {
  final DiscordClientStatus status;
  final DiscordClientError error;
  final int errorDetail;

  const DiscordStatusEvent({
    required this.status,
    required this.error,
    required this.errorDetail,
  });

  bool get isReady => status == DiscordClientStatus.ready;
  bool get hasError => error != DiscordClientError.none;

  @override
  String toString() =>
      'DiscordStatusEvent(status: $status, error: $error, detail: $errorDetail)';
}

/// Log entry emitted by the Discord Social SDK.
class DiscordLogEvent {
  final DiscordLogSeverity severity;
  final String message;

  const DiscordLogEvent({
    required this.severity,
    required this.message,
  });

  @override
  String toString() => '[${severity.name}] $message';
}

/// Typed exception thrown by [DiscordClient] when an SDK call fails.
class DiscordSdkException implements Exception {
  final DiscordErrorType errorType;
  final String message;

  const DiscordSdkException({
    required this.errorType,
    required this.message,
  });

  bool get isValidationError => errorType == DiscordErrorType.validationError;
  bool get isAuthError => errorType == DiscordErrorType.authorizationFailed;
  bool get isAborted => errorType == DiscordErrorType.aborted;

  @override
  String toString() => 'DiscordSdkException(${errorType.name}): $message';
}
