import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

class RecoveryCopy {
  RecoveryCopy(this.savedAt, this.bytes);
  final DateTime savedAt;
  final Uint8List bytes;
}

/// Local safety copies written *before* any restore replaces the database.
/// If a copy cannot be written the restore must not proceed.
abstract interface class RecoveryStore {
  Future<void> save(Uint8List backupJson);
  Future<RecoveryCopy?> latest();
}

class FileRecoveryStore implements RecoveryStore {
  FileRecoveryStore(this.directory, {DateTime Function()? clock, this.keep = 5})
    : _clock = clock ?? DateTime.now;

  final Directory directory;
  final DateTime Function() _clock;
  final int keep;

  static const _prefix = 'before-restore-';

  Future<List<File>> _files() async {
    if (!await directory.exists()) return [];
    final files = [
      await for (final f in directory.list())
        if (f is File &&
            p.basename(f.path).startsWith(_prefix) &&
            f.path.endsWith('.json'))
          f,
    ]..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
    return files;
  }

  @override
  Future<void> save(Uint8List backupJson) async {
    await directory.create(recursive: true);
    final stamp = _clock().toUtc().millisecondsSinceEpoch.toString().padLeft(
      15,
      '0',
    );
    final target = File(p.join(directory.path, '$_prefix$stamp.json'));
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(backupJson, flush: true);
    if (await tmp.length() != backupJson.length) {
      throw const FileSystemException('復原副本寫入不完整');
    }
    await tmp.rename(target.path);
    final files = await _files();
    for (final old in files.take(files.length > keep ? files.length - keep : 0)) {
      await old.delete();
    }
  }

  @override
  Future<RecoveryCopy?> latest() async {
    final files = await _files();
    if (files.isEmpty) return null;
    final f = files.last;
    final ms = int.tryParse(
      p.basenameWithoutExtension(f.path).substring(_prefix.length),
    );
    return RecoveryCopy(
      ms == null
          ? await f.lastModified()
          : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
      await f.readAsBytes(),
    );
  }
}
