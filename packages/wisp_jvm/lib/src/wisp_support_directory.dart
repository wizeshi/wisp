import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:wisp_shared/wisp_shared.dart';

/// Resolves the support directory owned by the installed wisp application.
class WispSupportDirectory {
  Future<Directory> get() async {
    final supportDirectory = await getApplicationSupportDirectory();
    return resolveWispSupportDirectory(supportDirectory);
  }
}
