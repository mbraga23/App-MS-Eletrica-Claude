import 'package:flutter/material.dart';
import '../budget/models.dart';
import '../data/app_data.dart';
import '../data/models.dart';
import '../ui/tech.dart';

Color stageColor(Stage stage) => switch (stage) {
  Stage.contact => blue,
  Stage.quoted => violet,
  Stage.closing => yellow,
  Stage.closed => green,
  Stage.done => const Color(0xFF9FD8C2),
  Stage.lost => danger,
};

class StageButton extends StatelessWidget {
  const StageButton({super.key, required this.data, required this.client});
  final AppData data;
  final Client client;
  @override
  Widget build(BuildContext context) {
    final color = stageColor(client.stage);
    return PopupMenuButton<Stage>(
      key: ValueKey('stage-${client.id}'),
      tooltip: 'Mudar situação',
      initialValue: client.stage,
      onSelected: (s) => data.setStage(client, s),
      itemBuilder: (_) => [
        for (final s in Stage.values)
          PopupMenuItem(
            value: s,
            child: Row(
              children: [
                Icon(Icons.circle, size: 11, color: stageColor(s)),
                const SizedBox(width: 10),
                Flexible(child: Text(s.label)),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.fromLTRB(11, 8, 6, 8),
        decoration: BoxDecoration(
          color: Color.alphaBlend(color.withValues(alpha: .15), panel),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: .7)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                client.stage.label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontFamily: displayFont,
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
            ),
            Icon(Icons.arrow_drop_down, color: color, size: 20),
          ],
        ),
      ),
    );
  }
}

String _since(DateTime d) {
  final today = DateTime.now();
  final days = DateTime(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime(d.year, d.month, d.day)).inDays;
  return switch (days) {
    <= 0 => 'desde hoje',
    1 => 'há 1 dia',
    _ => 'há $days dias',
  };
}

String _search(String s) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüç', to = 'aaaaaeeeeiiiiooooouuuuc';
  var t = s.toLowerCase();
  for (var i = 0; i < from.length; i++) {
    t = t.replaceAll(from[i], to[i]);
  }
  return t;
}

bool _matches(Client c, String query) {
  final q = _search(query.trim());
  if (q.isEmpty) return true;
  final digits = q.replaceAll(RegExp(r'\D'), '');
  return _search(
        [c.name, c.email, c.address, c.city, c.notes].join(' '),
      ).contains(q) ||
      digits.length >= 3 &&
          '${c.phone} ${c.document}'
              .replaceAll(RegExp(r'\D'), '')
              .contains(digits);
}

class ClientsPage extends StatefulWidget {
  const ClientsPage({
    super.key,
    required this.data,
    required this.onQuote,
    required this.onWallbox,
  });
  final AppData data;
  final VoidCallback onQuote, onWallbox;
  @override
  State<ClientsPage> createState() => _ClientsPageState();
}

