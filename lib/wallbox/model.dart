import 'dart:math' as math;
import '../budget/models.dart' show numberPt, parsePt, quantityPt;
import '../data/models.dart' show jsonMaps, newId;
import '../norm/tables.dart';

enum CheckState {
  open('Pendente'),
  reviewed('Conferido'),
  fix('Ajustar'),
  notApplicable('Não se aplica');

  const CheckState(this.label);
  final String label;
}

const items = [
  'Manual do carregador, tensão e corrente máxima configurada',
  'Demanda, capacidade da entrada, quadro e fases disponíveis',
  'Circuito dedicado, percurso, agrupamento e temperatura',
  'Condutor de proteção, aterramento e equipotencialização',
  'DR e proteção contra corrente residual contínua conforme o equipamento',
  'Proteção contra surtos, sobrecorrente e curto-circuito',
  'Regras da distribuidora, do condomínio e de segurança contra incêndio',
  'Identificação do circuito, aperto das conexões e acabamento',
];

enum Connection {
  single('Monofásico (fase e neutro)'),
  twoPhase('Bifásico (duas fases)'),
  three('Trifásico');

  const Connection(this.label);
  final String label;
  bool get isThree => this == three;
}

enum ResidualDevice {
  typeB('DR tipo B'),
  typeAWithDc('DR tipo A, com detecção de 6 mA CC no carregador'),
  typeA('DR tipo A, sem detecção de CC confirmada'),
  typeAc('DR tipo AC'),
  none('Sem DR no circuito');

  const ResidualDevice(this.label);
  final String label;
}

enum Input {
  power('Potência máxima do carregador', 'kW', max: 400),
  voltage('Tensão do circuito', 'V', max: 1000),
  factor('Fator de potência (vazio = 1)', '', max: 1, optional: true),
  plate('Corrente máxima de placa', 'A', max: 800),
  available('Corrente disponível por fase', 'A', max: 5000),
  breaker('Disjuntor do circuito', 'A', max: 800),
  length('Comprimento do cabo (só ida)', 'm', max: 2000),
  limit('Limite de queda do trecho', '%', max: 10),
  residual('Sensibilidade do DR', 'mA', max: 1000),
  base('Capacidade do cabo na mão', 'A', max: 2000, optional: true),
  temp('Fator de temperatura na mão', 'Ft', max: 1.5, optional: true),
  group('Fator de agrupamento na mão', 'Fg', max: 1, optional: true);

  const Input(
    this.label,
    this.unit, {
    required this.max,
    this.optional = false,
  });
  final String label, unit;
  final double max;
  final bool optional;

  double? parse(String s) {
    // Potência e fatores usam ponto como decimal quando digitado: 7.400 kW é
    // 7,4 kW. Corrente, tensão e metros seguem o padrão brasileiro.
    final raw = s.trim();
    final decimalDot = {power, factor, temp, group, limit}.contains(this);
    final n = decimalDot && RegExp(r'^\d*\.\d+$').hasMatch(raw)
        ? double.tryParse(raw)
        : parsePt(raw);
    return n == null || n <= 0 || n > max ? null : n;
  }
}

enum TestState {
  notDone('Não realizado'),
  pass('Conforme'),
  fail('Não conforme');

  const TestState(this.label);
  final String label;
}

enum FieldTest {
  continuity('Continuidade do condutor de proteção', 'Ω'),
  insulation(
    'Resistência de isolamento, com 500 V CC',
    'MΩ',
    hint: 'NBR 5410, tabela 60: mínimo de 0,5 MΩ',
  ),
  earth('Resistência de aterramento', 'Ω'),
  voltage('Tensão no ponto de recarga', 'V'),
  neutralEarth('Tensão entre neutro e proteção', 'V'),
  residualTime(
    'Tempo de disparo do DR',
    'ms',
    hint: 'Compare com o limite informado pelo fabricante',
  ),
  residualCurrent('Corrente de disparo do DR', 'mA'),
  loadCurrent('Corrente medida durante a recarga', 'A'),
  hotSpot('Temperatura máxima nas conexões', '°C'),
  charging('Teste de recarga com o veículo ou simulador', '');

  const FieldTest(this.label, this.unit, {this.hint = ''});
  final String label, unit, hint;
}

class TestResult {
  TestState state = TestState.notDone;
  String value = '';
}

