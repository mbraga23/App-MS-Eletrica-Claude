import 'dart:math' as math;

String newId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
    '${math.Random().nextInt(1 << 20).toRadixString(36)}';

String datePt(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String _s(Object? v, [String fallback = '']) => v is String ? v : fallback;
int _i(Object? v, [int fallback = 0]) => v is num ? v.round() : fallback;
int? _in(Object? v) => v is num ? v.round() : null;
double _d(Object? v, [double fallback = 0]) =>
    v is num ? v.toDouble() : fallback;
double? _dn(Object? v) => v is num ? v.toDouble() : null;
DateTime _date(Object? v) =>
    DateTime.tryParse(_s(v))?.toLocal() ?? DateTime.now();
List<Map<String, dynamic>> jsonMaps(Object? v) => [
  if (v is List)
    for (final e in v)
      if (e is Map) Map<String, dynamic>.from(e),
];

/// Situação do atendimento, na ordem em que o serviço costuma andar.
enum Stage {
  contact('Primeiro contato'),
  quoted('Só fiz orçamento'),
  closing('Falta fechar'),
  closed('Fechado, a executar'),
  done('Serviço concluído'),
  lost('Não fechou');

  const Stage(this.label);
  final String label;
}

class Client {
  Client({
    String? id,
    this.name = '',
    this.document = '',
    this.phone = '',
    this.email = '',
    this.address = '',
    this.city = '',
    this.notes = '',
    this.stage = Stage.contact,
    DateTime? created,
    DateTime? stageAt,
  }) : id = id ?? newId(),
       created = created ?? DateTime.now(),
       stageAt = stageAt ?? DateTime.now();
  final String id;
  String name, document, phone, email, address, city;

  /// Só para uso interno: nunca vai para o PDF.
  String notes;
  Stage stage;
  final DateTime created;
  DateTime stageAt;

  String get place => [
    address,
    city,
  ].map((s) => s.trim()).where((s) => s.isNotEmpty).join(' - ');

  factory Client.fromJson(Map<String, dynamic> m) => Client(
    id: _s(m['id'], newId()),
    name: _s(m['name']),
    document: _s(m['document']),
    phone: _s(m['phone']),
    email: _s(m['email']),
    address: _s(m['address']),
    city: _s(m['city']),
    notes: _s(m['notes']),
    stage: Stage.values.asNameMap()[m['stage']] ?? Stage.contact,
    created: _date(m['created']),
    stageAt: _date(m['stageAt']),
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'document': document,
    'phone': phone,
    'email': email,
    'address': address,
    'city': city,
    'notes': notes,
    'stage': stage.name,
    'created': created.toUtc().toIso8601String(),
    'stageAt': stageAt.toUtc().toIso8601String(),
  };
}

enum ItemKind {
  material('Material'),
  service('Mão de obra');

  const ItemKind(this.label);
  final String label;
}

/// Item cadastrado por quem usa o app. A lista começa vazia.
class SavedItem {
  SavedItem({
    String? id,
    required this.kind,
    required this.name,
    required this.unit,
    this.costCents,
    this.priceCents = 0,
    this.note = '',
  }) : id = id ?? newId();
  final String id;
  ItemKind kind;
  String name, unit, note;
  int? costCents;
  int priceCents;

  factory SavedItem.fromJson(Map<String, dynamic> m) => SavedItem(
    id: _s(m['id'], newId()),
    kind: ItemKind.values.asNameMap()[m['kind']] ?? ItemKind.material,
    name: _s(m['name']),
    unit: _s(m['unit'], 'un.'),
    costCents: _in(m['cost']),
    priceCents: _i(m['price']),
    note: _s(m['note']),
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'name': name,
    'unit': unit,
    'cost': costCents,
    'price': priceCents,
    'note': note,
  };
}

class QuoteLine {
  QuoteLine({
    String? id,
    required this.kind,
    required this.name,
    this.unit = 'un.',
    this.quantity = 1,
    this.costCents,
    this.priceCents = 0,
    this.note = '',
  }) : id = id ?? newId();
  final String id;
  ItemKind kind;
  String name, unit, note;
  double quantity;

  /// Custo unitário, só para uso interno.
  int? costCents;
  int priceCents;

  bool get pending => quantity <= 0 || priceCents <= 0;
  static int _times(double q, int cents) => (q * cents + 1e-6).round();
  int get totalCents => _times(quantity, priceCents);
  int? get totalCostCents =>
      costCents == null ? null : _times(quantity, costCents!);

  factory QuoteLine.fromJson(Map<String, dynamic> m) => QuoteLine(
    id: _s(m['id'], newId()),
    kind: ItemKind.values.asNameMap()[m['kind']] ?? ItemKind.material,
    name: _s(m['name']),
    unit: _s(m['unit'], 'un.'),
    quantity: _d(m['qty'], 1),
    costCents: _in(m['cost']),
    priceCents: _i(m['price']),
    note: _s(m['note']),
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'name': name,
    'unit': unit,
    'qty': quantity,
    'cost': costCents,
    'price': priceCents,
    'note': note,
  };
}

class Quote {
  Quote({
    String? id,
    required this.number,
    this.clientId,
    this.title = '',
    this.summary = '',
    this.deadline = '',
    this.notes = '',
    this.validityDays = 15,
    this.otherCostsCents = 0,
    this.realCostCents,
    this.realHours,
    this.showCard = true,
    DateTime? date,
    List<QuoteLine>? lines,
  }) : id = id ?? newId(),
       date = date ?? DateTime.now(),
       lines = lines ?? [];
  final String id;
  String number;
  String? clientId;
  String title, summary, deadline, notes;
  int validityDays;

  /// Combustível, ajudante, parceiro técnico: só para uso interno.
  int otherCostsCents;

  /// Preenchidos depois do serviço: tudo o que foi gasto e as horas de obra.
  int? realCostCents;
  double? realHours;
  bool showCard;
  DateTime date;
  final List<QuoteLine> lines;

  Iterable<QuoteLine> of(ItemKind kind) => lines.where((l) => l.kind == kind);
  int sum(ItemKind kind) => of(kind).fold(0, (n, l) => n + l.totalCents);
  int get totalCents => lines.fold(0, (n, l) => n + l.totalCents);
  int get pending => lines.where((l) => l.pending).length;
  int get knownCostCents =>
      lines.fold(0, (n, l) => n + (l.totalCostCents ?? 0));
  int get materialsWithoutCost =>
      of(ItemKind.material).where((l) => l.costCents == null).length;

  /// O que sobra depois do material e dos outros custos informados.
  int get marginCents => totalCents - knownCostCents - otherCostsCents;
  int? get realMarginCents =>
      realCostCents == null ? null : totalCents - realCostCents!;
  int? get realHourCents =>
      realMarginCents == null || realHours == null || realHours! <= 0
      ? null
      : (realMarginCents! / realHours!).round();
  bool get isBlank =>
      lines.isEmpty &&
      clientId == null &&
      title.trim().isEmpty &&
      summary.trim().isEmpty &&
      notes.trim().isEmpty &&
      deadline.trim().isEmpty;

  factory Quote.fromJson(Map<String, dynamic> m) => Quote(
    id: _s(m['id'], newId()),
    number: _s(m['number']),
    clientId: m['clientId'] as String?,
    title: _s(m['title']),
    summary: _s(m['summary']),
    deadline: _s(m['deadline']),
    notes: _s(m['notes']),
    validityDays: _i(m['validityDays'], 15),
    otherCostsCents: _i(m['otherCosts']),
    realCostCents: _in(m['realCost']),
    realHours: _dn(m['realHours']),
    showCard: m['showCard'] != false,
    date: _date(m['date']),
    lines: [for (final l in jsonMaps(m['lines'])) QuoteLine.fromJson(l)],
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'number': number,
    'clientId': clientId,
    'title': title,
    'summary': summary,
    'deadline': deadline,
    'notes': notes,
    'validityDays': validityDays,
    'otherCosts': otherCostsCents,
    'realCost': realCostCents,
    'realHours': realHours,
    'showCard': showCard,
    'date': date.toUtc().toIso8601String(),
    'lines': [for (final l in lines) l.toJson()],
  };
}

/// Identificação e condições comerciais. Ajustáveis na tela Ajustes.
class Settings {
  String company = 'MS Elétrica & Tech',
      tagline = 'Instalações e soluções elétricas',
      city = 'Lagoa Santa/MG',
      phone = '(31) 98257-3307',
      site = 'mseletricaetech.com.br',
      responsible = '',
      document = '',
      materialTerms = 'Materiais pagos antecipadamente, antes da compra',
      laborTerms = 'Mão de obra paga após a conclusão do serviço',
      warranty =
          'Garantia de 12 meses sobre a mão de obra, complementar à garantia '
          'legal. Não cobre material fornecido pelo cliente, mau uso, '
          'sobrecarga, surto elétrico ou intervenção de terceiros.';

  /// Percentuais internos ficam fora do código: vêm de config.local.json na
  /// compilação ou são preenchidos em Ajustes.
  static const _markup = int.fromEnvironment('MS_MARKUP');
  static const _travel = int.fromEnvironment('MS_TRAVEL');
  double markup = _markup + 0.0, debit = 1.5, credit = 6;
  int installments = 10, validityDays = 15;

  /// Estimativa de deslocamento, em % da mão de obra. Nulo: nunca informada.
  double? travel = _travel == 0 ? null : _travel + 0.0;

  /// Taxa que a maquininha cobra de verdade no crédito, se informada.
  double? realCreditFee;

  Settings();
  static int withRate(int cents, double percent) =>
      (cents * (1 + percent / 100) + 1e-6).round();
  int debitTotal(int cents) => withRate(cents, debit);
  int creditTotal(int cents) => withRate(cents, credit);

  /// Quanto entra líquido se o cliente pagar tudo no crédito.
  int? creditNet(int cents) => realCreditFee == null
      ? null
      : (creditTotal(cents) * (1 - realCreditFee! / 100)).round();

  factory Settings.fromJson(Map<String, dynamic> m) {
    final d = Settings();
    return Settings()
      ..company = _s(m['company'], d.company)
      ..tagline = _s(m['tagline'], d.tagline)
      ..city = _s(m['city'], d.city)
      ..phone = _s(m['phone'], d.phone)
      ..site = _s(m['site'], d.site)
      ..responsible = _s(m['responsible'])
      ..document = _s(m['document'])
      ..materialTerms = _s(m['materialTerms'], d.materialTerms)
      ..laborTerms = _s(m['laborTerms'], d.laborTerms)
      ..warranty = _s(m['warranty'], d.warranty)
      ..markup = _d(m['markup'], d.markup)
      ..debit = _d(m['debit'], d.debit)
      ..credit = _d(m['credit'], d.credit)
      ..installments = _i(m['installments'], d.installments).clamp(1, 24)
      ..validityDays = _i(m['validityDays'], d.validityDays).clamp(1, 365)
      ..realCreditFee = _dn(m['realCreditFee'])
      ..travel = _dn(m['travel']) ?? d.travel;
  }
  Map<String, dynamic> toJson() => {
    'company': company,
    'tagline': tagline,
    'city': city,
    'phone': phone,
    'site': site,
    'responsible': responsible,
    'document': document,
    'materialTerms': materialTerms,
    'laborTerms': laborTerms,
    'warranty': warranty,
    'markup': markup,
    'debit': debit,
    'credit': credit,
    'installments': installments,
    'validityDays': validityDays,
    'realCreditFee': realCreditFee,
    // Sem valor, não vai: apagaria o que outro aparelho já informou.
    'travel': ?travel,
  };
}
