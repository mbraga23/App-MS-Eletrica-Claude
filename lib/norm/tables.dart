import 'dart:math' as math;

/// Tabelas da NBR 5410 usadas pelo app. Os valores foram conferidos com a
/// norma impressa em 2004; compare com a versão corrigida de 2008 antes de
/// usar como referência em projeto.
enum Insulation {
  pvc('PVC (70 °C)', 70),
  epr('EPR ou XLPE (90 °C)', 90);

  const Insulation(this.label, this.maxTemperature);
  final String label;
  final int maxTemperature;
}

enum InstallMethod {
  b1('B1 · condutores isolados em eletroduto'),
  b2('B2 · cabo multipolar em eletroduto'),
  c('C · cabo fixado direto na parede');

  const InstallMethod(this.label);
  final String label;
}

const cableSections = <double>[
  1.5, 2.5, 4, 6, 10, 16, 25, 35, 50, 70, 95, //
];

/// Tabelas 36 (PVC) e 37 (EPR/XLPE), cobre: [B1 2c, B1 3c, B2 2c, B2 3c, C 2c, C 3c].
const _pvc = <List<double>>[
  [17.5, 15.5, 16.5, 15, 19.5, 17.5],
  [24, 21, 23, 20, 27, 24],
  [32, 28, 30, 27, 36, 32],
  [41, 36, 38, 34, 46, 41],
  [57, 50, 52, 46, 63, 57],
  [76, 68, 69, 62, 85, 76],
  [101, 89, 90, 80, 112, 96],
  [125, 110, 111, 99, 138, 119],
  [151, 134, 133, 118, 168, 144],
  [192, 171, 168, 149, 213, 184],
  [232, 207, 201, 179, 258, 223],
];
const _epr = <List<double>>[
  [23, 20, 22, 19.5, 24, 22],
  [31, 28, 30, 26, 33, 30],
  [42, 37, 40, 35, 45, 40],
  [54, 48, 51, 44, 58, 52],
  [75, 66, 69, 60, 80, 71],
  [100, 88, 91, 80, 107, 96],
  [133, 117, 119, 105, 138, 119],
  [164, 144, 146, 128, 171, 147],
  [198, 175, 175, 154, 209, 179],
  [253, 222, 221, 194, 269, 229],
  [306, 269, 265, 233, 328, 278],
];

/// Capacidade tabelada a 30 °C, sem agrupamento.
double? cableCapacity({
  required double section,
  required Insulation insulation,
  required InstallMethod method,
  required bool threeLoaded,
}) {
  final row = cableSections.indexOf(section);
  if (row < 0) return null;
  final table = insulation == Insulation.pvc ? _pvc : _epr;
  return table[row][method.index * 2 + (threeLoaded ? 1 : 0)];
}

/// Tabela 40, linhas não subterrâneas.
const _temperature = <int, (double, double?)>{
  10: (1.22, 1.15),
  15: (1.17, 1.12),
  20: (1.12, 1.08),
  25: (1.06, 1.04),
  30: (1, 1),
  35: (.94, .96),
  40: (.87, .91),
  45: (.79, .87),
  50: (.71, .82),
  55: (.61, .76),
  60: (.50, .71),
};
List<int> get ambientTemperatures => _temperature.keys.toList();
double temperatureFactor(int celsius, Insulation insulation) {
  final pair = _temperature[celsius]!;
  return insulation == Insulation.pvc ? pair.$1 : pair.$2!;
}

/// Tabela 42, linha 1: feixe, embutidos ou em conduto fechado.
double groupingFactorFor(int circuits) => switch (circuits) {
  <= 1 => 1,
  2 => .80,
  3 => .70,
  4 => .65,
  5 => .60,
  6 => .57,
  7 => .54,
  8 => .52,
  <= 11 => .50,
  <= 15 => .45,
  <= 19 => .41,
  _ => .38,
};

const groupingOptions = <int>[1, 2, 3, 4, 5, 6, 7, 8, 9, 12, 16, 20];
String groupingLabel(int circuits) => switch (circuits) {
  <= 1 => '1 circuito',
  <= 8 => '$circuits circuitos',
  <= 11 => '9 a 11 circuitos',
  <= 15 => '12 a 15 circuitos',
  <= 19 => '16 a 19 circuitos',
  _ => '20 ou mais circuitos',
};

/// Resistividade do cobre em Ω·mm²/m na temperatura de operação do condutor.
double copperResistivity(int celsius) => .0175 * (1 + .00393 * (celsius - 20));

/// Queda em volts. Em trifásico, cargas equilibradas e tensão entre fases.
double voltageDropVolts({
  required double current,
  required double length,
  required double section,
  int conductorTemperature = 70,
  bool threePhase = false,
  double powerFactor = 1,
  double reactanceOhmKm = 0,
}) {
  final r = copperResistivity(conductorTemperature) / section;
  final sin = math.sqrt(math.max(0, 1 - powerFactor * powerFactor));
  return (threePhase ? math.sqrt(3) : 2) *
      current *
      length *
      (r * powerFactor + reactanceOhmKm / 1000 * sin);
}
