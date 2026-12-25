import 'package:eletro_dimensiona/data/app_data.dart';
import 'package:eletro_dimensiona/data/models.dart';
import 'package:eletro_dimensiona/main.dart';
import 'package:eletro_dimensiona/qdc/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> phone(WidgetTester t, {double width = 390}) async {
  await t.binding.setSurfaceSize(Size(width, 950));
  addTearDown(() => t.binding.setSurfaceSize(null));
}

Future<AppData> openApp(WidgetTester t, [AppData? data]) async {
  final d = data ?? AppData.memory();
  await t.pumpWidget(
    EletroDimensionaApp(data: d, splashDuration: Duration.zero),
  );
  await t.pumpAndSettle();
  return d;
}

Future<void> openTab(WidgetTester t, String name) async {
  final tab = find.widgetWithText(Tab, name);
  await t.ensureVisible(tab);
  await t.pumpAndSettle();
  await t.tap(tab);
  await t.pumpAndSettle();
}

Future<void> tapKey(WidgetTester t, String key) async {
  final f = find.byKey(ValueKey(key));
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> tapText(WidgetTester t, String text) async {
  final f = find.text(text).last;
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

/// Dados com três circuitos e um quadro já desenhado.
AppData sample() {
  final design = QdcDesign()..seed(['Luz', 'Tomadas', 'Chuveiro']);
  final data = AppData.memory()
    ..dimensioner = {
      'project': 'Casa de teste',
      'loads': [
        for (final l in const [
          LoadItem(
            type: LoadType.lighting,
            name: 'Iluminação',
            quantity: 1,
            power: 500,
            voltage: 127,
            length: 12,
            powerFactor: .95,
          ),
          LoadItem(
            type: LoadType.outlet,
            name: 'Tomadas',
            quantity: 1,
            power: 1200,
            voltage: 127,
            length: 15,
            powerFactor: .95,
          ),
          LoadItem(
            type: LoadType.tue,
            name: 'Chuveiro',
            quantity: 1,
            power: 5500,
            voltage: 220,
            length: 20,
            powerFactor: 1,
          ),
        ])
          l.toJson(),
      ],
    }
    ..panel = design.toJson();
  design.dispose();
  return data;
}

/// Itens inventados: R$ 2452.50 de material + R$ 1.000,00 de serviço.
List<QuoteLine> exampleLines() => [
  for (final (name, unit, qty, cents) in const [
    ('Cabo A', 'm', 50.0, 700),
    ('Cabo B', 'm', 20.0, 700),
    ('Cabo C', 'm', 10.0, 1500),
    ('Cabo D', 'm', 5.0, 1500),
    ('Caixa de passagem', 'un.', 3.0, 2000),
    ('Conector', 'un.', 6.0, 1200),
    ('Quadro pequeno', 'un.', 1.0, 9000),
    ('Disjuntor A', 'un.', 1.0, 6000),
    ('Disjuntor B', 'un.', 2.0, 4000),
    ('Barramento', 'un.', 1.0, 3000),
    ('Eletroduto 1" - barra de 3 m', 'un.', 8.0, 2200),
    ('Luva 1"', 'un.', 12.0, 400),
    ('Abraçadeira', 'un.', 25.0, 150),
    ('Conexão reta 1"', 'un.', 4.0, 600),
    ('Curva 1"', 'un.', 5.0, 900),
    ('Kit de parafusos e buchas', 'kit', 1.0, 1500),
    ('Quadro com tomada', 'un.', 2.0, 50000),
  ])
    QuoteLine(
      kind: ItemKind.material,
      name: name,
      unit: unit,
      quantity: qty,
      priceCents: cents,
    ),
  QuoteLine(
    kind: ItemKind.service,
    name: 'Instalação e testes',
    unit: 'serv.',
    priceCents: 100000,
  ),
];
