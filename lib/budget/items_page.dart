import 'package:flutter/material.dart';
import '../data/app_data.dart';
import '../data/models.dart';
import '../ui/tech.dart';
import 'item_form.dart';
import 'models.dart';

/// Itens cadastrados pela pessoa. Em [pick], tocar escolhe o item.
class ItemsPage extends StatefulWidget {
  const ItemsPage({super.key, required this.data, this.pick = false});
  final AppData data;
  final bool pick;
  @override
  State<ItemsPage> createState() => _ItemsPageState();
}

class _ItemsPageState extends State<ItemsPage> {
  AppData get data => widget.data;
  String _query = '';

  Future<void> _edit([SavedItem? item]) async {
    final result = await Navigator.push<ItemResult>(
      context,
      MaterialPageRoute(
        builder: (_) => ItemFormPage(
          settings: data.settings,
          catalogOnly: true,
          line: item == null ? null : lineFrom(item),
        ),
      ),
    );
    if (result == null) return;
    final l = result.line;
    if (item == null) {
      data.rememberItem(l);
    } else {
      item
        ..kind = l.kind
        ..name = l.name
        ..unit = l.unit
        ..costCents = l.costCents
        ..priceCents = l.priceCents
        ..note = l.note;
    }
    data.touch();
  }

  Future<void> _delete(SavedItem item) async {
    final ok = await confirm(
      context,
      title: 'Apagar item?',
      message:
          '“${item.name}” sai de Meus itens. Os orçamentos que já usam esse item não mudam.',
      action: 'Apagar item',
    );
    if (!ok) return;
    data.items.remove(item);
    data.touch();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) {
      final shown =
          data.items
              .where((i) => i.name.toLowerCase().contains(_query.toLowerCase()))
              .toList()
            ..sort(
              (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            );
      return Scaffold(
        appBar: AppBar(
          title: Text(widget.pick ? 'Escolher item' : 'Meus itens'),
        ),
        floatingActionButton: widget.pick
            ? null
            : FloatingActionButton.extended(
                key: const ValueKey('new-saved-item'),
                onPressed: () => _edit(),
                icon: const Icon(Icons.add),
                label: const Text('Cadastrar item'),
              ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: data.items.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Nada cadastrado ainda. Cadastre seus materiais e serviços aqui, ou marque “Guardar em Meus itens” ao montar um orçamento.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted, height: 1.45),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
                    children: [
                      TextField(
                        decoration: const InputDecoration(
                          labelText: 'Buscar item',
                          prefixIcon: Icon(Icons.search),
                        ),
                        onChanged: (v) => setState(() => _query = v.trim()),
                      ),
                      const SizedBox(height: 8),
                      if (shown.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Nenhum item com esse nome.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: muted),
                          ),
                        ),
                      for (final i in shown)
                        Card(
                          margin: const EdgeInsets.only(top: 8),
                          child: ListTile(
                            key: ValueKey('saved-${i.id}'),
                            title: Text(i.name),
                            subtitle: Text(
                              [
                                i.kind.label,
                                i.priceCents == 0
                                    ? 'sem preço'
                                    : '${moneyCents(i.priceCents)} por ${i.unit}',
                                if (i.costCents != null)
                                  'custo ${moneyCents(i.costCents!)}',
                              ].join(' · '),
                              style: const TextStyle(color: muted),
                            ),
                            trailing: widget.pick
                                ? const Icon(Icons.add, color: blue)
                                : IconButton(
                                    tooltip: 'Apagar item',
                                    onPressed: () => _delete(i),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                            onTap: () => widget.pick
                                ? Navigator.pop(context, i)
                                : _edit(i),
                          ),
                        ),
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
