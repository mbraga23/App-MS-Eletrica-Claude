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
    this.onDelete,
  });
  final Settings settings;
  final QuoteLine? line;
  final bool catalogOnly;
  final ItemKind initialKind;

  /// Apaga o item do cadastro. Devolve false se a pessoa desistir.
  final Future<bool> Function()? onDelete;
  @override
  State<ItemFormPage> createState() => _ItemFormPageState();
}

/// Resultado: a linha pronta, se é para guardar no cadastro e se vem outra.
typedef ItemResult = ({QuoteLine line, bool remember, bool another});

const _units = ['un.', 'm', 'barra', 'rolo', 'kit', 'cj.', 'serv.', 'h', 'dia'];

class _ItemFormPageState extends State<ItemFormPage> {
  final _form = GlobalKey<FormState>();
  late ItemKind _kind;
  late final TextEditingController _name, _unit, _qty, _cost, _percent;
  late final TextEditingController _price, _note;

  /// Material costuma repetir; mão de obra é combinada a cada orçamento.
  bool _remember = true, _choseRemember = false;

  /// Vale o que foi digitado por último: com a porcentagem, o preço acompanha o
  /// custo; com o preço, é a porcentagem que acompanha.
  late bool _byPercent;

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
    final cost = l?.costCents ?? 0, price = l?.priceCents ?? 0;
    final percent = price == 0
        ? widget.settings.markup
        : cost == 0
        ? null
        : _percentOf(cost, price);
    _percent = TextEditingController(text: _percentText(percent));
    // 44 para 60 dá 36,36%: foi um preço escolhido, não uma porcentagem.
    _byPercent =
        price == 0 ||
        percent != null && Settings.withRate(cost, percent) == price;
    _remember = l == null && _kind == ItemKind.material;
    if (price == 0) _follow();
  }

  @override
  void dispose() {
    for (final c in [_name, _unit, _qty, _cost, _percent, _price, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Com uma casa decimal, que é como as pessoas pensam a porcentagem.
  static double _percentOf(int cost, int price) =>
      ((price / cost - 1) * 1000).roundToDouble() / 10;

  static String _percentText(double? v) => v == null
      ? ''
      : v < 0
      ? '-${quantityPt(-v)}'
      : quantityPt(v);

  /// Refaz o campo que não foi digitado por último.
  void _follow() {
    if (_kind != ItemKind.material) return;
    final cost = parseCents(_cost.text) ?? 0;
    if (_byPercent) {
      final percent = parsePt(_percent.text);
      if (percent == null) return;
      _price.text = cost == 0
          ? ''
          : numberPt(Settings.withRate(cost, percent) / 100);
    } else {
      final price = parseCents(_price.text) ?? 0;
      _percent.text = cost == 0 || price == 0
          ? ''
          : _percentText(_percentOf(cost, price));
    }
  }

  void _save({bool another = false}) {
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
      another: another,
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
    final material = _kind == ItemKind.material;
    final gain = cost == null || price == null || price == 0
        ? null
        : price - cost;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.catalogOnly
              ? (widget.line == null ? 'Cadastrar item' : 'Editar item salvo')
              : '${widget.line == null ? 'Adicionar' : 'Editar'} ${_kind.label.toLowerCase()}',
        ),
        actions: [
          if (widget.onDelete != null)
            IconButton(
              key: const ValueKey('item-delete'),
              tooltip: 'Apagar item',
              onPressed: () async {
                final navigator = Navigator.of(context);
                if (await widget.onDelete!()) navigator.pop();
              },
              icon: const Icon(Icons.delete_outline),
            ),
        ],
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
                  onPressed: () => _save(),
                  icon: const Icon(Icons.check),
                  label: Text(
                    widget.catalogOnly ? 'Salvar item' : 'Salvar no orçamento',
                  ),
                ),
              ),
              if (widget.line == null)
                TextButton(
                  key: const ValueKey('item-save-another'),
                  onPressed: () => _save(another: true),
                  child: Text(
                    widget.catalogOnly
                        ? 'Salvar e cadastrar outro'
                        : 'Salvar e adicionar mais',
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
                    if (widget.line == null && !_choseRemember) {
                      _remember = _kind == ItemKind.material;
                    }
                    if (['un.', 'serv.'].contains(_unit.text)) {
                      _unit.text = _kind == ItemKind.service ? 'serv.' : 'un.';
                    }
                    _follow();
                  }),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const ValueKey('item-name'),
                  controller: _name,
                  maxLength: 180,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: 'Descrição',
                    helperText: material
                        ? null
                        : 'Ex.: Quarto: tomadas e iluminação',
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
                    labelText: material
                        ? 'Quanto você paga (R\$)'
                        : 'Custo seu neste serviço (R\$)',
                    prefixIcon: const Icon(Icons.lock_outline, size: 19),
                    helperText: material
                        ? 'Opcional e só para você. Não aparece no PDF.'
                        : 'Opcional e só para você, como o valor de um ajudante.',
                  ),
                  onChanged: (_) => setState(_follow),
                  validator: (v) =>
                      v!.trim().isNotEmpty && parseCents(v) == null
                      ? 'Confira o valor.'
                      : null,
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (material) ...[
                      SizedBox(
                        width: 128,
                        child: TextFormField(
                          key: const ValueKey('item-percent'),
                          controller: _percent,
                          keyboardType: _decimal,
                          decoration: const InputDecoration(
                            labelText: 'Acréscimo (%)',
                          ),
                          onChanged: (_) => setState(() {
                            _byPercent = true;
                            _follow();
                          }),
                          validator: (v) {
                            if (v!.trim().isEmpty) return null;
                            final n = parsePt(v);
                            return n == null || n <= -100 || n > 9999
                                ? 'Confira.'
                                : null;
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: TextFormField(
                        key: const ValueKey('item-price'),
                        controller: _price,
                        keyboardType: _decimal,
                        decoration: InputDecoration(
                          labelText: 'Cliente paga (R\$)',
                          helperMaxLines: 2,
                          helperText: gain != null && gain >= 0
                              ? 'Por unidade. Sobram ${moneyCents(gain)}.'
                              : 'Por unidade. Pode preencher depois.',
                        ),
                        onChanged: (_) => setState(() {
                          _byPercent = false;
                          _follow();
                        }),
                        validator: (v) =>
                            v!.trim().isNotEmpty && parseCents(v) == null
                            ? 'Confira o valor.'
                            : null,
                      ),
                    ),
                  ],
                ),
                if (material)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Mude a porcentagem ou digite o preço direto: um acerta o outro.',
                      style: TextStyle(color: muted, fontSize: 13),
                    ),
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
                    title: const Text('Guardar também na guia Itens'),
                    subtitle: const Text(
                      'Para usar de novo sem digitar tudo.',
                      style: TextStyle(color: muted),
                    ),
                    value: _remember,
                    onChanged: (v) => setState(() {
                      _remember = v;
                      _choseRemember = true;
                    }),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
