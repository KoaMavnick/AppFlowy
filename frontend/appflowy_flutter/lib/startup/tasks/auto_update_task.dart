import 'dart:async';

import 'package:appflowy/shared/notely_updater.dart';
import 'package:appflowy_backend/log.dart';
import 'package:universal_platform/universal_platform.dart';

import '../startup.dart';

class AutoUpdateTask extends LaunchTask {
  AutoUpdateTask();

  @override
  Future<void> initialize(LaunchContext context) async {
    await super.initialize(context);

    // Check KoaMavnick/AppFlowy notely-latest release for Linux & Android updates.
    // Upstream AppFlowy update feeds are intentionally disabled.
    if (UniversalPlatform.isLinux || UniversalPlatform.isAndroid) {
      Log.info('[AutoUpdate] Checking Notely release channel');
      unawaited(NotelyUpdater.checkAndUpdate());
    }
  }
}
