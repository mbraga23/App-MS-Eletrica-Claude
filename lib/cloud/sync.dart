import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../data/app_data.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'api.dart';
import 'merge.dart';

enum CloudStatus { signedOut, waiting, syncing, synced, offline, failed }

class _Known {
  _Known(this.seq, this.data, this.deleted);
  final int seq;
  final Json data;
  final bool deleted;
}

/// Mantém este aparelho e a nuvem iguais. O aparelho é sempre a cópia de
/// trabalho: sem internet nada para, e o envio acontece quando ela volta.
class CloudSync extends ChangeNotifier {
  CloudSync(this.data, this.api, {this.site = false});
  final AppData data;
  final CloudApi api;

  /// No site, nada aparece sem entrar na conta e nada fica depois de sair.
  final bool site;
  LocalStore get _store => data.store;

  static const _sessionKey = 'nuvem-sessao.json', _stateKey = 'nuvem.json';
  static const quiet = Duration(seconds: 8);

  CloudStatus status = CloudStatus.signedOut;
  String? message;
  String email = '';
  DateTime? lastSync;

  /// O que a pessoa precisa conferir, como duas versões do mesmo orçamento.
  final notices = <String>[];

  /// Telas abertas dizem aqui se os dados podem mudar por baixo delas.
  final guards = <bool Function()>[];

  CloudSession? _session;
  String _user = '';
  int _seq = 0;
  Map<String, _Known> _known = {};
  Set<String> _photos = {};

  /// Enviado e ainda sem resposta. Se a conexão cair logo depois de a nuvem
  /// gravar, é assim que o app reconhece a própria mudança.
  Map<String, List<Json>> _sent = {};
  Timer? _timer, _poll;
  Future<void>? _running;
  bool _applying = false, _disposed = false, _active = false;

  bool get signedIn => _session != null;

  /// Falso enquanto o site deve mostrar só a tela de entrada. Antes da primeira
  /// sincronização o app pareceria vazio, e a numeração recomeçaria do 1.
  bool get unlocked => !site || signedIn && (_seq > 0 || lastSync != null);

  /// Há algo neste navegador que a nuvem ainda não tem.
  bool get pending =>
      data.state.value != SaveState.saved ||
      _changes(data.snapshot()).isNotEmpty ||
      data.photoKeys.any((k) => !_photos.contains(k));

  Future<void> open() async {
    data.state.addListener(_saved);
    try {
      final text = await _store.readText(_sessionKey);
      if (text != null) {
        _session = CloudSession.fromJson(jsonDecode(text) as Json);
        email = _session!.email;
        status = CloudStatus.waiting;
      }
    } catch (_) {
      // Sessão ilegível: basta entrar de novo.
    }
    await _loadState();
    if (!_disposed) notifyListeners();
  }

