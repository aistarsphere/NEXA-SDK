import 'dart:convert';

/// How prominently a notification is presented. Unknown values read as
/// [normal], so a newer backend never breaks an older app.
enum NotificationPriority {
  /// History only: no in-app banner while the app is open.
  low,
  normal,

  /// Emphasised in the list; in-app banner while the app is open.
  high,

  /// Highlighted in the list (error tone); in-app banner.
  urgent;

  static NotificationPriority parse(Object? v) => switch (v) {
    'low' => low,
    'high' => high,
    'urgent' || 'critical' => urgent,
    _ => normal,
  };

  bool get showsBanner => this != low;
}

/// The colour role of a status chip. The backend chooses the tone; the app
/// never maps service-specific status codes (`ready`, `confirmed`, …) itself.
enum NotificationTone {
  neutral,
  info,
  success,
  warning,
  error;

  static NotificationTone parse(Object? v) => switch (v) {
    'info' => info,
    'success' => success,
    'warning' => warning,
    'error' || 'danger' => error,
    _ => neutral,
  };
}

/// The current state of the thing a notification is about, as the backend
/// labels it (already localised), e.g. `{code: ready, label: جاهز, tone:
/// success}`.
final class NotificationStatus {
  const NotificationStatus({
    required this.code,
    this.label,
    this.tone = NotificationTone.neutral,
  });

  static NotificationStatus? fromJson(Object? j) {
    if (j is String && j.isNotEmpty) return NotificationStatus(code: j);
    if (j is! Map) return null;
    final code = _str(j['code']);
    if (code == null) return null;
    return NotificationStatus(
      code: code,
      label: _str(j['label']),
      tone: NotificationTone.parse(j['tone']),
    );
  }

  final String code;
  final String? label;
  final NotificationTone tone;

  /// What the chip shows: the backend's label, else the raw code.
  String get display => label ?? code;

  Map<String, Object?> toJson() => {
    'code': code,
    'label': ?label,
    'tone': tone.name,
  };
}

/// What a notification is about, owned by a backend service (an order of a
/// restaurant, a reservation, a ticket, …). The app treats every field as
/// opaque: the [type] selects a destination handler if one is registered.
final class NotificationResource {
  const NotificationResource({
    required this.type,
    required this.id,
    this.service,
    this.label,
  });

  static NotificationResource? fromJson(Object? j) {
    if (j is! Map) return null;
    final type = _str(j['type']);
    final id = _str(j['id']);
    if (type == null || id == null) return null;
    return NotificationResource(
      type: type,
      id: id,
      service: _str(j['service']),
      label: _str(j['label']),
    );
  }

  /// e.g. `order`, `reservation`, `ticket`.
  final String type;
  final String id;

  /// The backend service that owns it (e.g. `restaurant`), if any.
  final String? service;

  /// A short display name (e.g. "Order #1042"), already localised.
  final String? label;

  Map<String, Object?> toJson() => {
    'type': type,
    'id': id,
    'service': ?service,
    'label': ?label,
  };
}

/// Where tapping a notification leads. The app's router decides how each
/// [kind] is opened (`NotificationDestinations`); unknown kinds open the
/// notification's details in the Notification Center.
///
/// Known kinds: `conversation` (`id`: conversation id), `chat` (a new
/// conversation), `resource` (the notification's resource), `route`
/// (`path`: an allowlisted app path), `center` (the Notification Center).
final class NotificationDestination {
  const NotificationDestination({
    required this.kind,
    this.id,
    this.path,
    this.params = const {},
  });

  static const center = NotificationDestination(kind: 'center');

  static NotificationDestination? fromJson(Object? j) {
    if (j is String) {
      // FCM data values are strings: a JSON object, or a bare kind.
      final t = j.trim();
      if (t.startsWith('{')) return fromJson(_tryDecode(t));
      return t.isEmpty ? null : NotificationDestination(kind: t);
    }
    if (j is! Map) return null;
    final kind = _str(j['kind']);
    if (kind == null) return null;
    return NotificationDestination(
      kind: kind,
      id: _str(j['id']),
      path: _str(j['path']),
      params: switch (j['params']) {
        final Map<Object?, Object?> p => {
          for (final e in p.entries)
            if (e.value != null) '${e.key}': '${e.value}',
        },
        _ => const {},
      },
    );
  }

  final String kind;
  final String? id;
  final String? path;
  final Map<String, String> params;

  Map<String, Object?> toJson() => {
    'kind': kind,
    'id': ?id,
    'path': ?path,
    if (params.isNotEmpty) 'params': params,
  };
}

