import 'package:cloud_firestore/cloud_firestore.dart';

import '../../users/domain/user_profile.dart';

enum OperationalTaskPriority { high, medium, low }

extension OperationalTaskPriorityX on OperationalTaskPriority {
  String get value => name;
  String get label => switch (this) {
        OperationalTaskPriority.high => 'Alta',
        OperationalTaskPriority.medium => 'Media',
        OperationalTaskPriority.low => 'Baja',
      };
  static OperationalTaskPriority fromValue(Object? value) =>
      OperationalTaskPriority.values.firstWhere(
        (item) => item.value == value,
        orElse: () => OperationalTaskPriority.medium,
      );
}

enum OperationalTaskStatus {
  pending,
  inProgress,
  pendingReview,
  approved,
  rejected,
  cancelled,
}

extension OperationalTaskStatusX on OperationalTaskStatus {
  String get value => switch (this) {
        OperationalTaskStatus.inProgress => 'in_progress',
        OperationalTaskStatus.pendingReview => 'pending_review',
        _ => name,
      };
  String get label => switch (this) {
        OperationalTaskStatus.pending => 'Pendiente',
        OperationalTaskStatus.inProgress => 'En curso',
        OperationalTaskStatus.pendingReview => 'Pendiente de revisión',
        OperationalTaskStatus.approved => 'Finalizada',
        OperationalTaskStatus.rejected => 'Rechazada',
        OperationalTaskStatus.cancelled => 'Cancelada',
      };
  static OperationalTaskStatus fromValue(Object? value) => switch (value) {
        'in_progress' => OperationalTaskStatus.inProgress,
        'pending_review' => OperationalTaskStatus.pendingReview,
        'approved' => OperationalTaskStatus.approved,
        'rejected' => OperationalTaskStatus.rejected,
        'cancelled' => OperationalTaskStatus.cancelled,
        _ => OperationalTaskStatus.pending,
      };
}

enum OperationalTaskHistoryAction {
  created,
  started,
  submitted,
  resubmitted,
  approved,
  rejected,
  cancelled,
}

extension OperationalTaskHistoryActionX on OperationalTaskHistoryAction {
  String get value => name;
  String get label => switch (this) {
        OperationalTaskHistoryAction.created => 'Tarea creada',
        OperationalTaskHistoryAction.started => 'Tarea iniciada',
        OperationalTaskHistoryAction.submitted => 'Resultado enviado',
        OperationalTaskHistoryAction.resubmitted => 'Resultado reenviado',
        OperationalTaskHistoryAction.approved => 'Tarea aprobada',
        OperationalTaskHistoryAction.rejected => 'Tarea rechazada',
        OperationalTaskHistoryAction.cancelled => 'Tarea cancelada',
      };
  static OperationalTaskHistoryAction fromValue(Object? value) =>
      OperationalTaskHistoryAction.values.firstWhere(
        (item) => item.value == value,
        orElse: () => OperationalTaskHistoryAction.created,
      );
}

class OperationalTaskEvidence {
  const OperationalTaskEvidence({
    required this.url,
    required this.storagePath,
    required this.fileName,
    required this.uploadedBy,
  });
  final String url, storagePath, fileName, uploadedBy;

  factory OperationalTaskEvidence.fromMap(Map<String, dynamic> data) =>
      OperationalTaskEvidence(
        url: data['url'] as String? ?? '',
        storagePath: data['storagePath'] as String? ?? '',
        fileName: data['fileName'] as String? ?? '',
        uploadedBy: data['uploadedBy'] as String? ?? '',
      );

  Map<String, dynamic> toMap() => {
        'url': url,
        'storagePath': storagePath,
        'fileName': fileName,
        'uploadedBy': uploadedBy,
      };
}

class OperationalTask {
  const OperationalTask({
    required this.id,
    required this.title,
    required this.description,
    required this.assignedBy,
    required this.assignedByRole,
    required this.assignedTo,
    required this.assignedToRole,
    required this.priority,
    required this.status,
    required this.requiresEvidence,
    required this.evidence,
    this.projectId,
    this.scheduledStart,
    this.scheduledEnd,
    this.dueDate,
    this.completionDescription,
    this.submittedAt,
    this.reviewedBy,
    this.reviewedAt,
    this.reviewComment,
    this.createdAt,
    this.updatedAt,
  });

