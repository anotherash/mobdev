import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:channel_chat/l10n/app_localizations.dart';
import 'package:channel_chat/providers/chat_provider.dart';
import 'package:channel_chat/screens/chat_screen.dart';
import 'package:channel_chat/services/local_store.dart';
import 'package:channel_chat/services/api_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Новая строка не сдвигает историю. Кнопка показывает конец и снимает счётчик',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      var last = 40;
      final p = ChatProvider(
        ApiService(
          client: MockClient((r) async {
            if (r.url.path == '/channels') return http.Response('["A"]', 200);
            final q = r.url.queryParameters,
                cursor = int.parse(q['lastKnownId']!);
            final reverse = q['reverse'] == 'true',
                ids = List.generate(last, (i) => i + 1);
            final result = (reverse ? ids.reversed : ids)
                .where((n) => reverse ? n < cursor : n > cursor)
                .take(int.parse(q['limit']!));
            return http.Response(
              jsonEncode(
                result
                    .map(
                      (i) => {
                        'id': i,
                        'time': 1700000000000 + i,
                        'from': 'peer',
                        'data': {
                          'Text': {'text': 'Message $i'},
                        },
                      },
                    )
                    .toList(),
              ),
              200,
            );
          }),
        ),
        LocalStore(),
      );
      await p.enter('alice', 'token');
      p.selected = 'A';
      await p.load('A');
      await t.pumpWidget(
        ChangeNotifierProvider.value(
          value: p,
          child: MaterialApp(
            locale: const Locale('ru'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const ChatScreen(),
          ),
        ),
      );
      await t.pumpAndSettle();
      final list = find.byKey(const PageStorageKey('history:A'));
      await t.drag(list, const Offset(0, 320));
      await t.pumpAndSettle();
      final anchor = find.byKey(const ValueKey('34'));
      final y = t.getTopLeft(anchor).dy;
      last++;
      p.foreground = true;
      await p.poll();
      await t.pumpAndSettle();
      expect(t.getTopLeft(anchor).dy, closeTo(y, 1));
      expect(p.unread('A'), 1);
      await t.tap(find.text('Новые сообщения'));
      await t.pumpAndSettle();
      expect(find.text('Message 41'), findsOneWidget);
      expect(p.unread('A'), 0);
      await t.pumpWidget(const SizedBox());
      await t.pump();
    },
  );
}
