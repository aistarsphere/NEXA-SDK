/// The contract this app reads (AMEER Backend `5e6f409`, see
/// `docs/NOTIFICATIONS_CONTRACT.md`). Items with any other `schema` are
/// skipped; a breaking change gets `/2`.
const ameerNotificationSchema = 'ameer.notification/1';

/// Text in several languages (`{"ar": …, "en": …}`). Shown in the app
/// language, else English, else Arabic, else whatever is there.
final class LocalizedText {
  const LocalizedText(this.values);

  /// A push's text (already in the language the device registered with).
  LocalizedText.plain(String? s)
    : values = {if (s != null && s.isNotEmpty) '_': s};

  static LocalizedText parse(Object? v) => switch (v) {
    final String s => LocalizedText.plain(s),
    final Map<Object?, Object?> m => LocalizedText({
      for (final e in m.entries)
        if (e.value case final String s when s.isNotEmpty) '${e.key}': s,
    }),
    _ => const LocalizedText({}),
  };

  final Map<String, String> values;

  bool get isEmpty => values.isEmpty;

  /// [language] is a language code or tag (`ar`, `ar-IQ`, `en_US`).
  String resolve(String language) {
    final lang = language.split(RegExp('[-_]')).first.toLowerCase();
    return values[lang] ??
        values['en'] ??
        values['ar'] ??
        values.values.firstOrNull ??
        '';
  }

  Object toJson() => values;
}

/// What a notification is about: a snapshot at the event, owned by
/// whichever provider produced it. Opaque to the app: [type] and [id] say
/// what it is, [number] is shown, [status] is never shown (the text says
/// it), and every other field the backend sends is kept in [attributes].
final class NotificationResource {
  const NotificationResource({
    required this.type,
    required this.id,
    this.version,
    this.number,
    this.status,
    this.attributes = const {},
  });

  static const _known = {'type', 'id', 'version', 'number', 'status'};

  static NotificationResource? fromJson(Object? j) {
    if (j is! Map) return null;
    final type = _str(j['type']);
    final id = _str(j['id']);
    if (type == null || id == null) return null;
    return NotificationResource(
      type: type,
      id: id,
      version: _int(j['version']),
      number: _str(j['number']),
      status: _str(j['status']),
      attributes: {
        for (final e in j.entries)
          if (!_known.contains('${e.key}')) '${e.key}': e.value,
      },
    );
  }

  /// An open set, defined by the provider.
  final String type;
  final String id;

  /// An ordering hint for this resource only.
  final int? version;

  /// The customer-facing reference, if any.
  final String? number;

  /// The provider's status code at the event (not current, never shown).
  final String? status;

  /// Any other provider fields, kept as sent.
  final Map<String, Object?> attributes;

  Map<String, Object?> toJson() => {
    ...attributes,
    'type': type,
    'id': id,
    'version': version,
    'number': ?number,
    'status': ?status,
  };
}

/// Where tapping a notification leads: a [kind] and ids, generic metadata
/// the backend fills for every provider. The app maps them to its own
/// screens (`NotificationDestinations`); unknown kinds open the
/// Notification Center.
final class NotificationDestination {
  const NotificationDestination({
    required this.kind,
    this.id,
    this.conversationId,
  });

  static const none = NotificationDestination(kind: 'none');

  static NotificationDestination? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = _str(j['kind']);
    if (kind == null) return null;
    return NotificationDestination(
      kind: kind,
      id: _str(j['id']),
      conversationId: _str(j['conversation_id']),
    );
  }

  final String kind;

  /// The target's id in the kind's namespace.
  final String? id;

  /// The AMEER conversation the notification belongs to, when recorded.
  final String? conversationId;

  Map<String, Object?> toJson() => {
    'kind': kind,
    'id': ?id,
    'conversation_id': ?conversationId,
  };
}

