import 'package:eletro_dimensiona/data/app_data.dart';
import 'package:eletro_dimensiona/data/models.dart';
import 'package:eletro_dimensiona/data/store.dart';
import 'package:eletro_dimensiona/qdc/editor.dart';
import 'package:eletro_dimensiona/qdc/models.dart';
import 'package:eletro_dimensiona/ui/tech.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support.dart';

void main() {
  testWidgets('seis guias abrem vazias em tela pequena, sem estourar', (
    t,
  ) async {
    await phone(t, width: 320);
    final data = await openApp(t);
    expect(t.widget<TabBar>(find.byType(TabBar)).tabs, hasLength(6));
    for (final tab in [
      'QDC',
      'Clientes',
      'Orçamento',
      'Wallbox',
      'Guia 25',
      'Dimensionador',
    ]) {
      await openTab(t, tab);
      expect(t.takeException(), isNull, reason: tab);
    }
    expect(data.savedQuotes, isEmpty);
    expect(data.clients, isEmpty);
  });

  testWidgets('orçamento só recebe o que for lançado e guarda em Meus itens', (
    t,
  ) async {
    await phone(t);
    final data = await openApp(t, sample());
    await openTab(t, 'Orçamento');
    expect(data.quote.lines, isEmpty, reason: 'nada entra sozinho');
    await tapKey(t, 'add-material');
    await t.enterText(find.byKey(const ValueKey('item-name')), 'Cabo 6 mm²');
    await t.enterText(find.byKey(const ValueKey('item-quantity')), '12,5');
    await t.enterText(find.byKey(const ValueKey('item-cost')), '10,00');
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('item-price')), '13,50');
    await tapKey(t, 'item-save');
    expect(data.quote.lines.single.totalCents, 16875);
    expect(data.quote.lines.single.totalCostCents, 12500);
    expect(data.items.single.name, 'Cabo 6 mm²');
    expect(find.text(r'R$ 168,75'), findsWidgets);
    await tapKey(t, 'line-${data.quote.lines.single.id}');
    await t.enterText(find.byKey(const ValueKey('item-quantity')), '2');
    await tapKey(t, 'item-save');
    expect(data.quote.totalCents, 2700);
    expect(data.items, hasLength(1), reason: 'não duplica o cadastro');
    await tapKey(t, 'remove-${data.quote.lines.single.id}');
    expect(data.quote.lines, isEmpty);
    await t.tap(find.text('Desfazer'));
    await t.pumpAndSettle();
    expect(data.quote.totalCents, 2700);
    expect(t.takeException(), isNull);
  });

  testWidgets('cliente muda de situação e continua salvo', (t) async {
    await phone(t);
    final store = MemoryStore();
    final data = await AppData.open(store);
    data.clients.add(Client(name: 'Maria de Teste', stage: Stage.quoted));
    data.touch();
    await openApp(t, data);
    await openTab(t, 'Clientes');
    expect(find.text('Maria de Teste'), findsOneWidget);
    await tapKey(t, 'stage-${data.clients.single.id}');
    await tapText(t, 'Falta fechar');
    await data.flush();
    final again = await AppData.open(store);
    expect(again.clients.single.stage, Stage.closing);
    expect(t.takeException(), isNull);
  });

  testWidgets('dimensionador e quadro voltam como estavam', (t) async {
    await phone(t);
    final data = await openApp(t, sample());
    expect(find.text('Casa de teste'), findsOneWidget);
    await openTab(t, 'QDC');
    final design = t.widget<QdcEditor>(find.byType(QdcEditor)).design;
    final count = design.devices.length, wires = design.wires.length;
    expect(count, greaterThan(5));
    expect(wires, greaterThan(5));
    await tapKey(t, 'clear-qdc');
    await tapText(t, 'Apagar QDC');
    expect(design.devices, isEmpty);
    await data.flush();
    expect((data.panel['devices'] as List), isEmpty);
    design.undo();
    await t.pumpAndSettle();
    expect((data.panel['devices'] as List), hasLength(count));
    // Quadro montado pelos circuitos calculados leva o disjuntor de cada um.
    await tapKey(t, 'build-panel');
    await tapText(t, 'Refazer o quadro');
    final ratings = {
      for (final d in design.devices)
        if (d.id.startsWith('circuit-')) d.label: d.rating,
    };
    expect(ratings.keys, ['Q1', 'Q2', 'Q3']);
    expect(ratings['Q3'], 'B32');
    expect(t.takeException(), isNull);
  });

  testWidgets('apagar circuitos pede confirmação e não mexe no orçamento', (
    t,
  ) async {
    await phone(t);
    final data = sample();
    data.quote.lines.addAll(exampleLines());
    await openApp(t, data);
    await tapKey(t, 'clear-dimensioner');
    await tapText(t, 'Apagar circuitos');
    expect(data.dimensioner['loads'], isEmpty);
    expect(data.quote.totalCents, 345250);
    expect(t.takeException(), isNull);
  });

  test('desenho do quadro sobrevive a salvar e abrir', () {
    final a = QdcDesign()..seed(['Luz', 'Chuveiro']), b = QdcDesign();
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    b.restore(a.toJson());
    expect(b.toJson(), a.toJson());
    b.restore({
      'devices': [
        {'id': 'x', 'kind': 'inexistente'},
      ],
    });
    expect(b.devices, isEmpty);
  });

  testWidgets('textos legíveis: contraste mínimo da paleta', (t) async {
    double ratio(Color a, Color b) {
      final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
      return x > y ? x / y : y / x;
    }

    for (final text in [ink, muted, blue, violet, green, yellow, danger]) {
      for (final back in [background, panel, panelHigh, pale]) {
        expect(ratio(text, back), greaterThan(4.5), reason: '$text em $back');
      }
    }
  });
}
