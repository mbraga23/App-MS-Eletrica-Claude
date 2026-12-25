/// Números, moeda e a lista de materiais que o dimensionamento e o quadro
/// podem oferecer ao orçamento.
library;

String numberPt(double value, [int decimals = 2]) {
  final parts = value.toStringAsFixed(decimals).split('.');
  parts[0] = parts[0].replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]}.',
  );
  return parts.join(',');
}

/// Quantidade sem zeros sobrando: 68, 12,5 ou 2,75.
String quantityPt(double value) =>
    numberPt(value, 3).replaceFirst(RegExp(r',?0+$'), '');

String money(double value) => 'R\$ ${numberPt(value)}';
String moneyCents(int cents) =>
    '${cents < 0 ? '- ' : ''}${money(cents.abs() / 100)}';

/// Lê números digitados no padrão brasileiro. "1.500" é mil e quinhentos,
/// não um e meio; "1.5" continua valendo como 1,5.
double? parsePt(String value) {
  var v = value.replaceAll('R\$', '').replaceAll(RegExp(r'\s'), '');
  var sign = 1.0;
  if (v.startsWith('-')) {
    sign = -1;
    v = v.substring(1);
  }
  if (RegExp(r'^(?:\d{1,3}(?:\.\d{3})+|\d*),\d+$').hasMatch(v)) {
    v = v.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^[1-9]\d{0,2}(?:\.\d{3})+$').hasMatch(v)) {
    v = v.replaceAll('.', '');
  } else if (!RegExp(r'^(?:\d+(?:\.\d+)?|\.\d+)$').hasMatch(v)) {
    return null;
  }
  final n = double.tryParse(v);
  return n != null && n.isFinite ? sign * n : null;
}

double? parseDecimal(String value) {
  final n = parsePt(value);
  return n != null && n >= 0 && n <= 99999999 ? n : null;
}

int? parseCents(String value) {
  final n = parseDecimal(value);
  return n == null ? null : (n * 100).round();
}

class MaterialInput {
  const MaterialInput({
    required this.id,
    required this.name,
    required this.unit,
    required this.quantity,
    this.note = '',
    this.additive = false,
    this.pending = false,
  });
  final String id, name, unit, note;
  final double quantity;

  /// Cabo interno do quadro soma ao cabo dos circuitos.
  final bool additive;
  final bool pending;
}

/// Junta itens iguais da mesma origem para importar no orçamento.
List<MaterialInput> mergeMaterials(List<MaterialInput> items) {
  final result = <String, MaterialInput>{};
  for (final item in items) {
    final old = result[item.id];
    result[item.id] = old == null
        ? item
        : MaterialInput(
            id: item.id,
            name: item.name,
            unit: item.unit,
            quantity: old.quantity + item.quantity,
            note: old.note,
            additive: item.additive,
            pending: old.pending || item.pending,
          );
  }
  return result.values.toList();
}
