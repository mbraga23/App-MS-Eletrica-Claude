import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:eletro_dimensiona/budget/models.dart';
import 'package:eletro_dimensiona/data/app_data.dart';
import 'package:eletro_dimensiona/data/models.dart';
import 'package:eletro_dimensiona/data/store.dart';
import 'package:eletro_dimensiona/wallbox/model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support.dart';

class BrokenStore extends MemoryStore {
  bool broken = false;
  @override
  Future<void> writeText(String key, String value) {
    if (broken) throw const FileSystemException('sem espaço');
    return super.writeText(key, value);
  }
}

Future<AppData> filled(LocalStore store) async {
  final d = await AppData.open(store);
  final c = Client(name: 'Cliente A', stage: Stage.closing);
  d.clients.add(c);
  d.quote
    ..clientId = c.id
    ..title = 'Serviço A'
    ..lines.addAll(exampleLines());
  d.items.add(
    SavedItem(
      kind: ItemKind.material,
      name: 'Cabo',
      unit: 'm',
      costCents: 400,
      priceCents: 540,
    ),
  );
  d.inspection
    ..clientId = c.id
    ..model = 'Carregador A'
    ..connection = Connection.single
    ..fields[Input.power] = '7,4';
  d.inspection.checks[2] = CheckState.fix;
  d.inspection.tests[FieldTest.insulation]!
    ..state = TestState.pass
    ..value = '120';
  await d.addPhoto(d.inspection, Uint8List.fromList([1, 2, 3]), 'Quadro');
  d.settings.markup = 40;
  d.touch();
  await d.flush();
  return d;
}