class Photo {
  Photo({String? id, this.caption = ''}) : id = id ?? newId();
  final String id;
  String caption;
  String get key => 'foto-$id';
}

class Inspection {
  Inspection({String? id, DateTime? date})
    : id = id ?? newId(),
      date = date ?? DateTime.now();
  final String id;
  DateTime date;
  String? clientId;
  String model = '',
      serial = '',
      vehicle = '',
      uc = '',
      technician = '',
      notes = '',
      reference = '',
      protocol = '',
      instrument = '';
  Connection? connection;
  Insulation? insulation;
  InstallMethod? method;
  double? section;
  int temperature = 30, grouping = 1;
  ResidualDevice? residual;
  bool? surge;
  final fields = <Input, String>{Input.limit: '4'};
  final checks = List.filled(items.length, CheckState.open);
  final tests = {for (final t in FieldTest.values) t: TestResult()};
  final photos = <Photo>[];

  int get reviewed => checks.where((e) => e != CheckState.open).length;
  int get testsDone =>
      tests.values.where((t) => t.state != TestState.notDone).length;
  bool get isBlank =>
      clientId == null &&
      model.trim().isEmpty &&
      vehicle.trim().isEmpty &&
      uc.trim().isEmpty &&
      notes.trim().isEmpty &&
      connection == null &&
      photos.isEmpty &&
      reviewed == 0 &&
      testsDone == 0 &&
      !fields.entries.any((e) => e.key != Input.limit && e.value.isNotEmpty);

  double? value(Input key) => key.parse(fields[key] ?? '');
  bool invalid(Input key) =>
      (fields[key] ?? '').trim().isNotEmpty && value(key) == null;
  double get powerFactor => value(Input.factor) ?? 1;
  bool get _three => connection?.isThree ?? false;

  double? get load {
    final p = value(Input.power), u = value(Input.voltage);
    if (connection == null || p == null || u == null) return null;
    return 1000 * p / ((_three ? math.sqrt(3) : 1) * u * powerFactor);
  }

  /// A maior entre a calculada e a de placa. Só compara com as duas.
  double? get demand {
    final i = load, plate = value(Input.plate);
    return i == null || plate == null ? null : math.max(i, plate);
  }

  double? get tableCapacity {
    final manual = value(Input.base);
    if (manual != null) return manual;
    if (invalid(Input.base) ||
        section == null ||
        insulation == null ||
        method == null ||
        connection == null) {
      return null;
    }
    return cableCapacity(
      section: section!,
      insulation: insulation!,
      method: method!,
      threeLoaded: _three,
    );
  }

  double? get ft => invalid(Input.temp)
      ? null
      : value(Input.temp) ??
            (insulation == null
                ? null
                : temperatureFactor(temperature, insulation!));
  double? get fg => invalid(Input.group)
      ? null
      : value(Input.group) ?? groupingFactorFor(grouping);

  double? get capacity {
    final base = tableCapacity, a = ft, b = fg;
    return base == null || a == null || b == null ? null : base * a * b;
  }

  double? get dropVolts {
    final length = value(Input.length), i = demand;
    if (i == null || length == null || section == null || insulation == null) {
      return null;
    }
    return voltageDropVolts(
      current: i,
      length: length,
      section: section!,
      conductorTemperature: insulation!.maxTemperature,
      threePhase: _three,
      powerFactor: powerFactor,
      reactanceOhmKm: .08,
    );
  }

  double? get drop {
    final volts = dropVolts, u = value(Input.voltage);
    return volts == null || u == null ? null : volts / u * 100;
  }

