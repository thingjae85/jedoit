import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// 브라우저의 공유 창(휴대폰의 공유 시트)을 띄운다. 지원하지 않거나 사용자가 닫으면 false.
Future<bool> shareText({required String title, required String text, required String url}) async {
  try {
    final data = web.ShareData(title: title, text: text, url: url);
    final nav = web.window.navigator;
    if (!nav.canShare(data)) return false;
    await nav.share(data).toDart;
    return true;
  } catch (_) {
    return false;
  }
}
