import 'dart:typed_data';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../firebase_providers.dart';

/// A photo picked on the phone, already shrunk: a ~1600 px version for the
/// recipe page and a ~480 px thumbnail for lists.
class PickedPhoto {
  const PickedPhoto({required this.full, required this.thumb});

  final Uint8List full;
  final Uint8List thumb;
}

/// Where an uploaded photo lives in Cloud Storage, and the URLs to show it.
class UploadedPhoto {
  const UploadedPhoto({
    required this.photoPath,
    required this.thumbPath,
    required this.photoUrl,
    required this.thumbUrl,
  });

  final String photoPath;
  final String thumbPath;
  final String photoUrl;
  final String thumbUrl;
}

final photoServiceProvider = Provider<PhotoService>(
  (ref) => PhotoService(ref.watch(storageProvider)),
);

class PhotoService {
  PhotoService(this._storage);

  final FirebaseStorage _storage;
  final _picker = ImagePicker();

  static final _metadata = SettableMetadata(
    contentType: 'image/jpeg',
    // Photo files never change (a new photo gets a new name), so phones can
    // keep them cached for good.
    cacheControl: 'public, max-age=31536000',
  );

  /// Opens the camera or photo library. Null if the person cancels.
  Future<PickedPhoto?> pick(ImageSource source) async {
    final file = await _picker.pickImage(
      source: source,
      requestFullMetadata: false, // no photo-library permission prompt on iOS
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    // Shrinks to fit inside the box, keeping the shape; never enlarges.
    final full = await FlutterImageCompress.compressWithList(
      bytes,
      minWidth: 1600,
      minHeight: 1600,
      quality: 80,
    );
    final thumb = await FlutterImageCompress.compressWithList(
      bytes,
      minWidth: 480,
      minHeight: 480,
      quality: 75,
    );
    return PickedPhoto(full: full, thumb: thumb);
  }

  /// Uploads both sizes under `households/{hid}/recipes/{recipeId}/`.
  Future<UploadedPhoto> upload({
    required String householdId,
    required String recipeId,
    required PickedPhoto photo,
  }) async {
    final name = DateTime.now().millisecondsSinceEpoch.toString();
    final folder = 'households/$householdId/recipes/$recipeId';
    final fullRef = _storage.ref('$folder/$name.jpg');
    final thumbRef = _storage.ref('$folder/${name}_thumb.jpg');
    await Future.wait([
      fullRef.putData(photo.full, _metadata),
      thumbRef.putData(photo.thumb, _metadata),
    ]);
    final urls = await Future.wait([
      fullRef.getDownloadURL(),
      thumbRef.getDownloadURL(),
    ]);
    return UploadedPhoto(
      photoPath: fullRef.fullPath,
      thumbPath: thumbRef.fullPath,
      photoUrl: urls[0],
      thumbUrl: urls[1],
    );
  }

  /// Deletes old photo files. Failures are ignored: a leftover file costs
  /// next to nothing, and it shouldn't block saving the recipe.
  Future<void> delete(Iterable<String?> paths) async {
    for (final path in paths) {
      if (path == null || path.isEmpty) continue;
      try {
        await _storage.ref(path).delete();
      } catch (_) {
        // already gone, or offline
      }
    }
  }
}
