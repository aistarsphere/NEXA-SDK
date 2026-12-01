import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nexa_example/notifications/ui/notification_strings.dart';
import 'package:nexa_example/notifications/ui/notification_widgets.dart';

/// Push on or off per category, stored on AMEER Backend for the account
/// (every device). History is kept whatever these say.
class NotificationPreferencesPage extends StatefulWidget {
  const NotificationPreferencesPage({super.key});

  /// The contract's categories, shown first in this order. Any other
  /// category the server returns (a new provider) follows, by name.
  static const contractOrder = [
    'orders',
    'reservations',
    'assistant',
    'account',
  ];

  /// What the page lists: every category the server returned.
  static List<String> categoriesOf(Iterable<String> server) {
    final rest = server.where((c) => !contractOrder.contains(c)).toList()
      ..sort();
    return [
      for (final c in contractOrder)
        if (server.contains(c)) c,
      ...rest,
    ];
  }

  @override
  State<NotificationPreferencesPage> createState() =>
      _NotificationPreferencesPageState();
}

class _NotificationPreferencesPageState
    extends State<NotificationPreferencesPage> {
  bool _failed = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_load());
  }

  Future<void> _load() async {
    final service = NotificationsScope.maybeOf(context)?.service;
    if (service == null) return;
    setState(() => _failed = false);
    try {
      await service.loadPreferences();
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _set(String category, bool on) async {
    final scope = NotificationsScope.maybeOf(context);
    final s = NotificationStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await scope?.service.setCategoryPush(category, on);
    } on Object {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(s.preferencesSaveFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = NotificationStrings.of(context);
    final theme = Theme.of(context);
    final prefs = NotificationsScope.maybeOf(context)?.service.preferences;
    final Widget body;
    if (prefs == null && _failed) {
      body = Center(
        key: const Key('notification_preferences_error'),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(s.preferencesLoadFailed, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: () => unawaited(_load()),
                child: Text(s.tryAgain),
              ),
            ],
          ),
        ),
      );
    } else if (prefs == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = ListView(
        key: const Key('notification_preferences'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Text(
              s.preferencesIntro,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final c in NotificationPreferencesPage.categoriesOf(
            prefs.push.keys,
          ))
            SwitchListTile(
              key: Key('notification_pref_$c'),
              title: Text(s.categoryTitle(c)),
              subtitle: switch (s.categoryBody(c)) {
                final b? => Text(b),
                null => null,
              },
              value: prefs.push[c] ?? true,
              onChanged: (on) => unawaited(_set(c, on)),
            ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(s.preferences)),
      body: body,
    );
  }
}
