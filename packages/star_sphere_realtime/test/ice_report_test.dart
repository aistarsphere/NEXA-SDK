import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_realtime/src/ice_report.dart';

StatsReport r(String id, String type, Map<String, Object?> v) =>
    (id: id, type: type, values: v);

final hostLocal = r('L1', 'local-candidate', {
  'candidateType': 'host',
  'protocol': 'udp',
  'address': '192.168.1.20',
  'port': 50000,
  'networkType': 'wifi',
});
final srflxLocal = r('L2', 'local-candidate', {
  'candidateType': 'srflx',
  'protocol': 'udp',
  'address': '203.0.113.7',
  'port': 40000,
  'networkType': 'wifi',
});
final serverHost = r('R1', 'remote-candidate', {
  'candidateType': 'host',
  'protocol': 'udp',
  'address': '198.51.100.5',
  'port': 7882,
});

StatsReport pair({
  String state = 'in-progress',
  int requests = 0,
  int responses = 0,
}) => r('P1', 'candidate-pair', {
  'localCandidateId': 'L2',
  'remoteCandidateId': 'R1',
  'state': state,
  'nominated': state == 'succeeded',
  'requestsSent': requests,
  'responsesReceived': responses,
  'bytesSent': 0,
  'bytesReceived': 0,
});

void main() {
  test('the server has sent no candidates', () {
    final ice = IceReport.from([hostLocal, srflxLocal]);
    expect(ice.diagnosis, 'no_remote_candidates');
  });

  test('checks sent but never answered', () {
    final ice = IceReport.from([
      hostLocal,
      srflxLocal,
      serverHost,
      pair(requests: 12),
    ]);
    expect(ice.diagnosis, 'no_stun_responses');
    expect(ice.pairs.single['remote'], 'host/udp 198.51.100.5:7882');
    expect(ice.pairs.single['requests_sent'], 12);
  });

  test('connected: no diagnosis', () {
    final ice = IceReport.from([
      srflxLocal,
      serverHost,
      pair(state: 'succeeded', requests: 3, responses: 3),
      r('T', 'transport', {
        'dtlsState': 'connected',
        'selectedCandidatePairId': 'P1',
        'packetsSent': 40,
      }),
    ]);
    expect(ice.diagnosis, isNull);
    expect(ice.transport['tx_packets'], 40);
  });

  test('ICE ok but DTLS not connected', () {
    final ice = IceReport.from([
      srflxLocal,
      serverHost,
      pair(state: 'succeeded', requests: 3, responses: 3),
      r('T', 'transport', {'dtlsState': 'connecting'}),
    ]);
    expect(ice.diagnosis, 'dtls_connecting');
  });

  test('the phone host address is never recorded; its public address only '
      'with the flag; server addresses always', () {
    final reports = [hostLocal, srflxLocal, serverHost];
    final off = IceReport.from(reports).candidatesRecord('pub');
    expect(off.toString(), isNot(contains('192.168.1.20')));
    expect(off.toString(), isNot(contains('203.0.113.7')));
    expect(off.toString(), contains('198.51.100.5'));
    expect(off.containsKey('public_ip'), isFalse);

    final on = IceReport.from(
      reports,
      recordAddresses: true,
    ).candidatesRecord('pub');
    expect(on.toString(), isNot(contains('192.168.1.20')));
    expect(on['public_ip'], '203.0.113.7');
    expect(on['local'], contains('family=ipv4'));
    // Records hold scalars only.
    for (final v in on.values) {
      expect(v is String || v is num || v is bool || v == null, isTrue);
    }
  });

  test('loopback candidates are flagged without their address', () {
    final ice = IceReport.from([
      r('L9', 'local-candidate', {
        'candidateType': 'host',
        'protocol': 'tcp',
        'address': '127.0.0.1',
        'port': 9,
        'tcpType': 'active',
      }),
    ]);
    final rec = ice.candidatesRecord('pub')['local']! as String;
    expect(rec, contains('loopback=true'));
    expect(rec, contains('tcp_type=active'));
    expect(rec, isNot(contains('127.0.0.1')));
  });
}
