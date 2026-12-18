import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'platform.dart';

abstract class PlatformWebView {
  factory PlatformWebView() {
    if (Platform.isAndroid || Platform.isIOS) {
      return PlatformWebViewMobile();
    }
    return PlatformWebViewDesktop();
  }

  Future<Widget> loadUrl(String url);

  Future<bool> launchUrl(String url);
}
