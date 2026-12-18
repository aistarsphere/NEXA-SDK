import 'package:flutter/material.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// The user's server conversations; tapping one resumes it in the chat.
class ConversationsScreen extends StatefulWidget {
  const ConversationsScreen({
    required this.client,
    required this.onOpened,
    super.key,
  });

  final StarSphereClient client;
  final VoidCallback onOpened;

  @override
  State<ConversationsScreen> createState() => _ConversationsScreenState();
}

class _ConversationsScreenState extends State<ConversationsScreen> {
  late Future<StarSphereConversationPage> _page = _load();

  Future<StarSphereConversationPage> _load() =>
      widget.client.listConversations(limit: 20);

  @override
  Widget build(BuildContext context) {
    if (!widget.client.hasServerConversations) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Conversation history lives on the Star Sphere gateway. '
            'Run with --dart-define=STAR_SPHERE_GATEWAY=... to list it.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () async {
        setState(() => _page = _load());
        await _page;
      },
      child: FutureBuilder<StarSphereConversationPage>(
        future: _page,
        builder: (context, snap) {
          if (snap.hasError) {
            final e = snap.error;
            final signedOut = e is AuthenticationException && e.signedOut;
            return ListView(
              children: [
                ListTile(
                  title: Text(
                    signedOut
                        ? 'Signed out'
                        : 'Could not load: ${e is NexaException ? e.code.name : e}',
                  ),
                  trailing: TextButton(
                    onPressed: () => setState(() => _page = _load()),
                    child: const Text('Retry'),
                  ),
                ),
              ],
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final items = snap.requireData.items;
          return ListView.builder(
            itemCount: items.length,
            itemBuilder: (_, i) {
              final c = items[i];
              return ListTile(
                title: Text(c.title ?? c.id),
                subtitle: Text('${c.messageCount} messages'),
                onTap: () async {
                  await widget.client.resumeConversation(c.id);
                  widget.onOpened();
                },
              );
            },
          );
        },
      ),
    );
  }
}
