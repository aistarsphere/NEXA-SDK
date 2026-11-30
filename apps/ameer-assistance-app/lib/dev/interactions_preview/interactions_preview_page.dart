// DEVELOPMENT ONLY: pushed from the Settings developer section, which is
// built only when ExampleConfig.devTools is on. Never in the user flow.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nexa_example/dev/interactions_preview/preview_platform.dart';
import 'package:nexa_example/dev/interactions_preview/preview_samples.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// Interactions preview: renders SAMPLE interaction/v1 documents (the
/// vendored contract fixtures and two AMEER-shaped sandbox samples) through
/// the SDK's real [StarSphereInteractionController] and widgets, backed by
/// a local [PreviewInteractionPlatform]. It takes no client and has no
/// route to any server: nothing leaves the device.
class InteractionsPreviewPage extends StatefulWidget {
  const InteractionsPreviewPage({
    this.latency = const Duration(milliseconds: 600),
    this.step = const Duration(milliseconds: 1200),
    this.samples,
    this.platform,
    super.key,
  });

  /// Simulated answer latency and lifecycle step (zero in tests).
  final Duration latency;
  final Duration step;

  /// Preloaded samples (tests); null loads them from the app assets.
  final List<PreviewSample>? samples;

  /// The local platform to use (tests); null creates one. Either way it is
  /// local: the page has no way to reach a server.
  @visibleForTesting
  final PreviewInteractionPlatform? platform;

  @override
  State<InteractionsPreviewPage> createState() =>
      _InteractionsPreviewPageState();
}

/// Every interaction capability, as a session granted all renderers.
const Set<String> _granted = {
  InteractionCapabilities.base,
  InteractionCapabilities.proposal,
  InteractionCapabilities.form,
  InteractionCapabilities.cards,
};

class _InteractionsPreviewPageState extends State<InteractionsPreviewPage> {
  late final PreviewInteractionPlatform _platform =
      widget.platform ??
      PreviewInteractionPlatform(latency: widget.latency, step: widget.step);
  late final StarSphereInteractionController _controller =
      StarSphereInteractionController(api: _platform);

  List<PreviewSample>? _samples;
  Object? _loadError;
  String _lang = 'en';

  /// Standalone forms shown (interaction/v1 never presents one alone, so
  /// they are rendered directly, outside the controller).
  final List<PreviewSample> _forms = [];

  @override
  void initState() {
    super.initState();
    _platform.emit = _controller.ingest;
    _attach();
    final given = widget.samples;
    if (given != null) {
      _samples = given;
    } else {
      loadPreviewSamples().then(
        (s) {
          if (mounted) setState(() => _samples = s);
        },
        onError: (Object e) {
          if (mounted) setState(() => _loadError = e);
        },
      );
    }
  }

  void _attach() {
    // Restores nothing: the local platform starts empty.
    unawaited(
      _controller.attachSession(_platform.sessionId, grantedTokens: _granted),
    );
  }

  @override
  void dispose() {
    _platform.emit = null;
    _controller.dispose();
    _platform.dispose();
    super.dispose();
  }

  void _add(PreviewSample s) {
    if (s.isStandaloneForm) {
      setState(() => _forms.add(s));
    } else {
      _platform.present(s);
    }
  }

