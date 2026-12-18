/// One WebRTC stats report, reduced to what the summaries read.
typedef StatsReport = ({String id, String type, Map<dynamic, dynamic> values});

/// What one peer connection's stats say about its ICE / DTLS path: the
/// gathered candidates, the candidate pairs and a diagnosis when it is not
/// connected. Pure: built from stats reports so it can be unit tested.
///
/// Addresses: remote (server) candidates always carry `address:port`, which
/// the backend needs. Local host addresses are never recorded (family
/// only). The local public address (srflx) is recorded only when
/// [recordAddresses] is true (debug builds).
final class IceReport {
  IceReport._(this.local, this.remote, this.pairs, this.transport);

  factory IceReport.from(
    List<StatsReport> reports, {
    bool recordAddresses = false,
  }) {
    final byId = {for (final r in reports) r.id: r.values};
    final local = <Map<String, Object?>>[];
    final remote = <Map<String, Object?>>[];
    final pairs = <Map<String, Object?>>[];
    Map<String, Object?> transport = const {};
    for (final r in reports) {
      final v = r.values;
      switch (r.type) {
        case 'local-candidate':
          local.add(_candidate(v, remote: false, addresses: recordAddresses));
        case 'remote-candidate':
          remote.add(_candidate(v, remote: true, addresses: true));
        case 'candidate-pair':
          final l = byId[v['localCandidateId']] ?? const {};
          final rc = byId[v['remoteCandidateId']] ?? const {};
          pairs.add({
            'local': '${l['candidateType']}/${_family(_addr(l))}',
            'remote':
                '${rc['candidateType']}/${rc['protocol']} '
                '${_addr(rc) ?? '?'}:${rc['port'] ?? '?'}',
            'state': v['state'],
            'nominated': v['nominated'],
            'requests_sent': _int(v['requestsSent']),
            'responses_received': _int(v['responsesReceived']),
            'bytes_sent': _int(v['bytesSent']),
            'bytes_received': _int(v['bytesReceived']),
          });
        case 'transport':
          transport = {
            'dtls': v['dtlsState'],
            'ice': v['iceState'],
            'selected': v['selectedCandidatePairId'] != null,
            'tx_packets': _int(v['packetsSent']),
            'rx_packets': _int(v['packetsReceived']),
          };
      }
    }
    pairs.sort(
      (a, b) => (b['requests_sent'] as int? ?? 0).compareTo(
        a['requests_sent'] as int? ?? 0,
      ),
    );
    return IceReport._(
      local,
      remote,
      pairs.length > 10 ? pairs.sublist(0, 10) : pairs,
      transport,
    );
  }

  final List<Map<String, Object?>> local;
  final List<Map<String, Object?>> remote;
  final List<Map<String, Object?>> pairs;
  final Map<String, Object?> transport;

  /// Public address(es) seen by the STUN server (local srflx candidates);
  /// empty unless addresses are recorded.
  List<String> get publicAddresses => [
    for (final c in local)
      if (c['type'] == 'srflx' && c['address'] != null) c['address']! as String,
  ];

  /// Changes when the candidate sets change (not the counters).
  String get candidateKey => '${local.map(_key)}|${remote.map(_key)}';

  /// Changes when a pair's state or nomination changes.
  String get pairKey => [
    for (final p in pairs) '${p['remote']}:${p['state']}:${p['nominated']}',
  ].join(',');

  /// Why the path is not carrying media, from what the stats show. Null
  /// when a pair succeeded and DTLS is connected.
  String? get diagnosis {
    final succeeded = pairs.any((p) => p['state'] == 'succeeded');
    final dtls = transport['dtls'];
    if (succeeded && (dtls == null || dtls == 'connected')) return null;
    if (local.isEmpty) return 'no_local_candidates';
    if (remote.isEmpty) return 'no_remote_candidates';
    if (pairs.isEmpty) return 'no_candidate_pairs';
    final requests = pairs.fold<int>(
      0,
      (n, p) => n + (p['requests_sent'] as int? ?? 0),
    );
    final responses = pairs.fold<int>(
      0,
      (n, p) => n + (p['responses_received'] as int? ?? 0),
    );
    if (requests == 0) return 'no_connectivity_checks_sent';
    if (responses == 0) return 'no_stun_responses';
    if (!succeeded) return 'checks_answered_but_no_pair_succeeded';
    return 'dtls_$dtls';
  }

  /// Diagnostics records hold JSON scalars only: lists become `; `-joined
  /// text, each item `key=value` pairs.
  Map<String, Object?> candidatesRecord(String pc) => {
    'pc': pc,
    'local_count': local.length,
    'local': _join(local),
    'remote_count': remote.length,
    'remote': _join(remote),
    if (publicAddresses.isNotEmpty) 'public_ip': publicAddresses.join(', '),
  };

  Map<String, Object?> pairsRecord(String pc) => {
    'pc': pc,
    ...transport,
    'pair_count': pairs.length,
    'pairs': _join(pairs),
    'diagnosis': diagnosis,
  };

  static String _join(List<Map<String, Object?>> items) => [
    for (final m in items)
      [
        for (final e in m.entries)
          if (e.value != null) '${e.key}=${e.value}',
      ].join(' '),
  ].join('; ');

  static Map<String, Object?> _candidate(
    Map<dynamic, dynamic> v, {
    required bool remote,
    required bool addresses,
  }) {
    final type = v['candidateType'];
    final address = _addr(v);
    // Host addresses of the phone are private: family only.
    final keep = remote || (addresses && type != 'host');
    return {
      'type': type,
      'protocol': v['protocol'],
      'family': _family(address),
      if (!remote) 'network': v['networkType'],
      if (_isLoopback(address)) 'loopback': true,
      if (v['tcpType'] != null) 'tcp_type': v['tcpType'],
      if (v['relayProtocol'] != null) 'relay_protocol': v['relayProtocol'],
      if (keep && address != null) 'address': address,
      if (keep && v['port'] != null) 'port': v['port'],
    };
  }

  static String _key(Map<String, Object?> c) =>
      '${c['type']}/${c['protocol']}/${c['family']}/${c['loopback']}/'
      '${c['address']}';

  static bool _isLoopback(String? a) =>
      a != null && (a.startsWith('127.') || a == '::1');

  static String? _addr(Map<dynamic, dynamic> v) {
    final a = v['address'] ?? v['ip'];
    return a is String && a.isNotEmpty ? a : null;
  }

  static String _family(String? address) {
    if (address == null) return '?';
    if (address.endsWith('.local')) return 'mdns';
    return address.contains(':') ? 'ipv6' : 'ipv4';
  }

  static int? _int(Object? v) => v is num ? v.toInt() : null;
}
