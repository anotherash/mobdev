import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'l10n/app_localizations.dart';
import 'providers/chat_provider.dart';
import 'screens/login_screen.dart';
import 'screens/chat_screen.dart';
import 'services/api_service.dart';
import 'services/demo_client.dart';

import 'services/local_store.dart';

void main() => runApp(const ChannelChatApp());

class ChannelChatApp extends StatelessWidget {
  const ChannelChatApp({super.key});
  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
    create: (_) => ChatProvider(
      ApiService(
        client: const bool.fromEnvironment('DEMO') ? demoClient() : null,
      ),
      LocalStore(),
    )..restoreSession(),
    child: MaterialApp(
      restorationScopeId: 'channel_chat',
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
      locale: const Locale('ru'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
      ),
      home: Consumer<ChatProvider>(
        builder: (context, p, _) => p.restoring
            ? const Scaffold(body: Center(child: CircularProgressIndicator()))
            : p.token == null
            ? const LoginScreen()
            : const ChatScreen(),
      ),
    ),
  );
}
