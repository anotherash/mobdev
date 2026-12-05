import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/chat_provider.dart';
import '../l10n/app_localizations.dart';

class ChatImage extends StatefulWidget {
  const ChatImage(this.path, {super.key, this.thumb = false});
  final String path;
  final bool thumb;
  @override
  State<ChatImage> createState() => _ChatImageState();
}

class _ChatImageState extends State<ChatImage> {
  late Future<List<int>> data;
  Future<List<int>> fetch() =>
      context.read<ChatProvider>().getImage(widget.path, widget.thumb);
  @override
  void initState() {
    super.initState();
    data = fetch();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    final retry = TextButton.icon(
      onPressed: () => setState(() => data = fetch()),
      icon: const Icon(Icons.refresh),
      label: Text(
        '${widget.thumb ? s.imageError : s.fullImageOffline}. ${s.retry}',
      ),
    );
    return FutureBuilder<List<int>>(
      future: data,
      builder: (context, snapshot) {
        if (snapshot.hasError) return retry;
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final pic = Image.memory(
          Uint8List.fromList(snapshot.data!),
          fit: BoxFit.contain,
          semanticLabel: s.picture,
          errorBuilder: (_, _, _) => retry,
        );
        return widget.thumb
            ? pic
            : InteractiveViewer(maxScale: 5, child: Center(child: pic));
      },
    );
  }
}
