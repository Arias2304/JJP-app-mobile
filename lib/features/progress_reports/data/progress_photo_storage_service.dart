import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../domain/task_progress_report.dart';

class ProgressPhotoStorageService {
  ProgressPhotoStorageService(this._storage);
  final FirebaseStorage _storage;

  static const maxPhotos = 5;
  static const maxBytes = 10 * 1024 * 1024;

  Future<List<ProgressPhoto>> uploadPhotos({
    required String projectId,
    required String taskId,
    required String reportId,
    required String createdBy,
    required List<XFile> files,
    void Function(int completed, int total)? onProgress,
  }) async {
    if (files.isEmpty) {
      throw ArgumentError('Debes adjuntar al menos una fotografía.');
    }
    if (files.length > maxPhotos) {
      throw ArgumentError('Solo puedes adjuntar hasta 5 fotografías.');
    }
    final uploaded = <ProgressPhoto>[];
    try {
      for (var index = 0; index < files.length; index++) {
        final file = files[index];
        final bytes = await file.readAsBytes();
        final contentType = _contentType(file.name);
        if (contentType == null) {
          throw ArgumentError('Solo se permiten fotografías JPG, PNG o WEBP.');
        }
        if (bytes.length > maxBytes) {
          throw ArgumentError('Cada fotografía puede pesar máximo 10 MB.');
        }
        final fileName = 'photo_${index + 1}.${_extension(contentType)}';
        final path =
            'projects/$projectId/tasks/$taskId/progress_reports/$reportId/$fileName';
        final reference = _storage.ref(path);
        await reference.putData(
          bytes,
          SettableMetadata(contentType: contentType, customMetadata: {
            'createdBy': createdBy,
          }),
        );
        uploaded.add(ProgressPhoto(
          url: await reference.getDownloadURL(),
          storagePath: path,
          fileName: fileName,
        ));
        onProgress?.call(index + 1, files.length);
      }
      return uploaded;
    } catch (_) {
      await deletePhotos(uploaded);
      rethrow;
    }
  }

  Future<void> deletePhotos(List<ProgressPhoto> photos) async {
    for (final photo in photos) {
      try {
        await _storage.ref(photo.storagePath).delete();
      } catch (_) {
        // A later privileged cleanup can remove an object if the network drops.
      }
    }
  }

  String? _contentType(String fileName) {
    final extension = fileName.split('.').last.toLowerCase();
    return switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => null,
    };
  }

  String _extension(String contentType) =>
      contentType == 'image/jpeg' ? 'jpg' : contentType.split('/').last;
}

final progressPhotoStorageServiceProvider =
    Provider<ProgressPhotoStorageService>(
  (_) => ProgressPhotoStorageService(FirebaseStorage.instance),
);
