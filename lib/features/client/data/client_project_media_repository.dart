import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/client_project_media.dart';

abstract interface class ClientProjectMediaRepository {
  Stream<List<ClientProjectMedia>> watchPublishedMedia(String projectId);
  Stream<List<ClientProjectMedia>> watchAllMediaForAdmin(String projectId);
  Future<String> publishMedia({
    required String projectId,
    required String reportId,
    required String sourceStoragePath,
    String? title,
    String? description,
    int order,
  });
  Future<void> updateMedia(ClientProjectMedia media,
      {String? title, String? description, int? order});
  Future<void> unpublishMedia(ClientProjectMedia media);
}

class FirestoreClientProjectMediaRepository
    implements ClientProjectMediaRepository {
  FirestoreClientProjectMediaRepository(this._firestore, this._functions);
  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;

  CollectionReference<Map<String, dynamic>> get _media =>
      _firestore.collection('client_project_media');

  @override
  Stream<List<ClientProjectMedia>> watchPublishedMedia(String projectId) =>
      _media
          .where('projectId', isEqualTo: projectId)
          .where('isPublished', isEqualTo: true)
          .orderBy('order')
          .snapshots()
          .map((snapshot) => snapshot.docs
              .map(ClientProjectMedia.fromFirestore)
              .toList());

  @override
  Stream<List<ClientProjectMedia>> watchAllMediaForAdmin(String projectId) =>
      _media
          .where('projectId', isEqualTo: projectId)
          .orderBy('order')
          .snapshots()
          .map((snapshot) => snapshot.docs
              .map(ClientProjectMedia.fromFirestore)
              .toList());

  @override
  Future<String> publishMedia({
    required String projectId,
    required String reportId,
    required String sourceStoragePath,
    String? title,
    String? description,
    int order = 0,
  }) async {
    final result = await _functions
        .httpsCallable('publishClientMedia')
        .call<Map<String, dynamic>>({
      'projectId': projectId,
      'reportId': reportId,
      'sourceStoragePath': sourceStoragePath,
      'title': title?.trim(),
      'description': description?.trim(),
      'order': order,
    });
    return result.data['mediaId'] as String;
  }

  @override
  Future<void> updateMedia(ClientProjectMedia media,
      {String? title, String? description, int? order}) =>
      _media.doc(media.id).update({
        if (title != null) 'title': title.trim().isEmpty ? null : title.trim(),
        if (description != null)
          'description': description.trim().isEmpty ? null : description.trim(),
        if (order != null) 'order': order,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  @override
  Future<void> unpublishMedia(ClientProjectMedia media) => _media.doc(media.id)
      .update({'isPublished': false, 'updatedAt': FieldValue.serverTimestamp()});
}

final clientProjectMediaRepositoryProvider = Provider<ClientProjectMediaRepository>(
  (_) => FirestoreClientProjectMediaRepository(
    FirebaseFirestore.instance,
    FirebaseFunctions.instanceFor(region: 'southamerica-east1'),
  ),
);
