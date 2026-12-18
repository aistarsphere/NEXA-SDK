import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ix_kit.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

// Design "Dish search · Local filter" (SDK, no contract change): narrows the
// items already loaded in a cards document. Nothing is ever sent: a new
// query still goes through the assistant. Generic: it reads the item's own
// texts only, with no tool, domain or synonym knowledge.

/// Arabic letter variants folded to one form (Persian / Kurdish letters
/// used in Iraqi spelling, taa marbuta, alef maqsura and the hamza forms).
const Map<int, String> _fold = {
  0x067E: 'ب', // پ
  0x0686: 'ج', // چ
  0x06A4: 'ف', // ڤ
  0x06AF: 'ك', // گ
  0x06A9: 'ك', // ک (keheh)
  0x06CC: 'ي', // ی (Farsi yeh)
  0x0629: 'ه', // ة
  0x0649: 'ي', // ى
  0x0623: 'ا', // أ
  0x0625: 'ا', // إ
  0x0622: 'ا', // آ
  0x0671: 'ا', // ٱ
  0x0624: 'و', // ؤ
  0x0626: 'ي', // ئ
};

bool _dropped(int c) =>
    c == 0x0640 || // tatweel
    (c >= 0x064B && c <= 0x065F) || // tashkeel
    c == 0x0670 || // superscript alef
    (c >= 0x06D6 && c <= 0x06ED) || // Quranic marks
    c == 0x200C || // ZWNJ
    c == 0x200D || // ZWJ
    c == 0x200E || // LRM
    c == 0x200F; // RLM

/// [text] folded for matching: Arabic variants to one letter (پ→ب, چ→ج,
/// ڤ→ف, گ→ك, ة→ه, ى→ي, أ/إ/آ→ا, ؤ→و, ئ→ي), tashkeel, tatweel and
/// direction marks removed, Latin lower-cased, runs of spaces collapsed.
String starSphereNormalizeForSearch(String text) {
  final out = StringBuffer();
  var space = false;
  for (final c in text.toLowerCase().runes) {
    if (_dropped(c)) continue;
    final ch = _fold[c] ?? String.fromCharCode(c);
    final isSpace = ch.trim().isEmpty;
    if (isSpace) {
      if (!space && out.isNotEmpty) out.write(' ');
      space = true;
      continue;
    }
    space = false;
    out.write(ch);
  }
  return out.toString().trimRight();
}

Iterable<String> _texts(LText? t) => t == null ? const [] : t.entries.values;

/// Whether [item] matches [query] (any language the provider sent): every
/// word of the query appears in the title, subtitle, badges or facts.
bool starSphereCardItemMatches(InteractionCardItem item, String query) {
  final words = starSphereNormalizeForSearch(
    query,
  ).split(' ').where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return true;
  final hay = starSphereNormalizeForSearch(
    [
      ..._texts(item.title),
      ..._texts(item.subtitle),
      for (final b in item.badges) ..._texts(b),
      for (final f in item.facts) ...[..._texts(f.label), ..._texts(f.value)],
    ].join(' '),
  );
  return words.every(hay.contains);
}

/// The minimum item count for which a Sheet shows the filter field.
const int starSphereLocalFilterMinItems = 6;

/// Hosts the local filter's query for one surface: the field (under the
/// header) and the matching items (the body) read the same query. The
/// query is cleared when the filter is disabled (back to Peek, another
/// interaction).
class StarSphereLocalFilterHost extends StatefulWidget {
  const StarSphereLocalFilterHost({
    required this.enabled,
    required this.builder,
    super.key,
  });

  /// Whether the field is offered now (a Sheet of a long enough list).
  final bool enabled;

  /// Builds the surface; `query` is empty when nothing filters.
  final Widget Function(
    BuildContext context,
    String query,
    TextEditingController controller,
    FocusNode focusNode,
  )
  builder;

  @override
  State<StarSphereLocalFilterHost> createState() =>
      _StarSphereLocalFilterHostState();
}

class _StarSphereLocalFilterHostState extends State<StarSphereLocalFilterHost> {
  final _controller = TextEditingController();
  // Its own node: typing here never counts as typing in the composer.
  final _focus = FocusNode(debugLabel: 'ix_filter');

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void didUpdateWidget(StarSphereLocalFilterHost old) {
    super.didUpdateWidget(old);
    if (!widget.enabled && old.enabled) {
      _controller.clear();
      _focus.unfocus();
    }
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_changed)
      ..dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    widget.enabled ? _controller.text.trim() : '',
    _controller,
    _focus,
  );
}

/// The filter field with its "Matches: …" helper (design "Show all
/// sheet": "Search in results", a 48 px `--sf2` pill with the search
/// icon; ✕ clears it).
class StarSphereLocalFilterField extends StatelessWidget {
  const StarSphereLocalFilterField({
    required this.controller,
    required this.focusNode,
    required this.matches,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// Titles of the matching items (shown as the helper while a query is
  /// typed).
  final List<String> matches;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final query = controller.text.trim();
    final text = starSphereIxText(context, 14.5, FontWeight.w400, skin.ink);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(
              color: skin.surface2,
              borderRadius: BorderRadius.circular(24),
            ),
            padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 18, color: skin.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const Key('ix_filter_field'),
                    controller: controller,
                    focusNode: focusNode,
                    textInputAction: TextInputAction.search,
                    style: text,
                    cursorColor: skin.accent,
                    decoration: InputDecoration(
                      hintText: l10n.ixFilterHint,
                      hintStyle: text.copyWith(color: skin.muted),
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
                ),
                if (query.isNotEmpty)
                  IconButton(
                    key: const Key('ix_filter_clear'),
                    tooltip: l10n.ixFilterClear,
                    color: skin.muted,
                    onPressed: controller.clear,
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
              ],
            ),
          ),
          if (query.isNotEmpty && matches.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 6, start: 4),
              child: StarSphereBidiText(
                l10n.ixFilterMatches(matches.take(4).join(' · ')),
                key: const Key('ix_filter_matches'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: starSphereIxText(
                  context,
                  12,
                  FontWeight.w400,
                  skin.muted,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// No item matches the local filter (design "Empty search"): it names the
/// query (15 / 700, centred) and offers one way out, "Clear search" (a
/// 44 px secondary pill). [titleKey] keys the sentence.
class StarSphereIxEmptySearch extends StatelessWidget {
  const StarSphereIxEmptySearch({
    required this.query,
    required this.onClear,
    this.titleKey = const Key('ix_filter_empty'),
    super.key,
  });

  final String query;
  final VoidCallback onClear;
  final Key titleKey;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    return Semantics(
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          StarSphereBidiText(
            l10n.ixFilterEmpty(query),
            key: titleKey,
            textAlign: TextAlign.center,
            style: starSphereIxText(context, 15, FontWeight.w700, skin.ink),
          ),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('ix_filter_empty_clear'),
            style: starSphereIxSecondaryStyle(context, footer: false).copyWith(
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 16),
              ),
              textStyle: WidgetStatePropertyAll(
                starSphereIxText(context, 14, FontWeight.w700, skin.ink),
              ),
            ),
            onPressed: onClear,
            child: Text(l10n.ixFilterClear),
          ),
        ],
      ),
    );
  }
}