void main() {
  test('app novo começa sem cliente, item nem orçamento', () async {
    final d = await AppData.open(MemoryStore());
    expect(d.clients, isEmpty);
    expect(d.items, isEmpty);
    expect(d.savedQuotes, isEmpty);
    expect(d.quote.lines, isEmpty);
    expect(d.savedInspections, isEmpty);
    expect(d.dimensioner, isEmpty);
    expect(d.panel, isEmpty);
  });

  test('tudo volta depois de fechar e abrir', () async {
    final dir = await Directory.systemTemp.createTemp('ms-dados');
    addTearDown(() => dir.delete(recursive: true));
    final before = await filled(FileStore(dir));
    expect(before.state.value, SaveState.saved);
    final d = await AppData.open(FileStore(dir));
    expect(d.loadWarning, isNull);
    expect(d.clients.single.name, 'Cliente A');
    expect(d.clients.single.stage, Stage.closing);
    expect(d.quote.title, 'Serviço A');
    expect(d.quote.totalCents, 345250);
    expect(d.quotesOf(d.clients.single), hasLength(1));
    expect(d.items.single.costCents, 400);
    expect(d.settings.markup, 40);
    final w = d.inspection;
    expect(w.model, 'Carregador A');
    expect(w.connection, Connection.single);
    expect(w.value(Input.power), 7.4);
    expect(w.checks[2], CheckState.fix);
    expect(w.tests[FieldTest.insulation]!.value, '120');
    expect(w.photos.single.caption, 'Quadro');
    expect(await d.photo(w.photos.single), [1, 2, 3]);
  });

  test('arquivo com defeito abre a versão anterior e guarda cópia', () async {
    final store = MemoryStore();
    final d = await filled(store);
    d.clients.single.name = 'Cliente B';
    d.touch();
    await d.flush();
    store.texts['dados.json'] = '{"format":1,"clients":[{"na';
    final again = await AppData.open(store);
    expect(again.clients.single.name, 'Cliente A');
    expect(again.loadWarning, contains('versão anterior'));
    expect(store.texts['dados-com-defeito.json'], isNotNull);
    // Depois da recuperação, volta a gravar normalmente.
    again.touch();
    await again.flush();
    expect(again.state.value, SaveState.saved);
    expect((await AppData.open(store)).loadWarning, isNull);
  });

  test('sem versão anterior, avisa e não perde o arquivo original', () async {
    final store = MemoryStore()..texts['dados.json'] = 'lixo';
    final d = await AppData.open(store);
    expect(d.loadWarning, isNotNull);
    expect(store.texts['dados-com-defeito.json'], 'lixo');
    d.clients.add(Client(name: 'Novo'));
    d.touch();
    await d.flush();
    expect((await AppData.open(store)).clients.single.name, 'Novo');
  });

  test('duas janelas abertas: a antiga não grava por cima da nova', () async {
    final store = MemoryStore();
    final a = await filled(store), b = await AppData.open(store);
    a.clients.single.name = 'Mudança nova';
    a.touch();
    await a.flush();
    b.clients.single.name = 'Mudança velha';
    b.touch();
    await b.flush();
    expect(b.state.value, SaveState.conflict);
    expect((await AppData.open(store)).clients.single.name, 'Mudança nova');
  });

  test('falha ao gravar é avisada e a próxima tentativa salva', () async {
    final store = BrokenStore();
    final d = await filled(store);
    store.broken = true;
    d.clients.single.name = 'Depois da falha';
    d.touch();
    await d.flush();
    expect(d.state.value, SaveState.failed);
    store.broken = false;
    await d.flush();
    expect(d.state.value, SaveState.saved);
    expect((await AppData.open(store)).clients.single.name, 'Depois da falha');
  });

  test('backup leva tudo, com fotos, para outro aparelho', () async {
    final text = await (await filled(MemoryStore())).exportBackup();
    final store = MemoryStore();
    final other = await AppData.open(store);
    other.clients.add(Client(name: 'Vai sair'));
    await other.restoreBackup(text);
    expect(other.clients.single.name, 'Cliente A');
    expect(await other.photo(other.inspection.photos.single), [1, 2, 3]);
    expect((await AppData.open(store)).quote.totalCents, 345250);
    // Arquivo errado não apaga nada.
    await expectLater(other.restoreBackup('{"a":1}'), throwsFormatException);
    await expectLater(
      other.restoreBackup(jsonEncode({'format': 99})),
      throwsFormatException,
    );
    expect(other.clients.single.name, 'Cliente A');
  });

  test('backup adulterado não escolhe nome de arquivo', () async {
    final json =
        jsonDecode(await (await filled(MemoryStore())).exportBackup())
            as Map<String, dynamic>;
    json['photos'] = {'../fora': 'AQID', 'dados.json': 'AQID'};
    final store = MemoryStore();
    await (await AppData.open(store)).restoreBackup(jsonEncode(json));
    expect(store.files, isEmpty);
  });

  test('numeração segue no ano e pula rascunho em branco', () {
    final d = AppData.memory();
    final year = DateTime.now().year;
    expect(d.quote.number, '$year-001');
    d.quote.title = 'Um';
    expect(d.newQuote().number, '$year-002');
    // O 002 ficou em branco: o próximo reaproveita o número.
    expect(d.newQuote().number, '$year-002');
    d.quote.title = 'Dois';
    final copy = d.duplicateQuote(d.quote);
    expect(copy.number, '$year-003');
    expect(copy.title, 'Dois');
    expect(d.nextNumber(DateTime(year + 1)), '${year + 1}-001');
    d.dispose();
  });

  test('situação avança sozinha só do primeiro contato', () {
    final d = AppData.memory();
    final c = Client(name: 'A');
    d.clients.add(c);
    d.quote.clientId = c.id;
    d.quoteDelivered(d.quote);
    expect(c.stage, Stage.quoted);
    d.setStage(c, Stage.closed);
    d.quoteDelivered(d.quote);
    expect(c.stage, Stage.closed);
    d.deleteClient(c);
    expect(d.quote.clientId, isNull);
    d.dispose();
  });

  test('contas do orçamento', () {
    final s = Settings()..markup = 20;
    final q = Quote(number: '1')..lines.addAll(exampleLines());
    expect(q.sum(ItemKind.material), 245250);
    expect(q.sum(ItemKind.service), 100000);
    expect(q.totalCents, 345250);
    expect(s.debitTotal(q.totalCents), 350429);
    expect(s.creditTotal(q.totalCents), 365965);
    expect((s.creditTotal(q.totalCents) / s.installments).ceil(), 36597);
    // Lucro não é faturamento: custo e outros custos saem da conta.
    q.lines.first.costCents = 600;
    q.otherCostsCents = 5000;
    expect(q.marginCents, 345250 - 50 * 600 - 5000);
    expect(q.materialsWithoutCost, 16);
    expect(Settings.withRate(1000, s.markup), 1200);
    expect(s.creditNet(100000), isNull);
    s.realCreditFee = 10;
    expect(s.creditNet(100000), 95400);
  });

  test('número brasileiro: ponto de milhar não vira decimal', () {
    expect(parsePt('5.500'), 5500);
    expect(parsePt('1.234,56'), 1234.56);
    expect(parsePt('1.5'), 1.5);
    expect(parsePt('12,5'), 12.5);
    expect(parseCents('1.500'), 150000);
    expect(parseCents('8,5'), 850);
    for (final bad in ['-2', 'NaN', 'Infinity', 'abc']) {
      expect(parseDecimal(bad), isNull, reason: bad);
    }
    expect(money(1234.56), 'R\$ 1.234,56');
    expect(quantityPt(12.5), '12,5');
    expect(quantityPt(100), '100');
  });

  test('materiais repetidos se juntam; pendência aparece', () {
    MaterialInput m(double q, {bool pending = false}) => MaterialInput(
      id: 'cabo',
      name: 'Cabo',
      unit: 'm',
      quantity: q,
      pending: pending,
    );
    final merged = mergeMaterials([m(12.5), m(2.25), m(0, pending: true)]);
    expect(merged.single.quantity, 14.75);
    expect(merged.single.pending, isTrue);
  });
}
