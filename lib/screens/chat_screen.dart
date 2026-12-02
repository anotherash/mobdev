import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/chat_provider.dart';
import '../models/chat_message.dart';
import '../l10n/app_localizations.dart';
import 'image_screen.dart';

class ChatScreen extends StatelessWidget {
  const ChatScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final p = context.watch<ChatProvider>(), s = AppLocalizations.of(context)!;
    final c = p.selected, path = p.imagePath;
    void back() {
      if (path != null) {
        p.image(null);
      } else {
        p.select(null);
      }
    }

    final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
    final channels = Column(
      children: [
        ListTile(
          title: Text(s.channels),
          trailing: IconButton(
            tooltip: s.refresh,
            onPressed: p.loadingChannels ? null : p.loadChannels,
            icon: const Icon(Icons.refresh),
          ),
        ),
        if (p.loadingChannels) const LinearProgressIndicator(),
        if (p.channelError != null)
          TextButton(
            onPressed: p.loadChannels,
            child: Text(
              '${p.channelError == "network" ? s.networkError : s.serverError}. ${s.retry}',
            ),
          ),
        Expanded(
          child: p.channelsList.isEmpty
              ? Center(
                  child: Text(
                    p.loadingChannels || p.channelError != null
                        ? ''
                        : s.emptyChannels,
                  ),
                )
              : ListView.builder(
                  key: const PageStorageKey('channels'),
                  itemCount: p.channelsList.length,
                  itemBuilder: (context, i) {
                    final name = p.channelsList[i];
                    return ListTile(
                      selected: c == name,
                      title: Text(name),
                      onTap: () => p.select(name),
                    );
                  },
                ),
        ),
      ],
    );
    final chat = c == null
        ? Center(child: Text(s.chooseChannel))
        : Conversation(key: ValueKey(c), channel: c);
    return PopScope(
      canPop: c == null && path == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: c == null ? null : BackButton(onPressed: back),
          title: Text(path != null ? s.picture : c ?? s.channels),
          actions: [
            if (c != null && path == null)
              IconButton(
                tooltip: s.refresh,
                onPressed: () => p.load(c),
                icon: const Icon(Icons.refresh),
              ),
            if (path == null)
              IconButton(
                tooltip: s.logout,
                onPressed: p.logout,
                icon: const Icon(Icons.logout),
              ),
          ],
        ),
        body: SafeArea(
          child: path != null
              ? ChatImage(path)
              : Row(
                  children: [
                    if (wide || c == null)
                      Expanded(flex: wide ? 2 : 1, child: channels),
                    if (wide || c != null)
                      Expanded(
                        key: const ValueKey("chatPane"),
                        flex: 3,
                        child: chat,
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class Conversation extends StatefulWidget {
  const Conversation({super.key, required this.channel});
  final String channel;
  @override
  State<Conversation> createState() => _ConversationState();
}

class _ConversationState extends State<Conversation> {
  late final TextEditingController editor;
  @override
  void initState() {
    super.initState();
    editor = TextEditingController(
      text: context.read<ChatProvider>().drafts[widget.channel] ?? '',
    );
  }

  @override
  void dispose() {
    editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ChatProvider>(),
        s = AppLocalizations.of(context)!,
        c = widget.channel;
    final h = p.histories[c];
    if (h == null) return const Center(child: CircularProgressIndicator());
    final draft = p.drafts[c] ?? '';
    if (editor.text != draft) {
      editor.value = TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(offset: draft.length),
      );
    }
    final items = h.newestFirst;
    return Column(
      children: [
        if (h.busy) const LinearProgressIndicator(),
        Expanded(
          child: ListView.builder(
            reverse: true,
            key: PageStorageKey('history:$c'),
            itemCount: items.length + 1,
            itemBuilder: (context, i) {
              if (i == items.length) {
                return Column(
                  children: [
                    if (items.isEmpty && !h.busy && h.error == null)
                      Text(s.emptyMessages),
                    if (h.loaded && h.more)
                      TextButton(
                        onPressed: h.busy ? null : () => p.load(c, older: true),
                        child: Text(s.loadOlder),
                      ),
                  ],
                );
              }
              final m = items[i];
              return ListTile(
                key: ValueKey(m.id),
                title: Text(m.sender),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (m.image != null)
                      Semantics(
                        button: true,
                        label: s.picture,
                        child: InkWell(
                          onTap: () => p.image(m.image),
                          child: SizedBox(
                            height: 100,
                            child: ChatImage(
                              m.image!,
                              key: ValueKey(m.image),
                              thumb: true,
                            ),
                          ),
                        ),
                      )
                    else
                      Text(m.text),
                    if (m.sender == p.username)
                      Text(switch (m.status) {
                        MessageStatus.sent => s.sent,
                        MessageStatus.sending => s.sending,
                        MessageStatus.failed => s.sendFailed,
                      }),
                    if (m.status == MessageStatus.failed)
                      Wrap(
                        children: [
                          TextButton(
                            onPressed: h.sending
                                ? null
                                : () async {
                                    final yes = await showDialog<bool>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        content: Text(s.retryWarning),
                                        actions: [
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, false),
                                            child: Text(s.cancel),
                                          ),
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, true),
                                            child: Text(s.retryAnyway),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (yes == true &&
                                        mounted &&
                                        p.selected == c) {
                                      await p.send(c, retry: m);
                                    }
                                  },
                            child: Text(s.retry),
                          ),
                          TextButton(
                            onPressed: () {
                              final current = p.drafts[c] ?? '';
                              p.edit(
                                c,
                                current.isEmpty || current == m.text
                                    ? m.text
                                    : '$current\n${m.text}',
                              );
                            },
                            child: Text(s.restoreText),
                          ),
                        ],
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        if (h.error != null)
          TextButton(
            onPressed: () => p.load(c),
            child: Text(
              '${switch (h.error) {
                "network" => s.networkError,
                "storage" => s.storageError,
                _ => s.serverError,
              }}. ${s.refresh}',
              maxLines: 2,
            ),
          ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: editor,
                onChanged: (v) => p.edit(c, v),
                minLines: 1,
                maxLines: 2,
                decoration: InputDecoration(labelText: s.messageHint),
              ),
            ),
            IconButton(
              tooltip: s.send,
              onPressed:
                  h.sending ||
                      draft.trim().isEmpty ||
                      items.any(
                        (m) =>
                            m.status == MessageStatus.failed && m.text == draft,
                      )
                  ? null
                  : () => p.send(c),
              icon: const Icon(Icons.send),
            ),
          ],
        ),
      ],
    );
  }
}
