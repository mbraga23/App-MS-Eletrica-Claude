import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../client/page.dart';
import '../data/app_data.dart';
import '../data/models.dart';
import '../export/preview.dart';
import '../ui/tech.dart';
import 'item_form.dart';
import 'items_page.dart';
import 'models.dart';
import 'pdf_export.dart';

class BudgetPage extends StatefulWidget {
  const BudgetPage({
    super.key,
    required this.data,
    required this.onSettings,
    this.materialSources,
  });
  final AppData data;
  final VoidCallback onSettings;

  /// Materiais que o dimensionamento e o quadro podem oferecer, por origem.
  final Map<String, List<MaterialInput>> Function()? materialSources;
  @override
  State<BudgetPage> createState() => _BudgetPageState();
}

class _BudgetPageState extends State<BudgetPage>
    with AutomaticKeepAliveClientMixin {
  AppData get data => widget.data;
  Quote get quote => data.quote;
  bool _busy = false;
  @override
  bool get wantKeepAlive => true;

  // ------------------------------------------------------------------- itens

  Future<void> _edit({QuoteLine? line, ItemKind? kind}) async {
    final target = quote;
    while (true) {
      final result = await Navigator.push<ItemResult>(
        context,
        MaterialPageRoute(
          builder: (_) => ItemFormPage(
            settings: data.settings,
            line: line,
            initialKind: kind ?? ItemKind.material,
          ),
        ),
      );
      if (result == null) return;
      final index = target.lines.indexWhere((l) => l.id == result.line.id);
      if (index >= 0) {
        target.lines[index] = result.line;
      } else {
        target.lines.add(result.line);
      }
      if (result.remember) data.saveItem(result.line);
      data.touch();
      if (!result.another || !mounted) return;
      notify(context, '“${result.line.name}” entrou no orçamento.');
      kind = result.line.kind;
    }
  }

  Future<void> _pick([ItemKind? kind]) async {
    final target = quote;
    final chosen = await Navigator.push<List<QuoteLine>>(
      context,
      MaterialPageRoute(
        builder: (_) => ItemPickerPage(data: data, quote: target, kind: kind),
      ),
    );
    if (chosen == null) return;
    for (final l in chosen) {
      // Igual ao que já estava: soma a quantidade em vez de repetir a linha.
      final same = target.lines
          .where(
            (o) =>
                o.kind == l.kind &&
                o.name == l.name &&
                o.unit == l.unit &&
                o.costCents == l.costCents &&
                o.priceCents == l.priceCents,
          )
          .firstOrNull;
      if (same == null) {
        target.lines.add(l);
      } else {
        same.quantity += l.quantity;
      }
    }
    data.touch();
  }

  void _remove(QuoteLine line) {
    final target = quote;
    final index = target.lines.indexOf(line);
    if (index < 0) return;
    target.lines.removeAt(index);
    data.touch();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('“${line.name}” saiu do orçamento.'),
          action: SnackBarAction(
            label: 'Desfazer',
            textColor: blue,
            onPressed: () {
              target.lines.insert(index.clamp(0, target.lines.length), line);
              data.touch();
            },
          ),
        ),
      );
  }

  Future<void> _import() async {
    final sources = widget.materialSources?.call() ?? const {};
    final available = sources.entries.where((e) => e.value.isNotEmpty).toList();
    if (available.isEmpty) {
      notify(
        context,
        'Calcule circuitos no Dimensionador ou monte o QDC primeiro.',
      );
      return;
    }
    final chosen = await showModalBottomSheet<List<MaterialInput>>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Os materiais entram sem preço, para você preencher. Importar das duas origens pode repetir disjuntores e DR.',
                style: TextStyle(color: muted),
              ),
            ),
            for (final e in available)
              ListTile(
                leading: const Icon(Icons.playlist_add, color: blue),
                title: Text(e.key),
                subtitle: Text('${e.value.length} itens'),
                onTap: () => Navigator.pop(context, e.value),
              ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
    if (chosen == null) return;
    for (final m in chosen) {
      quote.lines.add(
        QuoteLine(
          kind: ItemKind.material,
          name: m.name,
          unit: m.unit,
          quantity: m.pending ? 0 : m.quantity,
        ),
      );
    }
    data.touch();
  }

  // -------------------------------------------------------------- documentos

  Future<void> _open() async {
    final q = await showModalBottomSheet<Quote>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .75,
          child: ListenableBuilder(
            listenable: data,
            builder: (context, _) => ListView(
              children: [
                if (data.savedQuotes.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'Nenhum orçamento salvo ainda.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted),
                    ),
                  ),
                for (final q in data.savedQuotes)
                  ListTile(
                    key: ValueKey('open-quote-${q.id}'),
                    selected: q.id == data.quote.id,
                    title: Text(
                      data.client(q.clientId)?.name ??
                          (q.title.isEmpty ? 'Sem cliente' : q.title),
                    ),
                    subtitle: Text(
                      [
                        q.number,
                        datePt(q.date),
                        if (q.clientId != null && q.title.isNotEmpty) q.title,
                      ].join(' · '),
                    ),
                    trailing: Text(
                      moneyCents(q.totalCents),
                      style: const TextStyle(
                        fontFamily: displayFont,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    onTap: () => Navigator.pop(context, q),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (q != null) data.openQuote(q);
  }

  Future<void> _menu(String action) async {
    switch (action) {
      case 'import':
        await _import();
      case 'duplicate':
        data.duplicateQuote(quote);
        if (mounted) notify(context, 'Cópia criada: ${quote.number}.');
      case 'copy':
        await _copySummary();
      case 'delete':
        final q = quote;
        final ok = await confirm(
          context,
          title: 'Apagar o orçamento ${q.number}?',
          message:
              'Os itens, preços e condições deste orçamento serão apagados. O cliente continua salvo.',
          action: 'Apagar orçamento',
        );
        if (ok) data.deleteQuote(q);
    }
  }

  Future<void> _copySummary() async {
    final q = quote, s = data.settings;
    final material = q.sum(ItemKind.material), labor = q.sum(ItemKind.service);
    await Clipboard.setData(
      ClipboardData(
        text: [
          if (q.title.trim().isNotEmpty) q.title.trim(),
          if (material > 0) 'Materiais: ${moneyCents(material)}',
          if (labor > 0) 'Mão de obra: ${moneyCents(labor)}',
          'Total: ${moneyCents(q.totalCents)}',
          if (q.showCard)
            'No cartão: até ${s.installments}x de ${moneyCents((s.creditTotal(q.totalCents) / s.installments).ceil())}',
          if (q.deadline.trim().isNotEmpty) 'Prazo: ${q.deadline.trim()}',
          'Validade: ${q.validityDays} dias',
        ].join('\n'),
      ),
    );
    if (mounted) notify(context, 'Resumo copiado para colar no WhatsApp.');
  }

  Future<void> _export() async {
    final q = quote;
    final client = data.client(q.clientId);
    final gaps = [
      if (q.pending > 0) '${q.pending} item(ns) sem preço ou quantidade',
      if (client == null) 'cliente',
      if (q.title.trim().isEmpty) 'nome do serviço',
      if (q.deadline.trim().isEmpty) 'prazo de execução',
      if (q.of(ItemKind.service).isEmpty) 'mão de obra',
    ];
    if (gaps.isNotEmpty) {
      final ok = await confirm(
        context,
        title: 'Falta preencher',
        message:
            'Este orçamento está sem: ${gaps.join(', ')}. Gerar o PDF mesmo assim?',
        action: 'Gerar assim mesmo',
        destructive: false,
      );
      if (!ok) return;
    }
    setState(() => _busy = true);
    try {
      final bytes = await buildQuotePdf(q, client, data.settings);
      data.quoteDelivered(q);
      await data.flush();
      if (!mounted) return;
      await deliverPdf(
        context,
        bytes,
        fileName(['orcamento', q.number, client?.name ?? ''], 'pdf'),
      );
    } catch (_) {
      if (mounted) {
        notify(
          context,
          'Não consegui gerar o PDF. O orçamento continua salvo; tente de novo.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // -------------------------------------------------------------------- tela

  Widget _field(
    String label,
    String value,
    ValueChanged<String> save, {
    int lines = 1,
    int max = 200,
    String? helper,
    TextInputType? keyboard,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      key: ValueKey('quote-${quote.id}-${data.epoch}-$label'),
      initialValue: value,
      minLines: 1,
      maxLines: lines,
      maxLength: max,
      keyboardType:
          keyboard ??
          (lines > 1 ? TextInputType.multiline : TextInputType.text),
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        counterText: '',
      ),
      onChanged: (v) {
        save(v);
        data.save();
      },
    ),
  );

  Widget _line(QuoteLine l) => InkWell(
    key: ValueKey('line-${l.id}'),
    borderRadius: BorderRadius.circular(8),
    onTap: () => _edit(line: l),
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: line, width: .6)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  '${quantityPt(l.quantity)} ${l.unit} x ${l.priceCents == 0 ? 'preço a definir' : moneyCents(l.priceCents)}',
                  style: TextStyle(
                    color: l.pending ? yellow : muted,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            l.pending ? 'Completar' : moneyCents(l.totalCents),
            style: TextStyle(
              fontFamily: displayFont,
              fontWeight: FontWeight.w700,
              color: l.pending ? yellow : ink,
            ),
          ),
          IconButton(
            key: ValueKey('remove-${l.id}'),
            tooltip: 'Tirar do orçamento',
            onPressed: () => _remove(l),
            icon: const Icon(Icons.close, size: 19, color: muted),
          ),
        ],
      ),
    ),
  );

  Widget _group(Quote q, ItemKind kind, IconData icon, String title) {
    final lines = q.of(kind).toList();
    return TechPanel(
      title: title,
      icon: icon,
      trailing: Text(
        moneyCents(q.sum(kind)),
        style: const TextStyle(
          fontFamily: displayFont,
          fontWeight: FontWeight.w700,
          fontSize: 16,
        ),
      ),
      children: [
        if (lines.isEmpty)
          Text(
            kind == ItemKind.material
                ? 'Nenhum material ainda.'
                : 'Falta a mão de obra.',
            style: const TextStyle(color: muted),
          ),
        for (final l in lines) _line(l),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          key: ValueKey('add-${kind.name}'),
          onPressed: () => _edit(kind: kind),
          icon: const Icon(Icons.add, size: 19),
          label: Text('Adicionar ${kind.label.toLowerCase()}'),
        ),
        TextButton.icon(
          key: ValueKey('pick-${kind.name}'),
          onPressed: () => _pick(kind),
          icon: const Icon(Icons.checklist, size: 19),
          label: const Text('Escolher do cadastro'),
        ),
      ],
    );
  }

  Widget _payment(Quote q) {
    final s = data.settings, total = q.totalCents;
    final credit = s.creditTotal(total);
    String rate(double v) => v == 0 ? '' : ' (+${quantityPt(v)}%)';
    return TechPanel(
      title: 'Pagamento',
      icon: Icons.credit_card,
      trailing: IconButton(
        tooltip: 'Mudar taxas e condições',
        onPressed: widget.onSettings,
        icon: const Icon(Icons.tune, color: blue),
      ),
      children: [
        ValueRow('Pix ou dinheiro', moneyCents(total)),
        if (q.showCard) ...[
          ValueRow('Débito${rate(s.debit)}', moneyCents(s.debitTotal(total))),
          ValueRow('Crédito${rate(s.credit)}', moneyCents(credit)),
          ValueRow(
            'Parcelas',
            '${s.installments}x de ${moneyCents((credit / s.installments).ceil())}',
          ),
        ],
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Oferecer cartão neste orçamento'),
          value: q.showCard,
          onChanged: (v) {
            q.showCard = v;
            data.touch();
          },
        ),
      ],
    );
  }

  /// Campo numérico opcional: vazio volta a ser "não informado".
  Widget _amount<T extends num>(
    String key,
    String label,
    String value,
    T? Function(String) parse,
    ValueChanged<T?> save, {
    String? helper,
  }) => TextFormField(
    key: ValueKey('quote-${quote.id}-${data.epoch}-$key'),
    initialValue: value,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    autovalidateMode: AutovalidateMode.onUserInteraction,
    decoration: InputDecoration(
      labelText: label,
      helperText: helper,
      helperMaxLines: 2,
    ),
    validator: (v) =>
        v!.trim().isNotEmpty && parse(v) == null ? 'Confira o valor.' : null,
    onChanged: (v) {
      final n = v.trim().isEmpty ? null : parse(v);
      if (n == null && v.trim().isNotEmpty) return;
      save(n);
      data.touch();
    },
  );

  Widget _internal(Quote q) {
    final s = data.settings, total = q.totalCents;
    final missing = q.materialsWithoutCost;
    final margin = q.marginCents;
    final travel = (q.sum(ItemKind.service) * Settings.travelPercent / 100)
        .round();
    final net = q.showCard ? s.creditNet(total) : null;
    return TechPanel(
      title: 'Só para você',
      icon: Icons.lock_outline,
      accent: violet,
      children: [
        ValueRow('Cobrado do cliente', moneyCents(total)),
        ValueRow('Custo dos itens', moneyCents(-q.knownCostCents)),
        ValueRow('Outros custos', moneyCents(-q.otherCostsCents)),
        const Divider(),
        ValueRow(
          missing > 0 ? 'Sobra (incompleta)' : 'Sobra estimada',
          moneyCents(margin),
          strong: true,
          color: margin < 0
              ? danger
              : missing > 0
              ? yellow
              : green,
        ),
        if (missing > 0)
          Notice(
            missing == 1
                ? 'Falta o custo de 1 material. A sobra real é menor que essa.'
                : 'Falta o custo de $missing materiais. A sobra real é menor que essa.',
          ),
        if (net != null && net < total)
          Notice(
            'Se o cliente pagar no crédito, entram ${moneyCents(net)} na sua conta: ${moneyCents(total - net)} a menos que no Pix. Para empatar, o acréscimo precisa ser de ${numberPt((1 / (1 - s.realCreditFee! / 100) - 1) * 100)}%.',
          ),
        const SizedBox(height: 12),
        TextFormField(
          key: ValueKey('quote-${q.id}-${data.epoch}-other-costs'),
          initialValue: q.otherCostsCents == 0
              ? ''
              : numberPt(q.otherCostsCents / 100),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autovalidateMode: AutovalidateMode.onUserInteraction,
          decoration: InputDecoration(
            labelText: 'Outros custos (R\$)',
            helperText: [
              'Combustível, ajudante, parceiro técnico.',
              if (travel > 0)
                'Pela sua regra de ${Settings.travelPercent}%, o deslocamento seria ${moneyCents(travel)}.',
            ].join(' '),
          ),
          validator: (v) => v!.trim().isNotEmpty && parseCents(v) == null
              ? 'Confira o valor.'
              : null,
          onChanged: (v) {
            final cents = v.trim().isEmpty ? 0 : parseCents(v);
            if (cents == null) return;
            q.otherCostsCents = cents;
            data.touch();
          },
        ),
        const SizedBox(height: 16),
        const Text(
          'Depois do serviço',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        FieldGrid(
          children: [
            _amount(
              'real-cost',
              'Gasto real, tudo somado (R\$)',
              q.realCostCents == null ? '' : numberPt(q.realCostCents! / 100),
              parseCents,
              (v) => q.realCostCents = v,
              helper: 'Material, combustível, ajudante e o que mais saiu.',
            ),
            _amount(
              'real-hours',
              'Horas trabalhadas',
              q.realHours == null ? '' : quantityPt(q.realHours!),
              (v) {
                final n = parseDecimal(v);
                return n == null || n <= 0 || n > 2000 ? null : n;
              },
              (v) => q.realHours = v,
              helper: 'Conte também visita e deslocamento.',
            ),
          ],
        ),
        if (q.realMarginCents != null) ...[
          const SizedBox(height: 6),
          ValueRow(
            'Sobra real',
            moneyCents(q.realMarginCents!),
            strong: true,
            color: q.realMarginCents! < 0 ? danger : green,
          ),
        ],
        if (q.realHourCents != null)
          ValueRow('Por hora trabalhada', moneyCents(q.realHourCents!)),
        const SizedBox(height: 10),
        const Text(
          'Nada desta parte sai no PDF. A sobra é antes de imposto e do valor das suas horas.',
          style: TextStyle(color: muted, fontSize: 13, height: 1.35),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final q = quote;
        return ListView(
          key: const PageStorageKey('budget-scroll'),
          padding: const EdgeInsets.all(16),
          children: [
            TechHeader(
              icon: Icons.receipt_long_outlined,
              label: 'Orçamento ${q.number} · ${datePt(q.date)}',
              title: moneyCents(q.totalCents),
              subtitle: q.pending > 0
                  ? 'Total parcial: ${q.pending} ${q.pending == 1 ? 'item precisa' : 'itens precisam'} de preço ou quantidade.'
                  : q.lines.isEmpty
                  ? 'Comece pelo cliente e escolha os itens do serviço.'
                  : '${q.lines.length} ${q.lines.length == 1 ? 'item' : 'itens'}',
              children: [
                ClientTile(
                  data: data,
                  clientId: q.clientId,
                  onChanged: (id) {
                    q.clientId = id;
                    data.touch();
                  },
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  key: const ValueKey('pick-item'),
                  onPressed: _pick,
                  icon: const Icon(Icons.checklist),
                  label: const Text('Escolher itens'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('add-item'),
                  onPressed: () => _edit(),
                  icon: const Icon(Icons.add),
                  label: const Text('Lançar item novo'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    children: [
                      TextButton.icon(
                        key: const ValueKey('new-quote'),
                        onPressed: q.isBlank ? null : () => data.newQuote(),
                        icon: const Icon(Icons.note_add_outlined, size: 19),
                        label: const Text('Novo'),
                      ),
                      TextButton.icon(
                        key: const ValueKey('open-quotes'),
                        onPressed: _open,
                        icon: const Icon(Icons.folder_open, size: 19),
                        label: Text('Salvos (${data.savedQuotes.length})'),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  key: const ValueKey('quote-menu'),
                  tooltip: 'Mais opções',
                  onSelected: _menu,
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'import',
                      child: Text('Trazer materiais do cálculo'),
                    ),
                    if (!q.isBlank) ...const [
                      PopupMenuItem(
                        value: 'copy',
                        child: Text('Copiar resumo'),
                      ),
                      PopupMenuItem(
                        value: 'duplicate',
                        child: Text('Duplicar orçamento'),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text('Apagar orçamento'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
            _group(
              q,
              ItemKind.material,
              Icons.inventory_2_outlined,
              'Materiais',
            ),
            _group(
              q,
              ItemKind.service,
              Icons.engineering_outlined,
              'Mão de obra',
            ),
            TechPanel(
              title: 'Dados da proposta',
              icon: Icons.description_outlined,
              children: [
                _field(
                  'Nome do serviço',
                  q.title,
                  (v) => q.title = v,
                  helper: 'Ex.: Instalação de ponto de recarga veicular',
                ),
                _field(
                  'Resumo do que será feito',
                  q.summary,
                  (v) => q.summary = v,
                  lines: 4,
                  max: 800,
                ),
                FieldGrid(
                  children: [
                    _field(
                      'Prazo de execução',
                      q.deadline,
                      (v) => q.deadline = v,
                      helper: 'Ex.: 2 dias após a compra dos materiais',
                    ),
                    _field(
                      'Validade em dias',
                      '${q.validityDays}',
                      (v) {
                        final n = int.tryParse(v.trim());
                        if (n != null && n > 0 && n <= 365) q.validityDays = n;
                      },
                      keyboard: TextInputType.number,
                      max: 3,
                    ),
                  ],
                ),
                _field(
                  'Observações e o que não está incluso',
                  q.notes,
                  (v) => q.notes = v,
                  lines: 8,
                  max: 2500,
                  helper: 'Cada linha vira um tópico no PDF.',
                ),
              ],
            ),
            _payment(q),
            _internal(q),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey('export-quote'),
              onPressed: _busy || q.lines.isEmpty ? null : _export,
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(_busy ? 'Gerando PDF...' : 'Gerar PDF do orçamento'),
            ),
            const SizedBox(height: 12),
          ],
        );
      },
    );
  }
}