  /// Problemas que impedem a liberação.
  List<String> get alerts {
    final i = demand,
        available = value(Input.available),
        iz = capacity,
        breaker = value(Input.breaker),
        pct = drop,
        limit = value(Input.limit),
        sensitivity = value(Input.residual);
    String a(double n) => '${numberPt(n, 1)} A';
    return [
      if (i != null && available != null && i > available + 1e-6)
        'A recarga pede ${a(i)} e só há ${a(available)} disponíveis por fase.',
      if (i != null && breaker != null && i > breaker + 1e-6)
        'A corrente da recarga (${a(i)}) passa do disjuntor (${a(breaker)}).',
      if (iz != null && breaker != null && breaker > iz + 1e-6)
        'O disjuntor (${a(breaker)}) não protege o cabo, que aguenta ${a(iz)}.',
      if (i != null && iz != null && i > iz + 1e-6)
        'A corrente da recarga (${a(i)}) passa do que o cabo aguenta (${a(iz)}).',
      if (pct != null && limit != null && pct > limit + 1e-6)
        'Queda de tensão de ${numberPt(pct)}%, acima do limite de ${quantityPt(limit)}%.',
      if (residual == ResidualDevice.none) 'Falta DR no circuito de recarga.',
      if (residual == ResidualDevice.typeAc)
        'DR tipo AC não é adequado para recarga de veículo.',
      if (residual == ResidualDevice.typeA)
        'Com DR tipo A, confirme no manual se o carregador detecta 6 mA CC. Sem isso, a proteção precisa ser revista.',
      if (sensitivity != null && sensitivity > 30)
        'O DR do ponto precisa ser de no máximo 30 mA.',
      if (surge == false) 'Não há DPS informado na instalação.',
      for (var n = 0; n < items.length; n++)
        if (checks[n] == CheckState.fix) 'Ajustar: ${items[n]}.',
      for (final t in FieldTest.values)
        if (failed(t)) 'Ensaio não conforme: ${t.label.toLowerCase()}.',
    ];
  }

  bool failed(FieldTest t) {
    final r = tests[t]!;
    if (r.state == TestState.notDone) return false;
    if (r.state == TestState.fail) return true;
    final n = parsePt(r.value);
    return t == FieldTest.insulation && n != null && n < .5;
  }

  /// Avisos que não reprovam, mas merecem atenção.
  List<String> get advice {
    final i = demand, breaker = value(Input.breaker);
    return [
      if (i != null && breaker != null && (i - breaker).abs() < .5)
        'Recarga é carga contínua e está no limite do disjuntor. Confira o aquecimento no quadro.',
      if (value(Input.base) != null ||
          value(Input.temp) != null ||
          value(Input.group) != null)
        'Há valores digitados na mão no lugar das tabelas. Anote a fonte em “Referência técnica”.',
    ];
  }

  List<String> get missing => [
    if (model.trim().isEmpty) 'modelo do carregador',
    if (technician.trim().isEmpty) 'responsável',
    if (connection == null) 'tipo de ligação',
    for (final k in Input.values)
      if (!k.optional && value(k) == null) k.label.toLowerCase(),
    for (final k in Input.values)
      if (k.optional && invalid(k)) '${k.label.toLowerCase()} (valor inválido)',
    if (section == null) 'seção do cabo',
    if (insulation == null) 'isolação do cabo',
    if (method == null && value(Input.base) == null) 'modo de instalação',
    if (residual == null) 'tipo de DR',
    if (surge == null) 'DPS',
    if (checks.contains(CheckState.open))
      '${items.length - reviewed} itens da conferência em campo',
    if (testsDone < tests.length)
      '${tests.length - testsDone} ensaios não realizados',
  ];

  bool get blocked => alerts.isNotEmpty;
  bool get complete => !blocked && missing.isEmpty;
  String get summary => blocked
      ? 'Não liberar para uso'
      : complete
      ? 'Conferência sem pendências'
      : 'Conferência incompleta';

  String displayed(double? n, String unit, [int decimals = 1]) =>
      n == null ? 'Pendente' : '${numberPt(n, decimals)} $unit';
  Map<String, String> get readings => {
    'Corrente calculada': displayed(load, 'A'),
    'Corrente considerada (maior entre cálculo e placa)': displayed(
      demand,
      'A',
    ),
    'Capacidade na tabela': displayed(tableCapacity, 'A'),
    'Fatores Ft x Fg': ft == null || fg == null
        ? 'Pendente'
        : '${numberPt(ft!)} x ${numberPt(fg!)}',
    'Capacidade corrigida do cabo': displayed(capacity, 'A'),
    'Queda de tensão': drop == null
        ? 'Pendente'
        : '${numberPt(drop!)}% (${numberPt(dropVolts!, 1)} V)',
  };

