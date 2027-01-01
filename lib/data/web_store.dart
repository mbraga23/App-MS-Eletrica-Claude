import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;
import 'store.dart';

const _table = 'dados';

Future<LocalStore> openDeviceStore() async {
  final request = web.window.indexedDB.open('eletrodimensiona', 1);
  request.onupgradeneeded = ((web.Event _) {
    (request.result as web.IDBDatabase).createObjectStore(_table);
  }).toJS;
  final db = await _wait<web.IDBDatabase>(request);
  // Pede ao navegador para não descartar os dados quando faltar espaço.
  // Sem esperar a resposta: há navegador que pergunta antes, e o app travaria.
  unawaited(
    web.window.navigator.storage.persist().toDart.then((_) {}, onError: (_) {}),
  );
  return _WebStore(db);
}

Future<T> _wait<T extends JSAny?>(web.IDBRequest request) {
  final done = Completer<T>();
  request.onsuccess = ((web.Event _) {
    if (!done.isCompleted) done.complete(request.result as T);
  }).toJS;
  request.onerror = ((web.Event _) {
    if (!done.isCompleted) {
      done.completeError(StateError('Falha no armazenamento do navegador'));
    }
  }).toJS;
  return done.future;
}

class _WebStore implements LocalStore {
  _WebStore(this.db);
  final web.IDBDatabase db;

  Future<JSAny?> _get(String key) => _wait<JSAny?>(
    db.transaction(_table.toJS, 'readonly').objectStore(_table).get(key.toJS),
  );

  Future<void> _write(void Function(web.IDBObjectStore store) action) {
    final done = Completer<void>();
    final transaction = db.transaction(_table.toJS, 'readwrite');
    transaction.oncomplete = ((web.Event _) => done.complete()).toJS;
    void fail(web.Event _) {
      if (!done.isCompleted) {
        done.completeError(StateError('Falha ao salvar no navegador'));
      }
    }

    transaction.onerror = fail.toJS;
    transaction.onabort = fail.toJS;
    action(transaction.objectStore(_table));
    return done.future;
  }

  @override
  Future<String?> readText(String key) async {
    final value = await _get(key);
    return value.isA<JSString>() ? (value as JSString).toDart : null;
  }

  @override
  Future<void> writeText(String key, String value) =>
      _write((s) => s.put(value.toJS, key.toJS));

  @override
  Future<Uint8List?> readBytes(String key) async {
    final value = await _get(key);
    return value.isA<JSUint8Array>() ? (value as JSUint8Array).toDart : null;
  }

  @override
  Future<void> writeBytes(String key, Uint8List value) =>
      _write((s) => s.put(value.toJS, key.toJS));

  @override
  Future<void> delete(String key) => _write((s) => s.delete(key.toJS));

  @override
  Future<void> clear() => _write((s) => s.clear());
}
