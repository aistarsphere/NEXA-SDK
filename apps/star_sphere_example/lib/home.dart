import 'dart:async';

import 'package:flutter/material.dart';
import 'package:star_sphere_example/account.dart';
import 'package:star_sphere_example/screens/conversations_screen.dart';
import 'package:star_sphere_example/screens/headless_chat_screen.dart';
import 'package:star_sphere_example/screens/voice_screen.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// Tabs for each integration surface, plus auth state, SDK errors,
/// sign-out and user switch in the app bar.
class HomePage extends StatefulWidget {
  const HomePage({
    required this.client,
    required this.account,
    required this.demo,
    required this.tab,
    super.key,
  });

  final StarSphereClient client;
  final HostAccount account;
  final bool demo;

  /// The selected tab (owned by the app: the call control opens
  /// [voiceTab]).
  final ValueNotifier<int> tab;

  static const voiceTab = 2;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int get _tab => widget.tab.value;
  set _tab(int value) => widget.tab.value = value;
  StreamSubscription<NexaLifecycleEvent>? _lifecycle;

  StarSphereClient get _client => widget.client;

  @override
  void initState() {
    super.initState();
    // Errors and lifecycle: log or surface them; never shows tokens.
    widget.tab.addListener(_onTab);
    _lifecycle = _client.lifecycle.listen((event) {
      if (event is NexaErrorOccurred && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('SDK error: ${event.error.code.name}')),
        );
      }
    });
  }

  void _onTab() => setState(() {});

  @override
  void dispose() {
    widget.tab.removeListener(_onTab);
    unawaited(_lifecycle?.cancel());
    super.dispose();
  }

  /// Sign-out: the SDK first (closes chat and voice, drops credentials,
  /// wipes cached conversation data), then the host's own logout.
  Future<void> _signOut() async {
    await _client.signOut();
    widget.account.user = null;
  }

  /// User switch without re-initialising the SDK.
  Future<void> _switchTo(String user) async {
    await _client.signOut();
    widget.account.user = user;
    _client.resumeAuthentication();
    setState(() {}); // rebuilds the chat for the new user
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.account.user;
    final screens = [
      // Managed UI: the SDK's chat widget inside the host's layout.
      KeyedSubtree(
        key: ValueKey('managed-$user'),
        child: _client.chatView(
          onVoice: () => _tab = HomePage.voiceTab,
          onOpenCall: () => _tab = HomePage.voiceTab,
        ),
      ),
      HeadlessChatScreen(key: ValueKey('headless-$user'), client: _client),
      VoiceScreen(client: _client),
      ConversationsScreen(
        key: ValueKey('list-$user'),
        client: _client,
        onOpened: () => _tab = 0,
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.demo ? 'Star Sphere (demo)' : 'Star Sphere'),
        actions: [
          ValueListenableBuilder<StarSphereAuthState>(
            valueListenable: _client.authState,
            builder: (_, state, _) =>
                Chip(label: Text('${user ?? '-'}: ${state.name}')),
          ),
          PopupMenuButton<String>(
            onSelected: (v) => v == 'out' ? _signOut() : _switchTo(v),
            itemBuilder: (_) => [
              for (final u in ['alice', 'bob'])
                if (u != user)
                  PopupMenuItem(value: u, child: Text('Switch to $u')),
              const PopupMenuItem(value: 'out', child: Text('Sign out')),
            ],
          ),
        ],
      ),
      body: user == null
          ? Center(
              child: FilledButton(
                onPressed: () => _switchTo('alice'),
                child: const Text('Sign in as alice'),
              ),
            )
          : IndexedStack(index: _tab, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => _tab = i,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.chat), label: 'Chat'),
          NavigationDestination(icon: Icon(Icons.code), label: 'Headless'),
          NavigationDestination(icon: Icon(Icons.mic), label: 'Voice'),
          NavigationDestination(icon: Icon(Icons.history), label: 'History'),
        ],
      ),
    );
  }
}
