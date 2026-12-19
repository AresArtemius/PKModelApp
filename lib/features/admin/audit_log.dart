import '../../core/admin_action_log_service.dart';
import '../../core/profile_action_log_service.dart';

const auditLimit = 300;

enum AuditLogScope { all, profile, admin }

class AuditLogData {
  AuditLogData({required this.profileLogs, required this.adminLogs});

  final List<ProfileActionLogEntry>? profileLogs;
  final List<AdminActionLogEntry>? adminLogs;
  bool get profileLogAvailable => profileLogs != null;
  bool get adminLogAvailable => adminLogs != null;

  late final List<AuditLogItem> items = _merge();
  List<AuditLogItem> _merge() {
    final result = <AuditLogItem>[
      for (final item in profileLogs ?? const <ProfileActionLogEntry>[])
        AuditLogItem.profile(item),
      for (final item in adminLogs ?? const <AdminActionLogEntry>[])
        AuditLogItem.admin(item),
    ];
    result.sort((a, b) {
      final left = a.createdAt;
      final right = b.createdAt;
      if (left == null || right == null) {
        if (left != right) return left == null ? 1 : -1;
        return a.id.compareTo(b.id);
      }
      final order = right.compareTo(left);
      return order == 0 ? a.id.compareTo(b.id) : order;
    });
    return result;
  }
}

class AuditLogItem {
  const AuditLogItem._({
    required this.id,
    required this.scope,
    required this.actionType,
    required this.title,
    required this.description,
    required this.actorLabel,
    required this.actorName,
    required this.actorCompany,
    required this.actorUserId,
    required this.status,
    required this.relatedTable,
    required this.relatedId,
    required this.relatedText,
    required this.templateKey,
    required this.templateBody,
    required this.metadata,
    required this.profileId,
    required this.createdAt,
    required this.deliveredAt,
    required this.readAt,
  });

  factory AuditLogItem.profile(ProfileActionLogEntry item) {
    return AuditLogItem._(
      id: 'profile:${item.id}',
      scope: AuditLogScope.profile,
      actionType: item.actionType,
      title: item.title,
      description: item.description,
      actorLabel: item.actorLabel,
      actorName: item.actorName,
      actorCompany: item.actorCompany,
      actorUserId: item.actorUserId,
      status: item.status,
      relatedTable: item.relatedTable,
      relatedId: item.relatedId,
      relatedText: item.relatedText,
      templateKey: item.templateKey,
      templateBody: item.templateBody,
      metadata: const <String, dynamic>{},
      profileId: item.profileId,
      createdAt: item.createdAt,
      deliveredAt: item.deliveredAt,
      readAt: item.readAt,
    );
  }

  factory AuditLogItem.admin(AdminActionLogEntry item) {
    return AuditLogItem._(
      id: 'admin:${item.id}',
      scope: AuditLogScope.admin,
      actionType: item.actionType,
      title: item.title,
      description: item.description,
      actorLabel: item.actorLabel,
      actorName: item.actorName,
      actorCompany: item.actorCompany,
      actorUserId: item.actorUserId,
      status: item.status,
      relatedTable: item.targetTable,
      relatedId: item.targetId,
      relatedText: item.targetText,
      templateKey: '',
      templateBody: '',
      metadata: item.metadata,
      profileId: '',
      createdAt: item.createdAt,
      deliveredAt: null,
      readAt: null,
    );
  }

  final String id;
  final AuditLogScope scope;
  final String actionType;
  final String title;
  final String description;
  final String actorLabel;
  final String actorName;
  final String actorCompany;
  final String actorUserId;
  final String status;
  final String relatedTable;
  final String relatedId;
  final String relatedText;
  final String templateKey;
  final String templateBody;
  final Map<String, dynamic> metadata;
  final String profileId;
  final DateTime? createdAt;
  final DateTime? deliveredAt;
  final DateTime? readAt;

  bool get isAdminAction => scope == AuditLogScope.admin;

  String get displayActor =>
      [actorName, actorCompany].where((v) => v.isNotEmpty).join(' · ');
  String get previous => _metadataString('previous_status');
  String get next => _metadataString('next_status');
  String _metadataString(String key) {
    final value = metadata[key];
    return value is String ? value.trim() : '';
  }

  bool get hasTransition =>
      isAdminAction && previous.isNotEmpty && next.isNotEmpty;
  bool get isSelection => actionType == 'selection_status_changed';

