import 'dart:io';

import 'package:path/path.dart' as p;

const String wispApplicationId = 'dev.wizeshi.wisp';

/// Resolves the shared support directory owned by the installed wisp application
/// given the caller's [appSupportDirectory].
Directory resolveWispSupportDirectory(Directory appSupportDirectory) {
  if (Platform.isIOS || Platform.isAndroid) {
    return appSupportDirectory;
  }

  if (Platform.isMacOS || Platform.isLinux) {
    return Directory(
      p.join(appSupportDirectory.parent.path, wispApplicationId),
    );
  }

  final segments = wispApplicationId.split('.');
  return Directory(
    p.join(
      appSupportDirectory.parent.parent.path,
      '${segments[0]}.${segments[1]}',
      segments[2],
    ),
  );
}
