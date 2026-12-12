import 'package:cloud_firestore/cloud_firestore.dart';

/// The deliberately small, safe projection of a project a client can read.
/// Internal IDs, people, counts, finance and technical progress never belong
/// in this document.
class ClientProject {
  const ClientProject({
    required this.id,
    required this.projectNumber,
    required this.name,
    required this.complexName,
    required this.address,
    required this.city,
    required this.startDate,
    required this.estimatedEndDate,
    required this.status,
  });

  final String id, projectNumber, name, complexName, address, city, status;
  final DateTime startDate, estimatedEndDate;

  factory ClientProject.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    DateTime date(String key) =>
        (data[key] as Timestamp?)?.toDate() ?? DateTime.now();
    return ClientProject(
      id: doc.id,
      projectNumber: data['projectNumber'] as String? ?? '',
      name: data['name'] as String? ?? '',
      complexName: data['complexName'] as String? ?? '',
      address: data['address'] as String? ?? '',
      city: data['city'] as String? ?? '',
      startDate: date('startDate'),
      estimatedEndDate: date('estimatedEndDate'),
      status: data['status'] as String? ?? 'started',
    );
  }
}
