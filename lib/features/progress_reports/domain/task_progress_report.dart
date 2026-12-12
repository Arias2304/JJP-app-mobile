import 'package:cloud_firestore/cloud_firestore.dart';

import '../../projects/domain/project_task.dart';
import '../../users/domain/user_profile.dart';

enum TaskProgressReportStatus {
  pendingSupervisor,
  pendingManager,
  pendingAdmin,
  approved,
  rejected,
}

extension TaskProgressReportStatusX on TaskProgressReportStatus {
  String get value => switch (this) {
        TaskProgressReportStatus.pendingSupervisor => 'pending_supervisor',
        TaskProgressReportStatus.pendingManager => 'pending_manager',
        TaskProgressReportStatus.pendingAdmin => 'pending_admin',
        TaskProgressReportStatus.approved => 'approved',
        TaskProgressReportStatus.rejected => 'rejected',
      };
  String get label => switch (this) {
        TaskProgressReportStatus.pendingSupervisor => 'Pendiente de Supervisor',
        TaskProgressReportStatus.pendingManager => 'Pendiente de Gestor',
        TaskProgressReportStatus.pendingAdmin => 'Pendiente de Administrador',
        TaskProgressReportStatus.approved => 'Aprobado',
        TaskProgressReportStatus.rejected => 'Rechazado',
      };

  static TaskProgressReportStatus fromValue(Object? value) => switch (value) {
        'pending_manager' => TaskProgressReportStatus.pendingManager,
        'pending_admin' => TaskProgressReportStatus.pendingAdmin,
        'approved' => TaskProgressReportStatus.approved,
        'rejected' => TaskProgressReportStatus.rejected,
        // `submitted` is a legacy value. It remains readable during the
        // migration and has the same meaning as pending_supervisor.
        _ => TaskProgressReportStatus.pendingSupervisor,
      };
}

/// Etapas de aprobación según la visibilidad de la tarea: si el Admin la
/// oculta a supervisores o gestores, su etapa se salta. Debe coincidir con
/// `reportEntryStatus`/`afterSupervisorStatus` de firestore.rules.
abstract final class ProgressReportFlow {
  static TaskProgressReportStatus entryStatus(
          {required bool hiddenFromSupervisors,
          required bool hiddenFromManagers}) =>
      !hiddenFromSupervisors
          ? TaskProgressReportStatus.pendingSupervisor
          : afterSupervisor(hiddenFromManagers: hiddenFromManagers);

  static TaskProgressReportStatus afterSupervisor(
          {required bool hiddenFromManagers}) =>
      hiddenFromManagers
          ? TaskProgressReportStatus.pendingAdmin
          : TaskProgressReportStatus.pendingManager;
}

class ProgressReportApproval {
  const ProgressReportApproval({
    required this.role,
    required this.userId,
    required this.action,
    required this.createdAt,
    this.comment,
    this.proposedProgress,
  });

  final UserRole? role;
  final String userId;
  final String action;
  final String? comment;

  /// Avance de la tarea que propone el Gestor; el Admin decide el final.
  final num? proposedProgress;
  final Timestamp? createdAt;

  factory ProgressReportApproval.fromMap(Map<String, dynamic> data) =>
      ProgressReportApproval(
        role: UserRoleX.fromValue(data['role']),
        userId: data['userId'] as String? ?? '',
        action: data['action'] as String? ?? '',
        comment: data['comment'] as String?,
        proposedProgress: data['proposedProgress'] as num?,
        createdAt: data['createdAt'] as Timestamp?,
      );
}

class ProgressPhoto {
  const ProgressPhoto({
    required this.url,
    required this.storagePath,
    required this.fileName,
  });

  final String url;
  final String storagePath;
  final String fileName;

  factory ProgressPhoto.fromMap(Map<String, dynamic> data) => ProgressPhoto(
        url: data['url'] as String? ?? '',
        storagePath: data['storagePath'] as String? ?? '',
        fileName: data['fileName'] as String? ?? '',
      );

  Map<String, dynamic> toMap() => {
        'url': url,
        'storagePath': storagePath,
        'fileName': fileName,
      };
}

class TaskProgressReport {
  const TaskProgressReport({
    required this.id,
    required this.projectId,
    required this.taskId,
    required this.objectiveId,
    required this.createdBy,
    required this.description,
    required this.workDate,
    required this.status,
    required this.photos,
    required this.photoCount,
    this.createdAt,
    this.updatedAt,
    this.approvalHistory = const {},
    this.rejectedByRole,
    this.rejectedBy,
    this.rejectedAt,
    this.rejectionComment,
    this.returnToRole,
    this.appliedObjectiveProgress,
    this.progressApplied = false,
    this.progressAppliedAt,
    this.progressAppliedBy,
  });

  final String id;
  final String projectId;
  final String taskId;
  final String objectiveId;
  final String createdBy;
  final String description;
  final DateTime workDate;
  final TaskProgressReportStatus status;
  final List<ProgressPhoto> photos;
  final int photoCount;
  final Timestamp? createdAt;
  final Timestamp? updatedAt;
  final Map<String, ProgressReportApproval> approvalHistory;
  final UserRole? rejectedByRole;
  final String? rejectedBy;
  final Timestamp? rejectedAt;
  final String? rejectionComment;
  final UserRole? returnToRole;
  final num? appliedObjectiveProgress;
  final bool progressApplied;
  final Timestamp? progressAppliedAt;
  final String? progressAppliedBy;

