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
  testWidgets('sete guias abrem vazias em tela pequena, sem estourar', (
    t,
  ) async {
    await phone(t, width: 320);
    final data = await openApp(t);
    expect(t.widget<TabBar>(find.byType(TabBar)).tabs, hasLength(7));
    for (final tab in [
      'QDC',
      'Clientes',
      'Itens',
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

  testWidgets('orçamento só recebe o que for lançado e guarda na guia Itens', (
    t,
  ) async {
    await phone(t);
    final data = await openApp(t, sample());
    await openTab(t, 'Orçamento');
    expect(data.quote.lines, isEmpty, reason: 'nada entra sozinho');
    await tapKey(t, 'add-item');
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

  testWidgets('preço do material sai pela porcentagem ou digitado direto', (
    t,
  ) async {
    await phone(t);
    final data = await openApp(t, sample());
    data.settings.markup = 20;
    await openTab(t, 'Orçamento');
    Finder field(String k) => find.byKey(ValueKey('item-$k'));
    String text(String k) => t.widget<TextFormField>(field(k)).controller!.text;
    Future<void> type(String k, String v) async {
      await t.enterText(field(k), v);
      await t.pumpAndSettle();
    }

    await tapKey(t, 'add-item');
    expect(text('percent'), '20', reason: 'começa no padrão dos Ajustes');
    await type('name', 'Disjuntor 40 A');
    await type('cost', '100');
    expect(text('price'), '120,00');
    await type('percent', '35');
    expect(text('price'), '135,00');
    await type('cost', '200');
    expect(text('price'), '270,00', reason: 'mantém a porcentagem do item');
    await type('price', '250');
    expect(text('percent'), '25');
    await type('cost', '210');
    expect(text('price'), '250', reason: 'preço digitado não muda sozinho');
    expect(text('percent'), '19');
    await type('price', '150');
    expect(text('percent'), '-28,6');
    expect(find.textContaining('abaixo do que você paga'), findsOneWidget);
    await type('percent', 'abc');
    await tapKey(t, 'item-save');
    expect(find.text('Confira.'), findsOneWidget);
    await type('percent', '10');
    await tapKey(t, 'item-save');
    final line = data.quote.lines.single;
    expect((line.costCents, line.priceCents), (21000, 23100));
    expect(data.items.single.priceCents, 23100);

    await tapKey(t, 'line-${line.id}');
    expect(text('percent'), '10', reason: 'reabre com a porcentagem do item');
    await tapText(t, ItemKind.service.label);
    expect(field('percent'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('cadastra na guia Itens e monta o orçamento só marcando', (
    t,
  ) async {
    await phone(t, width: 360);
    final data = await openApp(t);
    data.settings.markup = 20;
    Finder field(String k) => find.byKey(ValueKey(k));
    Future<void> type(String k, String v) async {
      await t.enterText(field(k), v);
      await t.pumpAndSettle();
    }

    await openTab(t, 'Itens');
    await tapKey(t, 'new-saved-item');
    await type('item-name', 'Cabo 6 mm²');
    await type('item-cost', '10');
    await tapKey(t, 'item-save-another');
    expect(find.text('Cadastrar item'), findsWidgets);
    await type('item-name', 'Disjuntor 40 A');
    await type('item-cost', '50');
    await tapKey(t, 'item-save');
    expect(data.items, hasLength(2));
    expect(data.quotes.every((q) => q.lines.isEmpty), isTrue);
    expect(find.text('2 itens cadastrados'), findsOneWidget);

    // Atualizar muda o cadastro, sem duplicar nem com nome novo.
    final cable = data.items.firstWhere((i) => i.name.startsWith('Cabo'));
    await tapKey(t, 'saved-${cable.id}');
    await type('item-name', 'Cabo flexível 6 mm²');
    await type('item-price', '15');
    await tapKey(t, 'item-save');
    expect(data.items, hasLength(2));
    expect((cable.name, cable.priceCents), ('Cabo flexível 6 mm²', 1500));

    await openTab(t, 'Orçamento');
    await tapKey(t, 'pick-item');
    expect(
      t.widget<FilledButton>(field('picker-add')).onPressed,
      isNull,
      reason: 'nada marcado ainda',
    );
    final breaker = data.items.firstWhere((i) => i != cable);
    await tapKey(t, 'pick-${breaker.id}');
    await type('item-search', 'flexivel 6');
    expect(field('pick-${breaker.id}'), findsNothing);
    await tapKey(t, 'pick-${cable.id}');
    await type('pick-quantity-${cable.id}', '0');
    expect(t.widget<FilledButton>(field('picker-add')).onPressed, isNull);
    await type('pick-quantity-${cable.id}', '12,5');
    expect(find.text('Adicionar 2 itens'), findsOneWidget);
    expect(find.text(r'R$ 247,50'), findsOneWidget);
    await tapKey(t, 'picker-add');
    expect(data.quote.totalCents, 24750);
    expect(data.quote.lines, hasLength(2));

    // Preço novo no cadastro não mexe no orçamento que já existe.
    data.items.firstWhere((i) => i == cable).priceCents = 2000;
    data.touch();
    await t.pumpAndSettle();
    expect(data.quote.totalCents, 24750);

    // Marcar de novo o mesmo item soma a quantidade.
    await tapKey(t, 'pick-material');
    expect(find.textContaining('já está no orçamento'), findsNWidgets(2));
    await tapKey(t, 'pick-${breaker.id}');
    await tapKey(t, 'picker-add');
    expect(data.quote.lines, hasLength(2));
    expect(data.quote.totalCents, 30750);

    // Item que faltava: cadastra dali mesmo e já volta marcado.
    await tapKey(t, 'pick-service');
    await tapKey(t, 'picker-new');
    await type('item-name', 'Instalação');
    await type('item-price', '300');
    await tapKey(t, 'item-save');
    await tapKey(t, 'picker-add');
    expect(data.items, hasLength(3));
    expect(data.quote.sum(ItemKind.service), 30000);
    expect(t.takeException(), isNull);
  });

  testWidgets('apagar item do cadastro pede confirmação', (t) async {
    await phone(t, width: 360);
    final data = await openApp(t);
    await openTab(t, 'Itens');
    await tapKey(t, 'new-saved-item');
    await t.enterText(find.byKey(const ValueKey('item-name')), 'Cabo');
    await t.enterText(find.byKey(const ValueKey('item-cost')), '10');
    await tapKey(t, 'item-save');
    final id = data.items.single.id;
    await tapKey(t, 'saved-$id');
    await tapKey(t, 'item-delete');
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(find.text('Editar item salvo'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await tapKey(t, 'delete-$id');
    expect(data.items, hasLength(1), reason: 'ainda não confirmou');
    await t.tap(find.widgetWithText(FilledButton, 'Apagar item'));
    await t.pumpAndSettle();
    expect(data.items, isEmpty);
    expect(find.byKey(ValueKey('saved-$id')), findsNothing);

    data.saveItem(QuoteLine(kind: ItemKind.material, name: 'DR'));
    await t.pumpAndSettle();
    await tapKey(t, 'saved-${data.items.single.id}');
    await tapKey(t, 'item-delete');
    await tapKey(t, 'confirm-action');
    expect(data.items, isEmpty);
    expect(find.text('Editar item salvo'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('mão de obra entra direto no orçamento, uma linha por cômodo', (
    t,
  ) async {
    await phone(t, width: 320);
    final data = await openApp(t);
    await openTab(t, 'Orçamento');
    Future<void> fill(String name, String price) async {
      await t.enterText(find.byKey(const ValueKey('item-name')), name);
      await t.enterText(find.byKey(const ValueKey('item-price')), price);
      await t.pumpAndSettle();
    }

    await tapKey(t, 'add-service');
    expect(find.text('Adicionar mão de obra'), findsWidgets);
    expect(find.byKey(const ValueKey('item-percent')), findsNothing);
    await fill('Quarto', '200');
    await tapKey(t, 'item-save-another');
    await fill('Sala', '150');
    await tapKey(t, 'item-save-another');
    await fill('Quadro', '400,50');
    await tapKey(t, 'item-save');
    expect(
      [for (final l in data.quote.of(ItemKind.service)) l.name],
      ['Quarto', 'Sala', 'Quadro'],
    );
    expect(data.quote.sum(ItemKind.service), 75050);
    expect(data.quote.sum(ItemKind.material), 0);
    expect(data.items, isEmpty, reason: 'só deste orçamento');

    await tapKey(t, 'line-${data.quote.lines.first.id}');
    expect(find.text('Editar mão de obra'), findsOneWidget);
    await fill('Quarto', '250');
    await tapKey(t, 'item-save');
    expect(data.quote.totalCents, 80050);

    // Quem quiser reaproveitar liga a chave.
    await tapKey(t, 'add-service');
    await fill('Instalar DPS', '90');
    await tapKey(t, 'item-remember');
    await tapKey(t, 'item-save');
    expect(data.items.single.kind, ItemKind.service);

    // Material também entra direto, e esse fica guardado.
    await t.dragUntilVisible(
      find.byKey(const ValueKey('add-material')),
      find.byType(ListView).last,
      const Offset(0, 200),
    );
    await tapKey(t, 'add-material');
    await fill('Fita isolante', '8');
    await tapKey(t, 'item-save');
    expect(data.items, hasLength(2));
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
