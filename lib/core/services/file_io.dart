import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';

class PickedFile {
  PickedFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

/// User-driven file access through the system picker. No broad storage
/// permission is needed on Android; the user chooses each file or location.
abstract interface class FileIo {
  /// Returns false when the user cancels.
  Future<bool> save(String fileName, Uint8List bytes, String mimeType);
  Future<PickedFile?> pickJson();

  /// Whether [pickPhoto] can open the camera on this device.
  bool get canTakePhoto;

  /// Takes a photo with the camera, or picks one from the gallery / files.
  /// On phones the result is already downscaled and re-encoded as JPEG, so
  /// it uploads quickly and stays within every analysis service's limit.
  Future<PickedFile?> pickPhoto({bool camera = false});

  /// Picks up to [limit] photos at once from the gallery / files (no camera),
  /// processed like [pickPhoto]. Empty when the user cancels.
  Future<List<PickedFile>> pickPhotos({required int limit});

  /// Android may stop the app while the camera is open; the photo taken then
  /// is handed back on the next start. Null when there is none.
  Future<PickedFile?> recoverLostPhoto();
}

class SystemFileIo implements FileIo {
  const SystemFileIo();

  /// Longest side after downscaling. Enough to read a meal or the digits on
  /// a body-composition printout, and typically a few hundred KB.
  static const maxPhotoSide = 2048.0;
  static const jpegQuality = 85;

  static bool get _phone => Platform.isAndroid || Platform.isIOS;

  @override
  Future<bool> save(String fileName, Uint8List bytes, String mimeType) async =>
      await FilePicker.saveFile(
        fileName: fileName,
        bytes: bytes,
        mimeType: mimeType,
      ) !=
      null;

  Future<PickedFile?> _pick(FileType type, [List<String>? extensions]) async {
    final f = await FilePicker.pickFile(type: type, allowedExtensions: extensions);
    return f == null ? null : PickedFile(f.name, await f.readAsBytes());
  }

  @override
  Future<PickedFile?> pickJson() => _pick(FileType.custom, const ['json']);

  @override
  bool get canTakePhoto => _phone;

  static Future<PickedFile?> _read(XFile? f) async =>
      f == null ? null : PickedFile(f.name, await f.readAsBytes());

  @override
  Future<PickedFile?> pickPhoto({bool camera = false}) async {
    if (!_phone) {
      // Desktop: the user picks an existing file; no camera.
      return camera ? null : _pick(FileType.image);
    }
    return _read(
      await ImagePicker().pickImage(
        source: camera ? ImageSource.camera : ImageSource.gallery,
        maxWidth: maxPhotoSide,
        maxHeight: maxPhotoSide,
        imageQuality: jpegQuality,
      ),
    );
  }

  @override
  Future<List<PickedFile>> pickPhotos({required int limit}) async {
    if (limit < 1) return const [];
    if (!_phone) {
      final files = await FilePicker.pickFiles(type: FileType.image);
      return [
        for (final f in files.take(limit)) PickedFile(f.name, await f.readAsBytes()),
      ];
    }
    if (limit == 1) {
      final one = await pickPhoto();
      return one == null ? const [] : [one];
    }
    final files = await ImagePicker().pickMultiImage(
      maxWidth: maxPhotoSide,
      maxHeight: maxPhotoSide,
      imageQuality: jpegQuality,
      limit: limit,
    );
    return [for (final f in files.take(limit)) PickedFile(f.name, await f.readAsBytes())];
  }

  @override
  Future<PickedFile?> recoverLostPhoto() async {
    if (!Platform.isAndroid) return null;
    final lost = await ImagePicker().retrieveLostData();
    if (lost.isEmpty) return null;
    return _read(lost.file);
  }
}
