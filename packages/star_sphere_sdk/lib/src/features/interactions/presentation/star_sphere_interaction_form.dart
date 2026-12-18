import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ix_kit.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// An interaction/v1 form (handoff §5.2): its fields in order, pre-filled
/// from `default` (or from [initialValues], the user's last submitted
/// values after a refusal), validated locally with the platform's rules
/// for instant feedback, and submitted as `{fieldId: value}`.
///
/// Values follow the contract: numbers and money amounts are strings,
/// quantities integers, dates `YYYY-MM-DD`, times `HH:MM`, date-times UTC
/// `…Z`. `read_only` fields are shown and never sent.
class StarSphereInteractionForm extends StatefulWidget {
  const StarSphereInteractionForm({
    required this.form,
    this.onSubmit,
    this.initialValues,
    this.issues = const [],
    this.fieldErrors = const [],
    this.enabled = true,
    this.busy = false,
    this.onUnsentChanged,
    this.revisionKey,
    this.submitFallbackLabel,
    this.submitIcon,
    this.submitPrimary = false,
    this.secondary,
    this.readOnlySummary = false,
    this.pinFooter = false,
    super.key,
  });

  /// Draw the values as label / value rows, nothing editable and nothing
  /// to send (design "Forms", in a call: view only). Off by default: a
  /// disabled form (offline, sent, closed) keeps its fields.
  final bool readOnlySummary;

  /// A standalone form in a sheet or the call panel: the fields scroll and
  /// the footer stays pinned under them (needs a bounded height).
  final bool pinFooter;

  /// The submit button's label when the form has no `submit_label`
  /// (default: "Update", a review's edit). A standalone form says "Send".
  final String? submitFallbackLabel;

  /// The submit button's icon (default: the review's "update" icon).
  final IconData? submitIcon;

  /// The submit button is always the primary (filled) one: a standalone
  /// form (Draft 9), whose only step is to send. Default: filled only
  /// while changes are unsent (a review's edit).
  final bool submitPrimary;

  /// Shown before the submit button on its line (a standalone form's
  /// "Cancel").
  final Widget? secondary;

  /// Identifies what the platform presented (revision + payload version).
  /// When it changes, the values shown become the new "sent" baseline; a
  /// plain re-read of the same revision does not reset it.
  final String? revisionKey;

  final FormDocument form;

  /// Whether the user changed values that were not submitted yet (a review
  /// keeps Confirm unavailable meanwhile: it would approve the old values).
  final ValueChanged<bool>? onUnsentChanged;

  /// Called with the values when the user submits and the local check
  /// passes. Null: no submit button (read-only display).
  final ValueChanged<Map<String, Object?>>? onSubmit;

  /// Values to show instead of the defaults (kept after `invalid_values`).
  final Map<String, Object?>? initialValues;

  /// Field issues from the platform (`invalid_values`) or the controller.
  final List<InteractionIssue> issues;

  /// The provider's verdict on the last edit (`field_errors`).
  final List<InteractionFieldError> fieldErrors;

  /// False: every field and the button are disabled.
  final bool enabled;

  /// An edit is on its way: the button shows progress.
  final bool busy;

  @override
  State<StarSphereInteractionForm> createState() =>
      _StarSphereInteractionFormState();
}

class _StarSphereInteractionFormState extends State<StarSphereInteractionForm> {
  late final Map<String, Object?> _values = _initial();
  final Map<String, TextEditingController> _text = {};

  /// Paths the user changed since the external issues arrived.
  final Set<String> _dirty = {};

  /// Local issues to show (touched fields, or all after a submit).
  List<InteractionIssue> _local = const [];
  bool _submitted = false;
  bool _unsent = false;

  /// The values as the platform last presented them. "Unsent" means the
  /// form differs from them: it stays so after a submit until a revision
  /// with the new values arrives (a failed or refused edit keeps it), and
  /// clears if the user puts the values back.
  late String _baseline;

  /// Each top-level field's presented value (wire form), for the "Edited"
  /// pill on the fields the user changed and has not sent yet.
  Map<String, Object?> _baselineFields = const {};

  Map<String, Object?> _fieldValues() => {
    for (final f in widget.form.fields)
      if (!f.readOnly) f.id: _wire(f, _values[f.id]),
  };

  static String _print(Object? v) {
    try {
      return jsonEncode(v);
    } on Object {
      return '$v';
    }
  }

  /// [field] differs from what the platform presented.
  bool _edited(InteractionField field) =>
      _baselineFields.containsKey(field.id) &&
      _print(_wire(field, _values[field.id])) !=
          _print(_baselineFields[field.id]);

  String _fingerprint() {
    try {
      return jsonEncode(_payload());
    } on Object {
      return _payload().toString();
    }
  }

  void _syncUnsent() {
    final v = _fingerprint() != _baseline;
    if (_unsent == v) return;
    _unsent = v;
    widget.onUnsentChanged?.call(v);
  }

  @override
  void initState() {
    super.initState();
    _baseline = _fingerprint();
    _baselineFields = _fieldValues();
  }