  String headline(bool ru) {
    if (title.isNotEmpty) return title;
    return switch (actionType) {
      'invite' => ru ? 'Приглашение' : 'Invitation',
      'selection' => ru ? 'Подборка' : 'Selection',
      'folder' => ru ? 'Папка' : 'Folder',
      'message' => ru ? 'Сообщение' : 'Message',
      'selection_status_changed' =>
        ru ? 'Изменён статус подборки' : 'Selection status changed',
      _ =>
        isAdminAction
            ? (ru ? 'Действие администратора' : 'Admin action')
            : (ru ? 'Действие с анкетой' : 'Profile action'),
    };
  }

  String statusLabel(bool ru, [String? raw]) {
    final code = (raw ?? status).trim().toLowerCase();
    if (isSelection && code == 'sent') {
      return ru ? 'Отправлено клиенту' : 'Sent to client';
    }
    if (isSelection && code == 'viewed') {
      return ru ? 'Клиент просмотрел' : 'Viewed by client';
    }
    final label = _labels[code];
    if (label != null) return ru ? label.$1 : label.$2;
    if (code.isEmpty) return '';
    return ru ? 'Другой статус' : 'Other status';
  }

  bool matches(String query, bool ru) {
    if (query.isEmpty) return true;
    return auditText(
      [
        headline(ru),
        description,
        actionType,
        status,
        statusLabel(ru),
        if (hasTransition) ...[
          statusLabel(ru, previous),
          statusLabel(ru, next),
        ],
        relatedTable,
        relatedText,
        templateBody,
        metadata,
        actorLabel,
        displayActor,
        actorUserId,
        profileId,
        relatedId,
        id,
        templateKey,
        auditSource(scope, ru),
      ].join(' '),
    ).contains(query);
  }
}

String auditText(String text) => text.trim().toLowerCase().replaceAll('ё', 'е');
String auditSource(AuditLogScope scope, bool ru) => switch (scope) {
  AuditLogScope.all => ru ? 'Все' : 'All',
  AuditLogScope.profile => ru ? 'Анкеты' : 'Profiles',
  AuditLogScope.admin => ru ? 'Админка' : 'Admin',
};

String auditType(ProfileActionLogType type, bool ru) => switch (type) {
  ProfileActionLogType.all => ru ? 'Все типы' : 'All types',
  ProfileActionLogType.invite => ru ? 'Приглашения' : 'Invites',
  ProfileActionLogType.selection => ru ? 'Подборки' : 'Selections',
  ProfileActionLogType.folder => ru ? 'Папки' : 'Folders',
  ProfileActionLogType.message => ru ? 'Сообщения' : 'Messages',
};

const _labels = {
  'created': ('Создано', 'Created'),
  'sent': ('Отправлено', 'Sent'),
  'delivered': ('Доставлено', 'Delivered'),
  'read': ('Прочитано', 'Read'),
  'failed': ('Ошибка', 'Failed'),
  'deleted': ('Удалено', 'Deleted'),
  'draft': ('Черновик', 'Draft'),
  'client_viewed': ('Клиент просмотрел', 'Viewed by client'),
  'sent_to_client': ('Отправлено клиенту', 'Sent to client'),
  'selected': ('Выбрано', 'Selected'),
  'chosen': ('Выбрано', 'Selected'),
  'declined': ('Отказ', 'Declined'),
  'approved': ('Одобрено', 'Approved'),
  'rejected': ('Отклонено', 'Rejected'),
  'pending': ('На рассмотрении', 'Pending'),
  'suspended': ('Заблокировано', 'Suspended'),
  'active': ('Активно', 'Active'),
  'open': ('Открыто', 'Open'),
  'closed': ('Закрыто', 'Closed'),
  'in_progress': ('В работе', 'In progress'),
  'resolved': ('Решено', 'Resolved'),
  'dismissed': ('Отклонено', 'Dismissed'),
  'assigned': ('Назначено', 'Assigned'),
  'unassigned': ('Назначение снято', 'Unassigned'),
  'due_updated': ('Срок изменён', 'Due date changed'),
  'due_cleared': ('Срок снят', 'Due date cleared'),
  'normal': ('Обычный приоритет', 'Normal priority'),
  'urgent': ('Срочно', 'Urgent'),
  'critical': ('Критично', 'Critical'),
  'partial': ('Выполнено частично', 'Partially completed'),
  'exported': ('Экспортировано', 'Exported'),
  'completed': ('Выполнено', 'Completed'),
  'success': ('Успешно', 'Success'),
};
