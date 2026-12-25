import 'dart:math' as math;
import 'package:eletro_dimensiona/norm/tables.dart';
import 'package:eletro_dimensiona/wallbox/model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support.dart';

Inspection fixture() => Inspection()
  ..model = 'Modelo demonstrativo'
  ..connection = Connection.single
  ..insulation = Insulation.pvc
  ..method = InstallMethod.b1
  ..section = 6
  ..residual = ResidualDevice.typeB
  ..surge = true
  ..fields.addAll({
    Input.power: '7,04',
    Input.voltage: '220',
    Input.plate: '32',
    Input.available: '40',
    Input.breaker: '40',
    Input.length: '20',
    Input.residual: '30',
  });

void main() {
  test('valores ausentes ou inválidos ficam pendentes', () {
    final w = Inspection();
    expect(w.summary, 'Conferência incompleta');
    expect(w.isBlank, isTrue);
    expect(w.drop, isNull);
    expect(w.capacity, isNull);
    for (final s in ['NaN', 'Infinity', '1,9', '-1', '0', 'abc']) {
      expect(Input.factor.parse(s), isNull, reason: s);
    }
    expect(Input.power.parse('7.4'), 7.4);
    expect(Input.power.parse('7,4'), 7.4);
  });

  test('corrente, capacidade pela tabela e queda com o cabo quente', () {
    final w = fixture();
    expect(w.load, closeTo(32, 1e-9));
    expect(w.capacity, 41);
    final r = .0175 * (1 + .00393 * 50) / 6;
    expect(w.dropVolts, closeTo(2 * 32 * 20 * r, 1e-9));
    expect(w.alerts, isEmpty);
    // Ainda assim não aprova: falta conferir em campo.
    expect(w.summary, 'Conferência incompleta');
    w.connection = Connection.three;
    expect(w.load, closeTo(32 / math.sqrt(3), 1e-9));
    expect(w.demand, 32);
    expect(w.capacity, 36);
    expect(w.dropVolts, closeTo(math.sqrt(3) * 32 * 20 * r, 1e-9));
    // Disjuntor de 40 A não protege cabo de 36 A.
    expect(w.alerts.single, contains('não protege o cabo'));
  });

  test('temperatura e agrupamento reduzem; valor na mão prevalece', () {
    final w = fixture()
      ..temperature = 40
      ..grouping = 2;
    expect(w.capacity, closeTo(41 * .87 * .8, 1e-9));
    expect(w.blocked, isTrue);
    w.fields[Input.base] = '70';
    expect(w.capacity, closeTo(70 * .87 * .8, 1e-9));
    expect(w.advice.last, contains('digitados na mão'));
    w.fields[Input.base] = 'abc';
    expect(w.capacity, isNull);
  });

  test('DR errado, sem DPS e ensaio ruim bloqueiam', () {
    final w = fixture()
      ..residual = ResidualDevice.typeAc
      ..surge = false
      ..fields[Input.residual] = '300';
    w.tests[FieldTest.insulation]!
      ..state = TestState.pass
      ..value = '0,2';
    expect(w.failed(FieldTest.insulation), isTrue);
    expect(w.alerts, hasLength(4));
    expect(w.summary, 'Não liberar para uso');
  });

  testWidgets('guia própria: preenche, vira orçamento e volta igual', (
    t,
  ) async {
    await phone(t, width: 360);
    final data = await openApp(t);
    await openTab(t, 'Wallbox');
    final field = find.byKey(
      ValueKey('wb-${data.inspection.id}-0-Marca e modelo do carregador'),
    );
    await t.ensureVisible(field);
    await t.enterText(field, 'Wallbox de teste');
    await t.pumpAndSettle();
    await tapKey(t, 'check-0-fix');
    expect(find.text('Não liberar para uso'), findsWidgets);
    await tapKey(t, 'wb-quote');
    expect(data.quote.title, 'Instalação de ponto de recarga veicular');
    expect(data.quote.lines, isEmpty, reason: 'preço quem define é o Marcelo');
    await openTab(t, 'Wallbox');
    expect(find.text('Wallbox de teste'), findsOneWidget);
    expect(data.inspection.checks.first, CheckState.fix);
    // Uma nova não apaga a anterior.
    await tapKey(t, 'new-inspection');
    expect(data.inspection.isBlank, isTrue);
    expect(data.savedInspections, hasLength(1));
    expect(find.text('Wallbox de teste'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