/// One AMEER notification (history entry or push), contract
/// `ameer.notification/1` (PROPOSED, see `docs/NOTIFICATIONS_CONTRACT.md`).
///
/// Parsing is tolerant: only `id` and a title or body are required; unknown
/// fields are ignored and unknown enum values fall back to defaults, so the
/// backend can add services, types and destinations without an app update.
final class AmeerNotification {
  const AmeerNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.createdAt,
    this.type = 'general',
    this.category,
    this.priority = NotificationPriority.normal,
    this.status,
    this.resource,
    this.destination,
    this.readAt,
    this.expiresAt,
    this.recipientId,
    this.icon,
  });

  /// A history item or a decoded push payload. Null when it is not a usable
  /// notification (no id, or neither title nor body).
  static AmeerNotification? fromJson(
    Map<Object?, Object?> j, {
    DateTime? receivedAt,
  }) {
    final id = _str(j['id']);
    final title = _str(j['title']) ?? '';
    final body = _str(j['body']) ?? '';
    if (id == null || (title.isEmpty && body.isEmpty)) return null;
    return AmeerNotification(
      id: id,
      title: title,
      body: body,
      type: _str(j['type']) ?? 'general',
      category: _str(j['category']),
      priority: NotificationPriority.parse(j['priority']),
      status: NotificationStatus.fromJson(_maybeJson(j['status'])),
      resource: NotificationResource.fromJson(_maybeJson(j['resource'])),
      destination: NotificationDestination.fromJson(j['destination']),
      createdAt: _date(j['created_at']) ?? receivedAt ?? DateTime.now().toUtc(),
      readAt: _date(j['read_at']),
      expiresAt: _date(j['expires_at']),
      recipientId: _str(j['recipient_id']),
      icon: _str(j['icon']),
    );
  }

  /// An FCM message: the `data` map (string values), with the system
  /// notification's title/body as a fallback. The structured payload is
  /// either the JSON string `data.ameer_notification` or flat data keys.
  static AmeerNotification? fromPush({
    required Map<String, Object?> data,
    String? messageId,
    String? title,
    String? body,
    DateTime? sentAt,
  }) {
    final Map<Object?, Object?> j = switch (data['ameer_notification']) {
      final String s => {...?_tryDecode(s) as Map?},
      final Map<Object?, Object?> m => {...m},
      _ => {...data},
    };
    j['id'] ??= data['notification_id'] ?? messageId;
    if (_str(j['title']) == null) j['title'] = title;
    if (_str(j['body']) == null) j['body'] = body;
    return fromJson(j, receivedAt: sentAt);
  }

  final String id;
  final String title;
  final String body;

  /// Service-defined, dotted (e.g. `order.status_changed`). Opaque to the
  /// app except for display grouping.
  final String type;

  /// A coarse family for the icon (e.g. `order`, `chat`, `account`).
  final String? category;
  final NotificationPriority priority;
  final NotificationStatus? status;
  final NotificationResource? resource;
  final NotificationDestination? destination;
  final DateTime createdAt;
  final DateTime? readAt;

  /// After this the destination is no longer opened (details only).
  final DateTime? expiresAt;

  /// The AMEER user the push was sent to (push payloads only). A push for
  /// another account is dropped.
  final String? recipientId;

  /// A symbolic icon name from the app's fixed set; unknown names fall back
  /// to the [category] icon.
  final String? icon;

  bool get isRead => readAt != null;

  bool isExpired(DateTime now) =>
      expiresAt != null && !now.isBefore(expiresAt!);

  AmeerNotification copyWith({DateTime? readAt, bool clearRead = false}) =>
      AmeerNotification(
        id: id,
        title: title,
        body: body,
        createdAt: createdAt,
        type: type,
        category: category,
        priority: priority,
        status: status,
        resource: resource,
        destination: destination,
        readAt: clearRead ? null : (readAt ?? this.readAt),
        expiresAt: expiresAt,
        recipientId: recipientId,
        icon: icon,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'body': body,
    'type': type,
    'category': ?category,
    'priority': priority.name,
    'status': ?status?.toJson(),
    'resource': ?resource?.toJson(),
    'destination': ?destination?.toJson(),
    'created_at': createdAt.toUtc().toIso8601String(),
    'read_at': ?readAt?.toUtc().toIso8601String(),
    'expires_at': ?expiresAt?.toUtc().toIso8601String(),
    'recipient_id': ?recipientId,
    'icon': ?icon,
  };
}

String? _str(Object? v) => switch (v) {
  final String s when s.trim().isNotEmpty => s,
  final num n => '$n',
  _ => null,
};

DateTime? _date(Object? v) => switch (v) {
  final String s when int.tryParse(s) != null => _date(int.parse(s)),
  final String s => DateTime.tryParse(s)?.toUtc(),
  // Epoch milliseconds (FCM-style) or seconds.
  final int n => DateTime.fromMillisecondsSinceEpoch(
    n < 100000000000 ? n * 1000 : n,
    isUtc: true,
  ),
  _ => null,
};

Object? _tryDecode(String s) {
  try {
    return jsonDecode(s);
  } on FormatException {
    return null;
  }
}

/// FCM data values are strings; nested objects arrive as JSON text.
Object? _maybeJson(Object? v) =>
    v is String && v.trimLeft().startsWith('{') ? _tryDecode(v) : v;
