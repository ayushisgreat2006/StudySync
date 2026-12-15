import 'package:flutter/services.dart';

class AppBlocker {
  static const MethodChannel _ch = MethodChannel('studysync/apps');

  static Future<bool> start() async {
    try {
      final bool? r = await _ch.invokeMethod<bool>('startBlocking');
      return r ?? true;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> stop() async {
    try {
      final bool? r = await _ch.invokeMethod<bool>('stopBlocking');
      return r ?? true;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> hasPermission() async {
    try {
      return await _ch.invokeMethod<bool>('hasUsagePermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> requestPermission() async {
    try {
      await _ch.invokeMethod('requestUsagePermission');
    } catch (_) {}
  }
}
