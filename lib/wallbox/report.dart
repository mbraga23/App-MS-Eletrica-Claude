import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../data/models.dart';
import '../export/ms_pdf.dart';
import '../export/theme.dart';
import 'model.dart';

/// Ficha da conferência. O que não foi preenchido ou medido aparece como tal.
Future<Uint8List> inspectionPdf(
  Inspection w,
  Client? client,
  Settings settings, [
  List<(Photo, Uint8List)> photos = const [],
]) async {
  final ms = MsPdf(settings);
  final doc = pw.Document(
    title: 'Conferência de wallbox',
    author: settings.company,
    creator: 'EletroDimensiona MS',
  );
  var number = 0;
  final tone = w.blocked
      ? MsPdf.red
      : w.complete
      ? MsPdf.green
      : PdfColor.fromHex('#92400E');

  pw.Widget row(
    String key,
    String value, {
    PdfColor? color,
    String note = '',
  }) => pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
    decoration: pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: MsPdf.rule, width: .5)),
    ),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          flex: 11,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(MsPdf.clean(key), style: ms.body),
              if (note.isNotEmpty) pw.Text(MsPdf.clean(note), style: ms.small),
            ],
          ),
        ),
        pw.SizedBox(width: 10),
        pw.Expanded(
          flex: 9,
          child: pw.Text(
            value.trim().isEmpty ? 'Não informado' : MsPdf.clean(value.trim()),
            textAlign: pw.TextAlign.right,
            style: ms.bold.copyWith(color: color),
          ),
        ),
      ],
    ),
  );

  String field(Input k) {
    final value = w.value(k);
    if (value == null) return '';
    return '${w.fields[k]!.trim()} ${k.unit}'.trim();
  }

  final images = [for (final p in photos) (p.$1, pw.MemoryImage(p.$2))];

  doc.addPage(
    pw.MultiPage(
      pageTheme: pw.PageTheme(
        pageFormat: PdfPageFormat.a4,
        theme: await pdfTheme(),
        margin: MsPdf.margin,
      ),
      maxPages: 80,
      header: (context) => context.pageNumber == 1
          ? ms.header(
              kind: 'CONFERÊNCIA DE WALLBOX',
              title: w.model,
              details: [datePt(w.date)],
            )
          : ms.runningHeader('Conferência de wallbox · ${datePt(w.date)}'),
      footer: ms.footer,
      build: (context) => [
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.fromLTRB(10, 9, 10, 9),
          decoration: pw.BoxDecoration(
            color: MsPdf.pale,
            border: pw.Border(left: pw.BorderSide(color: tone, width: 3)),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                w.summary.toUpperCase(),
                style: ms.bold.copyWith(fontSize: 13, color: tone),
              ),
              pw.SizedBox(height: 4),
              pw.Text(warning, style: ms.small),
            ],
          ),
        ),
        if (w.alerts.isNotEmpty) ...[
          ms.section(++number, 'O que precisa ser corrigido'),
          for (final a in w.alerts) ms.bullet(a),
        ],
        ms.section(++number, 'Identificação'),
        row('Cliente', client?.name ?? ''),
        if (client != null && client.place.isNotEmpty)
          row('Local', client.place),
        row('Carregador', w.model),
        if (w.serial.isNotEmpty) row('Número de série', w.serial),
        if (w.vehicle.isNotEmpty) row('Veículo', w.vehicle),
        if (w.uc.isNotEmpty) row('Unidade consumidora', w.uc),
        if (w.protocol.isNotEmpty)
          row('Protocolo na distribuidora', w.protocol),
        row('Responsável pela conferência', w.technician),
        if (w.reference.isNotEmpty) row('Referência técnica', w.reference),
        ms.section(++number, 'Circuito de recarga'),
        row('Ligação', w.connection?.label ?? ''),
        for (final k in [
          Input.voltage,
          Input.power,
          Input.plate,
          Input.available,
          Input.breaker,
          Input.length,
        ])
          row(k.label, field(k)),
        row('Cabo', w.cable),
        row('Temperatura ambiente', '${w.temperature} °C'),
        row('Circuitos no mesmo eletroduto', '${w.grouping}'),
        for (final k in [Input.base, Input.temp, Input.group])
          if (w.value(k) != null) row(k.label, field(k)),
        row(
          'DR do ponto',
          [
            w.residual?.label ?? '',
            field(Input.residual),
          ].where((s) => s.isNotEmpty).join(', '),
        ),
        row(
          'DPS na instalação',
          w.surge == null
              ? ''
              : w.surge!
              ? 'Sim'
              : 'Não',
        ),
        ms.section(++number, 'Resultado dos cálculos'),
        for (final e in w.readings.entries) row(e.key, e.value),
        row('Limite de queda considerado', field(Input.limit)),
        for (final a in w.advice)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 5),
            child: ms.bullet(a),
          ),
        ms.section(++number, 'Conferência em campo'),
        for (var i = 0; i < items.length; i++)
          row(
            items[i],
            w.checks[i].label,
            color: switch (w.checks[i]) {
              CheckState.reviewed => MsPdf.green,
              CheckState.fix => MsPdf.red,
              _ => MsPdf.gray,
            },
          ),
        ms.section(++number, 'Ensaios e medições'),
        if (w.instrument.isNotEmpty) row('Instrumento usado', w.instrument),
        for (final t in FieldTest.values)
          row(
            t.label,
            w.tests[t]!.state == TestState.notDone
                ? TestState.notDone.label
                : [
                    if (w.tests[t]!.value.trim().isEmpty)
                      'sem valor anotado'
                    else
                      '${w.tests[t]!.value.trim()} ${t.unit}'.trim(),
                    w.failed(t) ? TestState.fail.label : TestState.pass.label,
                  ].join(' · '),
            note: t == FieldTest.insulation ? t.hint : '',
            color: w.tests[t]!.state == TestState.notDone
                ? MsPdf.gray
                : w.failed(t)
                ? MsPdf.red
                : MsPdf.green,
          ),
        if (w.notes.trim().isNotEmpty) ...[
          ms.section(++number, 'Observações'),
          for (final p in w.notes.split('\n'))
            if (p.trim().isNotEmpty) ms.bullet(p.trim()),
        ],
        if (w.missing.isNotEmpty) ...[
          ms.section(++number, 'O que ficou pendente'),
          pw.Text(MsPdf.clean('${w.missing.join('; ')}.'), style: ms.body),
        ],
        if (images.isNotEmpty) ...[
          ms.section(++number, 'Fotos'),
          for (var i = 0; i < images.length; i += 2)
            pw.Inseparable(
              child: pw.Padding(
                padding: const pw.EdgeInsets.only(top: 6),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    for (var j = i; j < i + 2; j++) ...[
                      if (j > i) pw.SizedBox(width: 12),
                      pw.Expanded(
                        child: j >= images.length
                            ? pw.SizedBox()
                            : pw.Column(
                                children: [
                                  pw.Container(
                                    height: 210,
                                    alignment: pw.Alignment.center,
                                    color: MsPdf.pale,
                                    child: pw.Image(
                                      images[j].$2,
                                      fit: pw.BoxFit.contain,
                                    ),
                                  ),
                                  pw.SizedBox(height: 4),
                                  pw.Text(
                                    [
                                      'Foto ${j + 1}',
                                      if (images[j].$1.caption
                                          .trim()
                                          .isNotEmpty)
                                        images[j].$1.caption.trim(),
                                    ].join('. '),
                                    style: ms.small,
                                    textAlign: pw.TextAlign.center,
                                  ),
                                ],
                              ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
        ms.section(++number, 'Como foi calculado'),
        pw.Text(MsPdf.clean(formulas), style: ms.small),
        pw.SizedBox(height: 4),
        pw.Text(MsPdf.clean(assumptions), style: ms.small),
        pw.Inseparable(
          child: pw.Column(
            children: [
              pw.SizedBox(height: 44),
              pw.Row(
                children: [
                  ms.signature(
                    w.technician.trim().isEmpty
                        ? 'Responsável pela conferência'
                        : '${w.technician.trim()} · responsável pela conferência',
                  ),
                  pw.SizedBox(width: 34),
                  ms.signature(
                    client == null
                        ? 'Cliente, ciente do resultado'
                        : '${client.name} · ciente do resultado',
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
  return doc.save();
}
