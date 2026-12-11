import 'package:cloud_firestore/cloud_firestore.dart';

enum ProjectStatus { started, inProgress, completed }

extension ProjectStatusX on ProjectStatus {
  String get value => switch (this) {
        ProjectStatus.started => 'started',
        ProjectStatus.inProgress => 'in_progress',
        ProjectStatus.completed => 'completed',
      };
  String get label => switch (this) {
        ProjectStatus.started => 'Iniciado',
        ProjectStatus.inProgress => 'En proceso',
        ProjectStatus.completed => 'Finalizado',
      };
  static ProjectStatus fromValue(Object? value) => switch (value) {
        'completed' => ProjectStatus.completed,
        'in_progress' => ProjectStatus.inProgress,
        _ => ProjectStatus.started,
      };
}

class Project {
  const Project({
    required this.id,
    required this.projectNumber,
    required this.name,
    required this.complexName,
    required this.address,
    required this.city,
    required this.startDate,
    required this.estimatedEndDate,
    this.managerId = '',
    required this.supervisorId,
    required this.clientIds,
    required this.status,
    this.budgetAmount,
    required this.totalTasks,
    required this.completedTasks,
    required this.progressPercentage,
    this.internalProgressPercentage = 0,
    required this.createdBy,
    this.coverPhotoUrl,
    this.createdAt,
    this.updatedAt,
    this.isDeleted = false,
    this.deletedAt,
    this.deletedBy,
  });

  final String id,
      projectNumber,
      name,
      complexName,
      address,
      city,
      managerId,
      supervisorId,
      createdBy;
  final DateTime startDate, estimatedEndDate;
  final List<String> clientIds;
  final ProjectStatus status;
  /// Legacy only. New financial data lives in project_financials.
  final num? budgetAmount;
  final String? coverPhotoUrl;
  final int totalTasks, completedTasks, progressPercentage;
  final num internalProgressPercentage;
  final Timestamp? createdAt, updatedAt;

  /// Borrado lógico: la obra se oculta en la app pero sus datos se conservan.
  final bool isDeleted;
  final Timestamp? deletedAt;
  final String? deletedBy;

  factory Project.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    DateTime date(String key) =>
        (data[key] as Timestamp?)?.toDate() ?? DateTime.now();
    return Project(
      id: doc.id,
      projectNumber: data['projectNumber'] as String? ?? '',
      name: data['name'] as String? ?? '',
      complexName: data['complexName'] as String? ?? '',
      address: data['address'] as String? ?? '',
      city: data['city'] as String? ?? '',
      startDate: date('startDate'),
      estimatedEndDate: date('estimatedEndDate'),
      managerId: data['managerId'] as String? ?? '',
      supervisorId: data['supervisorId'] as String? ?? '',
      clientIds: List<String>.from(data['clientIds'] as List? ?? const []),
      status: ProjectStatusX.fromValue(data['status']),
      budgetAmount: data['budgetAmount'] as num?,
      coverPhotoUrl: data['coverPhotoUrl'] as String?,
      totalTasks: data['totalTasks'] as int? ?? 0,
      completedTasks: data['completedTasks'] as int? ?? 0,
      progressPercentage: data['progressPercentage'] as int? ?? 0,
      internalProgressPercentage:
          (data['internalProgressPercentage'] as num? ?? 0).clamp(0, 100),
      createdBy: data['createdBy'] as String? ?? '',
      createdAt: data['createdAt'] as Timestamp?,
      updatedAt: data['updatedAt'] as Timestamp?,
      isDeleted: data['isDeleted'] as bool? ?? false,
      deletedAt: data['deletedAt'] as Timestamp?,
      deletedBy: data['deletedBy'] as String?,
    );
  }

  Map<String, dynamic> toFirestore() => {
        'projectNumber': projectNumber,
        'name': name,
        'complexName': complexName,
        'address': address,
        'city': city,
        'startDate': Timestamp.fromDate(startDate),
        'estimatedEndDate': Timestamp.fromDate(estimatedEndDate),
        'managerId': managerId,
        'supervisorId': supervisorId,
        'clientIds': clientIds,
        'status': status.value,
        if (budgetAmount != null) 'budgetAmount': budgetAmount,
        'coverPhotoUrl': coverPhotoUrl,
        'totalTasks': totalTasks,
        'completedTasks': completedTasks,
        'progressPercentage': progressPercentage,
        'createdBy': createdBy,
      };
}