  @override
  void didUpdateWidget(StarSphereInteractionForm old) {
    super.didUpdateWidget(old);
    if (!identical(old.issues, widget.issues) ||
        !identical(old.fieldErrors, widget.fieldErrors)) {
      _dirty.clear();
    }
    // A new revision of the same review: what it presents is the new
    // baseline (an accepted edit makes the form "sent").
    // (Not on `initialValues`: they also carry the values of a failed or
    // refused edit, which were never applied.)
    if (old.revisionKey != widget.revisionKey) {
      _baseline = _fingerprint();
      _baselineFields = _fieldValues();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncUnsent();
      });
    }
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, Object?> _initial() {
    final given = widget.initialValues;
    return {
      for (final f in widget.form.fields)
        f.id: given != null && given.containsKey(f.id) && !f.readOnly
            ? _copy(given[f.id])
            : _defaultOf(f),
    };
  }

  static Object? _copy(Object? v) => switch (v) {
    final Map<Object?, Object?> m => {
      for (final e in m.entries) '${e.key}': _copy(e.value),
    },
    final List<Object?> l => [...l],
    _ => v,
  };

  static Object? _defaultOf(InteractionField f) => switch (f) {
    InteractionCompositeField(:final fields) => {
      for (final s in fields) s.id: ?_defaultOf(s),
      ..._mapOf(f.defaultValue),
    },
    InteractionToggleField() => f.defaultValue is bool ? f.defaultValue : false,
    InteractionMultiChoiceField() =>
      f.defaultValue is List ? [...f.defaultValue! as List] : <Object?>[],
    InteractionMoneyField() =>
      f.defaultValue is Map ? (f.defaultValue! as Map)['amount'] : null,
    _ => _copy(f.defaultValue),
  };

  static Map<String, Object?> _mapOf(Object? v) =>
      v is Map ? {for (final e in v.entries) '${e.key}': e.value} : const {};

  // ----------------------------------------------------------- payload

  /// The answer values: read-only and empty fields left out.
  Map<String, Object?> _payload() {
    final out = <String, Object?>{};
    for (final f in widget.form.fields) {
      if (f.readOnly) continue;
      final v = _wire(f, _values[f.id]);
      if (v != null) out[f.id] = v;
    }
    return out;
  }

  static Object? _wire(InteractionField f, Object? v) {
    switch (f) {
      case InteractionCompositeField(:final fields):
        final m = v is Map ? v : const <String, Object?>{};
        final sub = <String, Object?>{};
        for (final s in fields) {
          if (s.readOnly) continue;
          final w = _wire(s, m[s.id]);
          if (w != null) sub[s.id] = w;
        }
        return sub.isEmpty ? null : sub;
      case InteractionTextField():
        return v is String && v.isNotEmpty ? v : null;
      case InteractionNumberField():
        return _decimal(v);
      case InteractionMoneyField(:final currency):
        final a = _decimal(v);
        return a == null ? null : {'amount': a, 'currency': currency};
      case InteractionMultiChoiceField():
        return v is List && v.isNotEmpty ? [...v] : null;
      default:
        return v;
    }
  }

  /// A typed number as a Decimal string (`4.` → `4`, `05` → `5`).
  static String? _decimal(Object? v) {
    if (v is! String) return null;
    var s = v.trim();
    if (s.isEmpty || s == '-' || s == '.') return null;
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
    if (s.startsWith('.')) s = '0$s';
    if (s.startsWith('-.')) s = '-0${s.substring(1)}';
    final neg = s.startsWith('-');
    var body = neg ? s.substring(1) : s;
    while (body.length > 1 && body.startsWith('0') && body[1] != '.') {
      body = body.substring(1);
    }
    return '${neg ? '-' : ''}$body';
  }

  void _set(String path, Object? value) {
    setState(() {
      final parts = path.split('.');
      if (parts.length == 1) {
        _values[path] = value;
      } else {
        final m = Map<String, Object?>.of(_mapOf(_values[parts[0]]));
        m[parts[1]] = value;
        _values[parts[0]] = m;
      }
      _dirty.add(path);
      _local = _check(touchedOnly: !_submitted);
    });
    _syncUnsent();
  }

  List<InteractionIssue> _check({required bool touchedOnly}) {
    final all = widget.form.validate(_payload());
    if (!touchedOnly) return all;
    return [
      for (final i in all)
        if (_dirty.contains(i.field) && i.code != 'required') i,
    ];
  }

  void _submit() {
    final issues = _check(touchedOnly: false);
    setState(() {
      _submitted = true;
      _local = issues;
      _dirty.clear();
    });
    if (issues.isEmpty) widget.onSubmit?.call(_payload());
  }

  /// What to show under [path]: the provider's message, else the local or
  /// platform issue.
  String? _issueFor(String path, NexaLocalizations l10n, String loc) {
    if (!_dirty.contains(path)) {
      for (final e in widget.fieldErrors) {
        if (e.field == path) {
          final m = e.message.pick(loc);
          return m.isEmpty ? starSphereIssueText(l10n, e.code) : m;
        }
      }
      for (final i in widget.issues) {
        if (i.field == path) return starSphereIssueText(l10n, i.code);
      }
    }
    for (final i in _local) {
      if (i.field == path) return starSphereIssueText(l10n, i.code);
    }
    return null;
  }

  // ------------------------------------------------------------- build

  /// A platform or provider issue is shown on a field the user has not
  /// changed since.
  bool get _externalShown =>
      widget.fieldErrors.any((e) => !_dirty.contains(e.field)) ||
      widget.issues.any((i) => !_dirty.contains(i.field));

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final l10n = NexaLocalizations.of(context);
    final loc = starSphereInteractionLocale(context);
    final f = widget.form;
    final enabled = widget.enabled && !widget.busy;
    final submitLabel =
        f.submitLabel?.pick(loc) ?? widget.submitFallbackLabel ?? l10n.ixUpdate;
    // Design "Forms": the footer says what to fix while a field is marked.
    final showNote = (_submitted && _local.isNotEmpty) || _externalShown;
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 15;
    final header = <Widget>[
      // Design "Form" header: icon tile, title, the description under it.
      // (A review's form sits inside the review card: a plain title.)
      if (f.title != null && !widget.submitPrimary)
        StarSphereBidiText(
          f.title!.pick(loc),
          style: starSphereIxText(context, 14, FontWeight.w700, skin.ink),
        ),
      if (f.title != null && widget.submitPrimary)
        StarSphereCardHeader(
          icon: Icons.edit_outlined,
          title: f.title!.pick(loc),
          subtitle: f.description?.pick(loc),
          subtitleMaxLines: 3,
        )
      else if (f.description != null)
        StarSphereBidiText(
          f.description!.pick(loc),
          style: starSphereIxText(context, 12.5, FontWeight.w400, skin.muted),
        ),
    ];

    if (widget.readOnlySummary) {
      final rows = [
        for (final field in f.fields)
          ..._summaryRows(context, field, field.id, _values[field.id]),
      ];
      return Column(
        key: const Key('ix_form'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ...header,
          if (header.isNotEmpty && rows.isNotEmpty) const SizedBox(height: 6),
          for (final (i, r) in rows.indexed)
            KeyedSubtree(
              key: Key('ix_field_${r.$1}'),
              child: StarSphereIxFactRow(
                label: r.$2,
                divider: i < rows.length - 1,
                value: StarSphereBidiText(r.$3),
              ),
            ),
        ],
      );
    }

    Widget submit({required bool primary, required bool footer}) =>
        FilledButton.icon(
          key: const Key('ix_form_submit'),
          style: primary
              ? starSphereIxPrimaryStyle(context, footer: footer)
              : starSphereIxSecondaryStyle(context, footer: footer),
          onPressed: enabled ? _submit : null,
          icon: _submitIcon(),
          label: StarSphereBidiText(submitLabel),
        );

    final note = Text(
      l10n.ixFixFields,
      key: const Key('ix_form_issues'),
      style: starSphereIxText(context, 12.5, FontWeight.w400, skin.error),
    );

    final Widget? actions;
    if (widget.submitPrimary &&
        (widget.onSubmit != null || widget.secondary != null)) {
      // A standalone form: its footer (design "Sticky footer"), the note
      // above the buttons, Submit the wide accent pill.
      actions = KeyedSubtree(
        key: Key(showNote ? 'ix_form_issues' : 'ix_form_footer'),
        child: StarSphereIxFooter(
          padding: const EdgeInsetsDirectional.only(top: 12),
          note: showNote ? l10n.ixFixFields : null,
          actions: [
            ?widget.secondary,
            if (widget.onSubmit != null)
              stacked
                  ? submit(primary: true, footer: true)
                  : Expanded(child: submit(primary: true, footer: true)),
          ],
        ),
      );
    } else if (widget.onSubmit != null && widget.secondary == null && _unsent) {
      // A review's unsent changes: one full-width accent Update.
      actions = submit(primary: true, footer: false);
    } else if (widget.onSubmit != null || widget.secondary != null) {
      actions = Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ?widget.secondary,
            // While changes are unsent, sending them is the primary step
            // (Confirm waits for the new revision): design "Cart".
            if (widget.onSubmit != null)
              submit(primary: _unsent, footer: false),
          ],
        ),
      );
    } else {
      actions = null;
    }

    final fields = <Widget>[
      ...header,
      for (final (i, field) in f.fields.indexed)
        Padding(
          padding: EdgeInsets.only(top: i == 0 && header.isEmpty ? 0 : 12),
          child: _fieldBlock(
            context,
            field,
            field.id,
            _values[field.id],
            enabled: enabled && !field.readOnly,
          ),
        ),
    ];
    if (widget.pinFooter) {
      // The footer of a standalone form is pinned; anything else scrolls
      // with the fields.
      final pin = widget.submitPrimary ? actions : null;
      return Column(
        key: const Key('ix_form'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  ...fields,
                  if (showNote && !widget.submitPrimary)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: note,
                    ),
                  if (actions != null && pin == null) ...[
                    const SizedBox(height: 14),
                    actions,
                  ],
                ],
              ),
            ),
          ),
          ?pin,
        ],
      );
    }
    return Column(
      key: const Key('ix_form'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ...header,
        // Design "Forms": 10 between fields (2 more under the header).
        for (final (i, field) in f.fields.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 && header.isEmpty ? 0 : 12),
            child: _fieldBlock(
              context,
              field,
              field.id,
              _values[field.id],
              enabled: enabled && !field.readOnly,
            ),
          ),
        if (showNote && !widget.submitPrimary)
          Padding(padding: const EdgeInsets.only(top: 10), child: note),
        if (actions != null) ...[const SizedBox(height: 14), actions],
      ],
    );
  }

  /// [field]'s value as label / value rows (a composite: one per part):
  /// (path, label, value).
  List<(String, String, String)> _summaryRows(
    BuildContext context,
    InteractionField field,
    String path,
    Object? value,
  ) {
    final loc = starSphereInteractionLocale(context);
    if (field case InteractionCompositeField(:final fields)) {
      final m = value is Map ? value : const <String, Object?>{};
      return [
        for (final s in fields)
          ..._summaryRows(context, s, '$path.${s.id}', m[s.id]),
      ];
    }
    return [
      (path, field.label.pick(loc), _valueText(context, field, value) ?? '–'),
    ];
  }

  /// [value] of [f] as words (null: nothing yet).
  String? _valueText(BuildContext context, InteractionField f, Object? value) {
    final l10n = NexaLocalizations.of(context);
    final loc = starSphereInteractionLocale(context);
    String? optionLabel(List<InteractionOption> options, Object? id) {
      for (final o in options) {
        if (o.id == id) return o.label.pick(loc);
      }
      return null;
    }

    switch (f) {
      case InteractionToggleField():
        return value == true ? l10n.ixYes : l10n.ixNo;
      case InteractionChoiceField(:final options):
        return optionLabel(options, value);
      case InteractionMultiChoiceField(:final options):
        final names = [
          if (value is List)
            for (final v in value) ?optionLabel(options, v),
        ];
        return names.isEmpty
            ? null
            : names.join(loc.startsWith('ar') ? '، ' : ', ');
      case InteractionQuantityField(:final unit):
        if (value is! int) return null;
        final u = unit?.pick(loc).trim() ?? '';
        return [
          starSphereDigits(context, '$value'),
          u,
        ].where((t) => t.isNotEmpty).join(' ');
      case InteractionMoneyField(:final currency):
        return value is String && value.isNotEmpty
            ? '${starSphereDigits(context, value)} $currency'
            : null;
      case InteractionDateField() ||
          InteractionTimeField() ||
          InteractionDateTimeField():
        return _DateTimeControl.display(
          context,
          f,
          value is String ? value : null,
        );
      default:
        return value is String && value.isNotEmpty
            ? value
            : value is num
            ? starSphereDigits(context, '$value')
            : null;
    }
  }

  Widget _submitIcon() => widget.busy
      ? const SizedBox.square(
          dimension: 14,
          child: CircularProgressIndicator(strokeWidth: 1.6),
        )
      : Icon(widget.submitIcon ?? Icons.refresh_rounded, size: 18);

  /// "Edited" (or "Edited: was 2" for a number) on a top-level field whose
  /// value differs from the presented one.
  Widget? _editedPill(BuildContext context, InteractionField f, String path) {
    if (path.contains('.') || !_edited(f)) return null;
    final l10n = NexaLocalizations.of(context);
    final was = _baselineFields[f.id];
    final number =
        (f is InteractionQuantityField || f is InteractionNumberField) &&
        (was is num || (was is String && was.isNotEmpty));
    return StarSphereIxBadge(
      number ? l10n.ixEditedWas('$was') : l10n.ixEdited,
      key: Key('ix_edited_$path'),
      tone: InteractionTone.warning,
    );
  }

  /// The rule a choice group states beside its label (design "Forms":
  /// "Choose one", "Up to 3"), never discovered on submit.
  String? _groupHint(NexaLocalizations l10n, InteractionField f) {
    switch (f) {
      case InteractionChoiceField(:final options, :final presentation)
          when f.required && presentation != 'dropdown' && options.length > 1:
        return l10n.selectOne;
      case InteractionMultiChoiceField(
        :final options,
        :final minSelected,
        :final maxSelected,
      ):
        final capped = maxSelected < options.length;
        String n(int v) => starSphereDigits(context, '$v');
        if (minSelected > 0 && capped && minSelected != maxSelected) {
          return l10n.ixSelectRange(n(minSelected), n(maxSelected));
        }
        // Exactly n: the bound stops the n + 1st; "at least n" says it.
        if (minSelected > 0 && (!capped || minSelected == maxSelected)) {
          return l10n.ixSelectAtLeast(n(minSelected));
        }
        if (capped) return l10n.ixSelectUpTo(n(maxSelected));
        return null;
      default:
        return null;
    }
  }

  Widget _fieldBlock(
    BuildContext context,
    InteractionField f,
    String path,
    Object? value, {
    required bool enabled,
  }) {
    final skin = StarSphereSkin.of(context);
    final l10n = NexaLocalizations.of(context);
    final loc = starSphereInteractionLocale(context);
    final issue = _issueFor(path, l10n, loc);
    final edited = _editedPill(context, f, path);
    final hint = _groupHint(l10n, f);
    // Design "Forms": the label 13 / 700 over the field, a red "*" when
    // required, the group's rule at the end; a quantity puts its label
    // (14.5 / 600) beside the stepper.
    final quantity = f is InteractionQuantityField;
    final labelStyle = quantity
        ? starSphereIxText(context, 14.5, FontWeight.w600, skin.ink)
        : starSphereIxText(context, 13, FontWeight.w700, skin.ink);
    final title = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: StarSphereBidiText(f.label.pick(loc), style: labelStyle),
        ),
        if (f.required) ...[
          const SizedBox(width: 3),
          ExcludeSemantics(
            child: Text('*', style: labelStyle.copyWith(color: skin.error)),
          ),
        ],
      ],
    );
    // The "edited" tag goes to the next line when the room is short (a
    // quantity's label shares its row with the stepper).
    final Widget name = edited == null
        ? title
        : Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [title, edited],
          );
    final label = hint == null
        ? name
        : Row(
            children: [
              Expanded(child: name),
              const SizedBox(width: 8),
              Expanded(
                child: StarSphereBidiText(
                  hint,
                  textAlign: TextAlign.end,
                  style: starSphereIxText(
                    context,
                    12,
                    FontWeight.w400,
                    skin.muted,
                  ),
                ),
              ),
            ],
          );
    final control = _control(context, f, path, value, enabled: enabled);
    final toggle = f is InteractionToggleField;
    final composite = f is InteractionCompositeField;
    return Column(
      key: Key('ix_field_$path'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // At a large text size the stepper moves under its label.
        if (quantity && MediaQuery.textScalerOf(context).scale(10) > 13) ...[
          label,
          const SizedBox(height: 5),
          Align(alignment: AlignmentDirectional.centerStart, child: control),
        ] else if (quantity)
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Expanded(flex: 2, child: label),
                const SizedBox(width: 12),
                Flexible(
                  flex: 3,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: control,
                  ),
                ),
              ],
            ),
          )
        else ...[
          if (!toggle) ...[label, SizedBox(height: composite ? 2 : 5)],
          control,
        ],
        if (f.help != null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: StarSphereBidiText(
              f.help!.pick(loc),
              style: starSphereIxText(
                context,
                12,
                FontWeight.w400,
                skin.muted,
                height: 17,
              ),
            ),
          ),
        if (issue != null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Semantics(
              liveRegion: true,
              child: StarSphereBidiText(
                issue,
                key: Key('ix_issue_$path'),
                style: starSphereIxText(
                  context,
                  12,
                  FontWeight.w600,
                  skin.error,
                  height: 17,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// A single choice's look: the provider's `presentation`; without one,
  /// 2–4 short plain options (no description, picture, price or disabled
  /// one) are a segmented control (design "Forms": "Segmented for 2–4
  /// short options").
  String _singleLook(
    InteractionChoiceField f,
    String presentation,
    List<InteractionOption> options,
  ) {
    if (f.raw['presentation'] != null) return presentation;
    final loc = starSphereInteractionLocale(context);
    final short =
        options.length >= 2 &&
        options.length <= 4 &&
        options.every(
          (o) =>
              o.description == null &&
              o.image == null &&
              o.priceDelta == null &&
              !o.disabled &&
              o.label.pick(loc).characters.length <= 14,
        );
    return short ? 'segmented' : presentation;
  }

  TextEditingController _controller(String path, Object? value) =>
      _text.putIfAbsent(
        path,
        () => TextEditingController(text: value is String ? value : ''),
      );

  Widget _control(
    BuildContext context,
    InteractionField f,
    String path,
    Object? value, {
    required bool enabled,
  }) {
    final loc = starSphereInteractionLocale(context);
    switch (f) {
      case InteractionTextField():
        final c = _controller(path, value);
        final keyboard = switch (f.input) {
          'email' => TextInputType.emailAddress,
          'phone' => TextInputType.phone,
          'numeric_code' => TextInputType.number,
          _ => f.multiline ? TextInputType.multiline : TextInputType.text,
        };
        return TextField(
          key: Key('ix_input_$path'),
          controller: c,
          enabled: enabled,
          readOnly: f.readOnly,
          keyboardType: keyboard,
          textDirection: starSphereFirstStrongDirection(c.text),
          textAlign: starSphereLayoutAlign(context),
          minLines: f.multiline ? 3 : 1,
          maxLines: f.multiline ? 5 : 1,
          style: _valueStyle(context),
          maxLength: f.maxLength,
          maxLengthEnforcement: MaxLengthEnforcement.enforced,
          inputFormatters: f.multiline
              ? null
              : [FilteringTextInputFormatter.deny(RegExp('[\r\n]'))],
          decoration: _decoration(
            context,
            path,
            multiline: f.multiline,
          ).copyWith(counterText: ''),
          onChanged: (v) => _set(path, v),
        );
      case InteractionNumberField(:final scale, :final min):
        return _decimalInput(
          path,
          value,
          scale: scale,
          signed: min == null || min.startsWith('-'),
          enabled: enabled,
          readOnly: f.readOnly,
        );
      case InteractionMoneyField(:final scale, :final min, :final currency):
        return _decimalInput(
          path,
          value,
          scale: scale,
          signed: min != null && min.startsWith('-'),
          enabled: enabled,
          readOnly: f.readOnly,
          suffix: currency,
        );
      case InteractionQuantityField():
        return _QuantityStepper(
          path: path,
          field: f,
          value: value is int ? value : null,
          enabled: enabled,
          onChanged: (v) => _set(path, v),
        );
      case InteractionChoiceField(:final options, :final presentation):
        return _ChoiceControl(
          path: path,
          options: options,
          presentation: _singleLook(f, presentation, options),
          selected: {if (value is String) value},
          multi: false,
          enabled: enabled,
          locale: loc,
          decoration: _decoration(context, path),
          onChanged: (ids) => _set(path, ids.isEmpty ? null : ids.first),
        );
      case InteractionMultiChoiceField(
        :final options,
        :final presentation,
        :final maxSelected,
      ):
        return _ChoiceControl(
          path: path,
          options: options,
          presentation: presentation == 'list' ? 'list' : 'chips',
          selected: {
            if (value is List)
              for (final v in value) '$v',
          },
          multi: true,
          maxSelected: maxSelected,
          enabled: enabled,
          locale: loc,
          decoration: _decoration(context, path),
          onChanged: (ids) => _set(path, ids),
        );
      case InteractionDateField() ||
          InteractionTimeField() ||
          InteractionDateTimeField():
        return _DateTimeControl(
          path: path,
          field: f,
          value: value is String ? value : null,
          enabled: enabled,
          invalid: _issueFor(path, NexaLocalizations.of(context), loc) != null,
          onChanged: (v) => _set(path, v),
        );
      case InteractionToggleField():
        // Design "Forms" toggle: the label 14.5 / 600 at the start, the
        // switch (the skin's) at the end, a 48 px row.
        // (Its own row, not a list tile: it sits on any surface.)
        final change = enabled ? (bool v) => _set(path, v) : null;
        return MergeSemantics(
          child: InkWell(
            key: Key('ix_toggle_$path'),
            onTap: change == null ? null : () => change(value != true),
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Expanded(
                    child: StarSphereBidiText(
                      f.label.pick(loc),
                      style: starSphereIxText(
                        context,
                        14.5,
                        FontWeight.w600,
                        StarSphereSkin.of(context).ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Switch(value: value == true, onChanged: change),
                ],
              ),
            ),
          ),
        );
      case InteractionCompositeField(:final fields, :final preset):
        final m = value is Map ? value : const <String, Object?>{};
        // Design "Forms" address: its parts are fields of one group, under
        // the group's label, set in from the start by a `--ln` rule.
        return Container(
          key: Key('ix_composite_${path}_$preset'),
          padding: const EdgeInsetsDirectional.only(start: 12),
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(
                color: StarSphereSkin.of(context).line,
                width: 2,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, s) in fields.indexed)
                Padding(
                  padding: EdgeInsets.only(top: i == 0 ? 4 : 10),
                  child: _fieldBlock(
                    context,
                    s,
                    '$path.${s.id}',
                    m[s.id],
                    enabled: enabled && !s.readOnly,
                  ),
                ),
            ],
          ),
        );
    }
  }

  /// The field value's type: 14.5, ink.
  TextStyle _valueStyle(BuildContext context) => starSphereIxText(
    context,
    14.5,
    FontWeight.w400,
    StarSphereSkin.of(context).ink,
    height: 22,
  );

  /// Design "Forms" field: 48 tall (multiline at least 84), radius 22,
  /// `--sf2` with a 1 px `--ln` outline; an issue rings it 2 px in `--er`
  /// (the words say it under the field).
  InputDecoration _decoration(
    BuildContext context,
    String path, {
    bool multiline = false,
  }) {
    final bad =
        _issueFor(
          path,
          NexaLocalizations.of(context),
          starSphereInteractionLocale(context),
        ) !=
        null;
    return starSphereIxFieldDecoration(
      context,
      invalid: bad,
      multiline: multiline,
    );
  }

  Widget _decimalInput(
    String path,
    Object? value, {
    required int scale,
    required bool signed,
    required bool enabled,
    required bool readOnly,
    String? suffix,
  }) {
    final c = _controller(path, value);
    return TextField(
      key: Key('ix_input_$path'),
      controller: c,
      enabled: enabled,
      readOnly: readOnly,
      textDirection: TextDirection.ltr,
      textAlign: starSphereLayoutAlign(context),
      keyboardType: TextInputType.numberWithOptions(
        decimal: scale > 0,
        signed: signed,
      ),
      inputFormatters: [_DecimalFormatter(scale: scale, signed: signed)],
      style: _valueStyle(context),
      decoration: _decoration(context, path).copyWith(
        suffix: suffix == null
            ? null
            : Text(
                suffix,
                textDirection: TextDirection.ltr,
                style: starSphereIxText(
                  context,
                  13.5,
                  FontWeight.w500,
                  StarSphereSkin.of(context).muted,
                ),
              ),
      ),
      onChanged: (v) => _set(path, v),
    );
  }
}

