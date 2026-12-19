import 'package:flutter/material.dart';

import '../../core/session_dialog.dart';
import '../../gen_l10n/app_localizations.dart';
import '../../ui/brand/studio_theme.dart';

enum _ChatAction { profile, casting, delete }

class ChatActionsMenu extends StatefulWidget {
  const ChatActionsMenu({
    super.key,
    required this.title,
    required this.onDeleteChat,
    this.onOpenProfile,
    this.onOpenCasting,
  });

  final String title;
  final Future<void> Function() onDeleteChat;
  final VoidCallback? onOpenProfile;
  final VoidCallback? onOpenCasting;

  @override
  State<ChatActionsMenu> createState() => _ChatActionsMenuState();
}

class _ChatActionsMenuState extends State<ChatActionsMenu> {
  bool _busy = false;

  Future<void> _select(_ChatAction action) async {
    if (_busy) return;
    switch (action) {
      case _ChatAction.profile:
        widget.onOpenProfile?.call();
        return;
      case _ChatAction.casting:
        widget.onOpenCasting?.call();
        return;
      case _ChatAction.delete:
        break;
    }

    final t = AppLocalizations.of(context)!;
    final title = widget.title.trim();
    final onDelete = widget.onDeleteChat;
    setState(() => _busy = true);
    try {
      final confirmed = await showSessionDialog<bool>(
        context: context,
        builder: (dialog) {
          void finish(bool result) {
            if (ModalRoute.of(dialog)?.isCurrent == true) {
              Navigator.of(dialog).pop(result);
            }
          }

          return AlertDialog(
            scrollable: true,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 24,
            ),
            constraints: const BoxConstraints(maxWidth: 420),
            title: Text(t.deleteChatConfirm),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title.isNotEmpty) ...[
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                ],
                Text(t.deleteChatWarning),
              ],
            ),
            actions: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton(
                    autofocus: true,
                    onPressed: () => finish(false),
                    child: Text(t.cancel),
                  ),
                  SizedBox(height: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: context.studio.accent,
                      foregroundColor: context.studio.paper,
                    ),
                    onPressed: () => finish(true),
                    child: Text(
                      t.deleteChatForBoth,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      );
      if (mounted && confirmed == true) await onDelete();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ru = t.localeName.startsWith('ru');
    return PopupMenuButton<_ChatAction>(
      enabled: !_busy,
      tooltip: t.chatActions,
      position: PopupMenuPosition.under,
      icon: Icon(Icons.more_vert_rounded, color: context.studio.ink),
      onSelected: _select,
      itemBuilder: (context) => [
        if (widget.onOpenProfile != null)
          PopupMenuItem(
            value: _ChatAction.profile,
            child: Text(ru ? 'Открыть анкету' : 'Open profile'),
          ),
        if (widget.onOpenCasting != null)
          PopupMenuItem(
            value: _ChatAction.casting,
            child: Text(ru ? 'Открыть кастинг' : 'Open casting'),
          ),
        if (widget.onOpenProfile != null || widget.onOpenCasting != null)
          const PopupMenuDivider(),
        PopupMenuItem(
          value: _ChatAction.delete,
          child: Text(
            t.deleteChatForBoth,
            style: TextStyle(color: context.studio.accent),
          ),
        ),
      ],
    );
  }
}
