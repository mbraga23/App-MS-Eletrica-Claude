import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:eletro_dimensiona/cloud/api.dart';
import 'package:eletro_dimensiona/cloud/merge.dart';
import 'package:eletro_dimensiona/cloud/sync.dart';
import 'package:eletro_dimensiona/data/app_data.dart';
import 'package:eletro_dimensiona/data/models.dart';
import 'package:eletro_dimensiona/data/store.dart';
import 'package:eletro_dimensiona/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'support.dart';

/// Imita o Supabase com as mesmas regras de nuvem/001_base.sql.
class FakeCloud {
  final rows = <String, Map<String, dynamic>>{};
  final photos = <String, Uint8List>{};
  int seq = 0, calls = 0;
  bool offline = false, loseAnswer = false, expired = false, revoked = false;

  /// Roda no meio de uma sincronização, antes de a resposta chegar.
  void Function()? during;

  late final client = MockClient((r) async {
    if (offline) throw http.ClientException('sem internet');
    http.Response json(Object v, [int code = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(v)),
      code,
      headers: {'content-type': 'application/json'},
    );
    final path = r.url.path;
    if (path == '/auth/v1/token') {
      final body = jsonDecode(r.body) as Map;
      if (r.url.queryParameters['grant_type'] == 'password'
          ? body['password'] != 'certa'
          : revoked) {
        return json({'error_code': 'invalid_credentials'}, 400);
      }
      expired = false;
      return json({
        'access_token': 'a',
        'refresh_token': 'r',
        'expires_in': 3600,
        'user': {'id': 'dono', 'email': 'teste@exemplo.com'},
      });
    }
    if (path.startsWith('/auth/')) return json({}, 204);
    expect(r.headers['Authorization'], 'Bearer a');
    if (expired) return json({'message': 'JWT expired'}, 401);
    if (path.startsWith('/storage/')) {
      final name = path.split('/').last;
      expect(path, contains('/fotos/dono/'));
      if (r.method == 'POST') {
        if (photos.containsKey(name)) return json({'statusCode': '409'}, 400);
        photos[name] = r.bodyBytes;
        return json({});
      }
      final b = photos[name];
      return b == null ? json({}, 400) : http.Response.bytes(b, 200);
    }
    calls++;
    final body = jsonDecode(r.body) as Map<String, dynamic>;
    final ok = <Map>[], no = <Map>[];
    for (final m in jsonMaps(body['mudancas'])) {
      final key = '${m['tipo']}/${m['id']}';
      if ((rows[key]?['seq'] ?? 0) != m['base']) {
        no.add({'tipo': m['tipo'], 'id': m['id']});
      } else {
        put(key, Map.from(m['dados'] as Map), deleted: m['excluido'] == true);
        ok.add({'tipo': m['tipo'], 'id': m['id'], 'seq': seq});
      }
    }
    final answer = json({
      'aceitos': ok,
      'recusados': no,
      'registros': [
        for (final v in rows.values)
          if ((v['seq'] as int) > (body['desde'] as int)) v,
      ],
    });
    final action = during;
    during = null;
    action?.call();
    if (loseAnswer) {
      loseAnswer = false;
      throw http.ClientException('caiu');
    }
    return answer;
  });

  void put(String key, Map<String, dynamic> data, {bool deleted = false}) =>
      rows[key] = {
        'tipo': key.split('/').first,
        'id': key.split('/').last,
        'dados': data,
        'excluido': deleted,
        'seq': ++seq,
      };
}

/// Endereço de um banco de teste de verdade, para repetir os mesmos cenários.
const _realUrl = String.fromEnvironment('CLOUD_TEST_URL');

class Device {
  Device(this.store, this.data, this.cloud);
  final LocalStore store;
  final AppData data;
  final CloudSync cloud;

  static Future<Device> start(FakeCloud server, [LocalStore? store]) async {
    final s = store ?? MemoryStore();
    final data = await AppData.open(s);
    final cloud = CloudSync(
      data,
      _realUrl.isEmpty
          ? CloudApi('https://nuvem.exemplo', 'chave', server.client)
          : CloudApi(_realUrl, 'chave'),
    );
    await cloud.open();
    return Device(s, data, cloud);
  }

