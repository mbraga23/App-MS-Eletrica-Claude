import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../data/models.dart';
import '../export/ms_pdf.dart';
import '../export/theme.dart';
import 'models.dart';

/// Proposta no modelo que a MS já entrega. Só usa preço de venda: custo, lucro
/// e anotações internas não chegam aqui.
Future<Uint8List> buildQuotePdf(
  Quote quote,
  Client? client,
  Settings settings,
) async {
  final ms = MsPdf(settings);
  final materials = quote.of(ItemKind.material).toList();
  final services = quote.of(ItemKind.service).toList();
  final doc = pw.Document(
    title: 'Orçamento ${quote.number}',
    author: settings.company,
    creator: 'EletroDimensiona MS',
    subject: 'Orçamento de serviço',
  );
  final until = quote.date.add(Duration(days: quote.validityDays));
  final total = quote.totalCents;
  final materialTotal = quote.sum(ItemKind.material),
      serviceTotal = quote.sum(ItemKind.service);
  var number = 0;

  pw.Widget cell(
    String text, {
    pw.TextAlign align = pw.TextAlign.left,
    pw.TextStyle? style,
    String note = '',
  }) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4.2),
    child: pw.Column(
      crossAxisAlignment: align == pw.TextAlign.right
          ? pw.CrossAxisAlignment.end
          : align == pw.TextAlign.center
          ? pw.CrossAxisAlignment.center
          : pw.CrossAxisAlignment.start,
      children: [
        pw.Text(MsPdf.clean(text), textAlign: align, style: style ?? ms.body),
        if (note.trim().isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 2),
            child: pw.Text(MsPdf.clean(note.trim()), style: ms.small),
          ),
      ],
    ),
  );

  pw.Widget table(List<QuoteLine> lines, String subtotalLabel, int subtotal) {
    final head = pw.TextStyle(
      fontSize: 8,
      color: PdfColors.white,
      fontWeight: pw.FontWeight.bold,
    );
    pw.BoxDecoration row(PdfColor color) => pw.BoxDecoration(
      color: color,
      border: pw.Border(bottom: pw.BorderSide(color: MsPdf.rule, width: .5)),
    );
    return pw.Table(
      columnWidths: const {
        0: pw.FlexColumnWidth(5.6),
        1: pw.FlexColumnWidth(1.4),
        2: pw.FlexColumnWidth(1.9),
        3: pw.FlexColumnWidth(1.9),
      },
      children: [
        pw.TableRow(
          repeat: true,
          decoration: pw.BoxDecoration(color: MsPdf.navy),
          children: [
            cell('ITEM / DESCRIÇÃO', style: head),
            cell('QTD.', style: head, align: pw.TextAlign.center),
            cell('UNITÁRIO', style: head, align: pw.TextAlign.right),
            cell('TOTAL', style: head, align: pw.TextAlign.right),
          ],
        ),
        for (var i = 0; i < lines.length; i++)
          pw.TableRow(
            verticalAlignment: pw.TableCellVerticalAlignment.middle,
            decoration: row(i.isOdd ? MsPdf.pale : PdfColors.white),
            children: [
              cell(lines[i].name, note: lines[i].note),
              cell(
                '${quantityPt(lines[i].quantity)} ${lines[i].unit}',
                align: pw.TextAlign.center,
              ),
              cell(
                lines[i].priceCents == 0
                    ? 'A definir'
                    : moneyCents(lines[i].priceCents),
                align: pw.TextAlign.right,
              ),
              cell(
                lines[i].pending
                    ? 'A definir'
                    : moneyCents(lines[i].totalCents),
                align: pw.TextAlign.right,
                style: ms.bold,
              ),
            ],
          ),
        pw.TableRow(
          decoration: row(MsPdf.band),
          children: [
            cell(subtotalLabel, style: ms.bold),
            pw.SizedBox(),
            pw.SizedBox(),
            cell(
              moneyCents(subtotal),
              style: ms.bold,
              align: pw.TextAlign.right,
            ),
          ],
        ),
      ],
    );
  }

  pw.Widget amount(String label, int cents) => pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
    decoration: pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: MsPdf.rule, width: .5)),
    ),
    child: pw.Row(
      children: [
        pw.Expanded(child: pw.Text(MsPdf.clean(label), style: ms.body)),
        pw.Text(moneyCents(cents), style: ms.bold),
      ],
    ),
  );

  pw.Widget payment() {
    final n = settings.installments;
    final credit = settings.creditTotal(total);
    String extra(double p) => p == 0 ? '' : ' (+${quantityPt(p)}%)';
    pw.TextSpan part(String label, String value) => pw.TextSpan(
      children: [
        pw.TextSpan(text: '$label: ', style: ms.bold),
        pw.TextSpan(text: value),
      ],
    );
    return pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(top: 6),
      padding: const pw.EdgeInsets.fromLTRB(9, 7, 9, 7),
      decoration: pw.BoxDecoration(
        color: MsPdf.pale,
        border: pw.Border(left: pw.BorderSide(color: MsPdf.blue, width: 2.4)),
      ),
      child: pw.RichText(
        text: pw.TextSpan(
          style: ms.body.copyWith(lineSpacing: 4),
          children: [
            part('Pix ou dinheiro', moneyCents(total)),
            if (quote.showCard) ...[
              const pw.TextSpan(text: '   |   '),
              part(
                'Débito${extra(settings.debit)}',
                moneyCents(settings.debitTotal(total)),
              ),
              const pw.TextSpan(text: '\n'),
              part(
                n > 1
                    ? 'Crédito em até ${n}x${extra(settings.credit)}'
                    : 'Crédito à vista${extra(settings.credit)}',
                n > 1
                    ? '${moneyCents(credit)} (até ${n}x de ${moneyCents((credit / n).ceil())})'
                    : moneyCents(credit),
              ),
            ],
          ],
        ),
      ),
    );
  }

  final clientLines = <String>[
    if (client != null) ...[
      if (client.document.trim().isNotEmpty)
        'CPF/CNPJ: ${client.document.trim()}',
      if (client.phone.trim().isNotEmpty) client.phone.trim(),
      if (client.email.trim().isNotEmpty) client.email.trim(),
    ],
  ];

  doc.addPage(
    pw.MultiPage(
      pageTheme: pw.PageTheme(
        pageFormat: PdfPageFormat.a4,
        theme: await pdfTheme(),
        margin: MsPdf.margin,
      ),
      maxPages: 60,
      header: (context) => context.pageNumber == 1
          ? ms.header(
              kind: 'ORÇAMENTO DE SERVIÇO',
              title: quote.title,
              details: [
                'Nº ${quote.number}  ·  ${datePt(quote.date)}',
                'Válido até ${datePt(until)}',
              ],
            )
          : ms.runningHeader('Orçamento nº ${quote.number}'),
      footer: ms.footer,
      build: (context) => [
        if (client != null)
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            color: MsPdf.band,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'Cliente: ${client.name.trim()}',
                  style: ms.bold.copyWith(fontSize: 10),
                ),
                if (clientLines.isNotEmpty)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 3),
                    child: pw.Text(clientLines.join('  ·  '), style: ms.small),
                  ),
                if (client.place.isNotEmpty)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 3),
                    child: pw.Text('Local: ${client.place}', style: ms.small),
                  ),
              ],
            ),
          ),
        if (quote.summary.trim().isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 9),
            child: pw.Text(MsPdf.clean(quote.summary.trim()), style: ms.body),
          ),
        if (materials.isNotEmpty) ...[
          ms.section(++number, 'Materiais'),
          table(materials, 'Subtotal dos materiais', materialTotal),
        ],
        if (services.isNotEmpty) ...[
          // Evita o cabeçalho da tabela sozinho no pé da página.
          pw.NewPage(freeSpace: 110),
          ms.section(++number, 'Serviço'),
          if (services.length == 1 && services.first.quantity == 1)
            amount(
              [
                services.first.name,
                if (services.first.note.trim().isNotEmpty)
                  services.first.note.trim(),
              ].join('. '),
              services.first.totalCents,
            )
          else
            table(services, 'Subtotal da mão de obra', serviceTotal),
        ],
        pw.Container(
          margin: const pw.EdgeInsets.only(top: 9),
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          color: MsPdf.navy,
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                quote.pending > 0 ? 'TOTAL PARCIAL' : 'TOTAL DO ORÇAMENTO',
                style: ms.bold.copyWith(color: PdfColors.white, fontSize: 11),
              ),
              pw.Text(
                moneyCents(total),
                style: ms.bold.copyWith(color: MsPdf.cyan, fontSize: 14),
              ),
            ],
          ),
        ),
        pw.Inseparable(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              ms.section(++number, 'Condições de pagamento'),
              if (materials.isNotEmpty &&
                  settings.materialTerms.trim().isNotEmpty)
                amount('${settings.materialTerms.trim()}:', materialTotal),
              if (services.isNotEmpty && settings.laborTerms.trim().isNotEmpty)
                amount('${settings.laborTerms.trim()}:', serviceTotal),
              payment(),
            ],
          ),
        ),
        if (quote.deadline.trim().isNotEmpty ||
            settings.warranty.trim().isNotEmpty) ...[
          ms.section(++number, 'Prazo e garantia'),
          if (quote.deadline.trim().isNotEmpty)
            ms.bullet('Prazo de execução: ${quote.deadline.trim()}'),
          if (settings.warranty.trim().isNotEmpty)
            ms.bullet(settings.warranty.trim()),
        ],
        if (quote.notes.trim().isNotEmpty) ...[
          ms.section(++number, 'Observações'),
          for (final note in quote.notes.split('\n'))
            if (note.trim().isNotEmpty)
              ms.bullet(note.trim().replaceFirst(RegExp(r'^[-•]\s*'), '')),
        ],
        pw.Inseparable(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              ms.section(++number, 'Aceite'),
              pw.Text(
                'Li e aprovo o orçamento nº ${quote.number}, no valor de ${moneyCents(total)}, nas condições acima.',
                style: ms.body,
              ),
              pw.SizedBox(height: 32),
              pw.Row(
                children: [
                  ms.signature(
                    client == null
                        ? 'Cliente'
                        : [
                            client.name.trim(),
                            if (client.document.trim().isNotEmpty)
                              client.document.trim(),
                          ].join(' · '),
                  ),
                  pw.SizedBox(width: 34),
                  ms.signature(
                    [
                      if (settings.responsible.trim().isNotEmpty)
                        settings.responsible.trim(),
                      settings.company,
                      if (settings.document.trim().isNotEmpty)
                        settings.document.trim(),
                    ].join(' · '),
                  ),
                ],
              ),
              pw.SizedBox(height: 14),
              pw.Text('Data: ____/____/________', style: ms.small),
            ],
          ),
        ),
      ],
    ),
  );
  return doc.save();
}
