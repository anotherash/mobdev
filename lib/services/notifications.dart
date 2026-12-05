import 'package:flutter/services.dart';

class ChatNotifications {
  final channel = const MethodChannel('channel_chat/notifications');
  Future<void> start(void Function(String, String) open) async {
    Future<void> consume() async {
      final parts = await channel.invokeListMethod<String>('takeTap');
      if (parts != null && parts.length == 2) open(parts.first, parts.last);
    }

    channel.setMethodCallHandler((call) async {
      if (call.method == 'tap') await consume();
    });
    await consume();
  }

  Future<bool> request() async =>
      await channel.invokeMethod<bool>('request') ?? false;
  Future<void> show(String account, String chat, int count) => channel
      .invokeMethod('show', {'account': account, 'chat': chat, 'count': count});
  Future<void> clear(String account) =>
      channel.invokeMethod('clear', {'account': account});
}
