import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cy_shine_music/core/services/app_cache_cleaner.dart';

Future<Directory> _tempRoot() async {
  final root = await Directory.systemTemp.createTemp('cache-cleaner-test');
  addTearDown(() async {
    if (root.existsSync()) await root.delete(recursive: true);
  });
  return root;
}

Future<File> _file(Directory root, String path, int bytes) async {
  final file = File('${root.path}/$path');
  await file.parent.create(recursive: true);
  await file.writeAsBytes(List<int>.filled(bytes, 0));
  return file;
}

void main() {
  test('formatBytes keeps the numbers readable', () {
    expect(AppCacheCleaner.formatBytes(0), '0 B');
    expect(AppCacheCleaner.formatBytes(512), '512 B');
    expect(AppCacheCleaner.formatBytes(2048), '2.0 KB');
    expect(AppCacheCleaner.formatBytes(5 * 1024 * 1024), '5.0 MB');
    expect(AppCacheCleaner.formatBytes(1536 * 1024 * 1024), '1.5 GB');
  });

  test('size counts idle files and ignores the one being written', () async {
    final root = await _tempRoot();
    final old = DateTime.now().subtract(const Duration(hours: 2));
    await (await _file(root, 'a.bin', 100)).setLastModified(old);
    await (await _file(root, 'nested/b.bin', 200)).setLastModified(old);
    await _file(root, 'nested/fresh.bin', 900);
    await Directory('${root.path}/empty').create();

    // The fresh file is a stream still being written: not reported, not swept.
    expect(await AppCacheCleaner.sizeInBytes(root: root), 300);
  });

  test('an empty cache reports zero', () async {
    final root = await _tempRoot();
    expect(await AppCacheCleaner.sizeInBytes(root: root), 0);
    expect(await AppCacheCleaner.clear(root: root, clearImages: false), 0);
  });

  test('clear sweeps idle files and keeps what playback is writing', () async {
    final root = await _tempRoot();
    final stale = await _file(root, 'cover/img-1', 4000);
    final staleNested = await _file(root, 'bass-stream/stream-1.part', 3000);
    final fresh = await _file(root, 'bass-stream/stream-now.part', 2000);

    final old = DateTime.now().subtract(const Duration(hours: 2));
    await stale.setLastModified(old);
    await staleNested.setLastModified(old);

    final freed = await AppCacheCleaner.clear(root: root, clearImages: false);

    expect(freed, 7000);
    expect(stale.existsSync(), isFalse);
    expect(staleNested.existsSync(), isFalse);
    // Written moments ago: the current stream must survive.
    expect(fresh.existsSync(), isTrue);
    // Nothing left that is safe to delete.
    expect(await AppCacheCleaner.sizeInBytes(root: root), 0);
  });
}
