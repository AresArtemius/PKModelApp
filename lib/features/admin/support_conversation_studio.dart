part of 'admin_support_page.dart';

extension _StudioThread on _TicketDetail {
  Widget _conversation(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<_AdminSupportMessage>> messages,
    AsyncValue<List<_AdminSupportAttachment>> attachments,
    bool mine,
    bool colleague,
  ) {
    final c = context.studio;
    final ru = _russian(context);
    final group = _SupportGroup.of(ticket, currentAdminId);
    final menu = AdminPopupMenuButton<String>(
      tooltip: ru ? 'Действия' : 'Actions',
      options: [
        for (final status in _editableStatuses)
          AdminMenuOption(
            value: status,
            label: _status(status, ru),
            icon: ticket.status == status
                ? Icons.check_rounded
                : Icons.circle_outlined,
            enabled: mine && ticket.status != status,
          ),
        AdminMenuOption(
          value: 'delete',
          label: ru ? 'Удалить обращение' : 'Delete request',
          icon: Icons.delete_outline_rounded,
          destructive: true,
        ),
      ],
      onSelected: (s) => s == 'delete' ? onDelete() : onStatus(s),
      child: SizedBox.square(
        dimension: 44,
        child: Icon(Icons.more_horiz_rounded, color: c.ink),
      ),
    );
    final bar = Row(
      children: [
        if (onBack != null)
          IconButton(
            tooltip: ru ? 'К списку' : 'Back to list',
            onPressed: onBack,
            icon: Icon(Icons.arrow_back_rounded, color: c.muted, size: 20),
          ),
        Expanded(
          child: Text(
            group.label(ru),
            style: AppText.smallStrong.copyWith(color: c.muted),
          ),
        ),
        if (onBack != null &&
            MediaQuery.sizeOf(context).width >
                MediaQuery.textScalerOf(context).scale(330))
          const Flexible(
            child: FittedBox(fit: BoxFit.scaleDown, child: AdminWordmark()),
          ),
        menu,
      ],
    );
    final footer = mine
        ? _ReplyBox(
            controller: replyController,
            sending: sending,
            onSend: onReply,
          )
        : colleague
        ? Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.veil,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              children: [
                Icon(Icons.lock_outline_rounded, color: c.muted, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    ru
                        ? 'Отвечает другой администратор'
                        : 'Another administrator is replying',
                    style: AppText.smallStrong.copyWith(color: c.muted),
                  ),
                ),
              ],
            ),
          )
        : FilledButton(
            onPressed: claiming ? null : onClaim,
            child: Text(ru ? 'Взять в работу' : 'Claim'),
          );
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Text(
          ticket.subject,
          style: AppText.h2.copyWith(
            fontSize: 22,
            color: c.ink,
            letterSpacing: -.55,
          ),
        ),
        const SizedBox(height: 9),
        Text(
          '${_channelLabel(ticket.channel, ru)} · ${_categoryLabel(ticket.category, ru)}',
          style: AppText.small.copyWith(color: c.muted),
        ),
        const SizedBox(height: 9),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 6,
          spacing: 10,
          children: [
            _SupportStatus(ticket.status),
            Text(
              mine
                  ? (ru ? 'Назначено вам' : 'Assigned to you')
                  : colleague
                  ? (ru ? 'У коллеги' : 'Assigned to colleague')
                  : (ru ? 'Без назначения' : 'Unassigned'),
              style: AppText.caption.copyWith(color: c.muted),
            ),
          ],
        ),
        if (ticket.userId.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: SelectableText(
              'ID: ${ticket.userId}',
              style: AppText.caption.copyWith(color: c.muted),
            ),
          ),
        Divider(color: c.line, height: 28),
      ],
    );
    Widget retry(String label, VoidCallback onRetry) => Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(label, style: AppText.small.copyWith(color: c.accent)),
        TextButton(onPressed: onRetry, child: Text(ru ? 'Повторить' : 'Retry')),
      ],
    );
    final files = attachments.when(
      data: (items) => items.isEmpty
          ? const SizedBox.shrink()
          : SizedBox(
              height: 96,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => _AttachmentCard(attachment: items[i]),
              ),
            ),
      loading: () => const LinearProgressIndicator(),
      error: (_, _) => retry(
        ru ? 'Не удалось загрузить вложения' : 'Could not load attachments',
        () => ref.invalidate(adminSupportAttachmentsProvider(ticket.id)),
      ),
    );

    final thread = CustomScrollView(
      primary: false,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(child: heading),
        messages.when(
          data: (list) => list.isEmpty
              ? SliverToBoxAdapter(
                  child: Text(
                    ru ? 'Сообщений пока нет' : 'No messages yet',
                    style: AppText.small.copyWith(color: c.muted),
                  ),
                )
              : SliverList.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) => _StudioMessage(list[i]),
                ),
          loading: () => const SliverToBoxAdapter(
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) => SliverToBoxAdapter(
            child: retry(
              ru
                  ? 'Не удалось загрузить переписку'
                  : 'Could not load conversation',
              () => ref.invalidate(adminSupportMessagesProvider(ticket.id)),
            ),
          ),
        ),
        SliverToBoxAdapter(child: files),
        const SliverToBoxAdapter(child: SizedBox(height: 8)),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxHeight < 380;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bar,
            Expanded(child: thread),
            Padding(
              padding: EdgeInsets.symmetric(vertical: compact ? 4 : 12),
              child: footer,
            ),
          ],
        );
      },
    );
  }
}

