import 'package:cloud_firestore/cloud_firestore.dart';

/// Global, reusable activity definition. Project activities copy its values at
/// creation time; they never stay linked to later template edits.
class ActivityTemplate {
  const ActivityTemplate({
    required this.id,
    required this.name,
    required this.description,
    required this.order,
    required this.isActive,
    required this.createdBy,
    this.category,
    this.createdAt,
    this.updatedAt,
  });

  final String id, name, description, createdBy;
  final String? category;
  final int order;
  final bool isActive;
  final Timestamp? createdAt, updatedAt;

  factory ActivityTemplate.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return ActivityTemplate(
      id: doc.id,
      name: data['name'] as String? ?? '',
      description: data['description'] as String? ?? '',
      category: data['category'] as String?,
      order: (data['order'] as num? ?? 0).toInt(),
      isActive: data['isActive'] as bool? ?? true,
      createdBy: data['createdBy'] as String? ?? '',
      createdAt: data['createdAt'] as Timestamp?,
      updatedAt: data['updatedAt'] as Timestamp?,
    );
  }

  Map<String, dynamic> toFirestore() => {
        'name': name,
        'description': description,
        'category': category,
        'order': order,
        'isActive': isActive,
        'createdBy': createdBy,
      };
}

class ActivityTemplateDraft {
  const ActivityTemplateDraft({
    required this.name,
    this.description = '',
    this.category,
    this.order = 1,
    this.isActive = true,
  });

  final String name, description;
  final String? category;
  final int order;
  final bool isActive;

  String? validate() {
    if (name.trim().isEmpty) return 'El nombre de la actividad es obligatorio.';
    if (order < 0) return 'El orden debe ser un número válido.';
    return null;
  }

  String? get normalizedCategory {
    final value = category?.trim() ?? '';
    return value.isEmpty ? null : value;
  }
}
