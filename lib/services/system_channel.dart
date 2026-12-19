import 'package:flutter/services.dart';

/// Talks to the small bit of Kotlin in MainActivity.
class SystemChannel {
  static const _channel = MethodChannel('lets_get_it_done/system');

  /// The phone's default alarm tone: (uri, title), or null if unavailable.
  static Future<({String uri, String title})?> defaultTone() async {
    try {
      final m = await _channel.invokeMapMethod<String, String>('defaultTone');
      return m == null ? null : (uri: m['uri']!, title: m['title']!);
    } on Object {
      return null;
    }
  }

  /// Opens Android's alarm-sound picker. Null if cancelled.
  static Future<({String uri, String title})?> pickTone({String? current}) async {
    try {
      final m = await _channel
          .invokeMapMethod<String, String>('pickTone', {'current': current});
      return m == null ? null : (uri: m['uri']!, title: m['title']!);
    } on Object {
      return null;
    }
  }

  /// After an alarm: stop showing over the lock screen, and go back to the
  /// lock screen if the phone is locked.
  static Future<void> closeAlarm() async {
    try {
      await _channel.invokeMethod<void>('closeAlarm');
    } on Object {
      // Not on Android (tests).
    }
  }
}
