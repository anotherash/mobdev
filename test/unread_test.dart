import 'dart:convert';

import 'package:channel_chat/services/notifications.dart';

import 'package:channel_chat/providers/chat_provider.dart';
import 'package:channel_chat/services/local_store.dart';
import 'package:channel_chat/services/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Recorder extends ChatNotifications {
  final shown = <(String, String, int)>[];
  bool granted = true;
  @override
  Future<bool> request() async => granted;
  @override
  Future<void> show(String a, String c, int n) async {
    shown.add((a, c, n));
  }

  @override
  Future<void> clear(String a) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Старые страницы, повторы, свой текст и прочтение после перезапуска',
    () async {
      SharedPreferences.setMockInitialValues({});
      var newest = 50, requests = 0;
      final api = ApiService(
        client: MockClient((req) async {
          requests++;
          if (req.url.path == '/channels') return http.Response('["A"]', 200);
          final q = req.url.queryParameters,
              limit = int.parse(q['limit']!),
              cursor = int.parse(q['lastKnownId']!);
          expect(limit, lessThanOrEqualTo(20));
          final reverse = q['reverse'] == 'true';
          final ids = List.generate(newest, (i) => i + 1);
          final result = (reverse ? ids.reversed : ids)
              .where((id) => reverse ? id < cursor : id > cursor)
              .take(limit);
          return http.Response(
            jsonEncode(
              result
                  .map(
                    (id) => {
                      'id': id,
                      'from': id == 60 ? 'alice' : 'bob',
                      'to': 'A',
                      'data': {
                        'Text': {'text': 'msg$id'},
                      },
                    },
                  )
                  .toList(),
            ),
            200,
          );
        }),
      );
      final alerts = Recorder();
      final p = ChatProvider(api, LocalStore(), alerts);
      await p.enter('alice', 'token');
      await Future<void>.delayed(Duration.zero);
      expect(await p.toggleAlerts(), true);
      p.foreground = true;
      await p.poll();
      expect(p.unread('A'), 0);
      newest = 75;
      await p.poll();
      expect(p.unread('A'), 24);
      await p.poll();
      expect(p.unread('A'), 24);
      expect(alerts.shown, [('live/alice', 'A', 24)]);
      await p.toggleMute('A');
      await p.writes;
      final next = ChatProvider(api, LocalStore(), alerts);
      await next.enter('alice', 'token');
      expect(next.unread('A'), 24);
      next.selected = 'A';
      await next.load('A');
      await next.load('A', older: true);
      expect(next.unread('A'), 24);
      final before = requests;
      await next.poll();
      expect(requests, before);
      next.foreground = true;
      next.imagePath = 'a.png';
      next.readEnd('A');
      expect(next.unread('A'), 24);
      next.imagePath = null;
      next.readEnd('A');
      await next.writes;
      expect(next.unread('A'), 0);
      expect((await LocalStore().readMarks('alice'))['A'], (75, 0));
      expect(await LocalStore().readMarks('bob'), isEmpty);
      expect(next.muted, contains('A'));
      expect(next.alertsEnabled, true);
      next.selected = null;
      newest++;
      await next.poll();
      expect(next.unread('A'), 1);
      expect(alerts.shown.length, 1);
      await next.toggleMute('A');
      next.selected = 'A';
      newest++;
      await next.poll();
      expect(alerts.shown.length, 1);
      next.selected = null;
      await next.toggleAlerts();
      alerts.granted = false;
      expect(await next.toggleAlerts(), false);
      newest++;
      await next.poll();
      expect(next.unread('A'), 3);
      expect(alerts.shown.length, 1);
      final cold = ChatProvider(api, LocalStore(), alerts);
      cold.tapChannel(cold.accountTag('alice'), 'A');
      await cold.enter('bob', 'other');
      expect(cold.selected, isNull);
      final later = ChatProvider(api, LocalStore(), alerts);
      later.tapChannel(later.accountTag('alice'), 'A');
      await later.enter('alice', 'restored');
      expect(later.selected, 'A');
    },
  );
}
