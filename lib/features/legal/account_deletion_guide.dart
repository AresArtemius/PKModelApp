part of 'legal_page_v2.dart';

/// Read-only instructions. In both locales the first two sections are
/// alternatives; the remaining sections apply to either method.
class _DeletionGuide extends StatelessWidget {
  const _DeletionGuide({
    required this.sections,
    required this.anchors,
    required this.style,
    required this.method,
    required this.openCards,
    required this.onSelect,
    required this.onToggle,
  });

  static const methods = 2;
  final List<LegalSectionV2> sections;
  final List<GlobalKey> anchors;
  final TextStyle style;
  final int method;
  final Set<int> openCards;
  final ValueChanged<int> onSelect;
  final ValueChanged<int> onToggle;

  Color _tint(StudioPalette c) => c.porcelain
      ? Color.alphaBlend(c.accent.withValues(alpha: .09), c.paper)
      : c.highlight;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final surface = c.dark ? c.veil : c.paper;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: c.line),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: surface,
          shape: shape,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              children: [
                for (var i = 0; i < methods; i++)
                  _heading(c, i, active: method == i),
              ],
            ),
          ),
        ),
        Padding(
          key: ValueKey('deletion-body-$method'),
          padding: const EdgeInsets.fromLTRB(2, 20, 2, 6),
          child: method == 0
              ? _inApp(context, c, sections[method].body)
              : _withoutLogin(c, sections[method].body),
        ),
        for (var i = methods; i < sections.length; i++) ...[
          const SizedBox(height: 10),
          Material(
            shape: shape,
            clipBehavior: Clip.antiAlias,
            color: surface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _heading(c, i, active: openCards.contains(i)),
                if (openCards.contains(i))
                  Padding(
                    key: ValueKey('deletion-body-$i'),
                    padding: const EdgeInsets.fromLTRB(15, 0, 15, 16),
                    child: _text(c, sections[i].body),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _heading(StudioPalette c, int i, {required bool active}) {
    final choice = i < methods;
    final icon = switch (i) {
      0 => Icons.phone_iphone_rounded,
      1 => Icons.mail_outline_rounded,
      2 => Icons.storage_rounded,
      3 => Icons.description_outlined,
      4 => Icons.shield_outlined,
      _ => Icons.info_outline_rounded,
    };
    final radius = BorderRadius.circular(14);
    return Semantics(
      key: anchors[i],
      button: true,
      selected: choice ? active : null,
      inMutuallyExclusiveGroup: choice,
      expanded: choice ? null : active,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: radius,
          color: choice && active ? _tint(c) : null,
        ),
        child: InkWell(
          key: ValueKey('deletion-section-$i'),
          borderRadius: radius,
          onTap: () => choice ? onSelect(i) : onToggle(i),
          child: Container(
            constraints: BoxConstraints(minHeight: choice ? 48 : 56),
            padding: EdgeInsets.all(choice ? 11 : 14),
            child: Row(
              children: [
                Icon(icon, size: 19, color: c.accent),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    sections[i].title,
                    style: AppText.smallStrong.copyWith(
                      fontSize: style.fontSize,
                      color: active ? c.accent : c.ink,
                      height: 1.32,
                      letterSpacing: -.28,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                if (!choice)
                  Icon(
                    active
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: c.muted,
                    size: 20,
                  )
                else if (active)
                  Icon(Icons.check_rounded, color: c.accent, size: 19)
                else
                  const SizedBox(width: 19),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Keep the source numbers and punctuation. If the document structure
  // changes, fall back to the full paragraph rather than dropping any text.
  Widget _inApp(BuildContext context, StudioPalette c, String body) {
    final blocks = body.split('\n\n');
    final steps = blocks.first.split('\n');
    if (blocks.length != 2 ||
        !steps.every((s) => RegExp(r'^\d+\. .+').hasMatch(s))) {
      return _text(c, body);
    }
    final diameter =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) + 14;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, step) in steps.indexed)
          _step(c, step, diameter, connect: i < steps.length - 1),
        _notice(c, blocks.last),
      ],
    );
  }

  Widget _step(
    StudioPalette c,
    String step,
    double diameter, {
    required bool connect,
  }) {
    final split = step.indexOf(' ');
    final size = style.fontSize!;
    return Stack(
      children: [
        if (connect)
          Positioned(
            left: (diameter - 1) / 2,
            width: 1,
            top: diameter,
            bottom: 0,
            child: ColoredBox(color: c.line),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                alignment: Alignment.center,
                width: diameter,
                height: diameter,
                decoration: BoxDecoration(
                  color: _tint(c),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  step.substring(0, split),
                  style: style.copyWith(
                    fontSize: size * .87,
                    color: c.accent,
                    fontWeight: FontWeight.w600,
                    height: 1,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: _text(c, step.substring(split + 1)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _withoutLogin(StudioPalette c, String body) {
    // Both translations end with the processing time. Split only between
    // sentences, not at a dot inside the support address.
    final sentences = body.split('. ');
    if (sentences.length == 1) return _text(c, body);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final sentence in sentences.take(sentences.length - 1))
          Padding(
            padding: const EdgeInsets.fromLTRB(7, 0, 7, 12),
            child: _text(c, '$sentence.'),
          ),
        _notice(c, sentences.last),
      ],
    );
  }

  Widget _notice(StudioPalette c, String text) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.veil,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.info_outline_rounded, color: c.accent, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(child: SelectableText(text, style: style)),
        ],
      ),
    );
  }

  static final _emphasis = RegExp(r'«[^»]+»|“[^”]+”|[\w.+-]+@[\w.-]+\.\w+');

  SelectableText _text(StudioPalette c, String text) {
    final spans = <TextSpan>[];
    var start = 0;
    for (final match in _emphasis.allMatches(text)) {
      final value = match[0]!;
      spans.add(TextSpan(text: text.substring(start, match.start)));
      spans.add(
        TextSpan(
          text: value,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: value.contains('@') ? c.accent : c.ink,
          ),
        ),
      );
      start = match.end;
    }
    if (start == 0) return SelectableText(text, style: style);
    spans.add(TextSpan(text: text.substring(start)));
    return SelectableText.rich(TextSpan(children: spans), style: style);
  }
}
