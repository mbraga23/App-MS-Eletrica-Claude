import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../wallbox/model.dart';
import 'models.dart';
import 'store.dart';

enum SaveState { saved, saving, failed, conflict }

/// Tudo o que o app guarda. As telas mudam os objetos e chamam [touch]; a
/// gravação é automática e nunca substitui um arquivo que não pôde ser lido.
class AppData extends ChangeNotifier {
  AppData._(this._store);
  AppData.memory() : this._(MemoryStore());

  static const _key = 'dados.json', _backup = 'dados-anterior.json';
  static const formatVersion = 1;

  final LocalStore _store;
  Settings settings = Settings();
  final clients = <Client>[];
  final items = <SavedItem>[];
  final quotes = <Quote>[];
  final inspections = <Inspection>[];

  /// Estado do dimensionador e do quadro, gravado como veio dessas telas.
  Map<String, dynamic> dimensioner = {}, panel = {};

  String? _quoteId, _inspectionId;
  String _revision = '';
  String? loadWarning;
  final state = ValueNotifier(SaveState.saved);
  Timer? _timer;
  Future<void>? _running;
  bool _dirty = false, _disposed = false;

  static Future<AppData> open(LocalStore store) async {
    final data = AppData._(store);
    final main = await store.readText(_key);
    if (main == null) return data;
    try {
      data._read(_decode(main));
      return data;
    } catch (_) {
      // Guarda o arquivo com defeito e tenta a versão anterior.
      await store.writeText('dados-com-defeito.json', main);
    }
    final previous = await store.readText(_backup);
    if (previous != null) {
      try {
        data
          .._clear()
          .._read(_decode(previous))
          ..loadWarning =
              'O último arquivo salvo estava com defeito. Abri a versão anterior: confira os serviços mais recentes.';
        data._revision = _revisionOf(main);
        return data;
      } catch (_) {}
    }
    data
      .._clear()
      .._revision = _revisionOf(main)
      ..loadWarning =
          'Não consegui ler os dados salvos. Guardei uma cópia deles e comecei vazio. Se tiver um backup, restaure em Ajustes.';
    return data;
  }

  static Map<String, dynamic> _decode(String text) {
    final value = jsonDecode(text);
    if (value is! Map<String, dynamic> || value['format'] is! int) {
      throw const FormatException('Arquivo que não é do app');
    }
    if ((value['format'] as int) > formatVersion) {
      throw const FormatException('Arquivo de uma versão mais nova do app');
    }
    return value;
  }

  static String _revisionOf(String? text) => text == null
      ? ''
      : RegExp(r'"revision":"([^"]*)"').firstMatch(text)?.group(1) ?? '';

  void _clear() {
    settings = Settings();
    clients.clear();
    items.clear();
    quotes.clear();
    inspections.clear();
    dimensioner = {};
    panel = {};
    _quoteId = _inspectionId = null;
  }

  void _read(Map<String, dynamic> m) {
    Map<String, dynamic> map(String k) =>
        m[k] is Map ? Map<String, dynamic>.from(m[k] as Map) : {};
    settings = Settings.fromJson(map('settings'));
    clients.addAll(jsonMaps(m['clients']).map(Client.fromJson));
    items.addAll(jsonMaps(m['items']).map(SavedItem.fromJson));
    quotes.addAll(jsonMaps(m['quotes']).map(Quote.fromJson));
    inspections.addAll(jsonMaps(m['inspections']).map(Inspection.fromJson));
    dimensioner = map('dimensioner');
    panel = map('panel');
    _quoteId = m['quoteId'] as String?;
    _inspectionId = m['inspectionId'] as String?;
    _revision = m['revision'] is String ? m['revision'] as String : '';
  }

  Map<String, dynamic> _json(String revision) => {
    'app': 'EletroDimensiona MS',
    'format': formatVersion,
    'revision': revision,
    'settings': settings.toJson(),
    'clients': [for (final c in clients) c.toJson()],
    'items': [for (final i in items) i.toJson()],
    // Rascunho em branco não vira orçamento salvo.
    'quotes': [
      for (final q in quotes)
        if (!q.isBlank) q.toJson(),
    ],
    'inspections': [
      for (final w in inspections)
        if (!w.isBlank) w.toJson(),
    ],
    'dimensioner': dimensioner,
    'panel': panel,
    'quoteId': _quoteId,
    'inspectionId': _inspectionId,
  };