  void _clear() {
    setState(_forms.clear);
    _platform.clear();
    _controller.reset();
    _attach();
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final samples = _samples;
    return Scaffold(
      appBar: AppBar(title: const Text('Interactions preview (dev)')),
      body: ListView(
        key: const Key('ix_preview_list'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Container(
            key: const Key('ix_preview_banner'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.tertiaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'PREVIEW · SAMPLE sandbox data. A local fake platform answers: '
              'nothing is sent to any server, nothing is ordered or charged.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onTertiaryContainer,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Text('Language'),
              const SizedBox(width: 12),
              SegmentedButton<String>(
                key: const Key('ix_preview_lang'),
                segments: const [
                  ButtonSegment(
                    value: 'en',
                    label: Text('EN', key: Key('ix_preview_lang_en')),
                  ),
                  ButtonSegment(
                    value: 'ar',
                    label: Text('عربي', key: Key('ix_preview_lang_ar')),
                  ),
                ],
                selected: {_lang},
                onSelectionChanged: (v) => setState(() => _lang = v.first),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder(
            valueListenable: _platform.fault,
            builder: (context, fault, _) => Row(
              children: [
                const Text('Next answer'),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButton<PreviewFault>(
                    key: const Key('ix_preview_fault'),
                    isExpanded: true,
                    value: fault,
                    items: [
                      for (final f in PreviewFault.values)
                        DropdownMenuItem(
                          value: f,
                          child: Text(
                            f.label,
                            key: Key('ix_preview_fault_${f.name}'),
                          ),
                        ),
                    ],
                    onChanged: (f) => _platform.fault.value = f ?? fault,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (_loadError != null)
            Text('Samples failed to load: $_loadError')
          else if (samples == null)
            const LinearProgressIndicator()
          else
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final s in samples)
                  ActionChip(
                    key: Key('ix_preview_add_${s.id}'),
                    avatar: const Icon(Icons.add_rounded, size: 18),
                    label: Text(s.label),
                    onPressed: () => _add(s),
                  ),
                ActionChip(
                  key: const Key('ix_preview_chat_layout'),
                  avatar: const Icon(Icons.chat_bubble_outline, size: 18),
                  label: const Text('Chat layout'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _ChatLayoutPreview(
                        controller: _controller,
                        lang: _lang,
                      ),
                    ),
                  ),
                ),
                ActionChip(
                  key: const Key('ix_preview_clear'),
                  avatar: const Icon(Icons.clear_all_rounded, size: 18),
                  label: const Text('Clear'),
                  onPressed: _clear,
                ),
              ],
            ),
          const Divider(height: 24),
          // The SDK's widgets in the chosen language (and direction).
          Localizations.override(
            context: context,
            locale: Locale(_lang),
            child: Builder(
              builder: (context) => StarSphereInteractionTheme(
                style: const StarSphereInteractionStyle(
                  imageBuilder: _noNetworkImage,
                ),
                child: Column(
                  key: const Key('ix_preview_surface'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, s) in _forms.indexed) ...[
                      _StandaloneForm(
                        key: Key('ix_preview_form_$i'),
                        sample: s,
                        onSubmit: (values) => _snack(
                          'Preview: form submitted locally '
                          '(${values.length} fields, not sent).',
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    StarSphereInteractionList(
                      controller: _controller,
                      onOpenUrl: (uri) => _snack(
                        'Preview: would open ${uri.host} (not opened).',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Divider(height: 24),
          Text('Local platform log', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          ValueListenableBuilder(
            valueListenable: _platform.log,
            builder: (context, lines, _) => Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                lines.isEmpty ? '(empty)' : lines.reversed.take(12).join('\n'),
                key: const Key('ix_preview_log'),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The preview never loads a remote image (its samples carry none): any
/// image slot renders as a local placeholder box.
Widget _noNetworkImage(
  BuildContext context,
  InteractionImage image, {
  required double? width,
  required double? height,
}) => Container(
  width: width,
  height: height ?? 48,
  color: Theme.of(context).colorScheme.surfaceContainerHigh,
  alignment: Alignment.center,
  child: const Icon(Icons.image_not_supported_outlined),
);

class _StandaloneForm extends StatelessWidget {
  const _StandaloneForm({
    required this.sample,
    required this.onSubmit,
    super.key,
  });

  final PreviewSample sample;
  final ValueChanged<Map<String, Object?>> onSubmit;

  @override
  Widget build(BuildContext context) {
    final doc = parsePreviewDocument(sample);
    if (doc is! FormDocument) return Text('Not a form: ${sample.id}');
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: StarSphereInteractionForm(form: doc, onSubmit: onSubmit),
      ),
    );
  }
}

/// The same interactions in the SDK's chat layout: history chips, the
/// docked Peek / pill above a composer stand-in, and Sheet / Focus drawn
/// over it by [StarSphereInteractionHost] (the code path `NexaChatView`
/// uses). Still the local fake platform: nothing is sent anywhere.
class _ChatLayoutPreview extends StatefulWidget {
  const _ChatLayoutPreview({required this.controller, required this.lang});

  final StarSphereInteractionController controller;
  final String lang;

  @override
  State<_ChatLayoutPreview> createState() => _ChatLayoutPreviewState();
}

class _ChatLayoutPreviewState extends State<_ChatLayoutPreview> {
  late final StarSphereActiveInteractionController _active =
      StarSphereActiveInteractionController(widget.controller);

  @override
  void dispose() {
    _active.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Localizations.override(
      context: context,
      locale: Locale(widget.lang),
      child: Directionality(
        textDirection: widget.lang == 'ar'
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: Scaffold(
          appBar: AppBar(title: const Text('Chat layout (dev preview)')),
          body: StarSphereInteractionTheme(
            style: const StarSphereInteractionStyle(
              imageBuilder: _noNetworkImage,
            ),
            child: LayoutBuilder(
              builder: (context, box) => StarSphereInteractionHost(
                active: _active,
                dockedHeight: box.maxHeight - 72,
                overlayHeight: box.maxHeight,
                builder: (context, docked) => Column(
                  children: [
                    Expanded(
                      child: ListenableBuilder(
                        listenable: widget.controller,
                        builder: (context, _) => ListView(
                          key: const Key('ix_preview_history'),
                          padding: const EdgeInsets.all(16),
                          children: [
                            Text(
                              'PREVIEW · SAMPLE data, local platform only.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            for (final e in widget.controller.interactions)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: StarSphereInteractionReference(
                                  active: _active,
                                  interactionId: e.id,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    ?docked,
                    Container(
                      key: const Key('ix_preview_composer'),
                      height: 56,
                      margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(28),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
