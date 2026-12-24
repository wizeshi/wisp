import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class WispIcons {
  static const _base = "packages/wisp_assets/assets";
  static const logo = "$_base/wisp.png";
  static const appleLossless = "$_base/apple_lossless_logo.svg";
}

class WispInfo {
  static const github = "https://github.com/wizeshi/wisp";
  static const version = "pre-26.12.1";
  static const author = "wizeshi";
}

final caCertPath = "packages/wisp_assets/certs/cacert.pem";

void initializeWindowsCertificates() async {
  if (!Platform.isWindows) return;

  try {
    final ByteData certData = await rootBundle.load(caCertPath);
    final List<int> certBytes = certData.buffer.asUint8List();

    SecurityContext.defaultContext.setTrustedCertificatesBytes(certBytes);
  } catch (e) {
    debugPrint("Failed to load CA certificates: $e");
  }
}