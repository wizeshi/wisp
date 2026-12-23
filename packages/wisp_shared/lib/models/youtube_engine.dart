enum YoutubeEngineState {
  uninitialized,
  checking,
  installing,
  updating,
  ready,
  degraded,
  unavailable,
}

class EngineInstallProgress {
  final String stage;
  final int? bytesReceived;
  final int? totalBytes;
  const EngineInstallProgress(
    this.stage, {
    this.bytesReceived,
    this.totalBytes,
  });
}

class EngineUpdateCheckResult {
  final String? installedVersion;
  final String? latestVersion;
  final bool updateAvailable;
  final String? downloadUrl;
  final String? expectedSha256;
  final String? releaseNotes;
  final DateTime checkedAt;
  final String? error;

  const EngineUpdateCheckResult({
    this.installedVersion,
    this.latestVersion,
    required this.updateAvailable,
    this.downloadUrl,
    this.expectedSha256,
    this.releaseNotes,
    required this.checkedAt,
    this.error,
  });

  bool get hasError => error != null && error!.isNotEmpty;
}

abstract class EngineException implements Exception {
  final String message;
  const EngineException(this.message);
}

abstract class YoutubeEngine {
  String get name;
  YoutubeEngineState get state;
  Stream<YoutubeEngineState> get stateChanges;

  Stream<EngineInstallProgress> ensureReady({Object additionalData});
  Future<String> getStreamUrl(String videoId, {Duration timeout});

  Future<void> dispose();
}
