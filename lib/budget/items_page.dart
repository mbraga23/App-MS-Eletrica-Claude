import 'package:flutter/material.dart';
import '../data/app_data.dart';
import '../data/models.dart';
import '../ui/tech.dart';
import 'item_form.dart';
import 'models.dart';

/// Abre o cadastro e devolve o que foi salvo. Pode ser mais de um, por causa
/// de “Salvar e cadastrar outro”.
Future<List<SavedItem>> editSavedItem(
  BuildContext context,
  AppData data, {
  SavedItem? item,
  ItemKind kind = ItemKind.material,
}) async {
  final all = <SavedItem>[];
  while (true) {
    final result = await Navigator.push<ItemResult>(
      context,
      MaterialPageRoute(
        builder: (_) => ItemFormPage(
          settings: data.settings,
          catalogOnly: true,
          line: item == null ? null : lineFrom(item),
          initialKind: kind,
          onDelete: item == null
              ? null
              : () => deleteSavedItem(context, data, item),
        ),
      ),
    );
    if (result == null) return all;
    final saved = data.saveItem(result.line, item);
    if (!all.contains(saved)) all.add(saved);
    if (!result.another || !context.mounted) return all;
    notify(context, '“${saved.name}” salvo.');
    kind = saved.kind;
  }
}

/// Pede confirmação e tira do cadastro. Devolve se apagou.
Future<bool> deleteSavedItem(
  BuildContext context,
  AppData data,
  SavedItem item,
) async {
  final ok = await confirm(
    context,
    title: 'Apagar item?',
    message:
        '“${item.name}” sai do cadastro. Os orçamentos que já usam esse item não mudam.',
    action: 'Apagar item',
  );
  if (!ok) return false;
  // Pelo id: a sincronização pode ter trocado o objeto durante a pergunta.
  data.items.removeWhere((i) => i.id == item.id);
  data.touch();
  return true;
}

List<SavedItem> _filtered(AppData data, String query, ItemKind? kind) {
  final words = searchKey(query).split(' ').where((w) => w.isNotEmpty);
  return data.items.where((i) {
    final name = searchKey('${i.name} ${i.note}');
    return (kind == null || i.kind == kind) && words.every(name.contains);
  }).toList()..sort((a, b) => searchKey(a.name).compareTo(searchKey(b.name)));
}

String _prices(SavedItem i) => [
  i.priceCents == 0 ? 'sem preço' : '${moneyCents(i.priceCents)} por ${i.unit}',
  if (i.costCents != null) 'custo ${moneyCents(i.costCents!)}',
].join(' · ');

class _Filters extends StatelessWidget {
  const _Filters({
    required this.query,
    required this.kind,
    required this.onChanged,
    required this.onKind,
  });
  final TextEditingController query;
  final ItemKind? kind;
  final VoidCallback onChanged;
  final ValueChanged<ItemKind?> onKind;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        key: const ValueKey('item-search'),
        controller: query,
        onChanged: (_) => onChanged(),
        decoration: InputDecoration(
          labelText: 'Buscar item',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: query.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Limpar busca',
                  onPressed: () {
                    query.clear();
                    onChanged();
                  },
                  icon: const Icon(Icons.close),
                ),
        ),
      ),
      const SizedBox(height: 10),
      SegmentedButton<ItemKind?>(
        segments: [
          const ButtonSegment(value: null, label: Text('Todos')),
          for (final k in ItemKind.values)
            ButtonSegment(value: k, label: Text(k.label)),
        ],
        selected: {kind},
        showSelectedIcon: false,
        onSelectionChanged: (s) => onKind(s.first),
      ),
    ],
  );
}

const _noMatch = Padding(
  padding: EdgeInsets.all(24),
  child: Text(
    'Nenhum item com esse filtro.',
    textAlign: TextAlign.center,
    style: TextStyle(color: muted),
  ),
);

/// Guia com tudo o que a pessoa cadastrou, fora de qualquer orçamento.
class ItemsPage extends StatefulWidget {
  const ItemsPage({super.key, required this.data});
  final AppData data;
  @override
  State<ItemsPage> createState() => _ItemsPageState();
}

