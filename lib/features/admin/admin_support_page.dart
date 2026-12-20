import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth_providers.dart';
import '../../core/router.dart';
import '../../core/supabase_provider.dart';
import '../../ui/brand/brand_theme.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../support/support_unread_provider.dart';
import 'admin_shell_v2.dart';
import 'admin_style.dart';

part 'support_inbox_studio.dart';
part 'support_conversation_studio.dart';

final adminSupportAccessProvider = FutureProvider.autoDispose<bool>((
  ref,
) async {
  ref.watch(currentUserIdProvider);
  final result = await ref
      .read(supabaseProvider)
      .rpc('current_user_is_support_staff');
  return result == true;
});

/// How many tickets one request loads. The inbox says so when it is reached.
const _ticketLimit = 200;

final adminSupportTicketsProvider = FutureProvider.autoDispose
    .family<List<_AdminSupportTicket>, String>((ref, status) async {
      ref.watch(currentUserIdProvider);
      final sb = ref.read(supabaseProvider);
      const fields =
          'id,user_id,channel,category,subject,status,priority,assigned_to,created_at,updated_at';
      Future<List<Map<String, dynamic>>> load(bool preview) async {
        var query = sb
            .from('support_tickets')
            .select(
              preview
                  ? '$fields,support_messages(body,author_kind,is_internal)'
                  : fields,
            );
        if (status != 'all') query = query.eq('status', status);
        if (preview) {
          // A left embed keeps tickets with no public messages in the queue.
          return await query
              .eq('support_messages.is_internal', false)
              .order('updated_at', ascending: false)
              .order(
                'created_at',
                referencedTable: 'support_messages',
                ascending: false,
              )
              .limit(1, referencedTable: 'support_messages')
              .limit(_ticketLimit);
        }
        return await query
            .order('updated_at', ascending: false)
            .limit(_ticketLimit);
      }

      final List<Map<String, dynamic>> rows;
      try {
        rows = await load(adminV2);
      } on PostgrestException catch (error) {
        if (!adminV2 || !{'PGRST200', 'PGRST201'}.contains(error.code)) rethrow;
        // Older schema caches may not expose the relationship yet.
        return (await load(
          false,
        )).map(_AdminSupportTicket.fromMap).toList(growable: false);
      }
      return rows.map(_AdminSupportTicket.fromMap).toList(growable: false);
    });

final adminSupportMessagesProvider = FutureProvider.autoDispose
    .family<List<_AdminSupportMessage>, String>((ref, ticketId) async {
      final rows = await ref
          .read(supabaseProvider)
          .from('support_messages')
          .select('id,author_kind,body,is_internal,created_at')
          .eq('ticket_id', ticketId)
          .order('created_at', ascending: true);
      return rows.map(_AdminSupportMessage.fromMap).toList(growable: false);
    });

final adminSupportAttachmentsProvider = FutureProvider.autoDispose
    .family<List<_AdminSupportAttachment>, String>((ref, ticketId) async {
      final sb = ref.read(supabaseProvider);
      final rows = await sb
          .from('support_attachments')
          .select(
            'id,original_name,mime_type,size_bytes,storage_path,created_at',
          )
          .eq('ticket_id', ticketId)
          .order('created_at', ascending: true);
      return Future.wait(
        rows.map((row) async {
          final path = row['storage_path'] as String;
          final signedUrl = await sb.storage
              .from('support-attachments')
              .createSignedUrl(path, 900);
          return _AdminSupportAttachment.fromMap(row, signedUrl);
        }),
      );
    });

final adminSupportFaqProvider =
    FutureProvider.autoDispose<List<_SupportFaqItem>>((ref) async {
      final rows = await ref
          .read(supabaseProvider)
          .from('support_faq')
          .select('id,slug,question,answer,keywords,is_active,sort_order')
          .order('sort_order');
      return rows.map(_SupportFaqItem.fromMap).toList(growable: false);
    });

class AdminSupportPage extends ConsumerStatefulWidget {
  const AdminSupportPage({super.key});

  @override
  ConsumerState<AdminSupportPage> createState() => _AdminSupportPageState();
}

class _AdminSupportPageState extends ConsumerState<AdminSupportPage> {
  // Drafts live only while this page is open. An in-flight send must not
  // clear the next conversation, even when switching tickets on desktop.
  final _drafts = <(String, String), TextEditingController>{};
  final _outgoing = <(String, String)>{};
  final _claiming = <String>{};
  _SupportGroup _group = _SupportGroup.free;
  TextEditingController _draft(String admin, String id) =>
      _drafts.putIfAbsent((admin, id), () => TextEditingController());
  String _filter = 'all';
  String? _selectedId;

  bool get _ru => Localizations.localeOf(context).languageCode == 'ru';

  @override
  void dispose() {
    for (final draft in _drafts.values) {
      draft.dispose();
    }
    super.dispose();
  }