/// One AMEER notification, contract `ameer.notification/1`.
///
/// Parsing is tolerant within `/1`: unknown fields, types, categories and
/// destination kinds are accepted; only `id` is required.
final class AmeerNotification {
  const AmeerNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.occurredAt,
    required this.createdAt,
    this.cursor,
    this.type = '',
    this.category,
    this.source,
    this.resource,
    this.destination = NotificationDestination.none,
    this.data = const {},
    this.read = false,
    this.stale = false,
  });

  /// A history or sync item. Null when it is not usable: no id, or another
  /// `schema` (an absent schema is accepted).
  static AmeerNotification? fromJson(Map<Object?, Object?> j) {
    final id = _str(j['id']);
    if (id == null) return null;
    final schema = j['schema'];
    if (schema != null && schema != ameerNotificationSchema) return null;
    final created = _date(j['created_at']);
    final occurred = _date(j['occurred_at']) ?? created;
    final fallback = DateTime.now().toUtc();
    return AmeerNotification(
      id: id,
      cursor: _int(j['cursor']),
      type: _str(j['type']) ?? '',
      category: _str(j['category']),
      source: _str(j['source']),
      title: LocalizedText.parse(j['title']),
      body: LocalizedText.parse(j['body']),
      resource: NotificationResource.fromJson(j['resource']),
      destination:
          NotificationDestination.fromJson(j['destination']) ??
          NotificationDestination.none,
      data: switch (j['data']) {
        final Map<Object?, Object?> m => {
          for (final e in m.entries) '${e.key}': e.value,
        },
        _ => const {},
      },
      occurredAt: occurred ?? fallback,
      createdAt: created ?? occurred ?? fallback,
      read: j['read'] == true,
      stale: j['stale'] == true,
    );
  }

  /// An FCM message: `data` holds string values only (`notification_id`,
  /// `type`, `category`, `cursor`, `destination_kind`, `destination_id`,
  /// `conversation_id`); the text is the system notification's. Enough to
  /// show a banner and to open the destination; the full item comes from
  /// sync, so this is never stored. Null without an id or with another
  /// schema.
  static AmeerNotification? fromPush({
    required Map<String, Object?> data,
    String? title,
    String? body,
    DateTime? sentAt,
  }) {
    final id = _str(data['notification_id']);
    if (id == null) return null;
    final schema = data['schema'];
    if (schema != null && schema != ameerNotificationSchema) return null;
    final at = sentAt ?? DateTime.now().toUtc();
    final kind = _str(data['destination_kind']);
    return AmeerNotification(
      id: id,
      type: _str(data['type']) ?? '',
      category: _str(data['category']),
      title: LocalizedText.plain(title),
      body: LocalizedText.plain(body),
      destination: kind == null
          ? NotificationDestination.none
          : NotificationDestination(
              kind: kind,
              id: _str(data['destination_id']),
              conversationId: _str(data['conversation_id']),
            ),
      occurredAt: at,
      createdAt: at,
    );
  }

  final String id;

  /// Position in the account's change stream; changes when the item
  /// changes. Informational here: the sync cursor comes from responses.
  final int? cursor;

  /// What happened (dotted, provider-defined), an open set. Display only.
  final String type;

  /// The preference category (an open set). Display and preferences only.
  final String? category;
  final String? source;
  final LocalizedText title;
  final LocalizedText body;
  final NotificationResource? resource;
  final NotificationDestination destination;

  /// Source-specific details (`actor`, `reason`, `starts_at`, …).
  final Map<String, Object?> data;

  /// When it happened at the source: the list is sorted by this.
  final DateTime occurredAt;

  /// When AMEER stored it (used for the 180-day retention).
  final DateTime createdAt;

  /// Read on any of the account's devices.
  final bool read;

  /// An older event that arrived after a newer one for the same resource:
  /// history only, never unread, its status is not current.
  final bool stale;

  bool get isRead => read;

  /// Counts towards the unread badge.
  bool get isUnread => !read && !stale;

  String titleIn(String language) => title.resolve(language);
  String bodyIn(String language) => body.resolve(language);

  AmeerNotification copyWith({bool? read}) => AmeerNotification(
    id: id,
    cursor: cursor,
    type: type,
    category: category,
    source: source,
    title: title,
    body: body,
    resource: resource,
    destination: destination,
    data: data,
    occurredAt: occurredAt,
    createdAt: createdAt,
    read: read ?? this.read,
    stale: stale,
  );

  Map<String, Object?> toJson() => {
    'schema': ameerNotificationSchema,
    'id': id,
    'cursor': ?cursor,
    'type': type,
    'category': ?category,
    'source': ?source,
    'title': title.toJson(),
    'body': body.toJson(),
    'resource': resource?.toJson(),
    'destination': destination.toJson(),
    'data': data,
    'occurred_at': occurredAt.toUtc().toIso8601String(),
    'created_at': createdAt.toUtc().toIso8601String(),
    'read': read,
    'stale': stale,
  };

  /// Newest first by `occurred_at` (as an instant), ties by id.
  static int newestFirst(AmeerNotification a, AmeerNotification b) {
    final c = b.occurredAt.compareTo(a.occurredAt);
    return c != 0 ? c : b.id.compareTo(a.id);
  }
}

/// `GET/PUT /v1/notifications/preferences`: push on or off per category.
/// History is kept and synced whatever these say.
final class NotificationPreferences {
  const NotificationPreferences(this.push);

  static NotificationPreferences fromJson(Map<Object?, Object?> j) =>
      NotificationPreferences({
        if (j['categories'] case final Map<Object?, Object?> c)
          for (final e in c.entries)
            if (e.value case final Map<Object?, Object?> v)
              // An empty object counts as push on (server rule).
              '${e.key}': v['push'] != false,
      });

  /// Category → push enabled.
  final Map<String, bool> push;

  NotificationPreferences withPush(String category, bool on) =>
      NotificationPreferences({...push, category: on});
}

String? _str(Object? v) => switch (v) {
  final String s when s.trim().isNotEmpty => s,
  final num n => '$n',
  _ => null,
};

int? _int(Object? v) => switch (v) {
  final int n => n,
  final String s => int.tryParse(s),
  _ => null,
};

/// RFC 3339; may have fractional seconds.
DateTime? _date(Object? v) => switch (v) {
  final String s => DateTime.tryParse(s)?.toUtc(),
  _ => null,
};
