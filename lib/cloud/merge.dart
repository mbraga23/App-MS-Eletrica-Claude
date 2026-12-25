import 'dart:convert';

typedef Json = Map<String, dynamic>;

bool sameJson(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && sameJson(a[k], b[k]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

Json copyJson(Json m) => jsonDecode(jsonEncode(m)) as Json;

/// Junta o que mudou aqui e o que mudou lá, campo a campo, partindo da última
/// versão que os dois lados conheciam. [conflicts] traz os campos que mudaram
/// dos dois jeitos; neles o resultado fica com o valor da nuvem.
({Json merged, Set<String> conflicts}) mergeJson(
  Json? base,
  Json local,
  Json remote,
) {
  final merged = <String, dynamic>{}, conflicts = <String>{};
  for (final k in {...remote.keys, ...local.keys}) {
    final l = local[k], r = remote[k], b = base?[k];
    if (!remote.containsKey(k)) {
      merged[k] = l;
    } else if (!local.containsKey(k) || sameJson(l, r)) {
      merged[k] = r;
    } else if (base != null && sameJson(l, b)) {
      merged[k] = r;
    } else if (base != null && sameJson(r, b)) {
      merged[k] = l;
    } else {
      merged[k] = r;
      conflicts.add(k);
    }
  }
  // A situação do cliente e a data dela andam juntas: vale a mais recente.
  if (conflicts.contains('stageAt')) {
    DateTime at(Json m) =>
        DateTime.tryParse('${m['stageAt']}') ?? DateTime.utc(2000);
    final newer = at(local).isAfter(at(remote)) ? local : remote;
    merged['stage'] = newer['stage'];
    merged['stageAt'] = newer['stageAt'];
    conflicts.removeAll(const ['stage', 'stageAt']);
  }
  return (merged: merged, conflicts: conflicts);
}
