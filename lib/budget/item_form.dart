import 'package:flutter/material.dart';
import '../data/models.dart';
import '../ui/tech.dart';
import 'models.dart';

/// Formulário de um item. No modo cadastro, esconde a quantidade.
class ItemFormPage extends StatefulWidget {
  const ItemFormPage({
    super.key,
    required this.settings,
    this.line,
    this.catalogOnly = false,
    this.initialKind = ItemKind.material,
  });
  final Settings settings;
  final QuoteLine? line;
  final bool catalogOnly;
  final ItemKind initialKind;
  @override
  State<ItemFormPage> createState() => _ItemFormPageState();
}

/// Resultado: a linha pronta e se é para guardar em Meus itens.
typedef ItemResult = ({QuoteLine line, bool remember});

const _units = ['un.', 'm', 'barra', 'rolo', 'kit', 'cj.', 'serv.', 'h', 'dia'];

class _ItemFormPageState extends State<ItemFormPage> {
  final _form = GlobalKey<FormState>();
  late ItemKind _kind;
  late final TextEditingController _name, _unit, _qty, _cost, _price, _note;
  bool _remember = true;

  /// O preço acompanha o custo até a pessoa digitar um preço próprio.
  late bool _autoPrice;

  @override
  void initState() {
    super.initState();
    final l = widget.line;
    _kind = l?.kind ?? widget.initialKind;
    _name = TextEditingController(text: l?.name);
    _unit = TextEditingController(
      text: l?.unit ?? (_kind == ItemKind.service ? 'serv.' : 'un.'),
    );
    _qty = TextEditingController(text: quantityPt(l?.quantity ?? 1));
    _cost = TextEditingController(
      text: l?.costCents == null ? '' : numberPt(l!.costCents! / 100),
    );
    _price = TextEditingController(
      text: l == null || l.priceCents == 0 ? '' : numberPt(l.priceCents / 100),
    );
    _note = TextEditingController(text: l?.note);
    _autoPrice =
        l == null ||
        l.priceCents == 0 ||
        l.costCents != null &&
            l.priceCents == widget.settings.suggestedPrice(l.costCents!);
    _remember = l == null;
  }

