import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../budget/models.dart' show quantityPt;
import '../client/page.dart';
import '../data/app_data.dart';
import '../data/models.dart';
import '../export/preview.dart';
import '../norm/tables.dart';
import '../ui/tech.dart';
import 'model.dart';
import 'report.dart';

/// Guia Wallbox: a conferência aberta fica editável direto na aba.
class WallboxPage extends StatefulWidget {
  const WallboxPage({super.key, required this.data, required this.onQuote});
  final AppData data;
  final VoidCallback onQuote;
  @override
  State<WallboxPage> createState() => _WallboxPageState();
}

class _WallboxPageState extends State<WallboxPage>
    with AutomaticKeepAliveClientMixin {
  AppData get data => widget.data;
  Inspection get w => data.inspection;
  bool _busy = false;
  @override
  bool get wantKeepAlive => true;

  void _set(VoidCallback change) {
    change();
    data.touch();
  }

  // -------------------------------------------------------------- documentos

  Future<void> _open() async {
    final picked = await showModalBottomSheet<Inspection>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .75,
          child: ListView(
            children: [
              if (data.savedInspections.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(28),
                  child: Text(
                    'Nenhuma conferência salva ainda.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted),
                  ),
                ),
              for (final i in data.savedInspections)
                ListTile(
                  key: ValueKey('open-inspection-${i.id}'),
                  selected: i.id == w.id,
                  title: Text(data.client(i.clientId)?.name ?? 'Sem cliente'),
                  subtitle: Text(
                    [
                      datePt(i.date),
                      if (i.model.isNotEmpty) i.model,
                      i.summary,
                    ].join(' · '),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(context, i),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) data.openInspection(picked);
  }

  Future<void> _delete() async {
    final target = w;
    final ok = await confirm(
      context,
      title: 'Apagar esta conferência?',
      message:
          'Os valores, ensaios e fotos desta conferência serão apagados. O cliente e os orçamentos continuam salvos.',
      action: 'Apagar conferência',
    );
    if (ok) await data.deleteInspection(target);
  }

  void _quote() {
    final i = w;
    final q = data.newQuote(clientId: i.clientId);
    q.title = 'Instalação de ponto de recarga veicular';
    final details = [
      if (i.model.trim().isNotEmpty) 'Carregador ${i.model.trim()}',
      if (i.section != null) 'cabo de ${quantityPt(i.section!)} mm²',
      if (i.value(Input.breaker) != null)
        'disjuntor de ${quantityPt(i.value(Input.breaker)!)} A',
      if (i.value(Input.length) != null)
        'percurso de ${quantityPt(i.value(Input.length)!)} m',
    ];
    if (details.isNotEmpty) q.summary = '${details.join(', ')}.';
    data.touch();
    widget.onQuote();
  }

  Future<void> _report() async {
    final i = w;
    setState(() => _busy = true);
    try {
      final client = data.client(i.clientId);
      final photos = <(Photo, Uint8List)>[];
      for (final p in i.photos) {
        final bytes = await data.photo(p);
        if (bytes != null) photos.add((p, bytes));
      }
      final bytes = await inspectionPdf(i, client, data.settings, photos);
      await data.flush();
      if (!mounted) return;
      await deliverPdf(
        context,
        bytes,
        fileName([
          'conferencia-wallbox',
          client?.name ?? '',
          datePt(i.date),
        ], 'pdf'),
      );
    } catch (_) {
      if (mounted) {
        notify(
          context,
          'Não consegui gerar o PDF. A conferência continua salva; tente de novo.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _photo(ImageSource source) async {
    final target = w;
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 78,
      );
      if (file == null) return;
      await data.addPhoto(target, await file.readAsBytes(), '');
    } catch (_) {
      if (mounted) {
        notify(
          context,
          'Não consegui abrir a foto. Confira a permissão da câmera.',
        );
      }
    }
  }

  // ------------------------------------------------------------------ campos

  Widget _text(
    String label,
    String value,
    ValueChanged<String> save, {
    int lines = 1,
    String? helper,
  }) => TextFormField(
    key: ValueKey('wb-${w.id}-${data.epoch}-$label'),
    initialValue: value,
    minLines: 1,
    maxLines: lines,
    maxLength: lines > 1 ? 2000 : 140,
    textCapitalization: TextCapitalization.sentences,
    decoration: InputDecoration(
      labelText: label,
      helperText: helper,
      counterText: '',
    ),
    onChanged: (v) => _set(() => save(v)),
  );

  Widget _number(Input k, {String? helper}) => TextFormField(
    key: ValueKey('wb-${w.id}-${data.epoch}-${k.name}'),
    initialValue: w.fields[k] ?? '',
    maxLength: 12,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(
      labelText: k.label,
      suffixText: k.unit,
      helperText: helper,
      counterText: '',
      errorText: w.invalid(k)
          ? 'Confira: maior que zero e até ${quantityPt(k.max)}${k.unit.isEmpty ? '' : ' ${k.unit}'}'
          : null,
    ),
    onChanged: (v) => _set(() => w.fields[k] = v),
  );

  Widget _choice<T>(
    String label,
    T? value,
    List<T> options,
    String Function(T) text,
    ValueChanged<T> save,
  ) => DropdownButtonFormField<T>(
    key: ValueKey('wb-${w.id}-${data.epoch}-$label'),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final o in options)
        DropdownMenuItem(
          value: o,
          child: Text(text(o), overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) {
      if (v != null) _set(() => save(v));
    },
  );

  Color get _color => w.blocked
      ? danger
      : w.complete
      ? green
      : yellow;

  Widget _result() => TechPanel(
    key: const ValueKey('wb-results'),
    title: w.summary,
    icon: w.blocked
        ? Icons.block
        : w.complete
        ? Icons.verified_outlined
        : Icons.pending_outlined,
    accent: _color,
    children: [
      for (final e in w.readings.entries)
        ValueRow(e.key, e.value, color: e.value == 'Pendente' ? muted : null),
      for (final a in w.alerts)
        Notice(a, color: danger, icon: Icons.error_outline),
      for (final a in w.advice) Notice(a),
      if (w.missing.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text(
          'Falta: ${w.missing.join(', ')}.',
          style: const TextStyle(color: muted, fontSize: 13, height: 1.4),
        ),
      ],
    ],
  );

  Widget _circuit() {
    final manual = [
      Input.base,
      Input.temp,
      Input.group,
    ].any((k) => (w.fields[k] ?? '').isNotEmpty);
    return TechPanel(
      title: 'Circuito de recarga',
      icon: Icons.bolt,
      children: [
        FieldGrid(
          children: [
            _choice(
              'Ligação',
              w.connection,
              Connection.values,
              (v) => v.label,
              (v) => w.connection = v,
            ),
            _number(
              Input.voltage,
              helper: w.connection == Connection.three ? 'Entre fases' : null,
            ),
            _number(Input.power),
            _number(Input.plate),
            _number(Input.factor),
            _number(
              Input.available,
              helper: 'Na fase mais carregada, já com o consumo da casa',
            ),
            _number(Input.breaker),
            _number(Input.length),
          ],
        ),
        const SizedBox(height: 18),
        const Text(
          'Cabo de cobre',
          style: TextStyle(
            fontFamily: displayFont,
            fontWeight: FontWeight.w700,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'O app busca a capacidade e os fatores nas tabelas da NBR 5410.',
          style: TextStyle(color: muted, fontSize: 13),
        ),
        const SizedBox(height: 10),
        FieldGrid(
          children: [
            _choice<double>(
              'Seção',
              w.section,
              cableSections,
              (v) => '${quantityPt(v)} mm²',
              (v) => w.section = v,
            ),
            _choice(
              'Isolação',
              w.insulation,
              Insulation.values,
              (v) => v.label,
              (v) => w.insulation = v,
            ),
            _choice(
              'Modo de instalação',
              w.method,
              InstallMethod.values,
              (v) => v.label,
              (v) => w.method = v,
            ),
            _choice<int>(
              'Temperatura ambiente',
              w.temperature,
              ambientTemperatures,
              (v) => '$v °C',
              (v) => w.temperature = v,
            ),
            _choice<int>(
              'Circuitos no mesmo eletroduto',
              w.grouping,
              groupingOptions,
              groupingLabel,
              (v) => w.grouping = v,
            ),
            _number(
              Input.limit,
              helper: 'NBR 5410: até 4% no circuito terminal',
            ),
          ],
        ),
        Material(
          color: Colors.transparent,
          child: ExpansionTile(
            key: PageStorageKey('wb-manual-${w.id}'),
            initiallyExpanded: manual,
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 12),
            title: const Text('Digitar valores no lugar das tabelas'),
            subtitle: const Text(
              'Para cabo enterrado, em bandeja ou dado do fabricante.',
              style: TextStyle(color: muted, fontSize: 13),
            ),
            children: [
              const SizedBox(height: 6),
              FieldGrid(
                children: [
                  _number(Input.base),
                  _number(Input.temp),
                  _number(Input.group),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Proteção',
          style: TextStyle(
            fontFamily: displayFont,
            fontWeight: FontWeight.w700,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 10),
        FieldGrid(
          children: [
            _choice(
              'DR do ponto',
              w.residual,
              ResidualDevice.values,
              (v) => v.label,
              (v) => w.residual = v,
            ),
            _number(Input.residual),
            _choice<bool>(
              'DPS na instalação',
              w.surge,
              const [true, false],
              (v) => v ? 'Sim, instalado e conferido' : 'Não tem',
              (v) => w.surge = v,
            ),
          ],
        ),
        Material(
          color: Colors.transparent,
          child: ExpansionTile(
            key: PageStorageKey('wb-formulas-${w.id}'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 12),
            title: const Text('Como o app calcula'),
            children: const [
              Text(
                '$formulas\n\n$assumptions',
                style: TextStyle(color: muted, height: 1.45),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _checklist() => TechPanel(
    title: 'Conferência em campo',
    icon: Icons.fact_check_outlined,
    trailing: Text(
      '${w.reviewed} de ${items.length}',
      style: const TextStyle(color: muted),
    ),
    children: [
      LinearProgressIndicator(
        value: w.reviewed / items.length,
        color: blue,
        backgroundColor: pale,
        borderRadius: BorderRadius.circular(4),
      ),
      const SizedBox(height: 14),
      for (var i = 0; i < items.length; i++) ...[
        Text(items[i], style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 7),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final state in CheckState.values)
              ChoiceChip(
                key: ValueKey('check-$i-${state.name}'),
                showCheckmark: false,
                selectedColor: switch (state) {
                  CheckState.open => yellowTint,
                  CheckState.reviewed => greenTint,
                  CheckState.fix => redTint,
                  CheckState.notApplicable => panelHigh,
                },
                label: Text(state.label),
                selected: w.checks[i] == state,
                onSelected: (_) => _set(() => w.checks[i] = state),
              ),
          ],
        ),
        const SizedBox(height: 16),
      ],
    ],
  );

  Widget _tests() => TechPanel(
    title: 'Ensaios e medições',
    icon: Icons.speed,
    trailing: Text(
      '${w.testsDone} de ${FieldTest.values.length}',
      style: const TextStyle(color: muted),
    ),
    children: [
      const Text(
        'O que não for medido sai no PDF como “não realizado”. Nunca marque conforme sem ter o instrumento na mão.',
        style: TextStyle(color: muted, height: 1.4),
      ),
      const SizedBox(height: 12),
      _text(
        'Instrumento usado',
        w.instrument,
        (v) => w.instrument = v,
        helper: 'Marca, modelo, número de série e calibração, se houver',
      ),
      for (final t in FieldTest.values) _test(t),
    ],
  );

  Widget _test(FieldTest t) {
    final r = w.tests[t]!;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: line, width: .6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t.label, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (t.hint.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                t.hint,
                style: const TextStyle(color: muted, fontSize: 13),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final s in TestState.values)
                ChoiceChip(
                  key: ValueKey('test-${t.name}-${s.name}'),
                  showCheckmark: false,
                  selectedColor: switch (s) {
                    TestState.notDone => panelHigh,
                    TestState.pass => greenTint,
                    TestState.fail => redTint,
                  },
                  label: Text(s.label),
                  selected: r.state == s,
                  onSelected: (_) => _set(() => r.state = s),
                ),
              if (r.state != TestState.notDone)
                SizedBox(
                  width: 170,
                  child: TextFormField(
                    key: ValueKey('test-${w.id}-${data.epoch}-${t.name}-value'),
                    initialValue: r.value,
                    maxLength: 30,
                    keyboardType: t.unit.isEmpty
                        ? TextInputType.text
                        : const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: t.unit.isEmpty ? 'Como foi feito' : 'Medido',
                      suffixText: t.unit,
                      counterText: '',
                    ),
                    onChanged: (v) => _set(() => r.value = v),
                  ),
                ),
            ],
          ),
          if (t == FieldTest.insulation &&
              r.state == TestState.pass &&
              w.failed(t))
            const Notice(
              'Abaixo de 0,5 MΩ não pode ficar como conforme. O app trata como não conforme.',
              color: danger,
            ),
        ],
      ),
    );
  }

  Widget _photos() => TechPanel(
    title: 'Fotos',
    icon: Icons.photo_camera_outlined,
    trailing: Text('${w.photos.length}', style: const TextStyle(color: muted)),
    children: [
      if (w.photos.isEmpty)
        const Text(
          'Quadro aberto, etiqueta do carregador, percurso e instalação pronta. As fotos saem no PDF.',
          style: TextStyle(color: muted, height: 1.4),
        ),
      for (final p in w.photos)
        Padding(
          key: ValueKey('photo-${p.id}'),
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 84,
                  height: 84,
                  child: _Thumbnail(data: data, photo: p),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  key: ValueKey('caption-${p.id}-${data.epoch}'),
                  initialValue: p.caption,
                  maxLength: 120,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Legenda',
                    counterText: '',
                  ),
                  onChanged: (v) {
                    p.caption = v;
                    data.save();
                  },
                ),
              ),
              IconButton(
                tooltip: 'Apagar foto',
                onPressed: () async {
                  final target = w;
                  if (await confirm(
                    context,
                    title: 'Apagar esta foto?',
                    message: 'Ela sai desta conferência.',
                    action: 'Apagar foto',
                  )) {
                    await data.removePhoto(target, p);
                  }
                },
                icon: const Icon(Icons.delete_outline, color: muted),
              ),
            ],
          ),
        ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          if (!kIsWeb)
            OutlinedButton.icon(
              onPressed: () => _photo(ImageSource.camera),
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Tirar foto'),
            ),
          OutlinedButton.icon(
            onPressed: () => _photo(ImageSource.gallery),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Escolher foto'),
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final i = w;
        return SingleChildScrollView(
          key: const PageStorageKey('wallbox-scroll'),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TechHeader(
                icon: Icons.ev_station_outlined,
                label: 'Conferência de wallbox · ${datePt(i.date)}',
                title: i.summary,
                subtitle:
                    '${i.reviewed} de ${items.length} itens conferidos, ${i.testsDone} de ${FieldTest.values.length} ensaios feitos',
                children: [
                  ClientTile(
                    data: data,
                    clientId: i.clientId,
                    onChanged: (id) => _set(() => i.clientId = id),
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
                          key: const ValueKey('new-inspection'),
                          onPressed: i.isBlank
                              ? null
                              : () => data.newInspection(),
                          icon: const Icon(Icons.note_add_outlined, size: 19),
                          label: const Text('Nova'),
                        ),
                        TextButton.icon(
                          key: const ValueKey('open-inspections'),
                          onPressed: _open,
                          icon: const Icon(Icons.folder_open, size: 19),
                          label: Text(
                            'Salvas (${data.savedInspections.length})',
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('delete-inspection'),
                    tooltip: 'Apagar conferência',
                    onPressed: i.isBlank ? null : _delete,
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
              TechPanel(
                title: 'Equipamento e local',
                icon: Icons.badge_outlined,
                children: [
                  FieldGrid(
                    children: [
                      _text(
                        'Marca e modelo do carregador',
                        i.model,
                        (v) => i.model = v,
                      ),
                      _text('Número de série', i.serial, (v) => i.serial = v),
                      _text('Veículo', i.vehicle, (v) => i.vehicle = v),
                      _text(
                        'Responsável pela conferência',
                        i.technician,
                        (v) => i.technician = v,
                      ),
                      _text('Unidade consumidora', i.uc, (v) => i.uc = v),
                      _text(
                        'Protocolo na distribuidora',
                        i.protocol,
                        (v) => i.protocol = v,
                      ),
                      _text(
                        'Referência técnica',
                        i.reference,
                        (v) => i.reference = v,
                        helper: 'Manual, projeto ou fonte de valores digitados',
                      ),
                    ],
                  ),
                ],
              ),
              _circuit(),
              _result(),
              _checklist(),
              _tests(),
              _photos(),
              TechPanel(
                title: 'Observações',
                icon: Icons.notes,
                children: [
                  _text(
                    'O que foi visto e o que precisa ser feito',
                    i.notes,
                    (v) => i.notes = v,
                    lines: 8,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(warning, style: TextStyle(color: muted, height: 1.4)),
              const SizedBox(height: 14),
              FilledButton.icon(
                key: const ValueKey('wb-report'),
                onPressed: _busy || i.isBlank ? null : _report,
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: Text(
                  _busy ? 'Gerando PDF...' : 'Gerar PDF da conferência',
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const ValueKey('wb-quote'),
                onPressed: _quote,
                icon: const Icon(Icons.request_quote_outlined),
                label: const Text('Fazer orçamento desta instalação'),
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }
}

class _Thumbnail extends StatefulWidget {
  const _Thumbnail({required this.data, required this.photo});
  final AppData data;
  final Photo photo;
  @override
  State<_Thumbnail> createState() => _ThumbnailState();
}

class _ThumbnailState extends State<_Thumbnail> {
  late Future<Uint8List?> _bytes = widget.data.photo(widget.photo);

  /// A foto pode chegar da nuvem depois que a tela já abriu.
  @override
  void didUpdateWidget(_Thumbnail old) {
    super.didUpdateWidget(old);
    final asked = _bytes;
    asked.then((bytes) {
      if (bytes == null && mounted && identical(asked, _bytes)) {
        final again = widget.data.photo(widget.photo);
        again.then((b) {
          if (b != null && mounted) setState(() => _bytes = again);
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _bytes,
    builder: (context, snapshot) => snapshot.data == null
        ? const ColoredBox(
            color: pale,
            child: Icon(Icons.image_outlined, color: muted),
          )
        : Image.memory(snapshot.data!, fit: BoxFit.cover, cacheWidth: 260),
  );
}
