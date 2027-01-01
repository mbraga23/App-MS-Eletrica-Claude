import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'store.dart';

Future<LocalStore> openDeviceStore() async {
  final base = await getApplicationDocumentsDirectory();
  final dir = Directory('${base.path}/eletrodimensiona');
  await dir.create(recursive: true);
  return FileStore(dir);
}

class FileStore implements LocalStore {
  FileStore(this.dir);
  final Directory dir;
  File _file(String key) => File('${dir.path}/$key');

  @override
  Future<String?> readText(String key) async {
    final f = _file(key);
    return await f.exists() ? f.readAsString() : null;
  }

  /// Grava ao lado e só então troca, para uma queda de energia no meio da
  /// gravação não estragar o arquivo que já estava bom.
  @override
  Future<void> writeText(String key, String value) async {
    final temp = _file('$key.tmp');
    await temp.writeAsString(value, flush: true);
    await temp.rename(_file(key).path);
  }

  @override
  Future<Uint8List?> readBytes(String key) async {
    final f = _file(key);
    return await f.exists() ? f.readAsBytes() : null;
  }

  @override
  Future<void> writeBytes(String key, Uint8List value) =>
      _file(key).writeAsBytes(value, flush: true);

  @override
  Future<void> delete(String key) async {
    final f = _file(key);
    if (await f.exists()) await f.delete();
  }

  /// No aparelho, sair da conta mantém os dados.
  @override
  Future<void> clear() => throw UnsupportedError('Só no site');
}