  final String id, title, description, assignedBy, assignedTo;
  final UserRole assignedByRole, assignedToRole;
  final String? projectId, completionDescription, reviewedBy, reviewComment;
  final OperationalTaskPriority priority;
  final OperationalTaskStatus status;
  final bool requiresEvidence;
  final List<OperationalTaskEvidence> evidence;
  final Timestamp? scheduledStart,
      scheduledEnd,
      dueDate,
      submittedAt,
      reviewedAt;
  final Timestamp? createdAt, updatedAt;

  factory OperationalTask.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    return OperationalTask(
      id: doc.id,
      title: data['title'] as String? ?? '',
      description: data['description'] as String? ?? '',
      assignedBy: data['assignedBy'] as String? ?? '',
      assignedByRole:
          UserRoleX.fromValue(data['assignedByRole']) ?? UserRole.worker,
      assignedTo: data['assignedTo'] as String? ?? '',
      assignedToRole:
          UserRoleX.fromValue(data['assignedToRole']) ?? UserRole.worker,
      projectId: data['projectId'] as String?,
      priority: OperationalTaskPriorityX.fromValue(data['priority']),
      status: OperationalTaskStatusX.fromValue(data['status']),
      requiresEvidence: data['requiresEvidence'] as bool? ?? false,
      evidence: (data['evidence'] as List? ?? const [])
          .whereType<Map>()
          .map((item) =>
              OperationalTaskEvidence.fromMap(Map<String, dynamic>.from(item)))
          .toList(),
      scheduledStart: data['scheduledStart'] as Timestamp?,
      scheduledEnd: data['scheduledEnd'] as Timestamp?,
      dueDate: data['dueDate'] as Timestamp?,
      completionDescription: data['completionDescription'] as String?,
      submittedAt: data['submittedAt'] as Timestamp?,
      reviewedBy: data['reviewedBy'] as String?,
      reviewedAt: data['reviewedAt'] as Timestamp?,
      reviewComment: data['reviewComment'] as String?,
      createdAt: data['createdAt'] as Timestamp?,
      updatedAt: data['updatedAt'] as Timestamp?,
    );
  }
}

class OperationalTaskHistoryEvent {
  const OperationalTaskHistoryEvent({
    required this.id,
    required this.action,
    required this.userId,
    required this.userRole,
    this.comment,
    this.createdAt,
  });
  final String id, userId;
  final UserRole userRole;
  final OperationalTaskHistoryAction action;
  final String? comment;
  final Timestamp? createdAt;

  factory OperationalTaskHistoryEvent.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    return OperationalTaskHistoryEvent(
      id: doc.id,
      action: OperationalTaskHistoryActionX.fromValue(data['action']),
      userId: data['userId'] as String? ?? '',
      userRole: UserRoleX.fromValue(data['userRole']) ?? UserRole.worker,
      comment: data['comment'] as String?,
      createdAt: data['createdAt'] as Timestamp?,
    );
  }
}

class OperationalTaskDraft {
  const OperationalTaskDraft({
    required this.title,
    required this.description,
    required this.assignedTo,
    required this.assignedToRole,
    required this.priority,
    required this.requiresEvidence,
    this.projectId,
    this.scheduledStart,
    this.scheduledEnd,
    this.dueDate,
  });
  final String title, description, assignedTo;
  final UserRole assignedToRole;
  final OperationalTaskPriority priority;
  final bool requiresEvidence;
  final String? projectId;
  final DateTime? scheduledStart, scheduledEnd, dueDate;

  String? validate() {
    if (title.trim().isEmpty) return 'Ingresa un título.';
    if (description.trim().isEmpty) return 'Ingresa una descripción.';
    if (assignedTo.isEmpty) return 'Selecciona un responsable.';
    if (scheduledStart != null &&
        scheduledEnd != null &&
        scheduledEnd!.isBefore(scheduledStart!)) {
      return 'El fin programado no puede ser anterior al inicio.';
    }
    return null;
  }
}