class _ItemsPageState extends State<ItemsPage>
    with AutomaticKeepAliveClientMixin {
  AppData get data => widget.data;
  final _query = TextEditingController();
  ItemKind? _kind;
  @override
  bool get wantKeepAlive => true;
  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _edit([SavedItem? item]) async {
    final saved = await editSavedItem(
      context,
      data,
      item: item,
      kind: _kind ?? ItemKind.material,
    );
    if (saved.isNotEmpty && mounted) {
      notify(context, '“${saved.last.name}” salvo.');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final count = data.items.length;
        final shown = _filtered(data, _query.text, _kind);
        return ListView(
          key: const PageStorageKey('items-scroll'),
          padding: const EdgeInsets.all(16),
          children: [
            TechHeader(
              icon: Icons.inventory_2_outlined,
              label: 'Itens',
              title: count == 0
                  ? 'Nenhum item ainda'
                  : '$count ${count == 1 ? 'item cadastrado' : 'itens cadastrados'}',
              subtitle: count == 0
                  ? 'Cadastre aqui seus materiais e serviços. No orçamento, é só escolher.'
                  : 'Toque para atualizar. O preço novo vale para os próximos orçamentos; os que já existem não mudam.',
              children: [
                FilledButton.icon(
                  key: const ValueKey('new-saved-item'),
                  onPressed: () => _edit(),
                  icon: const Icon(Icons.add),
                  label: const Text('Cadastrar item'),
                ),
              ],
            ),
            if (count > 0) ...[
              const SizedBox(height: 12),
              _Filters(
                query: _query,
                kind: _kind,
                onChanged: () => setState(() {}),
                onKind: (k) => setState(() => _kind = k),
              ),
              const SizedBox(height: 4),
              if (shown.isEmpty) _noMatch,
            ],
            for (final i in shown)
              Card(
                margin: const EdgeInsets.only(top: 8),
                child: ListTile(
                  key: ValueKey('saved-${i.id}'),
                  minLeadingWidth: 24,
                  leading: Icon(
                    i.kind == ItemKind.material
                        ? Icons.inventory_2_outlined
                        : Icons.engineering_outlined,
                    semanticLabel: i.kind.label,
                    color: blue,
                    size: 21,
                  ),
                  title: Text(i.name),
                  subtitle: Text(
                    _prices(i),
                    style: const TextStyle(color: muted),
                  ),
                  trailing: IconButton(
                    key: ValueKey('delete-${i.id}'),
                    tooltip: 'Apagar item',
                    onPressed: () => deleteSavedItem(context, data, i),
                    icon: const Icon(Icons.delete_outline),
                  ),
                  onTap: () => _edit(i),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Escolhe vários itens do cadastro, com a quantidade de cada um.
class ItemPickerPage extends StatefulWidget {
  const ItemPickerPage({
    super.key,
    required this.data,
    required this.quote,
    this.kind,
  });
  final AppData data;
  final Quote quote;
  final ItemKind? kind;
  @override
  State<ItemPickerPage> createState() => _ItemPickerPageState();
}

class _ItemPickerPageState extends State<ItemPickerPage> {
  AppData get data => widget.data;
  final _query = TextEditingController();
  final _chosen = <String, TextEditingController>{};
  late ItemKind? _kind = widget.kind;

  @override
  void dispose() {
    _query.dispose();
    for (final c in _chosen.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _toggle(SavedItem i) => setState(() {
    if (_chosen.containsKey(i.id)) {
      _chosen.remove(i.id)!.dispose();
    } else {
      _chosen[i.id] = TextEditingController(text: '1');
    }
  });

  void _step(TextEditingController c, int by) => setState(() {
    final next = (parseDecimal(c.text) ?? 0) + by;
    if (next > 0) c.text = quantityPt(next);
  });

  Future<void> _new() async {
    final saved = await editSavedItem(
      context,
      data,
      kind: _kind ?? ItemKind.material,
    );
    if (saved.isEmpty || !mounted) return;
    setState(() {
      _query.clear();
      if (saved.any((i) => i.kind != _kind)) _kind = null;
    });
    for (final i in saved) {
      if (!_chosen.containsKey(i.id)) _toggle(i);
    }
  }

  /// Linhas prontas, na ordem em que foram escolhidas. Null se faltar número.
  List<QuoteLine>? get _lines {
    final result = <QuoteLine>[];
    for (final e in _chosen.entries) {
      final item = data.items.where((i) => i.id == e.key).firstOrNull;
      if (item == null) continue;
      final quantity = parseDecimal(e.value.text) ?? 0;
      if (quantity <= 0) return null;
      result.add(lineFrom(item)..quantity = quantity);
    }
    return result;
  }

  Widget _tile(SavedItem i) {
    final c = _chosen[i.id];
    final quantity = c == null ? null : parseDecimal(c.text) ?? 0;
    final used = widget.quote.lines
        .where((l) => l.kind == i.kind && l.name == i.name)
        .fold(0.0, (n, l) => n + l.quantity);
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          CheckboxListTile(
            key: ValueKey('pick-${i.id}'),
            controlAffinity: ListTileControlAffinity.leading,
            value: c != null,
            onChanged: (_) => _toggle(i),
            title: Text(i.name),
            subtitle: Text(
              [
                _prices(i),
                if (used > 0)
                  'já está no orçamento (${quantityPt(used)} ${i.unit})',
              ].join(' · '),
              style: const TextStyle(color: muted),
            ),
          ),
          if (c != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Menos um',
                    onPressed: () => _step(c, -1),
                    icon: const Icon(Icons.remove_circle_outline, color: blue),
                  ),
                  SizedBox(
                    width: 96,
                    child: TextField(
                      key: ValueKey('pick-quantity-${i.id}'),
                      controller: c,
                      textAlign: TextAlign.center,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: i.unit,
                        errorText: quantity! > 0 ? null : 'Confira',
                      ),
                      onTap: () => c.selection = TextSelection(
                        baseOffset: 0,
                        extentOffset: c.text.length,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Mais um',
                    onPressed: () => _step(c, 1),
                    icon: const Icon(Icons.add_circle_outline, color: blue),
                  ),
                  Expanded(
                    child: Text(
                      i.priceCents == 0
                          ? 'sem preço'
                          : moneyCents(
                              (lineFrom(i)..quantity = quantity).totalCents,
                            ),
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontFamily: displayFont,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) {
      final shown = _filtered(data, _query.text, _kind);
      final lines = _lines;
      final n = _chosen.length;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Escolher itens'),
          actions: [
            TextButton.icon(
              key: const ValueKey('picker-new'),
              onPressed: _new,
              icon: const Icon(Icons.add),
              label: const Text('Cadastrar'),
            ),
            const SizedBox(width: 6),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (lines != null && n > 0) ...[
                  ValueRow(
                    'Total escolhido',
                    moneyCents(lines.fold(0, (s, l) => s + l.totalCents)),
                    strong: true,
                  ),
                  const SizedBox(height: 4),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('picker-add'),
                    onPressed: n == 0 || lines == null
                        ? null
                        : () => Navigator.pop(context, lines),
                    icon: const Icon(Icons.check),
                    label: Text(
                      n == 0
                          ? 'Marque os itens do serviço'
                          : lines == null
                          ? 'Confira as quantidades'
                          : 'Adicionar $n ${n == 1 ? 'item' : 'itens'}',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: data.items.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Nada cadastrado ainda. Toque em Cadastrar: o item fica guardado na guia Itens e já entra marcado aqui.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted, height: 1.45),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _Filters(
                        query: _query,
                        kind: _kind,
                        onChanged: () => setState(() {}),
                        onKind: (k) => setState(() => _kind = k),
                      ),
                      const SizedBox(height: 4),
                      if (shown.isEmpty) _noMatch,
                      for (final i in shown) _tile(i),
                    ],
                  ),
          ),
        ),
      );
    },
  );
}

QuoteLine lineFrom(SavedItem i) => QuoteLine(
  kind: i.kind,
  name: i.name,
  unit: i.unit,
  costCents: i.costCents,
  priceCents: i.priceCents,
  note: i.note,
);
