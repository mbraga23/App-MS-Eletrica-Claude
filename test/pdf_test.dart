import 'dart:io';
import 'dart:typed_data';
import 'package:eletro_dimensiona/budget/pdf_export.dart';
import 'package:eletro_dimensiona/data/models.dart';
import 'package:eletro_dimensiona/norm/tables.dart';
import 'package:eletro_dimensiona/wallbox/model.dart';
import 'package:eletro_dimensiona/wallbox/report.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dir = Directory('output/pdf')..createSync(recursive: true);
  void save(String name, Uint8List bytes) {
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    File('${dir.path}/$name').writeAsBytesSync(bytes);
  }

  final client = Client(
    name: 'Cliente Demonstrativo',
    phone: '(31) 90000-0000',
    address: 'Rua Exemplo, 100, Centro',
    city: 'Lagoa Santa/MG',
    notes: 'ANOTAÇÃO INTERNA',
  );

  test('orçamento completo', () async {
    final q = Quote(
      number: '2026-001',
      title: 'Instalação de demonstração',
      summary: 'Texto de demonstração do serviço.',
      deadline: '2 dias após a compra dos materiais',
      notes:
          'Não inclui obra civil nem pintura.\nCarregador fornecido pelo cliente.',
    )..lines.addAll(exampleLines());
    save('orcamento.pdf', await buildQuotePdf(q, client, Settings()));
  });

  test('orçamento longo, vazio e com item sem preço', () async {
    final q = Quote(number: '2026-002', title: 'Teste de paginação')
      ..lines.addAll([
        for (var i = 0; i < 72; i++)
          QuoteLine(
            kind: i % 5 == 0 ? ItemKind.service : ItemKind.material,
            name: 'Item de teste ${i + 1}, com uma descrição que ocupa espaço',
            quantity: 1.25 + i,
            priceCents: i == 3 ? 0 : 1230,
            note: i % 4 == 0 ? 'Detalhe para conferir a quebra de linha.' : '',
          ),
      ]);
    save('orcamento-longo.pdf', await buildQuotePdf(q, null, Settings()));
    save(
      'orcamento-vazio.pdf',
      await buildQuotePdf(Quote(number: '2026-003'), null, Settings()),
    );
  });

  test('conferência de wallbox completa, vazia e com emoji', () async {
    final w = Inspection()
      ..model = 'Carregador de teste 7,4 kW'
      ..technician = 'Responsável Demonstrativo'
      ..connection = Connection.twoPhase
      ..insulation = Insulation.epr
      ..method = InstallMethod.b1
      ..section = 6
      ..residual = ResidualDevice.typeB
      ..surge = true
      ..notes = 'Instalação de demonstração 👍\nSem validade técnica.';
    w.fields.addAll({
      Input.power: '7,4',
      Input.voltage: '220',
      Input.plate: '32',
      Input.available: '45',
      Input.breaker: '40',
      Input.length: '18',
      Input.residual: '30',
    });
    for (var i = 0; i < items.length; i++) {
      w.checks[i] = CheckState.reviewed;
    }
    w.tests[FieldTest.insulation]!
      ..state = TestState.pass
      ..value = '180';
    w.tests[FieldTest.voltage]!
      ..state = TestState.pass
      ..value = '219';
    final photo = File('docs/qdc.png').readAsBytesSync();
    save(
      'conferencia.pdf',
      await inspectionPdf(w, client, Settings(), [
        for (var i = 0; i < 3; i++) (Photo(caption: 'Imagem de teste'), photo),
      ]),
    );
    save(
      'conferencia-vazia.pdf',
      await inspectionPdf(Inspection(), null, Settings()),
    );
  });
}
