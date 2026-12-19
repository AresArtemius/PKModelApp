import 'package:flutter/material.dart';

import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import 'document_links.dart';

enum RequisitesGroup {
  company(Icons.business_outlined),
  registration(Icons.badge_outlined),
  address(Icons.location_on_outlined),
  bank(Icons.account_balance_outlined),
  service(Icons.account_balance_wallet_outlined),
  contacts(Icons.mail_outline_rounded);

  const RequisitesGroup(this.icon);
  final IconData icon;

  // The reader already filters web-only sections. Contacts always come last.
  static RequisitesGroup at(int index, int count) =>
      index == count - 1 ? contacts : values[index];

  bool get collapsible => this == bank || this == service;
}

class RequisitesCard extends StatelessWidget {
  const RequisitesCard({
    super.key,
    required this.group,
    required this.title,
    required this.body,
    required this.style,
    required this.expanded,
    required this.onToggle,
    required this.mailButton,
  });

  final RequisitesGroup group;
  final String title;
  final String body;
  final TextStyle style;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget Function(String) mailButton;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final company = group == RequisitesGroup.company;
    final open = !group.collapsible || expanded;
    final heading = Container(
      constraints: BoxConstraints(minHeight: company ? 50 : 56),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(group.icon, color: c.accent, size: 19),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              title,
              style: AppText.smallStrong.copyWith(
                fontSize: style.fontSize! - (company ? 1 : 0),
                color: company || (group.collapsible && open)
                    ? c.accent
                    : c.ink,
                height: 1.3,
                letterSpacing: -.28,
              ),
            ),
          ),
          if (group.collapsible) ...[
            const SizedBox(width: 8),
            Icon(
              open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              color: c.muted,
              size: 20,
            ),
          ],
        ],
      ),
    );
    return Material(
      color: company ? c.highlight : (c.dark ? c.veil : c.paper),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: company ? BorderSide.none : BorderSide(color: c.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            expanded: group.collapsible ? open : null,
            child: group.collapsible
                ? InkWell(
                    key: ValueKey('requisites-toggle-${group.name}'),
                    onTap: onToggle,
                    child: heading,
                  )
                : heading,
          ),
          if (open)
            Padding(
              key: ValueKey('requisites-body-${group.name}'),
              padding: const EdgeInsets.fromLTRB(15, 0, 15, 16),
              child: _fields(context),
            ),
        ],
      ),
    );
  }

  // Split only at a new "Label: " after a full stop. Abbreviations, decimal
  // points, e-mail addresses and all punctuation stay in the original values.
  static final _boundary = RegExp(r'\. (?=[^.:]+: )');

  Widget _fields(BuildContext context) {
    if (group == RequisitesGroup.address || group == RequisitesGroup.service) {
      return SelectableText(body, style: style);
    }
    final c = context.studio;
    final company = group == RequisitesGroup.company;
    final registration = group == RequisitesGroup.registration;
    final contacts = group == RequisitesGroup.contacts;
    final labelStyle = AppText.caption.copyWith(
      color: c.muted,
      fontSize: style.fontSize! * .85,
      fontWeight: FontWeight.w500,
    );
    final valueStyle = style.copyWith(
      color: contacts ? c.accent : c.ink,
      fontSize: style.fontSize! + (company ? 1 : 0),
      fontWeight: company || contacts ? FontWeight.w600 : FontWeight.w500,
      height: company ? 1.32 : 1.5,
      letterSpacing: company ? -.36 : -.08,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    final rows = <Widget>[];
    var start = 0;
    for (final end in [
      for (final m in _boundary.allMatches(body)) m.end - 1,
      body.length,
    ]) {
      final field = body.substring(start, end);
      start = end + 1;
      final split = field.indexOf(': ');
      if (split < 0) return SelectableText(body, style: style);
      final label = Text(field.substring(0, split + 1), style: labelStyle);
      final value = field.substring(split + 2);
      if (rows.isNotEmpty) {
        rows.add(
          registration
              ? Divider(height: 17, color: c.line)
              : const SizedBox(height: 11),
        );
      }
      if (registration && end != body.length) {
        rows.add(
          Wrap(
            spacing: 14,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              label,
              SelectableText(value, style: valueStyle),
            ],
          ),
        );
      } else {
        rows.add(label);
        rows.add(const SizedBox(height: 3));
        if (contacts) {
          final parts = value.split(', ');
          for (final (i, part) in parts.indexed) {
            final text = SelectableText(
              i == parts.length - 1 ? part : '$part,',
              style: valueStyle,
            );
            if (part.contains('@')) {
              final email = part.endsWith('.')
                  ? part.substring(0, part.length - 1)
                  : part;
              rows.add(
                Row(
                  children: [
                    Expanded(child: text),
                    mailButton(email),
                  ],
                ),
              );
            } else {
              rows.add(text);
            }
          }
        } else if (group == RequisitesGroup.bank &&
            RegExp(r'^\d{20}').hasMatch(value)) {
          rows.add(DocumentTitle(value, style: valueStyle, selectable: true));
        } else {
          rows.add(SelectableText(value, style: valueStyle));
        }
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}
