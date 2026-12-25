import 'package:eletro_dimensiona/main.dart';
import 'package:eletro_dimensiona/norm/tables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support.dart';

void main() {
  test('tabelas 36, 37, 40 e 42 da NBR 5410', () {
    double? c(double s, Insulation i, InstallMethod m, bool three) =>
        cableCapacity(section: s, insulation: i, method: m, threeLoaded: three);
    expect(c(2.5, Insulation.pvc, InstallMethod.b1, false), 24);
    expect(c(2.5, Insulation.pvc, InstallMethod.b1, true), 21);
    expect(c(6, Insulation.pvc, InstallMethod.b1, false), 41);
    expect(c(6, Insulation.pvc, InstallMethod.b1, true), 36);
    expect(c(6, Insulation.epr, InstallMethod.b1, false), 54);
    expect(c(7, Insulation.pvc, InstallMethod.b1, false), isNull);
    // A tabela do dimensionador e a da norma não podem divergir.
    for (final x in nbr5410B1PvcTwoLoaded) {
      expect(
        c(x.section, Insulation.pvc, InstallMethod.b1, false),
        x.capacity,
        reason: '${x.section} mm²',
      );
    }
    expect(groupingFactorFor(4), .65);
    expect(groupingFactorFor(5), .60);
    expect(groupingFactorFor(6), .57);
    expect(temperatureFactor(40, Insulation.pvc), .87);
    expect(temperatureFactor(40, Insulation.epr), .91);
  });

  test('capacidade sobe com a seção e cai com três carregados', () {
    for (final i in Insulation.values) {
      for (final m in InstallMethod.values) {
        double? last;
        for (final s in cableSections) {
          final two = cableCapacity(
            section: s,
            insulation: i,
            method: m,
            threeLoaded: false,
          )!;
          final three = cableCapacity(
            section: s,
            insulation: i,
            method: m,
            threeLoaded: true,
          )!;
          expect(three, lessThan(two));
          if (last != null) expect(two, greaterThan(last));
          last = two;
        }
      }
    }
  });

  test('queda usa cobre a 70 °C', () {
    expect(
      copperResistivity(70) / copperResistivity(20),
      closeTo(1.1965, 1e-4),
    );
    expect(
      voltageDropVolts(current: 25, length: 30, section: 4),
      closeTo(2 * 25 * 30 * .0175 * 1.1965 / 4, 1e-6),
    );
  });

  test('alimentador coordena com o geral ou recusa', () {
    final (cable, breaker) = selectFeeder(48, phases: 2)!;
    expect(breaker, greaterThanOrEqualTo(48));
    expect(breaker, lessThanOrEqualTo(cable.capacity));
    expect(cable.section, 10);
    expect(selectFeeder(5000, phases: 3), isNull);
    expect(selectFeeder(double.nan, phases: 1), isNull);
  });

  testWidgets('queda alta aumenta o cabo e avisa; mudar entrada limpa', (
    t,
  ) async {
    await phone(t);
    final data = sample();
    final loads = data.dimensioner['loads'] as List;
    (loads[1] as Map)['length'] = 60.0;
    await openApp(t, data);
    final scroll = find
        .descendant(
          of: find.byKey(const PageStorageKey('dimensioner-scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
    await t.scrollUntilVisible(
      find.textContaining('por causa da queda de tensão nos 60 m'),
      300,
      scrollable: scroll,
    );
    expect(find.textContaining('acima do limite de 4%'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('tensão que a rede não tem é recusada', (t) async {
    await phone(t);
    final data = sample()..dimensioner['phases'] = 1;
    await openApp(t, data);
    final scroll = find
        .descendant(
          of: find.byKey(const PageStorageKey('dimensioner-scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
    final button = find.widgetWithText(FilledButton, 'Dimensionar projeto');
    await t.scrollUntilVisible(button, 300, scrollable: scroll);
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.textContaining('só oferece 127 V'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
