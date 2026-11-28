import 'dart:async';

import 'package:flutter/material.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// Headless chat: the SDK's chat engine with the host's own widgets.
class HeadlessChatScreen extends StatefulWidget {
  const HeadlessChatScreen({required this.client, super.key});

  final StarSphereClient client;

  @override
  State<HeadlessChatScreen> createState() => _HeadlessChatScreenState();
}

class _HeadlessChatScreenState extends State<HeadlessChatScreen> {
  late final StarSphereChat _chat = widget.client.createChat();
  final _input = TextEditingController();

  @override
  void dispose() {
    unawaited(_chat.close());
    _input.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty || !_chat.state.canSend) return;
    _chat.send(text);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<ChatState>(
    stream: _chat.states,
    initialData: _chat.state,
    builder: (context, snap) {
      final state = snap.requireData;
      final messages = state.conversation.messages;
      final streaming = messages.any(
        (m) => m.status == MessageStatus.streaming,
      );
      return Column(
        children: [
          ListTile(
            dense: true,
            title: Text('connection: ${state.connection.name}'),
            subtitle: state.error == null
                ? null
                : Text('error: ${state.error!.code.name}'),
            trailing: state.connection == ChatConnection.disconnected
                ? TextButton(
                    onPressed: _chat.reconnect,
                    child: const Text('Retry'),
                  )
                : null,
          ),
          Expanded(
            child: ListView.builder(
              itemCount: messages.length,
              itemBuilder: (_, i) {
                final m = messages[i];
                return ListTile(
                  leading: Icon(
                    m.role == MessageRole.user ? Icons.person : Icons.smart_toy,
                  ),
                  title: Text(m.text),
                  subtitle: Text(m.status.name),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(hintText: 'Message'),
                  ),
                ),
                if (streaming)
                  IconButton(
                    tooltip: 'Stop',
                    onPressed: _chat.stop,
                    icon: const Icon(Icons.stop),
                  )
                else
                  IconButton(
                    tooltip: 'Send',
                    onPressed: state.canSend ? _send : null,
                    icon: const Icon(Icons.send),
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
