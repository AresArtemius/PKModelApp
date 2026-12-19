import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/features/legal/legal_documents.dart';
import 'package:modelapp/features/legal/requisites_card.dart';

void main() {
  final doc = legalDocumentByKind(LegalDocumentKind.requisites);
  for (final ru in [true, false]) {
    testWidgets(
      'Requisites reproduce all visible fields: ${ru ? 'ru' : 'en'}',
      (t) async {
        final all = ru ? doc.sectionsRu : doc.sectionsEn;
        final sections = doc.sections(ru);
        expect(sections, hasLength(kIsWeb ? 6 : 5));
        expect(sections.contains(all.singleWhere((s) => s.webOnly)), kIsWeb);
        expect(
          RequisitesGroup.at(sections.length - 1, sections.length),
          RequisitesGroup.contacts,
        );

        for (final (i, section) in sections.indexed) {
          final group = RequisitesGroup.at(i, sections.length);
          expect(group == RequisitesGroup.service, section.webOnly);
          await t.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: RequisitesCard(
                    group: group,
                    title: section.title,
                    body: section.body,
                    style: const TextStyle(fontSize: 15),
                    expanded: true,
                    onToggle: () {},
                    mailButton: (email) =>
                        Icon(Icons.mail, key: ValueKey(email)),
                  ),
                ),
              ),
            ),
          );
          expect(find.text(section.title), findsOneWidget);
          final body = find.byKey(ValueKey('requisites-body-${group.name}'));
          final pieces = t.widgetList<Widget>(
            find.descendant(
              of: body,
              matching: find.byWidgetPredicate(
                (w) => w is Text || w is SelectableText,
              ),
            ),
          );
          final rendered = pieces
              .map((w) => w is Text ? w.data : (w as SelectableText).data)
              .join(' ');
          expect(rendered, section.body);
          if (group == RequisitesGroup.contacts) {
            expect(
              find.byKey(const ValueKey('info@president-kids.ru')),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('artem@president-kids.ru')),
              findsOneWidget,
            );
          }
        }
      },
    );
  }
}