class _ClientsPageState extends State<ClientsPage>
    with AutomaticKeepAliveClientMixin {
  AppData get data => widget.data;
  final _query = TextEditingController();
  Stage? _filter;
  @override
  bool get wantKeepAlive => true;
  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _new() async {
    final created = await editClient(context, data);
    if (created != null && mounted) {
      setState(() {
        _filter = null;
        _query.clear();
      });
      notify(context, 'Cliente salvo neste aparelho.');
    }
  }

  void _open(Client c) => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => ClientDetailPage(
        data: data,
        client: c,
        onQuote: widget.onQuote,
        onWallbox: widget.onWallbox,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final all = data.clients;
        int count(Stage s) => all.where((c) => c.stage == s).length;
        final shown =
            all
                .where(
                  (c) =>
                      (_filter == null || c.stage == _filter) &&
                      _matches(c, _query.text),
                )
                .toList()
              ..sort((a, b) => b.stageAt.compareTo(a.stageAt));
        return ListView(
          key: const PageStorageKey('clients-scroll'),
          padding: const EdgeInsets.all(16),
          children: [
            TechHeader(
              icon: Icons.people_alt_outlined,
              label: 'Clientes',
              title: all.isEmpty
                  ? 'Nenhum cliente ainda'
                  : count(Stage.closing) > 0
                  ? '${count(Stage.closing)} ${count(Stage.closing) == 1 ? 'negócio falta' : 'negócios faltam'} fechar'
                  : '${all.length} ${all.length == 1 ? 'cliente salvo' : 'clientes salvos'}',
              subtitle: all.isEmpty
                  ? 'Cadastre o primeiro. Ele fica salvo neste aparelho, com orçamentos e conferências.'
                  : 'Toque no cliente para ver orçamentos e conferências. Mude a situação direto na lista.',
              children: [
                FilledButton.icon(
                  key: const ValueKey('new-client'),
                  onPressed: _new,
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Novo cliente'),
                ),
              ],
            ),
            if (all.isNotEmpty) ...[
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('client-search'),
                controller: _query,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Buscar por nome, telefone ou endereço',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Limpar busca',
                          onPressed: () => setState(_query.clear),
                          icon: const Icon(Icons.close),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  ChoiceChip(
                    label: Text('Todos ${all.length}'),
                    selected: _filter == null,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _filter = null),
                  ),
                  for (final s in Stage.values)
                    if (count(s) > 0 || _filter == s)
                      ChoiceChip(
                        key: ValueKey('filter-${s.name}'),
                        avatar: Icon(
                          Icons.circle,
                          size: 10,
                          color: stageColor(s),
                        ),
                        label: Text('${s.label} ${count(s)}'),
                        selected: _filter == s,
                        showCheckmark: false,
                        onSelected: (on) =>
                            setState(() => _filter = on ? s : null),
                      ),
                ],
              ),
              if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(28),
                  child: Text(
                    'Nenhum cliente com essa busca.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted),
                  ),
                ),
            ],
            for (final c in shown) _card(c),
          ],
        );
      },
    );
  }

  Widget _card(Client c) {
    final quotes = data.quotesOf(c);
    return Card(
      key: ValueKey('client-${c.id}'),
      margin: const EdgeInsets.only(top: 11),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(c),
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: stageColor(c.stage), width: 4),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      c.name,
                      style: const TextStyle(
                        fontFamily: displayFont,
                        fontWeight: FontWeight.w700,
                        fontSize: 17.5,
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: muted),
                ],
              ),
              if (c.phone.isNotEmpty || c.city.isNotEmpty)
                Text(
                  [c.phone, c.city].where((s) => s.isNotEmpty).join(' · '),
                  style: const TextStyle(color: muted),
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StageButton(data: data, client: c),
                  Text(
                    [
                      _since(c.stageAt),
                      if (quotes.isNotEmpty)
                        moneyCents(quotes.first.totalCents),
                    ].join(' · '),
                    style: const TextStyle(color: muted, fontSize: 13),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Abre o cadastro. Devolve o cliente salvo ou null se a pessoa desistir.
Future<Client?> editClient(
  BuildContext context,
  AppData data, [
  Client? existing,
]) => Navigator.push<Client>(
  context,
  MaterialPageRoute(
    builder: (_) => ClientFormPage(data: data, existing: existing),
  ),
);

class ClientFormPage extends StatefulWidget {
  const ClientFormPage({super.key, required this.data, this.existing});
  final AppData data;
  final Client? existing;
  @override
  State<ClientFormPage> createState() => _ClientFormPageState();
}

class _ClientFormPageState extends State<ClientFormPage> {
  final _form = GlobalKey<FormState>();
  late final Client _draft;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    // Edita uma cópia: voltar sem salvar não muda o cadastro.
    _draft = Client.fromJson((widget.existing ?? Client()).toJson());
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final old = widget.existing;
    if (old == null) {
      widget.data.clients.add(_draft);
    } else {
      old
        ..name = _draft.name
        ..document = _draft.document
        ..phone = _draft.phone
        ..email = _draft.email
        ..address = _draft.address
        ..city = _draft.city
        ..notes = _draft.notes;
      if (old.stage != _draft.stage) {
        old
          ..stage = _draft.stage
          ..stageAt = DateTime.now();
      }
    }
    widget.data.touch();
    Navigator.pop(context, old ?? _draft);
  }

  Widget _field(
    String label,
    String value,
    ValueChanged<String> save, {
    TextInputType? keyboard,
    int lines = 1,
    int max = 180,
    String? helper,
    bool required = false,
  }) => TextFormField(
    key: ValueKey('client-field-$label'),
    initialValue: value,
    keyboardType: keyboard,
    minLines: 1,
    maxLines: lines,
    maxLength: max,
    textCapitalization: keyboard == null
        ? TextCapitalization.sentences
        : TextCapitalization.none,
    decoration: InputDecoration(
      labelText: label,
      helperText: helper,
      counterText: '',
    ),
    validator: required
        ? (v) => v == null || v.trim().isEmpty ? 'Informe o nome.' : null
        : null,
    onChanged: (v) {
      save(v.trim());
      if (!_changed) setState(() => _changed = true);
    },
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_changed,
    onPopInvokedWithResult: (popped, _) async {
      if (popped) return;
      final leave = await confirm(
        context,
        title: 'Sair sem salvar?',
        message: 'O que você digitou neste cadastro será perdido.',
        action: 'Sair sem salvar',
      );
      if (leave && context.mounted) {
        setState(() => _changed = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) Navigator.pop(context);
        });
      }
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          widget.existing == null ? 'Novo cliente' : 'Editar cliente',
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            key: const ValueKey('client-save'),
            onPressed: () {
              if (_form.currentState!.validate()) {
                setState(() => _changed = false);
                _save();
              }
            },
            icon: const Icon(Icons.check),
            label: const Text('Salvar cliente'),
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Form(
            key: _form,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              child: Column(
                children: [
                  TechPanel(
                    children: [
                      _field(
                        'Nome do cliente',
                        _draft.name,
                        (v) => _draft.name = v,
                        required: true,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<Stage>(
                        key: const ValueKey('client-stage'),
                        initialValue: _draft.stage,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Situação',
                        ),
                        items: [
                          for (final s in Stage.values)
                            DropdownMenuItem(value: s, child: Text(s.label)),
                        ],
                        onChanged: (s) => setState(() {
                          _draft.stage = s!;
                          _changed = true;
                        }),
                      ),
                      const SizedBox(height: 12),
                      FieldGrid(
                        children: [
                          _field(
                            'Telefone / WhatsApp',
                            _draft.phone,
                            (v) => _draft.phone = v,
                            keyboard: TextInputType.phone,
                          ),
                          _field(
                            'CPF / CNPJ',
                            _draft.document,
                            (v) => _draft.document = v,
                            keyboard: TextInputType.number,
                          ),
                          _field(
                            'Endereço da obra',
                            _draft.address,
                            (v) => _draft.address = v,
                          ),
                          _field(
                            'Cidade / UF',
                            _draft.city,
                            (v) => _draft.city = v,
                          ),
                          _field(
                            'E-mail',
                            _draft.email,
                            (v) => _draft.email = v,
                            keyboard: TextInputType.emailAddress,
                          ),
                        ],
                      ),
                    ],
                  ),
                  TechPanel(
                    title: 'Só para você',
                    icon: Icons.lock_outline,
                    children: [
                      _field(
                        'Anotações',
                        _draft.notes,
                        (v) => _draft.notes = v,
                        lines: 5,
                        max: 1500,
                        helper:
                            'Negociação, próximo contato, acesso à obra. Não sai em nenhum PDF.',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class ClientDetailPage extends StatelessWidget {
  const ClientDetailPage({
    super.key,
    required this.data,
    required this.client,
    required this.onQuote,
    required this.onWallbox,
  });
  final AppData data;
  final Client client;
  final VoidCallback onQuote, onWallbox;

  Future<void> _delete(BuildContext context) async {
    final ok = await confirm(
      context,
      title: 'Excluir ${client.name}?',
      message:
          'O cadastro e as anotações serão apagados deste aparelho. Os orçamentos e as conferências continuam salvos, sem cliente.',
      action: 'Excluir cliente',
    );
    if (!ok || !context.mounted) return;
    Navigator.pop(context);
    data.deleteClient(client);
  }

  void _go(BuildContext context, VoidCallback select, VoidCallback open) {
    select();
    Navigator.pop(context);
    open();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) {
      final quotes = data.quotesOf(client);
      final inspections = data.inspectionsOf(client);
      return Scaffold(
        appBar: AppBar(
          title: const Text('Cliente'),
          actions: [
            IconButton(
              tooltip: 'Editar cadastro',
              onPressed: () => editClient(context, data, client),
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              tooltip: 'Excluir cliente',
              onPressed: () => _delete(context),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TechHeader(
                  icon: Icons.person_outline,
                  label: _since(client.stageAt),
                  title: client.name,
                  subtitle: [
                    client.phone,
                    client.place,
                    client.email,
                    client.document,
                  ].where((s) => s.isNotEmpty).join('\n'),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: StageButton(data: data, client: client),
                    ),
                  ],
                ),
                if (client.notes.isNotEmpty)
                  TechPanel(
                    title: 'Só para você',
                    icon: Icons.lock_outline,
                    children: [Text(client.notes)],
                  ),
                TechPanel(
                  title: 'Orçamentos',
                  icon: Icons.receipt_long_outlined,
                  children: [
                    if (quotes.isEmpty)
                      const Text(
                        'Nenhum orçamento para este cliente.',
                        style: TextStyle(color: muted),
                      ),
                    for (final q in quotes)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          q.title.isEmpty ? 'Orçamento ${q.number}' : q.title,
                        ),
                        subtitle: Text('${q.number} · ${datePt(q.date)}'),
                        trailing: Text(
                          moneyCents(q.totalCents),
                          style: const TextStyle(
                            fontFamily: displayFont,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        onTap: () =>
                            _go(context, () => data.openQuote(q), onQuote),
                      ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const ValueKey('client-new-quote'),
                      onPressed: () => _go(
                        context,
                        () => data.newQuote(clientId: client.id),
                        onQuote,
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text('Novo orçamento'),
                    ),
                  ],
                ),
                TechPanel(
                  title: 'Conferências de wallbox',
                  icon: Icons.ev_station_outlined,
                  children: [
                    if (inspections.isEmpty)
                      const Text(
                        'Nenhuma conferência para este cliente.',
                        style: TextStyle(color: muted),
                      ),
                    for (final w in inspections)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          w.model.isEmpty ? 'Carregador sem modelo' : w.model,
                        ),
                        subtitle: Text('${datePt(w.date)} · ${w.summary}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _go(
                          context,
                          () => data.openInspection(w),
                          onWallbox,
                        ),
                      ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const ValueKey('client-new-wallbox'),
                      onPressed: () => _go(
                        context,
                        () => data.newInspection(clientId: client.id),
                        onWallbox,
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text('Nova conferência'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Linha que mostra o cliente do documento aberto e permite trocar.
class ClientTile extends StatelessWidget {
  const ClientTile({
    super.key,
    required this.data,
    required this.clientId,
    required this.onChanged,
  });
  final AppData data;
  final String? clientId;
  final ValueChanged<String?> onChanged;

  Future<void> _pick(BuildContext context) async {
    var query = '';
    final result = await showModalBottomSheet<(Client?, bool)>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .75,
          child: StatefulBuilder(
            builder: (context, setSheet) {
              final shown =
                  data.clients.where((c) => _matches(c, query)).toList()..sort(
                    (a, b) => _search(a.name).compareTo(_search(b.name)),
                  );
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: TextField(
                      decoration: const InputDecoration(
                        labelText: 'Buscar cliente',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (v) => setSheet(() => query = v),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        ListTile(
                          key: const ValueKey('pick-new-client'),
                          leading: const Icon(
                            Icons.person_add_alt_1,
                            color: blue,
                          ),
                          title: const Text('Cadastrar novo cliente'),
                          onTap: () => Navigator.pop(context, (null, true)),
                        ),
                        if (clientId != null)
                          ListTile(
                            leading: const Icon(Icons.person_off_outlined),
                            title: const Text('Deixar sem cliente'),
                            onTap: () => Navigator.pop(context, (null, false)),
                          ),
                        for (final c in shown)
                          ListTile(
                            key: ValueKey('pick-${c.id}'),
                            leading: Icon(
                              Icons.circle,
                              size: 12,
                              color: stageColor(c.stage),
                            ),
                            title: Text(c.name),
                            subtitle: Text(c.stage.label),
                            onTap: () => Navigator.pop(context, (c, false)),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    if (result == null || !context.mounted) return;
    if (result.$2) {
      final created = await editClient(context, data);
      if (created != null) onChanged(created.id);
    } else {
      onChanged(result.$1?.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = data.client(clientId);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('choose-client'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => _pick(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: pale.withValues(alpha: .7),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: line),
          ),
          child: Row(
            children: [
              Icon(
                c == null ? Icons.person_add_alt : Icons.person_outline,
                color: blue,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  c?.name ?? 'Escolher ou cadastrar cliente',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                c == null ? '' : 'Trocar',
                style: const TextStyle(color: blue, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
