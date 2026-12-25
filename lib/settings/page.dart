import 'dart:convert';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../budget/items_page.dart';
import '../budget/models.dart';
import '../cloud/panel.dart';
import '../cloud/sync.dart';
import '../data/app_data.dart';
import '../data/models.dart';
import '../export/download.dart';
import '../ui/tech.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.data,
    this.cloud,
    this.onRestored,
  });
  final AppData data;
  final CloudSync? cloud;
  final VoidCallback? onRestored;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  AppData get data => widget.data;
  Settings get s => data.settings;
  bool _busy = false;
  int _version = 0;

  /// Os campos daqui leem sempre os dados atuais: a nuvem pode atualizar.
  bool _onTop() => mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  @override
  void initState() {
    super.initState();
    widget.cloud?.guards.add(_onTop);
  }

  @override
  void dispose() {
    widget.cloud?.guards.remove(_onTop);
    super.dispose();
  }

  Widget _text(
    String label,
    String value,
    ValueChanged<String> save, {
    int lines = 1,
    int max = 160,
  }) => TextFormField(
    key: ValueKey('setting-$_version-${data.epoch}-$label'),
    initialValue: value,
    minLines: 1,
    maxLines: lines,
    maxLength: max,
    decoration: InputDecoration(labelText: label, counterText: ''),
    onChanged: (v) {
      save(v);
      data.save();
    },
  );

  Widget _number(
    String label,
    double? value,
    ValueChanged<double?> save, {
    String? helper,
    double min = 0,
    double max = 99,
    bool optional = false,
    bool whole = false,
  }) {
    double? read(String v) {
      final n = parseDecimal(v);
      return n == null || n < min || n > max || whole && n != n.roundToDouble()
          ? null
          : n;
    }

    return TextFormField(
      key: ValueKey('setting-$_version-${data.epoch}-$label'),
      initialValue: value == null ? '' : quantityPt(value),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      decoration: InputDecoration(labelText: label, helperText: helper),
      validator: (v) => optional && v!.trim().isEmpty || read(v!) != null
          ? null
          : 'Use um número de ${quantityPt(min)} a ${quantityPt(max)}.',
      onChanged: (v) {
        final n = read(v);
        if (n == null && !(optional && v.trim().isEmpty)) return;
        save(n);
        data.touch();
      },
    );
  }

  Future<void> _run(Future<void> Function() action, String failure) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) notify(context, failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _backup() => _run(() async {
    await data.flush();
    final text = await data.exportBackup();
    final now = DateTime.now();
    String two(int n) => '$n'.padLeft(2, '0');
    await download(
      Uint8List.fromList(utf8.encode(text)),
      'backup-ms-${now.year}-${two(now.month)}-${two(now.day)}.json',
      'application/json',
    );
  }, 'Não consegui gerar o backup.');

  Future<void> _restore() => _run(() async {
    final file = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(
          label: 'Backup do app',
          extensions: ['json'],
          mimeTypes: [
            'application/json',
            'text/plain',
            'application/octet-stream',
          ],
        ),
      ],
    );
    if (file == null || !mounted) return;
    final text = utf8.decode(await file.readAsBytes());
    if (!mounted) return;
    final ok = await confirm(
      context,
      title: 'Restaurar este backup?',
      message:
          'Os clientes, itens, orçamentos e conferências que estão agora no app serão trocados pelos do arquivo.${widget.cloud?.signedIn ?? false ? ' A troca vale também para a nuvem e para os outros aparelhos.' : ''}',
      action: 'Restaurar',
    );
    if (!ok) return;
    await data.restoreBackup(text);
    widget.onRestored?.call();
    if (!mounted) return;
    setState(() => _version++);
    notify(context, 'Backup restaurado: ${data.clients.length} clientes.');
  }, 'Este arquivo não é um backup válido do app. Nada foi alterado.');

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ajustes')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListenableBuilder(
          listenable: data,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
            children: [
              if (widget.cloud != null) CloudPanel(cloud: widget.cloud!),
              TechPanel(
                title: 'Preços e cartão',
                icon: Icons.percent,
                children: [
                  FieldGrid(
                    children: [
                      _number(
                        'Acréscimo sobre o material (%)',
                        s.markup,
                        (v) => s.markup = v!,
                        max: 500,
                        helper:
                            'É o padrão. Dá para mudar em cada item, por porcentagem ou preço.',
                      ),
                      _number(
                        'Acréscimo no débito (%)',
                        s.debit,
                        (v) => s.debit = v!,
                      ),
                      _number(
                        'Acréscimo no crédito (%)',
                        s.credit,
                        (v) => s.credit = v!,
                      ),
                      _number(
                        'Parcelas no crédito, até',
                        s.installments.toDouble(),
                        (v) => s.installments = v!.round(),
                        min: 1,
                        max: 24,
                        whole: true,
                      ),
                      _number(
                        'Taxa real da sua maquininha no crédito (%)',
                        s.realCreditFee,
                        (v) => s.realCreditFee = v,
                        optional: true,
                        max: 60,
                        helper:
                            'Opcional. Use a taxa do maior parcelamento e o app avisa quando o acréscimo não cobre.',
                      ),
                      _number(
                        'Validade padrão (dias)',
                        s.validityDays.toDouble(),
                        (v) => s.validityDays = v!.round(),
                        min: 1,
                        max: 365,
                        whole: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(builder: (_) => ItemsPage(data: data)),
                    ),
                    icon: const Icon(Icons.inventory_2_outlined),
                    label: Text('Meus itens (${data.items.length})'),
                  ),
                ],
              ),
              TechPanel(
                title: 'O que sai nos PDFs',
                icon: Icons.picture_as_pdf_outlined,
                children: [
                  FieldGrid(
                    children: [
                      _text('Empresa', s.company, (v) => s.company = v),
                      _text(
                        'Frase da empresa',
                        s.tagline,
                        (v) => s.tagline = v,
                      ),
                      _text('Telefone', s.phone, (v) => s.phone = v),
                      _text('Site', s.site, (v) => s.site = v),
                      _text('Cidade', s.city, (v) => s.city = v),
                      _text(
                        'Responsável',
                        s.responsible,
                        (v) => s.responsible = v,
                      ),
                      _text(
                        'CPF ou CNPJ da empresa',
                        s.document,
                        (v) => s.document = v,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _text(
                    'Pagamento dos materiais',
                    s.materialTerms,
                    (v) => s.materialTerms = v,
                    lines: 2,
                  ),
                  const SizedBox(height: 12),
                  _text(
                    'Pagamento da mão de obra',
                    s.laborTerms,
                    (v) => s.laborTerms = v,
                    lines: 2,
                  ),
                  const SizedBox(height: 12),
                  _text(
                    'Garantia',
                    s.warranty,
                    (v) => s.warranty = v,
                    lines: 5,
                    max: 700,
                  ),
                ],
              ),
              TechPanel(
                title: 'Backup',
                icon: Icons.save_outlined,
                children: [
                  Text(
                    '${widget.cloud == null ? 'Os dados ficam só neste aparelho. Guarde um backup no Drive de tempos em tempos, e use o mesmo arquivo para levar tudo do celular para o PC.' : 'Mesmo com a nuvem, guarde um backup no Drive de tempos em tempos.'} O arquivo tem dados de clientes: não mande para ninguém.',
                    style: const TextStyle(color: muted, height: 1.4),
                  ),
                  const SizedBox(height: 12),
                  FieldGrid(
                    children: [
                      FilledButton.icon(
                        key: const ValueKey('backup-save'),
                        onPressed: _busy ? null : _backup,
                        icon: const Icon(Icons.upload_file),
                        label: const Text('Salvar backup'),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey('backup-restore'),
                        onPressed: _busy ? null : _restore,
                        icon: const Icon(Icons.settings_backup_restore),
                        label: const Text('Restaurar backup'),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
