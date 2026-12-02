import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/chat_provider.dart';
import '../l10n/app_localizations.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final name = TextEditingController(), pwd = TextEditingController();
  @override
  void dispose() {
    name.dispose();
    pwd.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ChatProvider>();
    final s = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(s.loginTitle)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  autofillHints: const [AutofillHints.username],
                  decoration: InputDecoration(labelText: s.username),
                ),
                TextField(
                  controller: pwd,
                  obscureText: true,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(labelText: s.password),
                  onSubmitted: (_) => p.login(name.text, pwd.text),
                ),
                if (p.error != null)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(switch (p.error) {
                      'auth' => s.authError,
                      'expired' => s.sessionExpired,
                      'network' => s.networkError,
                      _ => s.serverError,
                    }),
                  ),
                FilledButton(
                  onPressed: p.authBusy
                      ? null
                      : () => p.login(name.text.trim(), pwd.text),
                  child: p.authBusy
                      ? const CircularProgressIndicator()
                      : Text(s.login),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