  String get cable => section == null
      ? ''
      : [
          '${quantityPt(section!)} mm² cobre',
          if (insulation != null) insulation!.label,
          if (method != null) method!.label,
        ].join(', ');

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date.toUtc().toIso8601String(),
    'clientId': clientId,
    'model': model,
    'serial': serial,
    'vehicle': vehicle,
    'uc': uc,
    'technician': technician,
    'notes': notes,
    'reference': reference,
    'protocol': protocol,
    'instrument': instrument,
    'connection': connection?.name,
    'insulation': insulation?.name,
    'method': method?.name,
    'section': section,
    'temperature': temperature,
    'grouping': grouping,
    'residual': residual?.name,
    'surge': surge,
    'fields': {for (final e in fields.entries) e.key.name: e.value},
    'checks': [for (final c in checks) c.name],
    'tests': {
      for (final e in tests.entries)
        e.key.name: {'state': e.value.state.name, 'value': e.value.value},
    },
    'photos': [
      for (final p in photos) {'id': p.id, 'caption': p.caption},
    ],
  };

  factory Inspection.fromJson(Map<String, dynamic> m) {
    String s(String k) => m[k] is String ? m[k] as String : '';
    final w =
        Inspection(
            id: s('id').isEmpty ? null : s('id'),
            date: DateTime.tryParse(s('date'))?.toLocal(),
          )
          ..clientId = m['clientId'] as String?
          ..model = s('model')
          ..serial = s('serial')
          ..vehicle = s('vehicle')
          ..uc = s('uc')
          ..technician = s('technician')
          ..notes = s('notes')
          ..reference = s('reference')
          ..protocol = s('protocol')
          ..instrument = s('instrument')
          ..connection = Connection.values.asNameMap()[m['connection']]
          ..insulation = Insulation.values.asNameMap()[m['insulation']]
          ..method = InstallMethod.values.asNameMap()[m['method']]
          ..residual = ResidualDevice.values.asNameMap()[m['residual']]
          ..surge = m['surge'] as bool?;
    final section = m['section'];
    if (section is num && cableSections.contains(section.toDouble())) {
      w.section = section.toDouble();
    }
    if (ambientTemperatures.contains(m['temperature'])) {
      w.temperature = m['temperature'] as int;
    }
    if (groupingOptions.contains(m['grouping'])) {
      w.grouping = m['grouping'] as int;
    }
    final fields = m['fields'];
    if (fields is Map) {
      for (final k in Input.values) {
        if (fields[k.name] is String) w.fields[k] = fields[k.name] as String;
      }
    }
    final checks = m['checks'];
    if (checks is List) {
      for (var i = 0; i < math.min(checks.length, items.length); i++) {
        w.checks[i] =
            CheckState.values.asNameMap()[checks[i]] ?? CheckState.open;
      }
    }
    final tests = m['tests'];
    if (tests is Map) {
      for (final t in FieldTest.values) {
        final r = tests[t.name];
        if (r is! Map) continue;
        w.tests[t]!
          ..state =
              TestState.values.asNameMap()[r['state']] ?? TestState.notDone
          ..value = r['value'] is String ? r['value'] as String : '';
      }
    }
    for (final p in jsonMaps(m['photos'])) {
      // O id vira nome de arquivo: aceita só o formato gerado pelo app.
      final id = '${p['id']}';
      if (!RegExp(r'^[a-z0-9]+$').hasMatch(id)) continue;
      w.photos.add(Photo(id: id, caption: '${p['caption'] ?? ''}'));
    }
    return w;
  }
}

const warning =
    'Esta conferência registra o que foi visto e medido no local. Não é laudo, projeto nem documento de responsabilidade técnica, e não substitui o manual do carregador e as normas aplicáveis.';
const assumptions =
    'Cabo de cobre, com a queda calculada na temperatura máxima de operação. No trifásico, cargas equilibradas e tensão entre fases. Cabo enterrado, em bandeja ou de alumínio não está nas tabelas do app: digite os valores na mão e anote a fonte.';
const formulas =
    'I = 1000 P / (k U FP), com k = 1, ou raiz de 3 no trifásico. Vale a maior entre a calculada e a de placa. Iz = capacidade da tabela 36 ou 37 x Ft (tabela 40) x Fg (tabela 42, linha 1) da NBR 5410. O circuito precisa atender I ≤ disjuntor ≤ Iz (5.3.4.1). Queda = m I L (r FP + x sen φ), com m = 2, ou raiz de 3 no trifásico, e x = 0,08 Ω/km.';