  @override
  void dispose() {
    for (final c in [_name, _unit, _qty, _cost, _price, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _suggest() {
    final cost = parseCents(_cost.text);
    _price.text = cost == null
        ? ''
        : numberPt(widget.settings.suggestedPrice(cost) / 100);
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop<ItemResult>(context, (
      line: QuoteLine(
        id: widget.line?.id,
        kind: _kind,
        name: _name.text.trim(),
        unit: _unit.text.trim(),
        quantity: parseDecimal(_qty.text) ?? 1,
        costCents: _cost.text.trim().isEmpty ? null : parseCents(_cost.text),
        priceCents: parseCents(_price.text) ?? 0,
        note: _note.text.trim(),
      ),
      remember: _remember,
    ));
  }

  static const _decimal = TextInputType.numberWithOptions(decimal: true);

  @override
  Widget build(BuildContext context) {
    final qty = parseDecimal(_qty.text),
        price = parseCents(_price.text),
        cost = parseCents(_cost.text);
    final preview = qty == null || price == null
        ? null
        : QuoteLine(kind: _kind, name: '', quantity: qty, priceCents: price);
    final markup = quantityPt(widget.settings.markup);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.catalogOnly
              ? (widget.line == null ? 'Cadastrar item' : 'Editar item salvo')
              : (widget.line == null ? 'Adicionar item' : 'Editar item'),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (preview != null && !widget.catalogOnly)
                ValueRow(
                  'Total do item',
                  moneyCents(preview.totalCents),
                  strong: true,
                ),
              const SizedBox(height: 4),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('item-save'),
                  onPressed: _save,
                  icon: const Icon(Icons.check),
                  label: Text(
                    widget.catalogOnly ? 'Salvar item' : 'Salvar no orçamento',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SegmentedButton<ItemKind>(
                  segments: [
                    for (final k in ItemKind.values)
                      ButtonSegment(value: k, label: Text(k.label)),
                  ],
                  selected: {_kind},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() {
                    _kind = s.first;
                    if (['un.', 'serv.'].contains(_unit.text)) {
                      _unit.text = _kind == ItemKind.service ? 'serv.' : 'un.';
                    }
                  }),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const ValueKey('item-name'),
                  controller: _name,
                  maxLength: 180,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Descrição',
                    counterText: '',
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Informe a descrição.'
                      : null,
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!widget.catalogOnly) ...[
                      Expanded(
                        child: TextFormField(
                          key: const ValueKey('item-quantity'),
                          controller: _qty,
                          keyboardType: _decimal,
                          decoration: const InputDecoration(
                            labelText: 'Quantidade',
                          ),
                          onChanged: (_) => setState(() {}),
                          validator: (v) => (parseDecimal(v ?? '') ?? 0) <= 0
                              ? 'Use um número maior que zero.'
                              : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: TextFormField(
                        key: const ValueKey('item-unit'),
                        controller: _unit,
                        maxLength: 12,
                        decoration: InputDecoration(
                          labelText: 'Unidade',
                          counterText: '',
                          suffixIcon: PopupMenuButton<String>(
                            tooltip: 'Escolher unidade',
                            icon: const Icon(Icons.arrow_drop_down),
                            onSelected: (v) => _unit.text = v,
                            itemBuilder: (_) => [
                              for (final u in _units)
                                PopupMenuItem(value: u, child: Text(u)),
                            ],
                          ),
                        ),
                        validator: (v) => v == null || v.trim().isEmpty
                            ? 'Informe a unidade.'
                            : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('item-cost'),
                  controller: _cost,
                  keyboardType: _decimal,
                  decoration: InputDecoration(
                    labelText: _kind == ItemKind.material
                        ? 'Quanto você paga (R\$)'
                        : 'Custo seu neste serviço (R\$)',
                    prefixIcon: const Icon(Icons.lock_outline, size: 19),
                    helperText: _kind == ItemKind.material
                        ? 'Opcional e só para você. O preço sai com +$markup%, e dá para mudar.'
                        : 'Opcional e só para você, como o valor de um ajudante.',
                  ),
                  onChanged: (_) => setState(() {
                    if (_autoPrice && _kind == ItemKind.material) _suggest();
                  }),
                  validator: (v) =>
                      v!.trim().isNotEmpty && parseCents(v) == null
                      ? 'Confira o valor.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('item-price'),
                  controller: _price,
                  keyboardType: _decimal,
                  decoration: InputDecoration(
                    labelText: 'Preço para o cliente (R\$)',
                    helperText:
                        'Por unidade. Pode deixar para preencher depois.',
                    suffixIcon:
                        !_autoPrice &&
                            cost != null &&
                            _kind == ItemKind.material
                        ? IconButton(
                            tooltip: 'Voltar ao custo + $markup%',
                            onPressed: () => setState(() {
                              _autoPrice = true;
                              _suggest();
                            }),
                            icon: const Icon(Icons.restart_alt),
                          )
                        : null,
                  ),
                  onChanged: (_) => setState(() => _autoPrice = false),
                  validator: (v) =>
                      v!.trim().isNotEmpty && parseCents(v) == null
                      ? 'Confira o valor.'
                      : null,
                ),
                if (cost != null && price != null && price > 0 && price < cost)
                  const Notice(
                    'O preço está abaixo do que você paga. Nesse item você perde dinheiro.',
                    color: danger,
                  ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('item-note'),
                  controller: _note,
                  maxLength: 400,
                  minLines: 1,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Detalhe que aparece no PDF',
                    counterText: '',
                  ),
                ),
                if (!widget.catalogOnly)
                  SwitchListTile.adaptive(
                    key: const ValueKey('item-remember'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Guardar em Meus itens'),
                    subtitle: const Text(
                      'Para usar de novo sem digitar tudo.',
                      style: TextStyle(color: muted),
                    ),
                    value: _remember,
                    onChanged: (v) => setState(() => _remember = v),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
