// DEVELOPMENT ONLY: reached from the Settings developer section, which is
// built only when ExampleConfig.devTools is on.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:star_sphere_core/star_sphere_core.dart';

/// Where the preview's SAMPLE documents live (app assets, no network).
const String previewAssetDir = 'assets/interactions_preview';

/// One SAMPLE document of the Interactions preview, with the envelope flags
/// the platform would add (`requires_tap`, `confirmation.voice`, expiry) and
/// the canned re-priced revision an `edit` returns. The app never computes
/// a price: the revision is a fixed document from the assets.
@immutable
final class PreviewSample {
  const PreviewSample({
    required this.id,
    required this.label,
    required this.document,
    this.revised,
    this.requiresTap = false,
    this.voice,
    this.ttl = const Duration(minutes: 15),
  });

  final String id;

  /// Developer-facing label (English only: a dev tool).
  final String label;

  /// The interaction/v1 document (JSON), as the platform would send it.
  final Map<String, Object?> document;

  /// The document of the superseding revision an `edit` returns (null:
  /// the same document again, with a new `payload_version`).
  final Map<String, Object?>? revised;
  final bool requiresTap;

  /// `confirmation.voice` (null: no `confirmation` member).
  final bool? voice;

  /// Lifetime of a presented revision (`expires_at` = now + ttl).
  final Duration ttl;

  /// `proposal`, `cards` or `form` (a standalone form is rendered without
  /// the controller: interaction/v1 never presents one on its own).
  String get kind =>
      document['kind'] is String ? document['kind']! as String : 'unknown';

  bool get isStandaloneForm => kind == 'form';
}

/// Loads the samples listed in `manifest.json` from [bundle].
Future<List<PreviewSample>> loadPreviewSamples([AssetBundle? bundle]) async {
  final b = bundle ?? rootBundle;
  Future<Map<String, Object?>> read(String name) async =>
      (jsonDecode(await b.loadString('$previewAssetDir/$name')) as Map)
          .cast<String, Object?>();
  final manifest = await read('manifest.json');
  final samples = <PreviewSample>[];
  for (final raw in manifest['samples']! as List) {
    final m = (raw as Map).cast<String, Object?>();
    final revised = m['revised'];
    final ttl = m['ttl_seconds'];
    samples.add(
      PreviewSample(
        id: m['id']! as String,
        label: m['label']! as String,
        document: await read(m['document']! as String),
        revised: revised is String ? await read(revised) : null,
        requiresTap: m['requires_tap'] == true,
        voice: m['voice'] is bool ? m['voice']! as bool : null,
        ttl: ttl is int ? Duration(seconds: ttl) : const Duration(minutes: 15),
      ),
    );
  }
  return samples;
}

/// Parses a sample's document with the SDK (never throws).
InteractionDocument parsePreviewDocument(PreviewSample sample) =>
    InteractionDocument.parse(sample.document);