  // ---------------------------------------------------------------- gravação

  /// Avisa as telas e agenda a gravação.
  void touch() {
    if (_disposed) return;
    save();
    notifyListeners();
  }

  /// Agenda a gravação sem redesenhar (usado enquanto a pessoa digita).
  void save() {
    if (_disposed || state.value == SaveState.conflict) return;
    _dirty = true;
    state.value = SaveState.saving;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 400), flush);
  }

  /// Grava agora o que estiver pendente.
  Future<void> flush() async {
    _timer?.cancel();
    while (_running != null) {
      await _running;
    }
    if (!_dirty || state.value == SaveState.conflict) return;
    _running = _write();
    await _running;
  }

  Future<void> _write() async {
    _dirty = false;
    try {
      final current = await _store.readText(_key);
      if (current != null && _revisionOf(current) != _revision) {
        if (!_disposed) state.value = SaveState.conflict;
        return;
      }
      final revision = newId();
      final text = jsonEncode(_json(revision));
      if (current != null) await _store.writeText(_backup, current);
      await _store.writeText(_key, text);
      _revision = revision;
      if (!_disposed && !_dirty) state.value = SaveState.saved;
    } catch (_) {
      _dirty = true;
      if (!_disposed) state.value = SaveState.failed;
    } finally {
      _running = null;
    }
  }

  // ---------------------------------------------------------------- clientes

  Client? client(String? id) {
    for (final c in clients) {
      if (c.id == id) return c;
    }
    return null;
  }

  void setStage(Client c, Stage stage) {
    if (c.stage == stage) return;
    c
      ..stage = stage
      ..stageAt = DateTime.now();
    touch();
  }

  List<Quote> quotesOf(Client c) => _byDate(
    quotes.where((q) => q.clientId == c.id && !q.isBlank),
    (q) => q.date,
  );
  List<Inspection> inspectionsOf(Client c) => _byDate(
    inspections.where((w) => w.clientId == c.id && !w.isBlank),
    (w) => w.date,
  );
  static List<T> _byDate<T>(Iterable<T> all, DateTime Function(T) date) =>
      all.toList()..sort((a, b) => date(b).compareTo(date(a)));

  /// Exclui o cadastro. Orçamentos e conferências ficam, sem cliente.
  void deleteClient(Client c) {
    clients.remove(c);
    for (final q in quotes) {
      if (q.clientId == c.id) q.clientId = null;
    }
    for (final w in inspections) {
      if (w.clientId == c.id) w.clientId = null;
    }
    touch();
  }

  // -------------------------------------------------------------- orçamentos

  Quote get quote {
    for (final q in quotes) {
      if (q.id == _quoteId) return q;
    }
    return _addQuote();
  }

  List<Quote> get savedQuotes =>
      _byDate(quotes.where((q) => !q.isBlank), (q) => q.date);

  String nextNumber([DateTime? now]) {
    final year = (now ?? DateTime.now()).year;
    var last = 0;
    for (final q in quotes) {
      final m = RegExp(r'^(\d{4})-(\d+)$').firstMatch(q.number);
      if (m != null && int.parse(m[1]!) == year && !q.isBlank) {
        final n = int.parse(m[2]!);
        if (n > last) last = n;
      }
    }
    return '$year-${(last + 1).toString().padLeft(3, '0')}';
  }

  Quote _addQuote({String? clientId}) {
    quotes.removeWhere((q) => q.isBlank);
    final q = Quote(
      number: nextNumber(),
      clientId: clientId,
      validityDays: settings.validityDays,
    );
    quotes.add(q);
    _quoteId = q.id;
    return q;
  }

  Quote newQuote({String? clientId}) {
    final q = _addQuote(clientId: clientId);
    touch();
    return q;
  }

  void openQuote(Quote q) {
    _quoteId = q.id;
    touch();
  }

  Quote duplicateQuote(Quote source) {
    final json = source.toJson()..remove('id');
    for (final line in json['lines'] as List) {
      (line as Map).remove('id');
    }
    final copy = Quote.fromJson({
      ...json,
      'number': nextNumber(),
      'date': DateTime.now().toUtc().toIso8601String(),
    });
    quotes.add(copy);
    _quoteId = copy.id;
    touch();
    return copy;
  }

  void deleteQuote(Quote q) {
    quotes.remove(q);
    touch();
  }

  /// Orçamento gerado: quem estava no primeiro contato avança uma etapa.
  void quoteDelivered(Quote q) {
    final c = client(q.clientId);
    if (c != null && c.stage == Stage.contact) setStage(c, Stage.quoted);
  }

  /// Cadastra ou atualiza um item próprio, sem duplicar pelo nome.
  void rememberItem(QuoteLine line) {
    final name = line.name.trim().toLowerCase();
    for (final i in items) {
      if (i.name.trim().toLowerCase() == name && i.kind == line.kind) {
        i
          ..unit = line.unit
          ..costCents = line.costCents
          ..priceCents = line.priceCents
          ..note = line.note;
        return;
      }
    }
    items.add(
      SavedItem(
        kind: line.kind,
        name: line.name.trim(),
        unit: line.unit,
        costCents: line.costCents,
        priceCents: line.priceCents,
        note: line.note,
      ),
    );
  }

  // ----------------------------------------------------------------- wallbox

  Inspection get inspection {
    for (final w in inspections) {
      if (w.id == _inspectionId) return w;
    }
    return _addInspection();
  }

  List<Inspection> get savedInspections =>
      _byDate(inspections.where((w) => !w.isBlank), (w) => w.date);

  Inspection _addInspection({String? clientId}) {
    inspections.removeWhere((w) => w.isBlank);
    final w = Inspection()
      ..clientId = clientId
      ..technician = settings.responsible;
    inspections.add(w);
    _inspectionId = w.id;
    return w;
  }

  Inspection newInspection({String? clientId}) {
    final w = _addInspection(clientId: clientId);
    touch();
    return w;
  }

  void openInspection(Inspection w) {
    _inspectionId = w.id;
    touch();
  }

  Future<void> deleteInspection(Inspection w) async {
    inspections.remove(w);
    touch();
    for (final p in w.photos) {
      await _store.delete(p.key);
    }
  }

  Future<void> addPhoto(Inspection w, Uint8List bytes, String caption) async {
    final photo = Photo(caption: caption);
    await _store.writeBytes(photo.key, bytes);
    w.photos.add(photo);
    touch();
  }

  Future<Uint8List?> photo(Photo p) => _store.readBytes(p.key);

  Future<void> removePhoto(Inspection w, Photo p) async {
    w.photos.remove(p);
    touch();
    await _store.delete(p.key);
  }

  // ------------------------------------------------------------------ backup

  Future<String> exportBackup() async {
    final photos = <String, String>{};
    for (final w in inspections) {
      for (final p in w.photos) {
        final bytes = await photo(p);
        if (bytes != null) photos[p.key] = base64Encode(bytes);
      }
    }
    return jsonEncode({..._json(_revision), 'photos': photos});
  }

  /// Troca tudo pelo conteúdo do backup. Valida antes de apagar.
  Future<void> restoreBackup(String text) async {
    final json = _decode(text);
    final trial = AppData._(MemoryStore()).._read(json);
    final files = <String, Uint8List>{
      if (json['photos'] is Map)
        for (final e in (json['photos'] as Map).entries)
          if ('${e.key}'.startsWith('foto-') &&
              RegExp(r'^foto-[a-z0-9]+$').hasMatch('${e.key}'))
            '${e.key}': base64Decode('${e.value}'),
    };
    await flush();
    for (final e in files.entries) {
      await _store.writeBytes(e.key, e.value);
    }
    final revision = _revision;
    _clear();
    settings = trial.settings;
    clients.addAll(trial.clients);
    items.addAll(trial.items);
    quotes.addAll(trial.quotes);
    inspections.addAll(trial.inspections);
    dimensioner = trial.dimensioner;
    panel = trial.panel;
    _quoteId = trial._quoteId;
    _inspectionId = trial._inspectionId;
    _revision = revision;
    touch();
    await flush();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    state.dispose();
    super.dispose();
  }
}