class _ReplyBox extends StatelessWidget {
  const _ReplyBox({
    required this.controller,
    required this.onSend,
    required this.sending,
  });
  final TextEditingController controller;
  final VoidCallback onSend;
  final bool sending;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final ru = _russian(context);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: c.line),
        color: c.dark ? c.veil : c.paper,
      ),
      padding: const EdgeInsets.fromLTRB(13, 5, 5, 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              enabled: true,
              textCapitalization: TextCapitalization.sentences,
              maxLines: MediaQuery.textScalerOf(context).scale(16) > 20 ? 2 : 4,
              minLines: 1,
              maxLength: 5000,
              style: AppText.body.copyWith(color: c.ink),
              decoration: InputDecoration(
                hintText: ru ? 'Ответ пользователю…' : 'Reply to user…',
                counterText: '',
                filled: false,
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
          const SizedBox(width: 8),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (_, value, _) => IconButton.filled(
              tooltip: ru ? 'Отправить' : 'Send',
              style: IconButton.styleFrom(
                backgroundColor: c.action,
                foregroundColor: c.paper,
                minimumSize: const Size.square(44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              onPressed: sending || value.text.trim().isEmpty ? null : onSend,
              icon: sending
                  ? const SizedBox.square(
                      dimension: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.arrow_upward_rounded, size: 21),
            ),
          ),
        ],
      ),
    );
  }
}

class _StudioMessage extends StatelessWidget {
  const _StudioMessage(this.message);
  final _AdminSupportMessage message;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final ru = _russian(context);
    final admin = message.authorKind == 'admin';
    final author = switch (message.authorKind) {
      'admin' => ru ? 'Поддержка' : 'Support',
      'bot' => ru ? 'Бот' : 'Bot',
      'system' => ru ? 'Система' : 'System',
      _ => ru ? 'Пользователь' : 'User',
    };
    final time = _time(context, message.created);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Align(
        alignment: admin ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: EdgeInsets.only(left: admin ? 28 : 0, right: admin ? 0 : 28),
          constraints: const BoxConstraints(maxWidth: 560),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: admin
                ? Color.alphaBlend(
                    c.accent.withValues(alpha: c.dark ? 0.15 : 0.09),
                    c.paper,
                  )
                : c.dark
                ? c.veil
                : c.paper,
            border: Border.all(color: admin ? Colors.transparent : c.line),
            borderRadius: BorderRadius.circular(17).copyWith(
              bottomRight: admin ? const Radius.circular(5) : null,
              bottomLeft: admin ? null : const Radius.circular(5),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  author,
                  if (message.internal) ru ? 'Внутреннее' : 'Internal',
                  if (time.isNotEmpty) time,
                ].join(' · '),
                style: AppText.caption.copyWith(
                  color: admin ? c.accent : c.muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 5),
              SelectableText(
                message.body,
                style: AppText.body.copyWith(color: c.ink, fontSize: 15),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