/// The kit's field look (design "Forms" field): 48 tall ([multiline]: at
/// least 84), padding 0 16, radius 22, `--sf2`, a 1 px `--ln` outline;
/// [invalid]: a 2 px `--er` ring. Focus rings it in `--acL`.
InputDecoration starSphereIxFieldDecoration(
  BuildContext context, {
  bool invalid = false,
  bool multiline = false,
}) {
  final skin = StarSphereSkin.of(context);
  OutlineInputBorder ring(Color c, double w) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(22),
    borderSide: BorderSide(color: c, width: w),
  );
  final rest = invalid ? ring(skin.error, 2) : ring(skin.line, 1);
  return InputDecoration(
    isDense: true,
    filled: true,
    fillColor: skin.surface2,
    constraints: BoxConstraints(minHeight: multiline ? 84 : 48),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
    hintStyle: starSphereIxText(context, 14.5, FontWeight.w400, skin.muted),
    border: rest,
    enabledBorder: rest,
    disabledBorder: ring(skin.line, 1),
    focusedBorder: invalid ? rest : ring(skin.accentLine, 1.5),
  );
}

/// Accepts a decimal with at most [scale] fraction digits; Arabic-Indic
/// digits and separators typed on an Arabic keyboard become ASCII.
class _DecimalFormatter extends TextInputFormatter {
  _DecimalFormatter({required this.scale, required this.signed});