  factory TaskProgressReport.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    final photos = (data['photos'] as List? ?? const [])
        .whereType<Map>()
        .map((photo) => ProgressPhoto.fromMap(Map<String, dynamic>.from(photo)))
        .toList();
    final historyData = Map<String, dynamic>.from(
        data['approvalHistory'] as Map? ?? const <String, dynamic>{});
    return TaskProgressReport(
      id: doc.id,
      projectId: data['projectId'] as String? ?? '',
      taskId: data['taskId'] as String? ?? '',
      objectiveId: data['objectiveId'] as String? ?? '',
      createdBy: data['createdBy'] as String? ?? '',
      description: data['description'] as String? ?? '',
      workDate: (data['workDate'] as Timestamp?)?.toDate() ?? DateTime.now(),
      status: TaskProgressReportStatusX.fromValue(data['status']),
      photos: photos,
      photoCount: data['photoCount'] as int? ?? photos.length,
      createdAt: data['createdAt'] as Timestamp?,
      updatedAt: data['updatedAt'] as Timestamp?,
      approvalHistory: historyData.map((key, value) => MapEntry(
          key,
          ProgressReportApproval.fromMap(
              Map<String, dynamic>.from(value as Map? ?? const {})))),
      rejectedByRole: UserRoleX.fromValue(data['rejectedByRole']),
      rejectedBy: data['rejectedBy'] as String?,
      rejectedAt: data['rejectedAt'] as Timestamp?,
      rejectionComment: data['rejectionComment'] as String?,
      returnToRole: UserRoleX.fromValue(data['returnToRole']),
      appliedObjectiveProgress: data['appliedObjectiveProgress'] as num?,
      progressApplied: data['progressApplied'] as bool? ?? false,
      progressAppliedAt: data['progressAppliedAt'] as Timestamp?,
      progressAppliedBy: data['progressAppliedBy'] as String?,
    );
  }

  Map<String, dynamic> toFirestore() => {
        'projectId': projectId,
        'taskId': taskId,
        'objectiveId': objectiveId,
        'createdBy': createdBy,
        'description': description,
        'workDate': Timestamp.fromDate(workDate),
        'status': status.value,
        'photos': photos.map((photo) => photo.toMap()).toList(),
        'photoCount': photoCount,
        'approvalHistory': const <String, dynamic>{},
        'rejectedByRole': null,
        'rejectedBy': null,
        'rejectedAt': null,
        'rejectionComment': null,
        'returnToRole': null,
        'appliedObjectiveProgress': appliedObjectiveProgress,
        'progressApplied': progressApplied,
        'progressAppliedAt': progressAppliedAt,
        'progressAppliedBy': progressAppliedBy,
      };
}

abstract final class TaskProgressReviewValidation {
  static String? approve(
      {required num? newProgress, required num currentProgress}) {
    if (newProgress == null) {
      return 'Debes indicar el porcentaje actual del objetivo.';
    }
    if (newProgress < 0 || newProgress > 100) {
      return 'El porcentaje debe estar entre 0 y 100.';
    }
    if (newProgress < currentProgress) {
      return 'El nuevo avance no puede ser menor al avance actual del objetivo.';
    }
    return null;
  }

  static String? reject(String comment) =>
      comment.trim().isEmpty ? 'Indica el motivo del rechazo.' : null;
}

abstract final class TaskProgressReportValidation {
  static String? validate({
    required String description,
    required DateTime workDate,
    required int photoCount,
    required String objectiveId,
    DateTime? now,
  }) {
    if (description.trim().isEmpty) return 'Debes ingresar una descripción.';
    if (objectiveId.isEmpty) return 'Debes seleccionar un objetivo activo.';
    if (description.trim().length > 2000) {
      return 'La descripción no puede superar 2000 caracteres.';
    }
    final today = _dateOnly(now ?? DateTime.now());
    if (_dateOnly(workDate).isAfter(today)) {
      return 'La fecha del trabajo no puede ser futura.';
    }
    if (photoCount == 0) return 'Debes adjuntar al menos una fotografía.';
    if (photoCount > 5) return 'Solo puedes adjuntar hasta 5 fotografías.';
    return null;
  }

  static DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);
}

abstract final class TaskProgressReportPermission {
  static String? validate({
    required UserProfile actor,
    required ProjectTask task,
    required bool isActiveProjectMember,
  }) {
    if (actor.role != UserRole.worker || !actor.isActive) {
      return 'No tienes permiso para registrar avances en esta tarea.';
    }
    if (!isActiveProjectMember) return 'No eres miembro activo de esta obra.';
    if (!task.assignedUserIds.contains(actor.uid)) {
      return 'No tienes permiso para registrar avances en esta tarea.';
    }
    if (task.status == TaskStatus.cancelled) {
      return 'No puedes registrar avances en una tarea cancelada.';
    }
    if (task.status == TaskStatus.completed) {
      return 'No puedes registrar avances en una tarea finalizada.';
    }
    return null;
  }
}