  /// Chamado quando o app aparece e quando vai para o segundo plano.
  void resume() {
    _active = true;
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 60), (_) => _soon());
    _soon(Duration.zero);
  }

  void pause() {
    _active = false;
    _poll?.cancel();
    _timer?.cancel();
  }

  void _saved() {
    if (!_applying && data.state.value == SaveState.saved) {
      _soon(const Duration(seconds: 3));
    }
  }

  void _soon([Duration wait = Duration.zero]) {
    if (!_active || !signedIn || _disposed) return;
    _timer?.cancel();
    _timer = Timer(wait, sync);
  }

  // ------------------------------------------------------------------- conta

  Future<void> signIn(String email, String password) async {
    final s = await api.signIn(email.trim(), password);
    await _keep(s);
    await _loadState();
    _set(CloudStatus.waiting);
    await sync(force: true);
  }

  /// Sai da conta. No aparelho os dados ficam; no site, o navegador é limpo.
  Future<void> signOut() async {
    final s = _session;
    _timer?.cancel();
    await _running;
    await _forget();
    if (site) await _wipe();
    if (s != null) unawaited(api.signOut(s).then((_) {}, onError: (_) {}));
  }

  Future<void> _wipe() async {
    await data.wipe();
    lastSync = null;
    email = '';
    notices.clear();
    await _loadState();
    if (!_disposed) notifyListeners();
  }

  Future<void> _keep(CloudSession s) async {
    _session = s;
    email = s.email;
    await _store.writeText(_sessionKey, jsonEncode(s.toJson()));
  }

  Future<void> _forget([String? why]) async {
    _session = null;
    await _store.delete(_sessionKey);
    _set(CloudStatus.signedOut, why);
  }

  Future<CloudSession> _fresh({bool renew = false}) async {
    bool valid(CloudSession s) =>
        s.expires.isAfter(DateTime.now().add(const Duration(minutes: 1)));
    if (!renew && valid(_session!)) return _session!;
    // Outra janela do navegador pode já ter renovado.
    try {
      final text = await _store.readText(_sessionKey);
      if (text != null) {
        final s = CloudSession.fromJson(jsonDecode(text) as Json);
        if (s.access != _session!.access && valid(s)) return _session = s;
      }
    } catch (_) {}
    final s = await api.refresh(_session!);
    await _keep(s);
    return s;
  }

  Future<T> _call<T>(Future<T> Function(CloudSession s) action) async {
    try {
      return await action(await _fresh());
    } on CloudSignedOut {
      return action(await _fresh(renew: true));
    }
  }

  // ------------------------------------------------------------ sincronização

  /// Com [force], não espera uma pausa na digitação (botão da tela Ajustes).
  Future<void> sync({bool force = false}) async {
    if (!signedIn || _disposed) return;
    if (_running != null) {
      await _running;
      if (!force || !signedIn) return;
    }
    final run = _run(force);
    _running = run;
    try {
      await run;
    } finally {
      _running = null;
    }
  }

  Future<void> _run(bool force) async {
    _set(CloudStatus.syncing);
    try {
      // Saiu da conta em outra aba: esta também fecha.
      if (site && await _store.readText(_sessionKey) == null) {
        await _forget();
        return await _wipe();
      }
      final done = await _records(force);
      if (done) await _syncPhotos();
      if (!signedIn) return;
      if (done) {
        lastSync = DateTime.now();
        _set(CloudStatus.synced);
      } else {
        _set(CloudStatus.waiting);
        _soon(const Duration(seconds: 5));
      }
    } on CloudOffline {
      _set(CloudStatus.offline);
    } on CloudSignedOut {
      await _forget('Sua entrada venceu. Entre de novo para sincronizar.');
    } on CloudFailure catch (e) {
      await _loadState();
      _set(CloudStatus.failed, e.message);
    } catch (_) {
      await _loadState();
      _set(CloudStatus.failed, 'Não consegui sincronizar.');
    }
  }

  bool _mayApply(bool force) =>
      (guards.isEmpty || guards.last()) &&
      (force || DateTime.now().difference(data.lastEdit) > quiet);

  /// Falso quando ficou algo para depois: tela ocupada ou gravação pendente.
  Future<bool> _records(bool force) async {
    for (var round = 0; round < 6; round++) {
      await data.flush();
      if (data.state.value != SaveState.saved) return false;
      final sent = _changes(data.snapshot());
      if (sent.isNotEmpty) {
        for (final e in sent.entries) {
          final tries = _sent[e.key] ??= [];
          if (!tries.any((t) => sameJson(t, e.value.data))) {
            tries.add(copyJson(e.value.data));
          }
          if (tries.length > 8) tries.removeAt(0);
        }
        await _saveState();
      }
      final answer = await _call(
        (s) => api.sync(s, _seq, [
          for (final e in sent.entries)
            {
              'tipo': _kind(e.key),
              'id': _id(e.key),
              'base': _known[e.key]?.seq ?? 0,
              'dados': e.value.data,
              'excluido': e.value.deleted,
            },
        ]),
      );
      for (final a in jsonMaps(answer['aceitos'])) {
        final key = '${a['tipo']}/${a['id']}', change = sent[key]!;
        _known[key] = _Known(
          (a['seq'] as num).toInt(),
          change.data,
          change.deleted,
        );
      }
      final rows = [
        for (final r in jsonMaps(answer['registros']))
          if ((r['seq'] as num) > (_known['${r['tipo']}/${r['id']}']?.seq ?? 0))
            r,
      ];
      if (rows.isNotEmpty && !_mayApply(force)) {
        await _saveState();
        return false;
      }
      if (!await _receive(rows)) return false;
      for (final r in jsonMaps(answer['registros'])) {
        final n = (r['seq'] as num).toInt();
        if (n > _seq) _seq = n;
      }
      _sent = {};
      await _saveState();
      if (_changes(data.snapshot()).isEmpty) return true;
    }
    return false;
  }

  static String _kind(String key) => key.substring(0, key.indexOf('/'));
  static String _id(String key) => key.substring(key.indexOf('/') + 1);

  /// Mantém campos que uma versão mais nova do app tenha gravado.
  static Json _over(Json? base, Json local) => {...?base, ...local};

  Map<String, _Known> _changes(Map<String, Json> local) => {
    for (final e in local.entries)
      if (_known[e.key] case final k
          when k == null ||
              k.deleted ||
              !sameJson(_over(k.data, e.value), k.data))
        e.key: _Known(0, _over(k?.data, e.value), false),
    for (final e in _known.entries)
      if (!e.value.deleted && !local.containsKey(e.key))
        e.key: _Known(0, e.value.data, true),
  };

  /// Junta as mudanças da nuvem às deste aparelho. Grava os dados antes do
  /// controle: se o app fechar no meio, a próxima vez só repete o trabalho.
  Future<bool> _receive(List<Json> rows) async {
    if (rows.isEmpty) return true;
    final local = data.snapshot();
    final apply = <String, Json?>{}, known = <String, _Known>{};
    for (final row in rows) {
      final kind = '${row['tipo']}', id = '${row['id']}', key = '$kind/$id';
      final remote = Json.from(row['dados'] as Map);
      final deleted = row['excluido'] == true;
      known[key] = _Known((row['seq'] as num).toInt(), remote, deleted);
      if (!AppData.kinds.contains(kind)) continue;
      final before = _known[key], mine = local[key];
      final base = (_sent[key] ?? const []).any((t) => sameJson(t, remote))
          ? remote
          : before == null || before.deleted
          ? null
          : before.data;
      final changed = mine == null
          ? base != null
          : base == null || !sameJson(_over(base, mine), base);
      if (deleted) {
        // Apagado lá e mexido aqui: fica, e volta para a nuvem.
        if (mine != null && !changed) apply[key] = null;
        continue;
      }
      if (mine == null || !changed) {
        apply[key] = remote;
        continue;
      }
      final first = kind == 'ajustes' && base == null;
      final result = mergeJson(base, _over(base, mine), remote);
      apply[key] = first ? remote : result.merged;
      if (first) {
        if (!sameJson(mine, Settings().toJson()) && !sameJson(mine, remote)) {
          _notice(
            'Os Ajustes deste aparelho eram diferentes. Ficou o que estava na nuvem: confira.',
          );
        }
        continue;
      }
      if (result.conflicts.isEmpty) continue;
      if (kind == 'ajustes') {
        _notice(
          'Os Ajustes mudaram nos dois aparelhos. Ficou o que estava na nuvem: confira.',
        );
        continue;
      }
      // O mesmo campo mudou nos dois lados: as duas versões ficam.
      apply[key] = remote;
      final copy = copyJson(_over(base, mine));
      copy['id'] = newId();
      final label = data.markCopy(kind, copy);
      apply['$kind/${copy['id']}'] = copy;
      _notice(
        '$label mudou nos dois aparelhos. Guardei as duas versões: confira e apague a que não vale.',
      );
    }
    _applying = true;
    try {
      data.applyRemote(apply);
      await data.flush();
    } finally {
      _applying = false;
    }
    if (data.state.value != SaveState.saved) return false;
    _known.addAll(known);
    return true;
  }

  void _notice(String text) {
    if (!notices.contains(text)) notices.add(text);
  }

  void clearNotices() {
    notices.clear();
    notifyListeners();
  }

  // ------------------------------------------------------------------- fotos

  Future<void> _syncPhotos() async {
    var missing = false;
    for (final name in data.photoKeys) {
      final bytes = await _store.readBytes(name);
      if (bytes == null) {
        final received = await _call((s) => api.download(s, name));
        if (received == null) continue;
        await _store.writeBytes(name, received);
        _photos.add(name);
        missing = true;
      } else if (!_photos.contains(name)) {
        await _call((s) => api.upload(s, name, bytes));
        _photos.add(name);
        await _saveState();
      }
    }
    if (missing) {
      await _saveState();
      data.photosArrived();
    }
  }

  // ---------------------------------------------------------------- controle

  /// Lê até onde este aparelho e a nuvem estavam iguais. Sem isso, ou com
  /// outra conta, tudo é comparado de novo.
  Future<void> _loadState() async {
    _user = _session?.user ?? '';
    _seq = 0;
    _known = {};
    _photos = {};
    _sent = {};
    try {
      final text = await _store.readText(_stateKey);
      if (text == null) return;
      final m = jsonDecode(text) as Json;
      if (_user.isNotEmpty && m['user'] != _user) return;
      final known = {
        for (final e in (m['conhecidos'] as Json).entries)
          e.key: _Known(
            ((e.value as List)[0] as num).toInt(),
            (e.value as List)[1] as Json,
            (e.value as List)[2] as bool,
          ),
      };
      final photos = {...(m['fotos'] as List).cast<String>()};
      final seq = (m['seq'] as num).toInt();
      _sent = {
        for (final e in (m['enviados'] as Json).entries)
          e.key: jsonMaps(e.value),
      };
      _known = known;
      _photos = photos;
      _seq = seq;
    } catch (_) {
      // Controle ilegível: compara tudo de novo.
    }
  }

  Future<void> _saveState() => _store.writeText(
    _stateKey,
    jsonEncode({
      'user': _user,
      'seq': _seq,
      'fotos': [..._photos],
      'enviados': _sent,
      'conhecidos': {
        for (final e in _known.entries)
          e.key: [e.value.seq, e.value.data, e.value.deleted],
      },
    }),
  );

  void _set(CloudStatus s, [String? text]) {
    if (_disposed) return;
    status = s;
    message = text;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    data.state.removeListener(_saved);
    pause();
    super.dispose();
  }
}