  final int scale;
  final bool signed;

  static const _map = {
    '٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4', //
    '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9',
    '۰': '0', '۱': '1', '۲': '2', '۳': '3', '۴': '4',
    '۵': '5', '۶': '6', '۷': '7', '۸': '8', '۹': '9',
    '٫': '.',
  };

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text.split('').map((c) => _map[c] ?? c).join();
    final pattern = RegExp(
      '^${signed ? '-?' : ''}[0-9]{0,15}'
      '${scale > 0 ? '(\\.[0-9]{0,$scale})?' : ''}\$',
    );
    if (!pattern.hasMatch(text)) return oldValue;
    return newValue.copyWith(text: text);
  }
}

/// Design "Quantity stepper": a `--sf2` track (radius 24, padding 2)
/// with − value +: 44 px buttons, "+" on `--ac`, the value 15 / 800
/// (at least 34 wide). At the last step above 0 (when the
/// field allows 0) "−" becomes a trash icon that removes the item (sets
/// 0); otherwise it disables at `min`. Holding − or + repeats the step
/// (never through the remove step, never past `max`). The value is
/// announced: the control is one adjustable semantics node whose value is
/// the number (and unit).
class _QuantityStepper extends StatefulWidget {
  const _QuantityStepper({
    required this.path,
    required this.field,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final String path;
  final InteractionQuantityField field;
  final int? value;
  final bool enabled;
  final ValueChanged<int?> onChanged;

  @override
  State<_QuantityStepper> createState() => _QuantityStepperState();
}

class _QuantityStepperState extends State<_QuantityStepper> {
  static const _repeatDelay = Duration(milliseconds: 400);
  static const _repeatEvery = Duration(milliseconds: 110);

  Timer? _repeat;

  /// The value as stepped (ahead of the parent's rebuild while repeating).
  int? _value;

  @override
  void initState() {
    super.initState();
    _value = widget.value;
  }

  @override
  void didUpdateWidget(_QuantityStepper old) {
    super.didUpdateWidget(old);
    _value = widget.value;
    if (!widget.enabled) _stop();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  InteractionQuantityField get _f => widget.field;

  /// "−" removes (sets 0) instead of stepping down.
  bool get _removes {
    final v = _value;
    return v != null && v > 0 && v - _f.step <= 0 && _f.min <= 0;
  }

  bool get _canDec {
    final v = _value;
    if (!widget.enabled || v == null) return false;
    return _removes || v - _f.step >= _f.min;
  }

  bool get _canInc {
    final v = _value;
    return widget.enabled && (v == null || v + _f.step <= _f.max);
  }

  void _dec() {
    final v = _value;
    if (!_canDec || v == null) return;
    _set(_removes ? 0 : v - _f.step);
  }

  void _inc() {
    if (!_canInc) return;
    final v = _value;
    _set(v == null ? _f.min : v + _f.step);
  }

  void _set(int v) {
    setState(() => _value = v);
    widget.onChanged(v);
  }

  /// Holding a button: one step, then after a short delay the step repeats until the
  /// finger lifts, a bound is reached, or the next "−" would remove.
  void _startRepeat(bool up) {
    _stop();
    // The hold itself counts as one step (a long press is not a tap).
    if (up ? _canInc : _canDec && !_removes) up ? _inc() : _dec();
    _repeat = Timer(_repeatDelay, () {
      _repeat = Timer.periodic(_repeatEvery, (_) {
        if (!mounted) return _stop();
        final ok = up ? _canInc : _canDec && !_removes;
        if (!ok) return _stop();
        up ? _inc() : _dec();
      });
    });
  }

  void _stop() {
    _repeat?.cancel();
    _repeat = null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final path = widget.path;
    final v = _value;
    final unit = _f.unit?.pick(starSphereInteractionLocale(context));
    final hasUnit = unit != null && unit.isNotEmpty;
    final on = widget.enabled;
    final fg = on ? skin.ink : skin.muted;
    final valueText = v == null ? '–' : starSphereDigits(context, '$v');
    String say(int? n) => [if (n != null) '$n', if (hasUnit) unit].join(' ');
    final spoken = say(v);
    final up = _canInc ? (v == null ? _f.min : v + _f.step) : null;
    final down = _canDec && !_removes && v != null ? v - _f.step : null;

    Widget button({
      required String key,
      required String label,
      required IconData icon,
      required bool enabled,
      required VoidCallback onTap,
      required bool up,
    }) {
      // "+" carries the accent; "−" is quiet on the track.
      final accent = up && enabled;
      return Semantics(
        button: true,
        enabled: enabled,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          key: Key(key),
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onTap : null,
          onLongPressStart: enabled ? (_) => _startRepeat(up) : null,
          onLongPressEnd: (_) => _stop(),
          onLongPressCancel: _stop,
          child: AnimatedContainer(
            duration: StarSphereIxMotion.tint,
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: accent ? skin.accent : Colors.transparent,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: 20,
              color: accent
                  ? skin.onAccent
                  : enabled
                  ? skin.ink
                  : skin.muted,
            ),
          ),
        ),
      );
    }

    final removes = _removes;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          key: Key('ix_qty_$path'),
          container: true,
          liveRegion: true,
          label: _f.label.pick(starSphereInteractionLocale(context)),
          // Never empty next to an increased / decreased value (a field
          // without a default and a unit): the framework asserts on it.
          value: spoken.isEmpty ? valueText : spoken,
          increasedValue: up == null ? null : say(up),
          decreasedValue: down == null ? null : say(down),
          onIncrease: up == null ? null : _inc,
          onDecrease: down == null ? null : _dec,
          child: Container(
            key: Key('ix_qty_pill_$path'),
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: skin.surface2,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                button(
                  key: 'ix_qty_dec_$path',
                  label: removes ? l10n.ixRemove : l10n.ixDecrease,
                  icon: removes
                      ? Icons.delete_outline_rounded
                      : Icons.remove_rounded,
                  enabled: _canDec,
                  onTap: _dec,
                  up: false,
                ),
                const SizedBox(width: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 34),
                  child: ExcludeSemantics(
                    child: Text(
                      valueText,
                      key: Key('ix_qty_value_$path'),
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.ltr,
                      style: starSphereIxText(context, 15, FontWeight.w800, fg),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                button(
                  key: 'ix_qty_inc_$path',
                  label: l10n.ixIncrease,
                  icon: Icons.add_rounded,
                  enabled: _canInc,
                  onTap: _inc,
                  up: true,
                ),
              ],
            ),
          ),
        ),
        if (hasUnit) ...[
          const SizedBox(width: 10),
          Flexible(
            child: StarSphereBidiText(
              unit,
              style: starSphereIxText(
                context,
                13.5,
                FontWeight.w500,
                skin.muted,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// A choice's options in the look its `presentation` asks for (design
/// "Forms"): rows with a 24 px mark at the start (radio for one, check
/// for many), chips, a segmented control, option cards, or a dropdown
/// field. Every option keeps the key `ix_opt_<path>_<id>`.
class _ChoiceControl extends StatelessWidget {
  const _ChoiceControl({
    required this.path,
    required this.options,
    required this.presentation,
    required this.selected,
    required this.multi,
    required this.enabled,
    required this.locale,
    required this.onChanged,
    required this.decoration,
    this.maxSelected,
  });

  final String path;
  final List<InteractionOption> options;
  final String presentation;
  final Set<String> selected;
  final bool multi;
  final int? maxSelected;
  final bool enabled;
  final String locale;
  final ValueChanged<List<String>> onChanged;

  /// The field look (a dropdown).
  final InputDecoration decoration;

  bool _canPick(InteractionOption o) {
    if (!enabled || o.disabled) return false;
    if (multi && !selected.contains(o.id) && maxSelected != null) {
      return selected.length < maxSelected!;
    }
    return true;
  }

  void _toggle(InteractionOption o) {
    if (!multi) {
      onChanged([o.id]);
      return;
    }
    final next = [
      for (final opt in options)
        if (opt.id == o.id
            ? !selected.contains(o.id)
            : selected.contains(opt.id))
          opt.id,
    ];
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    // A segmented control does not wrap its words: at a large text size
    // its options become chips.
    final big = MediaQuery.textScalerOf(context).scale(10) > 13;
    switch (presentation) {
      case 'segmented' when !multi && !big:
        return _segmented(context);
      case 'chips' || 'segmented':
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final o in options) _chip(context, o)],
        );
      case 'dropdown' when !multi:
        final current = selected.isEmpty ? null : selected.first;
        return DropdownButtonFormField<String>(
          key: Key('ix_dropdown_$path'),
          isExpanded: true,
          initialValue: options.any((o) => o.id == current) ? current : null,
          decoration: decoration,
          borderRadius: BorderRadius.circular(18),
          icon: Icon(Icons.expand_more_rounded, color: skin.muted),
          style: starSphereIxText(context, 14.5, FontWeight.w400, skin.ink),
          hint: Text(
            NexaLocalizations.of(context).ixChoose,
            style: starSphereIxText(context, 14.5, FontWeight.w400, skin.muted),
          ),
          onChanged: enabled
              ? (id) => id == null ? null : onChanged([id])
              : null,
          items: [
            for (final o in options)
              DropdownMenuItem(
                value: o.id,
                enabled: !o.disabled,
                child: Opacity(
                  opacity: o.disabled ? 0.45 : 1,
                  child: StarSphereBidiText(o.label.pick(locale)),
                ),
              ),
          ],
        );
      case 'cards':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, o) in options.indexed)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
                child: _optionCard(context, o),
              ),
          ],
        );
      default:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, o) in options.indexed)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: i == 0
                      ? null
                      : Border(top: BorderSide(color: skin.line)),
                ),
                child: _row(context, o),
              ),
          ],
        );
    }
  }

  /// The 24 px mark (design "Choice row"): round for one, radius 8 for
  /// many; on: `--ac` with a `--acT` check; off: a 2 px `--mut` ring.
  Widget _mark(BuildContext context, bool on) {
    final skin = StarSphereSkin.of(context);
    return AnimatedContainer(
      duration: StarSphereIxMotion.tint,
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: on ? skin.accent : Colors.transparent,
        shape: multi ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: multi ? BorderRadius.circular(8) : null,
        border: Border.all(color: on ? skin.accent : skin.muted, width: 2),
      ),
      child: on
          ? Icon(Icons.check_rounded, size: 16, color: skin.onAccent)
          : null,
    );
  }

  /// Picked semantics: a radio (in a group) for one, a checkbox for many.
  Widget _semantics(InteractionOption o, bool on, Widget child) => Semantics(
    checked: on,
    inMutuallyExclusiveGroup: !multi,
    enabled: _canPick(o) || (on && enabled && !o.disabled),
    child: child,
  );

  /// Design "Choice row": min 48 tall, padding 8 0, the mark, 12, the
  /// label (14.5 / 600) and description (12.5 `--mut`), the price delta
  /// (13.5 / 600 `--mut`) at the end. Disabled: 45 %.
  Widget _row(BuildContext context, InteractionOption o) {
    final on = selected.contains(o.id);
    return _semantics(
      o,
      on,
      Opacity(
        opacity: o.disabled ? 0.45 : 1,
        child: InkWell(
          key: Key('ix_opt_${path}_${o.id}'),
          onTap: _canPick(o) ? () => _toggle(o) : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  _mark(context, on),
                  const SizedBox(width: 12),
                  Expanded(child: _optionText(context, o)),
                  if (o.priceDelta != null) ...[
                    const SizedBox(width: 8),
                    _PriceDelta(o.priceDelta!),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Design chip: 40 tall, padding 0 14, radius 20; selected `--ac` /
  /// `--acT` (13.5 / 700), idle `--sf2` / ink (13.5 / 500).
  Widget _chip(BuildContext context, InteractionOption o) {
    final skin = StarSphereSkin.of(context);
    final on = selected.contains(o.id);
    return _semantics(
      o,
      on,
      Opacity(
        opacity: o.disabled ? 0.45 : 1,
        child: Material(
          color: on ? skin.accent : skin.surface2,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: Key('ix_opt_${path}_${o.id}'),
            onTap: _canPick(o) ? () => _toggle(o) : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: StarSphereBidiText(
                        o.label.pick(locale),
                        style: starSphereIxText(
                          context,
                          13.5,
                          on ? FontWeight.w700 : FontWeight.w500,
                          on ? skin.onAccent : skin.ink,
                        ),
                      ),
                    ),
                    if (o.priceDelta != null) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: _PriceDelta(
                          o.priceDelta!,
                          color: on ? skin.onAccent : skin.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Design "Segmented": 2–4 options side by side in a 4 px `--sf2` track
  /// (radius 24); each 40 tall, the chosen one on `--sf` with a `--ln`
  /// ring (13.5 / 700), the others 13.5 / 500.
  Widget _segmented(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return Container(
      key: Key('ix_segmented_$path'),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: skin.surface2,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          for (final o in options)
            Expanded(
              child: _semantics(
                o,
                selected.contains(o.id),
                Material(
                  color: selected.contains(o.id)
                      ? skin.surface
                      : Colors.transparent,
                  shape: StadiumBorder(
                    side: selected.contains(o.id)
                        ? BorderSide(color: skin.line)
                        : BorderSide.none,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: Key('ix_opt_${path}_${o.id}'),
                    onTap: _canPick(o) ? () => _toggle(o) : null,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 40),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: StarSphereBidiText(
                            o.label.pick(locale),
                            textAlign: TextAlign.center,
                            style: starSphereIxText(
                              context,
                              13.5,
                              selected.contains(o.id)
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              skin.ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _optionText(BuildContext context, InteractionOption o) {
    final skin = StarSphereSkin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        StarSphereBidiText(
          o.label.pick(locale),
          style: starSphereIxText(
            context,
            14.5,
            FontWeight.w600,
            skin.ink,
            height: 21,
          ),
        ),
        if (o.description != null)
          StarSphereBidiText(
            o.description!.pick(locale),
            style: starSphereIxText(
              context,
              12.5,
              FontWeight.w400,
              skin.muted,
              height: 18,
            ),
          ),
      ],
    );
  }

  /// An option card: the row's content on `--sf2` (radius 18, padding
  /// 12) with the option's picture (44, radius 12); chosen: `--acS` with
  /// a 2 px `--acL` ring.
  Widget _optionCard(BuildContext context, InteractionOption o) {
    final skin = StarSphereSkin.of(context);
    final on = selected.contains(o.id);
    return _semantics(
      o,
      on,
      Opacity(
        opacity: o.disabled ? 0.45 : 1,
        child: Material(
          color: on ? skin.accentSoft : skin.surface2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: on ? skin.accentLine : Colors.transparent,
              width: 2,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: Key('ix_opt_${path}_${o.id}'),
            onTap: _canPick(o) ? () => _toggle(o) : null,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  _mark(context, on),
                  const SizedBox(width: 12),
                  if (o.image != null) ...[
                    StarSphereIxImageTile(
                      image: o.image,
                      name: o.label.pick(locale),
                      width: 44,
                      height: 44,
                      radius: 12,
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(child: _optionText(context, o)),
                  if (o.priceDelta != null) ...[
                    const SizedBox(width: 8),
                    _PriceDelta(o.priceDelta!),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An option's price difference, as the provider sent it (a `+` is added
/// for display only; nothing is computed): 13.5 / 600 `--mut`.
class _PriceDelta extends StatelessWidget {
  const _PriceDelta(this.money, {this.color});

  final InteractionMoney money;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final label = starSphereMoneyLabel(
      money,
      arabicIndicDigits: StarSphereInteractionTheme.of(
        context,
      ).arabicIndicDigits,
    );
    return Text(
      money.amount.startsWith('-') ? label : '+$label',
      textDirection: TextDirection.ltr,
      style: starSphereIxText(
        context,
        13.5,
        FontWeight.w600,
        color ?? StarSphereSkin.of(context).muted,
      ),
    );
  }
}

/// Date, time and date-time pickers bounded by the field's `min`/`max`
/// (`step_minutes` for times). A date-time is picked in local time and
/// sent as a UTC instant `YYYY-MM-DDTHH:MM:SSZ`.
class _DateTimeControl extends StatelessWidget {
  const _DateTimeControl({
    required this.path,
    required this.field,
    required this.value,
    required this.enabled,
    required this.onChanged,
    this.invalid = false,
  });

  final String path;
  final InteractionField field;
  final String? value;
  final bool enabled;
  final ValueChanged<String> onChanged;

  /// An issue is shown under it: the field's error ring.
  final bool invalid;

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';

  static DateTime? _parseDate(String? s) {
    if (s == null || s.length < 10) return null;
    final d = DateTime.tryParse(s.substring(0, 10));
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }

  static String _clamp(String v, String? min, String? max) {
    if (min != null && v.compareTo(min) < 0) return min;
    if (max != null && v.compareTo(max) > 0) return max;
    return v;
  }

  (DateTime, DateTime) _bounds(String? min, String? max, {bool utc = false}) {
    final now = DateTime.now();
    DateTime? local(String? s) {
      if (s == null) return null;
      if (!utc) return _parseDate(s);
      final i = DateTime.tryParse(s)?.toLocal();
      return i == null ? null : DateTime(i.year, i.month, i.day);
    }

    final first = local(min) ?? DateTime(now.year - 100);
    final last = local(max) ?? DateTime(now.year + 10, 12, 31);
    return (first, last.isBefore(first) ? first : last);
  }

  Future<void> _pick(BuildContext context) async {
    switch (field) {
      case InteractionDateField(:final min, :final max):
        final (first, last) = _bounds(min, max);
        final current = _parseDate(value) ?? DateTime.now();
        final picked = await showDatePicker(
          context: context,
          firstDate: first,
          lastDate: last,
          initialDate: current.isBefore(first)
              ? first
              : current.isAfter(last)
              ? last
              : current,
        );
        if (picked != null) onChanged(_clamp(_date(picked), min, max));
      case InteractionTimeField(:final min, :final max, :final stepMinutes):
        final t = await showTimePicker(
          context: context,
          initialTime: _parseTime(value) ?? TimeOfDay.now(),
        );
        if (t == null) return;
        var minutes = t.hour * 60 + t.minute;
        final step = stepMinutes;
        if (step != null && step > 0) {
          minutes = (minutes / step).round() * step;
          while (minutes >= 24 * 60) {
            minutes -= step;
          }
        }
        onChanged(
          _clamp('${_two(minutes ~/ 60)}:${_two(minutes % 60)}', min, max),
        );
      case InteractionDateTimeField(:final min, :final max):
        final (first, last) = _bounds(min, max, utc: true);
        final current = (value == null ? null : DateTime.tryParse(value!))
            ?.toLocal();
        final base = current ?? DateTime.now();
        final day = await showDatePicker(
          context: context,
          firstDate: first,
          lastDate: last,
          initialDate: base.isBefore(first)
              ? first
              : base.isAfter(last)
              ? last
              : base,
        );
        if (day == null || !context.mounted) return;
        final t = await showTimePicker(
          context: context,
          initialTime: TimeOfDay.fromDateTime(base),
        );
        if (t == null) return;
        final u = DateTime(
          day.year,
          day.month,
          day.day,
          t.hour,
          t.minute,
        ).toUtc();
        final s = '${_date(u)}T${_two(u.hour)}:${_two(u.minute)}:00Z';
        onChanged(_clamp(s, min, max));
      default:
        break;
    }
  }

  static TimeOfDay? _parseTime(String? s) {
    if (s == null || s.length != 5) return null;
    final h = int.tryParse(s.substring(0, 2));
    final m = int.tryParse(s.substring(3, 5));
    return h == null || m == null ? null : TimeOfDay(hour: h, minute: m);
  }

  /// [value] of [field] as the user reads it (null: none).
  static String? display(
    BuildContext context,
    InteractionField field,
    String? value,
  ) {
    final v = value;
    if (v == null) return null;
    final ml = MaterialLocalizations.of(context);
    switch (field) {
      case InteractionDateField():
        final d = _parseDate(v);
        return d == null ? v : ml.formatMediumDate(d);
      case InteractionTimeField():
        final t = _parseTime(v);
        return t == null ? v : ml.formatTimeOfDay(t);
      default:
        final i = DateTime.tryParse(v)?.toLocal();
        if (i == null) return v;
        return '${ml.formatMediumDate(i)} '
            '${ml.formatTimeOfDay(TimeOfDay.fromDateTime(i))}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final shown = display(context, field, value);
    final isTime = field is InteractionTimeField;
    // Design "Forms": a picker looks like a field (48, radius 22, `--sf2`,
    // the outline or error ring), its icon at the end.
    final ring = invalid
        ? BorderSide(color: skin.error, width: 2)
        : BorderSide(color: skin.line);
    return Semantics(
      button: true,
      child: Material(
        color: skin.surface2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: ring,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('ix_pick_$path'),
          onTap: enabled ? () => _pick(context) : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: shown == null
                        ? Text(
                            isTime ? l10n.ixChooseTime : l10n.ixChooseDate,
                            style: starSphereIxText(
                              context,
                              14.5,
                              FontWeight.w400,
                              skin.muted,
                            ),
                          )
                        : StarSphereBidiText(
                            shown,
                            key: Key('ix_pick_value_$path'),
                            style: starSphereIxText(
                              context,
                              14.5,
                              FontWeight.w400,
                              enabled ? skin.ink : skin.muted,
                            ),
                          ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    isTime ? Icons.schedule_rounded : Icons.event_rounded,
                    size: 20,
                    color: skin.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