  Future<void> signIn() => cloud.signIn('teste@exemplo.com', 'certa');
  Future<void> sync() => cloud.sync(force: true);
}

Future<(Device, Device)> pair(FakeCloud server) async {
  final a = await Device.start(server), b = await Device.start(server);
  if (_realUrl.isNotEmpty) await http.post(Uri.parse('$_realUrl/zerar'));
  await a.signIn();
  await b.signIn();
  return (a, b);
}

Client addClient(Device d, String name) {
  final c = Client(name: name);
  d.data.clients.add(c);
  d.data.touch();
  return c;
}

Quote addQuote(Device d, String title) => d.data.newQuote()
  ..title = title
  ..lines.addAll(exampleLines());

void main() {
  late FakeCloud server;
  setUp(() {
    server = FakeCloud();
    // O ambiente de teste bloqueia a rede; aqui ela é o objetivo.
    if (_realUrl.isNotEmpty) HttpOverrides.global = null;
  });

  test('o que é cadastrado num aparelho aparece no outro', () async {
    final (a, b) = await pair(server);
    final c = addClient(a, 'Cliente A');
    final q = addQuote(a, 'Serviço A')..clientId = c.id;
    q
      ..realCostCents = 123456
      ..realHours = 7.5;
    a.data.settings.markup = 42;
    await a.data.addPhoto(
      a.data.inspection..clientId = c.id,
      Uint8List.fromList([1, 2, 3]),
      'Quadro',
    );
    await a.sync();
    expect(a.cloud.status, CloudStatus.synced);
    await b.sync();
    expect(b.data.clients.single.name, 'Cliente A');
    expect(b.data.savedQuotes.single.totalCents, 345250);
    expect(b.data.savedQuotes.single.realCostCents, 123456);
    expect(b.data.savedQuotes.single.realHours, 7.5);
    expect(b.data.settings.markup, 42);
    final photo = b.data.savedInspections.single.photos.single;
    expect(photo.caption, 'Quadro');
    expect(await b.data.photo(photo), [1, 2, 3]);
    expect(b.cloud.notices, isEmpty);

    // Sem mudança, não envia nada nem repete registro.
    final before = server.seq;
    await a.sync();
    await b.sync();
    expect(server.seq, before);
    expect(b.data.clients, hasLength(1));
  });

  test('sem internet tudo continua e vai quando ela volta', () async {
    final (a, b) = await pair(server);
    server.offline = true;
    addClient(a, 'Feito na obra');
    await a.sync();
    expect(a.cloud.status, CloudStatus.offline);
    expect(a.data.state.value, SaveState.saved);
    server.offline = false;

    // Fecha e abre o app no meio do caminho.
    final again = await Device.start(server, a.store);
    expect(again.cloud.signedIn, isTrue);
    await again.sync();
    await b.sync();
    expect(b.data.clients.single.name, 'Feito na obra');
  }, skip: _realUrl.isNotEmpty);

  test('resposta perdida não duplica nem apaga nada', () async {
    final (a, b) = await pair(server);
    final c = addClient(a, 'Cliente A');
    server.loseAnswer = true;
    await a.sync();
    expect(a.cloud.status, CloudStatus.offline);
    c.phone = '31 99999-0000';
    a.data.touch();
    await a.sync();
    expect(a.cloud.status, CloudStatus.synced);
    await b.sync();
    expect(a.data.clients, hasLength(1));
    expect(a.data.clients.single.phone, '31 99999-0000');
    expect(b.data.clients.single.phone, '31 99999-0000');
    expect(a.cloud.notices, isEmpty);
  }, skip: _realUrl.isNotEmpty);

  test('campos diferentes do mesmo registro se juntam', () async {
    final (a, b) = await pair(server);
    addClient(a, 'Cliente A');
    await a.sync();
    await b.sync();
    a.data.clients.single.phone = '111';
    a.data.setStage(a.data.clients.single, Stage.quoted);
    b.data.clients.single.city = 'Lagoa Santa';
    b.data.touch();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    b.data.setStage(b.data.clients.single, Stage.closed);
    await a.sync();
    await b.sync();
    await a.sync();
    for (final d in [a, b]) {
      final c = d.data.clients.single;
      expect((c.phone, c.city, c.stage), ('111', 'Lagoa Santa', Stage.closed));
      expect(d.cloud.notices, isEmpty);
    }
  });

  test('o mesmo campo mudado nos dois lados guarda as duas versões', () async {
    final (a, b) = await pair(server);
    addQuote(a, 'Serviço');
    await a.sync();
    await b.sync();
    a.data.savedQuotes.single.title = 'Do celular';
    b.data.savedQuotes.single.title = 'Do PC';
    a.data.touch();
    b.data.touch();
    await a.sync();
    await b.sync();
    await a.sync();
    for (final d in [a, b]) {
      expect(
        {for (final q in d.data.savedQuotes) q.title: q.number},
        {'Do celular': startsWith('20'), 'Do PC': endsWith('-B')},
      );
    }
    expect(b.cloud.notices.single, contains('duas versões'));
    expect(a.cloud.notices, isEmpty);
  });

  test('apagar vale para os dois, mas não vence uma edição', () async {
    final (a, b) = await pair(server);
    addClient(a, 'Some');
    addClient(a, 'Fica');
    await a.sync();
    await b.sync();
    Client find(Device d, String n) =>
        d.data.clients.firstWhere((c) => c.name == n);
    a.data.deleteClient(find(a, 'Some'));
    a.data.deleteClient(find(a, 'Fica'));
    find(b, 'Fica').phone = '222';
    b.data.touch();
    await a.sync();
    await b.sync();
    await a.sync();
    for (final d in [a, b]) {
      expect(d.data.clients.single.name, 'Fica');
      expect(d.data.clients.single.phone, '222');
    }
  });

  test('entrar com dados antigos soma os dois aparelhos', () async {
    final (a, _) = await pair(server);
    addClient(a, 'Do celular');
    a.data.settings.city = 'Vespasiano/MG';
    a.data.touch();
    await a.sync();
    final c = await Device.start(server);
    addClient(c, 'Do PC');
    await c.signIn();
    await a.sync();
    for (final d in [a, c]) {
      expect(d.data.clients.map((c) => c.name).toSet(), {
        'Do celular',
        'Do PC',
      });
      expect(d.data.settings.city, 'Vespasiano/MG');
    }
  });

  test('o mesmo backup nos dois aparelhos não duplica', () async {
    final (a, _) = await pair(server);
    addClient(a, 'Cliente A');
    addQuote(a, 'Serviço');
    await a.sync();
    final c = await Device.start(server);
    await c.data.restoreBackup(await a.data.exportBackup());
    await c.signIn();
    expect(c.data.clients, hasLength(1));
    expect(c.data.savedQuotes, hasLength(1));
    expect(c.cloud.notices, isEmpty);
  });

  test(
    'o que é digitado durante a sincronização não se perde',
    () async {
      final (a, b) = await pair(server);
      final c = addClient(a, 'Cliente');
      server.during = () {
        c.name = 'Cliente completo';
        a.data.touch();
      };
      await a.sync();
      await b.sync();
      expect(b.data.clients.single.name, 'Cliente completo');
    },
    skip: _realUrl.isNotEmpty,
  );

  test(
    'mudança feita direto no banco chega e guarda campos novos',
    () async {
      final (a, _) = await pair(server);
      final c = addClient(a, 'Cliente');
      await a.sync();
      final key = 'cliente/${c.id}';
      server.put(key, {
        ...server.rows[key]!['dados'] as Map<String, dynamic>,
        'stage': 'closed',
        'campoNovo': 1,
      });
      // Um registro escrito à mão, só com o essencial.
      server.put('orcamento/manual', {
        'number': '2026-900',
        'title': 'Manual',
        'lines': [
          {'kind': 'service', 'name': 'X', 'qty': 1, 'price': 5000},
        ],
      });
      await a.sync();
      expect(a.data.clients.single.stage, Stage.closed);
      expect(a.data.savedQuotes.single.totalCents, 5000);
      a.data.clients.single.phone = '333';
      a.data.touch();
      await a.sync();
      expect((server.rows[key]!['dados'] as Map)['campoNovo'], 1);
      expect(a.cloud.status, CloudStatus.synced);
      final settled = server.seq;
      await a.sync();
      expect(server.seq, settled);
    },
    skip: _realUrl.isNotEmpty,
  );

  test(
    'entrada vencida renova; revogada pede a senha de novo',
    () async {
      final (a, _) = await pair(server);
      addClient(a, 'Cliente');
      server.expired = true;
      await a.sync();
      expect(a.cloud.status, CloudStatus.synced);
      server
        ..expired = true
        ..revoked = true;
      await a.sync();
      expect(a.cloud.signedIn, isFalse);
      expect(a.cloud.message, contains('Entre de novo'));
      expect(a.data.clients, hasLength(1));
      await expectLater(
        a.cloud.signIn('teste@exemplo.com', 'errada'),
        throwsA(isA<CloudFailure>()),
      );
    },
    skip: _realUrl.isNotEmpty,
  );

  test('sair e entrar de novo continua de onde parou', () async {
    final (a, b) = await pair(server);
    addClient(a, 'Cliente');
    await a.sync();
    await b.sync();
    await a.cloud.signOut();
    expect(a.data.clients, hasLength(1));
    a.data.clients.single.notes = 'mudou fora da conta';
    a.data.touch();
    await a.signIn();
    await b.sync();
    expect(b.data.clients.single.notes, 'mudou fora da conta');
    expect(b.data.clients, hasLength(1));
  });

  test('tela aberta segura a troca, mas o envio continua', () async {
    final (a, b) = await pair(server);
    addClient(b, 'Do outro');
    await b.sync();
    addClient(a, 'Daqui');
    var free = false;
    a.cloud.guards.add(() => free);
    await a.sync();
    expect(a.data.clients.single.name, 'Daqui');
    expect(a.cloud.status, CloudStatus.waiting);
    await b.sync();
    expect(b.data.clients, hasLength(2));
    free = true;
    await a.sync();
    expect(a.data.clients, hasLength(2));
  });

  test('números repetidos são apontados', () async {
    final (a, b) = await pair(server);
    addQuote(a, 'Um');
    addQuote(b, 'Dois');
    await a.sync();
    await b.sync();
    expect(b.data.savedQuotes, hasLength(2));
    expect(b.data.repeatedNumbers, hasLength(1));
  });

  test('duas versões da conferência não perdem a foto em comum', () async {
    final d = AppData.memory();
    final w = d.inspection..model = 'X';
    await d.addPhoto(w, Uint8List.fromList([9]), '');
    final copy = {...w.toJson(), 'id': 'copia'};
    d.applyRemote({'conferencia/copia': copy});
    await d.deleteInspection(w);
    expect(await d.photo(d.savedInspections.single.photos.single), [9]);
  });

  test('comparação ignora a ordem e o tipo do número', () {
    expect(
      sameJson(
        {
          'a': 1,
          'b': [1.0, null],
        },
        {
          'b': [1, null],
          'a': 1.0,
        },
      ),
      isTrue,
    );
    expect(sameJson({'a': null}, {'b': null}), isFalse);
  });

  testWidgets('entrar, ver o estado e sair pela tela Ajustes', (t) async {
    await phone(t, width: 340);
    server.put('cliente/c1', Client(id: 'c1', name: 'Da nuvem').toJson());
    final data = AppData.memory();
    final cloud = CloudSync(
      data,
      CloudApi('https://nuvem.exemplo', 'chave', server.client),
    );
    await cloud.open();
    await t.pumpWidget(
      MsEletricaApp(data: data, cloud: cloud, splashDuration: Duration.zero),
    );
    await t.pumpAndSettle();
    await tapKey(t, 'save-state');
    expect(find.text('Nuvem'), findsOneWidget);
    await t.enterText(
      find.byKey(const ValueKey('cloud-email')),
      'teste@exemplo.com',
    );
    await t.enterText(find.byKey(const ValueKey('cloud-password')), 'errada');
    await tapKey(t, 'cloud-sign-in');
    expect(find.text('E-mail ou senha não conferem.'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('cloud-password')), 'certa');
    await tapKey(t, 'cloud-sign-in');
    expect(find.text('Tudo salvo aqui e na nuvem.'), findsOneWidget);
    expect(data.clients.single.name, 'Da nuvem');
    await tapKey(t, 'cloud-sign-out');
    await tapText(t, 'Sair');
    await t.drag(find.byType(ListView).last, const Offset(0, 3000));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('cloud-email')), findsOneWidget);
    expect(data.clients, hasLength(1));
    await t.pumpWidget(const SizedBox());
  });

  group('site', () {
    Future<(AppData, MemoryStore, CloudSync)> openSite(
      WidgetTester t, [
      MemoryStore? used,
    ]) async {
      final store = used ?? MemoryStore();
      final data = await AppData.open(store);
      final cloud = CloudSync(
        data,
        CloudApi('https://nuvem.exemplo', 'chave', server.client),
        site: true,
      );
      await cloud.open();
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(
        MsEletricaApp(data: data, cloud: cloud, splashDuration: Duration.zero),
      );
      await t.pumpAndSettle();
      return (data, store, cloud);
    }

    Future<void> enter(WidgetTester t, String password) async {
      await t.enterText(
        find.byKey(const ValueKey('cloud-email')),
        'teste@exemplo.com',
      );
      await t.enterText(find.byKey(const ValueKey('cloud-password')), password);
      await tapKey(t, 'cloud-sign-in');
    }

    testWidgets('só mostra o app depois de entrar e limpa tudo ao sair', (
      t,
    ) async {
      await phone(t, width: 340);
      server
        ..put('cliente/c1', Client(id: 'c1', name: 'Da nuvem').toJson())
        ..put('ajustes/ajustes', (Settings()..markup = 17).toJson());
      var (data, store, cloud) = await openSite(t);
      expect(find.byType(TabBar), findsNothing);
      expect(find.byKey(const ValueKey('cloud-email')), findsOneWidget);
      await enter(t, 'errada');
      expect(find.text('E-mail ou senha não conferem.'), findsOneWidget);
      expect(find.byType(TabBar), findsNothing);

      await enter(t, 'certa');
      expect(find.byType(TabBar), findsOneWidget);
      expect(data.clients.single.name, 'Da nuvem');
      expect(data.settings.markup, 17);

      // Recarregar a página não pede a senha de novo.
      (data, store, cloud) = await openSite(t, store);
      expect(find.byType(TabBar), findsOneWidget);

      data.quote.title = 'Serviço novo';
      data.quote.lines.addAll(exampleLines());
      data.touch();
      await data.flush();
      await t.pumpAndSettle();
      await tapKey(t, 'settings');
      await tapKey(t, 'cloud-sign-out');
      expect(find.textContaining('navegador fica limpo'), findsOneWidget);
      await tapKey(t, 'confirm-action');
      await t.pumpAndSettle(const Duration(seconds: 1));
      expect(find.byType(TabBar), findsNothing);
      expect(find.byKey(const ValueKey('cloud-email')), findsOneWidget);
      expect(data.clients, isEmpty);
      expect(data.savedQuotes, isEmpty);
      expect(store.texts, isEmpty);
      expect(store.files, isEmpty);
      expect(
        server.rows.keys.where((k) => k.startsWith('orcamento/')),
        hasLength(1),
        reason: 'foi para a nuvem antes de limpar',
      );
      expect(server.rows['cliente/c1']!['excluido'], isFalse);

      await enter(t, 'certa');
      expect(data.savedQuotes.single.title, 'Serviço novo');
      expect(server.rows['cliente/c1']!['excluido'], isFalse);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('sem internet, avisa antes de perder mudanças', (t) async {
      await phone(t);
      final (data, _, cloud) = await openSite(t);
      await enter(t, 'certa');
      server.offline = true;
      data.clients.add(Client(name: 'Ainda não enviado'));
      data.touch();
      await data.flush();
      await t.pumpAndSettle();
      await tapKey(t, 'settings');
      await tapKey(t, 'cloud-sign-out');
      expect(find.text('Sair e perder as mudanças'), findsOneWidget);
      await t.tap(find.text('Cancelar'));
      await t.pumpAndSettle();
      expect(data.clients, hasLength(1));
      expect(cloud.signedIn, isTrue);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('sair em uma aba fecha a outra', (t) async {
      await phone(t);
      final store = MemoryStore();
      final other = CloudSync(
        await AppData.open(store),
        CloudApi('https://nuvem.exemplo', 'chave', server.client),
        site: true,
      );
      final (data, _, cloud) = await openSite(t, store);
      server.put('cliente/c1', Client(id: 'c1', name: 'Da nuvem').toJson());
      await enter(t, 'certa');
      await tapKey(t, 'settings');
      await other.open();
      await other.signOut();
      await cloud.sync(force: true);
      await t.pumpAndSettle(const Duration(seconds: 1));
      expect(find.byType(TabBar), findsNothing);
      expect(find.byKey(const ValueKey('cloud-email')), findsOneWidget);
      expect(data.clients, isEmpty);
      expect(store.texts, isEmpty);
      expect(server.rows['cliente/c1']!['excluido'], isFalse);
      await t.pumpWidget(const SizedBox());
    });
  });

  test('deslocamento sem valor não apaga o que outro aparelho informou', () {
    final m = Settings().toJson();
    expect(m.containsKey('travel'), isFalse);
    expect(Settings.fromJson({...m, 'travel': 7}).toJson()['travel'], 7);
  });

  testWidgets('campo aberto mostra o valor que veio da nuvem', (t) async {
    await phone(t);
    final data = AppData.memory();
    final cloud = CloudSync(
      data,
      CloudApi('https://nuvem.exemplo', 'chave', server.client),
    );
    await cloud.open();
    data.quote
      ..title = 'Antes'
      ..lines.addAll(exampleLines());
    await data.flush();
    await cloud.signIn('teste@exemplo.com', 'certa');
    await t.pumpWidget(
      MsEletricaApp(data: data, cloud: cloud, splashDuration: Duration.zero),
    );
    await t.pumpAndSettle();
    await openTab(t, 'Orçamento');
    final key = 'orcamento/${data.quote.id}';
    server.put(key, {
      ...server.rows[key]!['dados'] as Map<String, dynamic>,
      'title': 'Depois',
    });
    await cloud.sync(force: true);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Depois'),
      300,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('budget-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Antes'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('custo real e horas mostram a sobra de verdade', (t) async {
    await phone(t, width: 340);
    final data = AppData.memory();
    data.quote.lines.addAll(exampleLines());
    await openApp(t, data);
    await openTab(t, 'Orçamento');
    Future<void> fill(String name, String value) async {
      final f = find.byKey(ValueKey('quote-${data.quote.id}-0-$name'));
      await t.scrollUntilVisible(
        f,
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const PageStorageKey('budget-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await t.enterText(f, value);
      await t.pumpAndSettle();
    }

    await fill('real-cost', '2.452,50');
    await fill('real-hours', '8');
    expect(data.quote.realMarginCents, 100000);
    expect(data.quote.realHourCents, 12500);
    expect(find.text('Por hora trabalhada'), findsOneWidget);
    await fill('real-cost', '');
    expect(data.quote.realCostCents, isNull);
    final copy = data.duplicateQuote(data.quote..realHours = 3);
    expect(copy.realHours, isNull);
  });
}