  Future<void> _sendReply(_AdminSupportTicket ticket) async {
    final sb = ref.read(supabaseProvider);
    final admin = sb.auth.currentUser?.id;
    if (admin == null || admin != ticket.assignedTo) return;
    final key = (admin, ticket.id);
    final draft = _draft(admin, ticket.id);
    final text = draft.text;
    final body = text.trim();
    if (body.isEmpty || _outgoing.contains(key)) return;
    setState(() => _outgoing.add(key));
    try {
      await sb.from('support_messages').insert({
        'ticket_id': ticket.id,
        'author_id': sb.auth.currentUser?.id,
        'author_kind': 'admin',
        'body': body,
        'source': 'admin',
      });
      if (!mounted || sb.auth.currentUser?.id != admin) return;
      if (draft.text == text) draft.clear();
      ref.invalidate(adminSupportMessagesProvider(ticket.id));
      ref.invalidate(adminSupportTicketsProvider(_filter));
      if (_selectedId != ticket.id) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _ru ? 'Ответ отправлен пользователю.' : 'Reply sent to the user.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted || sb.auth.currentUser?.id != admin) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _ru
                ? 'Не удалось отправить ответ: ${ticket.subject}'
                : 'Could not send reply: ${ticket.subject}',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _outgoing.remove(key));
    }
  }

  Future<void> _claimTicket(_AdminSupportTicket ticket) async {
    if (_claiming.contains(ticket.id)) return;
    setState(() => _claiming.add(ticket.id));
    try {
      final claimed = await ref
          .read(supabaseProvider)
          .rpc('claim_support_ticket', params: {'p_ticket_id': ticket.id});
      if (!mounted) return;
      if (adminV2 && claimed == true && _selectedId == ticket.id) {
        setState(() {
          _group = _SupportGroup.mine;
          _filter = 'all';
        });
      }
      ref.invalidate(adminSupportTicketsProvider(_filter));
      ref.invalidate(supportUnreadByTicketProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            claimed == true
                ? (_ru
                      ? 'Обращение назначено вам.'
                      : 'Request assigned to you.')
                : (_ru
                      ? 'Обращение уже взял другой администратор.'
                      : 'Another administrator has already claimed this request.'),
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _ru
                ? 'Не удалось назначить обращение.'
                : 'Could not assign request.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _claiming.remove(ticket.id));
    }
  }

  Future<void> _changeStatus(_AdminSupportTicket ticket, String status) async {
    final ru = _ru;
    final messenger = ScaffoldMessenger.of(context);
    final values = <String, dynamic>{
      'status': status,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      if (status == 'resolved')
        'resolved_at': DateTime.now().toUtc().toIso8601String(),
      if (status == 'closed')
        'closed_at': DateTime.now().toUtc().toIso8601String(),
    };
    // A failed change used to pass silently: the menu closed and nothing on
    // the screen said that the status had stayed as it was.
    try {
      final changed = await ref
          .read(supabaseProvider)
          .from('support_tickets')
          .update(values)
          .eq('id', ticket.id)
          .select('id');
      ref.invalidate(adminSupportTicketsProvider(_filter));
      if (!mounted) return;
      if (changed.isEmpty) {
        // No such ticket any more: the user or a colleague has deleted it.
        setState(() => _selectedId = null);
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              ru
                  ? 'Обращение уже удалено. Список обновлён.'
                  : 'The request has been deleted. The list is updated.',
            ),
          ),
        );
        return;
      }
      setState(() {});
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ru
                ? 'Не удалось изменить статус. Попробуйте ещё раз.'
                : 'Could not change the status. Try again.',
          ),
        ),
      );
    }
  }

  Future<void> _deleteTicket(_AdminSupportTicket ticket) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_ru ? 'Удалить обращение?' : 'Delete request?'),
        content: Text(
          _ru
              ? 'Обращение и вся переписка будут удалены без восстановления.'
              : 'The request and its entire conversation will be permanently deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(_ru ? 'Отмена' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(_ru ? 'Удалить' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref
          .read(supabaseProvider)
          .from('support_tickets')
          .delete()
          .eq('id', ticket.id);
      ref.invalidate(adminSupportTicketsProvider(_filter));
      setState(() => _selectedId = null);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_ru ? 'Обращение удалено.' : 'Request deleted.'),
        ),
      );
    } on PostgrestException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _ru ? 'Не удалось удалить обращение.' : 'Could not delete request.',
          ),
        ),
      );
    }
  }

  Widget _inbox(
    AsyncValue<List<_AdminSupportTicket>> data,
    String admin,
    Map<String, int> unread,
    bool split,
    VoidCallback openFaq,
  ) {
    final c = context.studio;
    final ru = _ru;
    final tickets = data.asData?.value;
    final selected = tickets
        ?.where(
          (t) => t.id == _selectedId && _SupportGroup.of(t, admin) == _group,
        )
        .firstOrNull;
    void back() => setState(() => _selectedId = null);
    final detail = selected == null
        ? null
        : _TicketDetail(
            key: ValueKey((admin, selected.id)),
            ticket: selected,
            replyController: _draft(admin, selected.id),
            sending: _outgoing.contains((admin, selected.id)),
            claiming: _claiming.contains(selected.id),
            currentAdminId: admin,
            onClaim: () => _claimTicket(selected),
            onBack: split ? null : back,
            onReply: () => _sendReply(selected),
            onStatus: (status) => _changeStatus(selected, status),
            onDelete: () => _deleteTicket(selected),
          );
    if (!split && detail != null) {
      return BackButtonListener(
        onBackButtonPressed: () async {
          if (ModalRoute.isCurrentOf(context) != true ||
              Navigator.of(context, rootNavigator: true).canPop()) {
            return false;
          }
          back();
          return true;
        },
        child: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: detail,
                ),
              ),
            ),
          ),
        ),
      );
    }
    Widget body() {
      if (data.hasError) {
        return _supportError(
          context,
          ru ? 'Не удалось загрузить обращения' : 'Could not load requests',
          () => ref.invalidate(adminSupportTicketsProvider(_filter)),
        );
      }
      if (tickets == null) {
        return const Center(child: CircularProgressIndicator());
      }
      final queue = _SupportInbox(
        tickets: tickets,
        group: _group,
        selectedId: selected?.id,
        admin: admin,
        filter: _filter,
        unread: unread,
        onRefresh: () async {
          ref.invalidate(supportUnreadByTicketProvider);
          // Failures are shown by the provider's error view.
          try {
            final provider = adminSupportTicketsProvider(_filter);
            ref.invalidate(provider);
            await ref.read(provider.future);
          } catch (_) {}
        },
        onGroup: (g) => setState(() {
          _group = g;
          _selectedId = null;
        }),
        onFilter: (f) => setState(() {
          _filter = f;
          _selectedId = null;
        }),
        onOpen: (ticket) {
          setState(() => _selectedId = ticket.id);
          markSupportTicketRead(ref, ticket.id);
        },
      );
      if (!split) {
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: queue,
          ),
        );
      }
      return LayoutBuilder(
        builder: (context, box) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: (box.maxWidth * .4).clamp(332.0, 430.0),
              child: queue,
            ),
            VerticalDivider(width: 36, thickness: 1, color: c.line),
            Expanded(
              child:
                  detail ??
                  Center(
                    child: Text(
                      ru ? 'Выберите обращение' : 'Select a request',
                      textAlign: TextAlign.center,
                      style: AppText.bodyStrong.copyWith(color: c.muted),
                    ),
                  ),
            ),
          ],
        ),
      );
    }

    return AdminPageScaffold(
      title: ru ? 'Поддержка' : 'Support',
      onBack: () => context.go(Routes.admin),
      actions: [
        if (MediaQuery.sizeOf(context).width >= kAdminShellWideBreakpoint)
          OutlinedButton.icon(
            onPressed: openFaq,
            icon: const Icon(Icons.help_outline_rounded, size: 17),
            label: const Text('FAQ'),
          )
        else
          IconButton(
            tooltip: 'FAQ',
            onPressed: openFaq,
            icon: Icon(Icons.help_outline_rounded, color: c.muted),
          ),
      ],
      children: [Expanded(child: body())],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final access = ref.watch(adminSupportAccessProvider);
    if (adminV2 && access.hasError) {
      return AdminPageScaffold(
        title: ru ? 'Поддержка' : 'Support',
        onBack: () => context.go(Routes.admin),
        children: [
          Expanded(
            child: _supportError(
              context,
              ru ? 'Не удалось проверить доступ' : 'Could not check access',
              () => ref.invalidate(adminSupportAccessProvider),
            ),
          ),
        ],
      );
    }
    final allowed = access.asData?.value;
    if (allowed != true) {
      if (allowed == false) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) context.go(Routes.support);
        });
      }
      return const Scaffold(
        body: Stack(
          children: [
            BrandBackground(),
            Center(child: CircularProgressIndicator()),
          ],
        ),
      );
    }
    final ticketsAsync = ref.watch(adminSupportTicketsProvider(_filter));
    final currentAdminId =
        ref.read(supabaseProvider).auth.currentUser?.id ?? '';
    final unreadByTicket = ref
        .watch(supportUnreadByTicketProvider)
        .maybeWhen(data: (value) => value, orElse: () => const <String, int>{});
    final width = MediaQuery.sizeOf(context).width;
    final split = width >= 900;
    final narrow = width < 700;
    void openFaq() => showDialog<void>(
      context: context,
      builder: (_) => const _FaqAdminDialog(),
    );
    if (adminV2) {
      return _inbox(
        ticketsAsync,
        currentAdminId,
        unreadByTicket,
        split,
        openFaq,
      );
    }
    return AdminPageScaffold(
      title: ru ? 'Обращения в поддержку' : 'Support inbox',
      subtitle: ru
          ? 'Обращения и ответы пользователям'
          : 'Requests and user replies',
      onBack: () => context.go(Routes.admin),
      brandBackground: true,
      padding: const EdgeInsets.all(kPagePadH),
      headerGap: 14,
      children: [
        if (!adminV2) ...[
          Row(
            children: [
              Expanded(
                child: _FilterBar(
                  value: _filter,
                  ru: ru,
                  onChanged: (value) => setState(() {
                    _filter = value;
                    _selectedId = null;
                  }),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const _FaqAdminDialog(),
                ),
                icon: const Icon(Icons.quiz_outlined),
                label: const Text('FAQ'),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        Expanded(
          child: ticketsAsync.when(
            data: (tickets) {
              final selected = tickets
                  .where((item) => item.id == _selectedId)
                  .firstOrNull;
              if (!split) {
                return selected == null
                    ? _TicketList(
                        tickets: tickets,
                        selectedId: _selectedId,
                        unreadByTicket: unreadByTicket,
                        onSelect: (ticket) {
                          setState(() => _selectedId = ticket.id);
                          markSupportTicketRead(ref, ticket.id);
                        },
                      )
                    : _TicketDetail(
                        ticket: selected,
                        replyController: _draft(currentAdminId, selected.id),
                        sending: _outgoing.contains((
                          currentAdminId,
                          selected.id,
                        )),
                        currentAdminId: currentAdminId,
                        narrow: narrow,
                        onClaim: () => _claimTicket(selected),
                        onBack: () => setState(() => _selectedId = null),
                        onReply: () => _sendReply(selected),
                        onStatus: (status) => _changeStatus(selected, status),
                        onDelete: () => _deleteTicket(selected),
                      );
              }
              return Row(
                children: [
                  SizedBox(
                    width: adminV2 ? 400 : 390,
                    child: _TicketList(
                      tickets: tickets,
                      selectedId: _selectedId,
                      unreadByTicket: unreadByTicket,
                      onSelect: (ticket) {
                        setState(() => _selectedId = ticket.id);
                        markSupportTicketRead(ref, ticket.id);
                      },
                    ),
                  ),
                  SizedBox(width: adminV2 ? 28 : 14),
                  Expanded(
                    child: selected == null
                        ? const _EmptyDetail()
                        : _TicketDetail(
                            ticket: selected,
                            replyController: _draft(
                              currentAdminId,
                              selected.id,
                            ),
                            sending: _outgoing.contains((
                              currentAdminId,
                              selected.id,
                            )),
                            currentAdminId: currentAdminId,
                            onClaim: () => _claimTicket(selected),
                            onReply: () => _sendReply(selected),
                            onStatus: (status) =>
                                _changeStatus(selected, status),
                            onDelete: () => _deleteTicket(selected),
                          ),
                  ),
                ],
              );
            },
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => adminV2
                ? AdminEmptyV2(
                    text: ru
                        ? 'Не удалось загрузить обращения: $error'
                        : 'Could not load requests: $error',
                    error: true,
                  )
                : Center(
                    child: Text(
                      ru
                          ? 'Не удалось загрузить обращения: $error'
                          : 'Could not load requests: $error',
                      textAlign: TextAlign.center,
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.value,
    required this.ru,
    required this.onChanged,
  });
  final String value;
  final bool ru;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    decoration: adminCardDecoration(),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: value,
        isExpanded: true,
        items: _filterStatuses
            .map(
              (status) => DropdownMenuItem(
                value: status,
                child: Text(_supportStatus(status, ru)),
              ),
            )
            .toList(growable: false),
        onChanged: (next) {
          if (next != null) onChanged(next);
        },
      ),
    ),
  );
}

class _TicketList extends StatelessWidget {
  const _TicketList({
    required this.tickets,
    required this.selectedId,
    required this.unreadByTicket,
    required this.onSelect,
  });
  final List<_AdminSupportTicket> tickets;
  final String? selectedId;
  final Map<String, int> unreadByTicket;
  final ValueChanged<_AdminSupportTicket> onSelect;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    if (tickets.isEmpty) {
      return _EmptyDetail(
        text: ru ? 'Новых обращений нет.' : 'No new requests.',
      );
    }
    return ListView.separated(
      padding: adminV2 ? const EdgeInsets.only(bottom: 24) : EdgeInsets.zero,
      itemCount: tickets.length,
      separatorBuilder: (_, _) =>
          adminV2 ? const SizedBox.shrink() : const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final ticket = tickets[index];
        final selected = ticket.id == selectedId;
        final unreadCount = unreadByTicket[ticket.id] ?? 0;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => onSelect(ticket),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: adminCardDecoration().copyWith(
                border: Border.all(
                  color: selected ? BrandTheme.redTop : kBorderColor,
                  width: selected ? 1.5 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          ticket.subject,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (unreadCount > 0) ...[
                        _AdminUnreadBadge(count: unreadCount),
                        const SizedBox(width: 8),
                      ],
                      _PriorityDot(priority: ticket.priority),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    '${_channelLabel(ticket.channel, ru)} • ${_categoryLabel(ticket.category, ru)} • ${_supportStatus(ticket.status, ru)}',
                    style: const TextStyle(
                      color: kTextMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${ru ? 'Пользователь' : 'User'}: ${ticket.userId}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kTextMuted, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AdminUnreadBadge extends StatelessWidget {
  const _AdminUnreadBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    alignment: Alignment.center,
    decoration: const BoxDecoration(
      color: BrandTheme.redTop,
      borderRadius: BorderRadius.all(Radius.circular(999)),
    ),
    child: Text(
      count > 99 ? '99+' : '$count',
      style: const TextStyle(
        color: Colors.white,
        fontSize: 12,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _FaqAdminDialog extends ConsumerWidget {
  const _FaqAdminDialog();

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref, [
    _SupportFaqItem? item,
    _FaqDraft? typed,
  ]) async {
    final draft = await showDialog<_FaqDraft>(
      context: context,
      builder: (_) => _FaqEditDialog(item: item, draft: typed),
    );
    if (draft == null) return;
    final values = {
      'question': draft.question,
      'answer': draft.answer,
      'keywords': draft.keywords,
      'is_active': draft.active,
      'sort_order': draft.sortOrder,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      final table = ref.read(supabaseProvider).from('support_faq');
      if (item == null) {
        await table.insert({
          ...values,
          'slug': 'admin_${DateTime.now().microsecondsSinceEpoch}',
        });
      } else {
        await table.update(values).eq('id', item.id);
      }
      ref.invalidate(adminSupportFaqProvider);
    } catch (_) {
      // A failed save used to close the form and lose the text without a
      // word. Now the form opens again with what was typed and says so.
      if (!context.mounted) return;
      await _edit(context, ref, item, draft);
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    _SupportFaqItem item,
  ) async {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    // One tap on the bin used to delete the entry at once.
    final confirmed = await showAdminConfirmDialog(
      context: context,
      // No acronym next to the question mark: the dialog's sentence case
      // would print «faq?».
      title: ru ? 'Удалить этот вопрос?' : 'Delete this question?',
      message: ru
          ? '${item.question}\n\nВопрос и ответ будут удалены без восстановления. Чтобы только скрыть вопрос, откройте его и выключите «Активный вопрос».'
          : '${item.question}\n\nThe question and the answer will be deleted for good. To only hide the entry, open it and switch «Active question» off.',
      confirmLabel: ru ? 'Удалить' : 'Delete',
      destructive: true,
    );
    if (!confirmed) return;
    try {
      await ref
          .read(supabaseProvider)
          .from('support_faq')
          .delete()
          .eq('id', item.id);
      ref.invalidate(adminSupportFaqProvider);
    } catch (_) {
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(
            ru ? 'Не удалось удалить вопрос' : 'Could not delete the entry',
          ),
          content: Text(
            ru
                ? 'Вопрос остался в FAQ. Проверьте соединение и попробуйте ещё раз.'
                : 'The entry is still in the FAQ. Check the connection and try again.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: Text(ru ? 'Понятно' : 'OK'),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final items = ref.watch(adminSupportFaqProvider);
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      titlePadding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      actionsPadding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
      title: Text(ru ? 'FAQ поддержки' : 'Support FAQ'),
      content: SizedBox(
        width: 760,
        height: 560,
        child: items.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: Text(
              ru ? 'Не удалось загрузить FAQ.' : 'Could not load FAQ.',
            ),
          ),
          data: (rows) => rows.isEmpty
              ? Center(
                  child: Text(ru ? 'Вопросов пока нет.' : 'No questions yet.'),
                )
              : ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const Divider(),
                  itemBuilder: (_, index) {
                    final item = rows[index];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              item.active
                                  ? Icons.check_circle_rounded
                                  : Icons.pause_circle_rounded,
                              size: 18,
                              color: item.active
                                  ? context.studio.success
                                  : context.studio.muted,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                item.active
                                    ? (ru ? 'Активен' : 'Active')
                                    : (ru ? 'Скрыт' : 'Hidden'),
                                style: AppText.caption.copyWith(
                                  color: context.studio.muted,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: ru ? 'Удалить FAQ' : 'Delete FAQ',
                              onPressed: () => _delete(context, ref, item),
                              icon: const Icon(Icons.delete_outline_rounded),
                            ),
                          ],
                        ),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            item.question,
                            style: AppText.bodyStrong.copyWith(
                              color: context.studio.ink,
                            ),
                          ),
                          subtitle: Text(
                            item.answer,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => _edit(context, ref, item),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(ru ? 'Закрыть' : 'Close'),
        ),
        FilledButton.icon(
          onPressed: () => _edit(context, ref),
          icon: const Icon(Icons.add_rounded),
          label: Text(ru ? 'Добавить вопрос' : 'Add question'),
        ),
      ],
    );
  }
}

class _FaqEditDialog extends StatefulWidget {
  const _FaqEditDialog({this.item, this.draft});
  final _SupportFaqItem? item;

  /// What was typed before a save that failed: the form opens with it again.
  final _FaqDraft? draft;

  @override
  State<_FaqEditDialog> createState() => _FaqEditDialogState();
}

class _FaqEditDialogState extends State<_FaqEditDialog> {
  late final TextEditingController _question;
  late final TextEditingController _answer;
  late final TextEditingController _keywords;
  late final TextEditingController _sortOrder;
  late bool _active;

  /// Why the form is still open: the save failed, or the text is too short.
  String? _problem;

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    final draft = widget.draft;
    _question = TextEditingController(
      text: draft?.question ?? item?.question ?? '',
    );
    _answer = TextEditingController(text: draft?.answer ?? item?.answer ?? '');
    _keywords = TextEditingController(
      text: (draft?.keywords ?? item?.keywords)?.join(', ') ?? '',
    );
    _sortOrder = TextEditingController(
      text: '${draft?.sortOrder ?? item?.sortOrder ?? 100}',
    );
    _active = draft?.active ?? item?.active ?? true;
    if (draft != null) _problem = 'save';
  }

  @override
  void dispose() {
    _question.dispose();
    _answer.dispose();
    _keywords.dispose();
    _sortOrder.dispose();
    super.dispose();
  }

  void _save() {
    final question = _question.text.trim();
    final answer = _answer.text.trim();
    if (question.length < 3 || answer.length < 3) {
      // The button used to do nothing here, with no explanation.
      setState(() => _problem = 'short');
      return;
    }
    Navigator.of(context).pop(
      _FaqDraft(
        question: question,
        answer: answer,
        keywords: _keywords.text
            .split(',')
            .map((value) => value.trim().toLowerCase())
            .where((value) => value.isNotEmpty)
            .toList(growable: false),
        active: _active,
        sortOrder: int.tryParse(_sortOrder.text.trim()) ?? 100,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      titlePadding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      actionsPadding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      title: keyboard
          ? null
          : Text(
              widget.item == null
                  ? (ru ? 'Новый вопрос' : 'New question')
                  : (ru ? 'Изменить FAQ' : 'Edit FAQ'),
            ),
      content: SizedBox(
        width: 620,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (event) {
            if (event.depth == 0 &&
                MediaQuery.viewInsetsOf(context).bottom > 0) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                final field = FocusManager.instance.primaryFocus?.context
                    ?.findAncestorStateOfType<EditableTextState>();
                if (field != null &&
                    ModalRoute.of(field.context) == ModalRoute.of(context)) {
                  Scrollable.ensureVisible(field.context, alignment: .5);
                }
              });
            }
            return false;
          },
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_problem != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _problem == 'save'
                            ? (ru
                                  ? 'Не удалось сохранить. Текст на месте: проверьте соединение и нажмите «Сохранить» ещё раз.'
                                  : 'Could not save. Your text is kept: check the connection and press Save again.')
                            : (ru
                                  ? 'Вопрос и ответ должны быть не короче трёх символов.'
                                  : 'The question and the answer need at least three characters each.'),
                        key: const ValueKey('faq-problem'),
                        style: AppText.small.copyWith(
                          color: context.studio.accent,
                        ),
                      ),
                    ),
                  ),
                TextField(
                  textCapitalization: TextCapitalization.sentences,
                  controller: _question,
                  decoration: InputDecoration(
                    labelText: ru ? 'Вопрос' : 'Question',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  textCapitalization: TextCapitalization.sentences,
                  controller: _answer,
                  minLines: 2,
                  maxLines: 8,
                  decoration: InputDecoration(
                    labelText: ru ? 'Ответ' : 'Answer',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  textCapitalization: TextCapitalization.sentences,
                  controller: _keywords,
                  decoration: InputDecoration(
                    labelText: ru
                        ? 'Ключевые слова через запятую'
                        : 'Keywords separated by commas',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _sortOrder,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: ru ? 'Порядок' : 'Sort order',
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _active,
                  onChanged: (value) => setState(() => _active = value),
                  title: Text(ru ? 'Активный вопрос' : 'Active question'),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(ru ? 'Отмена' : 'Cancel'),
        ),
        FilledButton(onPressed: _save, child: Text(ru ? 'Сохранить' : 'Save')),
      ],
    );
  }
}

class _TicketDetail extends ConsumerWidget {
  const _TicketDetail({
    required this.ticket,
    required this.replyController,
    required this.sending,
    required this.currentAdminId,
    required this.onClaim,
    required this.onReply,
    required this.onStatus,
    required this.onDelete,
    this.claiming = false,
    super.key,
    this.onBack,
    this.narrow = false,
  });
  final _AdminSupportTicket ticket;
  final TextEditingController replyController;
  final bool sending;
  final String currentAdminId;
  final VoidCallback onClaim;
  final VoidCallback onReply;
  final ValueChanged<String> onStatus;
  final VoidCallback onDelete;
  final bool claiming;
  final VoidCallback? onBack;
  final bool narrow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final messages = ref.watch(adminSupportMessagesProvider(ticket.id));
    final attachments = ref.watch(adminSupportAttachmentsProvider(ticket.id));
    final assignedToMe = ticket.assignedTo == currentAdminId;
    final assignedElsewhere =
        ticket.assignedTo != null && ticket.assignedTo != currentAdminId;
    if (adminV2) {
      return _conversation(
        context,
        ref,
        messages,
        attachments,
        assignedToMe,
        assignedElsewhere,
      );
    }
    return Container(
      padding: adminV2 ? EdgeInsets.zero : const EdgeInsets.all(18),
      decoration: adminV2 ? null : adminCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (onBack != null)
                IconButton(
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ticket.subject,
                      style: adminV2
                          ? AppText.h2
                          : const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                            ),
                    ),
                    Text(
                      '${_channelLabel(ticket.channel, ru)} • ${_categoryLabel(ticket.category, ru)} • ${ticket.userId}',
                      style: adminV2
                          ? AppText.caption
                          : const TextStyle(color: kTextMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              IconButton(
                tooltip: ru ? 'Удалить обращение' : 'Delete request',
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded),
              ),
              DropdownButton<String>(
                value: ticket.status,
                items: _editableStatuses
                    .map(
                      (status) => DropdownMenuItem(
                        value: status,
                        child: Text(_supportStatus(status, ru)),
                      ),
                    )
                    .toList(growable: false),
                onChanged: assignedToMe
                    ? (value) {
                        if (value != null) onStatus(value);
                      }
                    : null,
              ),
            ],
          ),
          const Divider(height: 24),
          if (!assignedToMe) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: adminV2
                    ? Tokens.surfaceAlt
                    : assignedElsewhere
                    ? const Color(0xFFF3F3F3)
                    : BrandTheme.redTop.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(adminV2 ? 10 : 12),
                border: adminV2 ? null : Border.all(color: kBorderColor),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      assignedElsewhere
                          ? (ru
                                ? 'Обращение назначено другому администратору.'
                                : 'Request assigned to another administrator.')
                          : (ru
                                ? 'Обращение пока никому не назначено.'
                                : 'This request has not been assigned yet.'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (!assignedElsewhere)
                    FilledButton(
                      onPressed: onClaim,
                      child: Text(
                        adminV2
                            ? (ru ? 'Взять в работу' : 'Claim')
                            : (ru ? 'ВЗЯТЬ В РАБОТУ' : 'CLAIM'),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ] else ...[
            if (adminV2)
              AdminStatusV2(
                text: ru ? 'Назначено вам' : 'Assigned to you',
                color: Tokens.success,
              )
            else
              Text(
                ru ? 'НАЗНАЧЕНО ВАМ' : 'ASSIGNED TO YOU',
                style: TextStyle(
                  color: BrandTheme.redTop,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            const SizedBox(height: 10),
          ],
          Expanded(
            child: messages.when(
              data: (items) => ListView.separated(
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, index) =>
                    _MessageBubble(message: items[index]),
              ),
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => Center(
                child: Text(
                  ru
                      ? 'Не удалось загрузить переписку.'
                      : 'Could not load the conversation.',
                ),
              ),
            ),
          ),
          attachments.when(
            data: (items) => items.isEmpty
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: SizedBox(
                      height: 112,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (_, index) =>
                            _AttachmentCard(attachment: items[index]),
                      ),
                    ),
                  ),
            loading: () => const SizedBox.shrink(),
            error: (_, _) => const SizedBox.shrink(),
          ),
          const SizedBox(height: 12),
          TextField(
            textCapitalization: TextCapitalization.sentences,
            controller: replyController,
            minLines: 2,
            maxLines: 5,
            maxLength: 5000,
            decoration: InputDecoration(
              hintText: ru ? 'Ответ пользователю…' : 'Reply to user…',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: sending || !assignedToMe ? null : onReply,
            icon: const Icon(Icons.send_rounded),
            label: Text(
              sending
                  ? (ru ? 'ОТПРАВКА…' : 'SENDING…')
                  : (ru ? 'ОТПРАВИТЬ ОТВЕТ' : 'SEND REPLY'),
            ),
          ),
        ],
      ),
    );
  }

  /// Flat v2 conversation: header with a «⋯» menu (status, delete),
  /// status line, bubbles, attachments, composer at the bottom.
}

class _AttachmentCard extends StatelessWidget {
  const _AttachmentCard({required this.attachment});

  final _AdminSupportAttachment attachment;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => launchUrl(
        Uri.parse(attachment.signedUrl),
        mode: LaunchMode.externalApplication,
      ),
      child: Container(
        width: 150,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          border: Border.all(color: kBorderColor),
          borderRadius: BorderRadius.circular(12),
          color: adminV2 ? context.studio.veil : const Color(0xFFF5F5F5),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.network(
              attachment.signedUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  const Center(child: Icon(Icons.image_not_supported_outlined)),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                color: Colors.black.withValues(alpha: 0.72),
                child: Text(
                  attachment.originalName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});
  final _AdminSupportMessage message;

  @override
  Widget build(BuildContext context) {
    final admin = message.authorKind == 'admin';
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return Align(
      alignment: admin ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 620),
        padding: adminV2
            ? const EdgeInsets.fromLTRB(12, 8, 12, 10)
            : const EdgeInsets.all(12),
        decoration: adminV2
            ? BoxDecoration(
                color: admin ? Tokens.ink : Tokens.surfaceAlt,
                borderRadius: BorderRadius.circular(Tokens.radiusMd),
              )
            : BoxDecoration(
                color: admin ? const Color(0xFFEDEDED) : Colors.white,
                border: Border.all(color: kBorderColor),
                borderRadius: BorderRadius.circular(14),
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              admin
                  ? (ru ? 'Администратор' : 'Administrator')
                  : (ru ? 'Пользователь' : 'User'),
              style: adminV2
                  ? AppText.caption.copyWith(
                      color: admin
                          ? Colors.white.withValues(alpha: 0.7)
                          : Tokens.textSecondary,
                    )
                  : TextStyle(
                      color: admin ? BrandTheme.redTop : kTextMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
            ),
            const SizedBox(height: 4),
            Text(
              message.body,
              style: adminV2
                  ? AppText.body.copyWith(
                      fontSize: 15,
                      color: admin ? Colors.white : Tokens.text,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyDetail extends StatelessWidget {
  const _EmptyDetail({this.text});
  final String? text;

  @override
  Widget build(BuildContext context) => Container(
    alignment: adminV2 ? Alignment.topLeft : Alignment.center,
    padding: adminV2 ? const EdgeInsets.fromLTRB(8, 24, 8, 8) : null,
    decoration: adminV2 ? null : adminCardDecoration(),
    child: Text(
      text ??
          (Localizations.localeOf(context).languageCode == 'ru'
              ? 'Выберите обращение слева.'
              : 'Select a request on the left.'),
      textAlign: adminV2 ? TextAlign.left : TextAlign.center,
      style: adminV2
          ? AppText.small.copyWith(color: Tokens.textSecondary)
          : const TextStyle(color: kTextMuted, fontWeight: FontWeight.w600),
    ),
  );
}

class _PriorityDot extends StatelessWidget {
  const _PriorityDot({required this.priority});
  final String priority;

  @override
  Widget build(BuildContext context) => Container(
    width: 9,
    height: 9,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: switch (priority) {
        'urgent' => Tokens.danger,
        'high' => Tokens.warning,
        _ => Tokens.borderStrong,
      },
    ),
  );
}

class _AdminSupportTicket {
  const _AdminSupportTicket({
    required this.id,
    required this.userId,
    required this.channel,
    required this.category,
    required this.subject,
    required this.status,
    required this.priority,
    required this.assignedTo,
    required this.updated,
    required this.preview,
  });

  factory _AdminSupportTicket.fromMap(Map<String, dynamic> map) =>
      _AdminSupportTicket(
        id: (map['id'] ?? '').toString(),
        userId: (map['user_id'] ?? '').toString(),
        channel: (map['channel'] ?? 'in_app').toString(),
        category: (map['category'] ?? 'other').toString(),
        subject: (map['subject'] ?? '').toString(),
        status: (map['status'] ?? 'new').toString(),
        priority: (map['priority'] ?? 'normal').toString(),
        assignedTo: (map['assigned_to'] as String?)?.trim(),
        updated: DateTime.tryParse(
          '${map['updated_at'] ?? map['created_at']}',
        )?.toLocal(),
        preview: _latestPublicMessage(map['support_messages']),
      );

  final String id;
  final String userId;
  final String channel;
  final String category;
  final String subject;
  final String status;
  final String priority;
  final String? assignedTo;
  final DateTime? updated;
  final _AdminSupportMessage? preview;
}

class _AdminSupportAttachment {
  const _AdminSupportAttachment({
    required this.id,
    required this.originalName,
    required this.mimeType,
    required this.sizeBytes,
    required this.signedUrl,
  });

  factory _AdminSupportAttachment.fromMap(
    Map<String, dynamic> map,
    String signedUrl,
  ) {
    return _AdminSupportAttachment(
      id: map['id'] as String,
      originalName: map['original_name'] as String,
      mimeType: map['mime_type'] as String,
      sizeBytes: (map['size_bytes'] as num).toInt(),
      signedUrl: signedUrl,
    );
  }

  final String id;
  final String originalName;
  final String mimeType;
  final int sizeBytes;
  final String signedUrl;
}

class _AdminSupportMessage {
  const _AdminSupportMessage({
    required this.authorKind,
    required this.body,
    required this.created,
    required this.internal,
  });

  factory _AdminSupportMessage.fromMap(Map<String, dynamic> map) =>
      _AdminSupportMessage(
        authorKind: (map['author_kind'] ?? 'user').toString(),
        body: (map['body'] ?? '').toString(),
        internal: map['is_internal'] == true,
        created: DateTime.tryParse('${map['created_at']}')?.toLocal(),
      );

  final String authorKind;
  final String body;
  final DateTime? created;
  final bool internal;
}

class _SupportFaqItem {
  const _SupportFaqItem({
    required this.id,
    required this.question,
    required this.answer,
    required this.keywords,
    required this.active,
    required this.sortOrder,
  });

  factory _SupportFaqItem.fromMap(Map<String, dynamic> map) => _SupportFaqItem(
    id: (map['id'] ?? '').toString(),
    question: (map['question'] ?? '').toString(),
    answer: (map['answer'] ?? '').toString(),
    keywords: (map['keywords'] as List? ?? const [])
        .map((value) => value.toString())
        .toList(growable: false),
    active: map['is_active'] == true,
    sortOrder: int.tryParse((map['sort_order'] ?? 100).toString()) ?? 100,
  );

  final String id;
  final String question;
  final String answer;
  final List<String> keywords;
  final bool active;
  final int sortOrder;
}

class _FaqDraft {
  const _FaqDraft({
    required this.question,
    required this.answer,
    required this.keywords,
    required this.active,
    required this.sortOrder,
  });

  final String question;
  final String answer;
  final List<String> keywords;
  final bool active;
  final int sortOrder;
}

const _filterStatuses = [
  'all',
  'queued_for_admin',
  'in_progress',
  'waiting_for_user',
  'resolved',
  'closed',
];
const _editableStatuses = [
  'queued_for_admin',
  'in_progress',
  'waiting_for_user',
  'resolved',
  'closed',
];

String _supportStatus(String status, bool ru) {
  if (status == 'all') return ru ? 'Все обращения' : 'All requests';
  if (!ru) return status.replaceAll('_', ' ');
  return switch (status) {
    'queued_for_admin' => 'Ожидает администратора',
    'in_progress' => 'В работе',
    'waiting_for_user' => 'Ждёт пользователя',
    'resolved' => 'Решено',
    'closed' => 'Закрыто',
    _ => 'Новое',
  };
}

String _categoryLabel(String category, bool ru) => switch (category) {
  'account' => ru ? 'Аккаунт' : 'Account',
  'profile' => ru ? 'Анкета' : 'Profile',
  'moderation' => ru ? 'Модерация' : 'Moderation',
  'billing' => ru ? 'Оплата' : 'Billing',
  'casting' => ru ? 'Кастинги' : 'Castings',
  'security' => ru ? 'Безопасность' : 'Security',
  _ => ru ? 'Другое' : 'Other',
};

String _channelLabel(String channel, bool ru) => switch (channel) {
  'telegram' => 'Telegram',
  'email' => 'Email',
  'admin' => ru ? 'Админ' : 'Admin',
  _ => ru ? 'Приложение' : 'App',
};
