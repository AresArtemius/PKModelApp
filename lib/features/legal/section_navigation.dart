import 'package:flutter/material.dart';

import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';

class SectionProgress extends StatelessWidget {
  const SectionProgress({super.key, required this.index, required this.count});

  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final number = (index + 1).toString().padLeft(2, '0');
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (var i = 0; i < count; i++) ...[
                if (i > 0) const SizedBox(width: 5),
                Expanded(
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: i <= index ? c.accent : c.line,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 22),
          Text(
            ru ? 'РАЗДЕЛ $number' : 'SECTION $number',
            style: AppText.label.copyWith(
              color: c.accent,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class SectionNavigation extends StatelessWidget {
  const SectionNavigation({
    super.key,
    required this.index,
    required this.count,
    required this.onSelect,
  });

  final int index;
  final int count;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final last = index == count - 1;
    final previous = ru ? 'Предыдущий раздел' : 'Previous section';
    final next = last
        ? (ru ? 'К началу' : 'Back to start')
        : (ru ? 'Дальше' : 'Next');
    final counter = ru ? '${index + 1} из $count' : '${index + 1} of $count';
    final wide = MediaQuery.sizeOf(context).width >= 900;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.dark ? c.veil : c.paper,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: wide ? 32 : 16, vertical: 10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact =
                constraints.maxWidth <
                300 * MediaQuery.textScalerOf(context).scale(13) / 13;
            final text = AppText.button.copyWith(fontSize: 13);
            return Row(
              children: [
                if (compact)
                  IconButton(
                    key: const ValueKey('terms-prev'),
                    tooltip: previous,
                    color: c.accent,
                    onPressed: index == 0 ? null : () => onSelect(index - 1),
                    icon: const Icon(Icons.arrow_back_rounded),
                  )
                else
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: const ValueKey('terms-prev'),
                        onPressed: index == 0
                            ? null
                            : () => onSelect(index - 1),
                        style: TextButton.styleFrom(
                          minimumSize: const Size.square(48),
                          foregroundColor: c.accent,
                          textStyle: text,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        icon: const Icon(Icons.arrow_back_rounded, size: 19),
                        label: Text(
                          ru ? 'Назад' : 'Back',
                          semanticsLabel: previous,
                        ),
                      ),
                    ),
                  ),
                if (compact) const Spacer(),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    counter,
                    style: AppText.caption.copyWith(color: c.muted),
                  ),
                ),
                if (compact) const Spacer(),
                Flexible(
                  flex: compact ? 6 : 1,
                  fit: compact ? FlexFit.loose : FlexFit.tight,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      key: const ValueKey('terms-next'),
                      onPressed: () => onSelect(last ? 0 : index + 1),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.square(48),
                        textStyle: text,
                        shape: const StadiumBorder(),
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 12 : 14,
                          vertical: 10,
                        ),
                        backgroundColor: c.action,
                        foregroundColor: c.paper,
                      ),
                      iconAlignment: IconAlignment.end,
                      icon: Icon(
                        last
                            ? Icons.arrow_upward_rounded
                            : Icons.arrow_forward_rounded,
                        size: 19,
                      ),
                      label: Text(next),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
