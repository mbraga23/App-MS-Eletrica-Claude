import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../data/models.dart';

/// Peças comuns dos PDFs: barra azul, títulos numerados e rodapé da empresa.
class MsPdf {
  MsPdf(this.settings);
  final Settings settings;
  static final navy = PdfColor.fromHex('#0F172A'),
      blue = PdfColor.fromHex('#0284C7'),
      cyan = PdfColor.fromHex('#38BDF8'),
      gray = PdfColor.fromHex('#475569'),
      rule = PdfColor.fromHex('#CBD5E1'),
      pale = PdfColor.fromHex('#F8FAFC'),
      band = PdfColor.fromHex('#F1F5F9'),
      red = PdfColor.fromHex('#B42318'),
      green = PdfColor.fromHex('#047857');

  static const margin = pw.EdgeInsets.fromLTRB(40, 34, 40, 30);
  pw.TextStyle get body =>
      pw.TextStyle(fontSize: 9, color: navy, lineSpacing: 2);
  pw.TextStyle get small =>
      pw.TextStyle(fontSize: 8, color: gray, lineSpacing: 1.6);
  pw.TextStyle get bold =>
      pw.TextStyle(fontSize: 9, color: navy, fontWeight: pw.FontWeight.bold);

  /// Roboto não tem todos os símbolos; troca só o que faltaria no papel.
  /// Troca símbolos que a fonte do PDF não tem e tira emojis.
  static String clean(String t) => t
      .replaceAll('Ω', 'ohm')
      .replaceAll('≤', '<=')
      .replaceAll('φ', 'phi')
      .replaceAll(_emoji, '')
      .trimRight();
  static final _emoji = RegExp(
    r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}\u{200D}]',
    unicode: true,
  );

  pw.Widget header({
    required String kind,
    required String title,
    required List<String> details,
  }) => pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 10),
    padding: const pw.EdgeInsets.only(bottom: 11),
    decoration: pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: navy, width: 1.6)),
    ),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Container(
          padding: const pw.EdgeInsets.only(left: 8),
          decoration: pw.BoxDecoration(
            border: pw.Border(left: pw.BorderSide(color: blue, width: 3)),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                settings.company.toUpperCase(),
                style: pw.TextStyle(
                  fontSize: 15,
                  color: navy,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(settings.tagline, style: small),
            ],
          ),
        ),
        pw.SizedBox(width: 20),
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                kind,
                style: pw.TextStyle(
                  fontSize: 11,
                  color: blue,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              if (title.trim().isNotEmpty)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 3),
                  child: pw.Text(
                    title.trim(),
                    textAlign: pw.TextAlign.right,
                    style: bold.copyWith(fontSize: 10),
                  ),
                ),
              for (final d in details)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 2.5),
                  child: pw.Text(d, style: small),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  /// Cabeçalho curto das páginas seguintes.
  pw.Widget runningHeader(String text) => pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 12),
    padding: const pw.EdgeInsets.only(bottom: 6),
    decoration: pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: rule, width: .7)),
    ),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(settings.company, style: bold),
        pw.Text(text, style: small),
      ],
    ),
  );

  pw.Widget footer(pw.Context context) => pw.Container(
    margin: const pw.EdgeInsets.only(top: 10),
    padding: const pw.EdgeInsets.only(top: 7),
    decoration: pw.BoxDecoration(
      border: pw.Border(top: pw.BorderSide(color: rule, width: .7)),
    ),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          [
            settings.company,
            settings.city,
          ].where((s) => s.trim().isNotEmpty).join(' · '),
          style: small,
        ),
        pw.Text(
          [
            settings.phone,
            settings.site,
            if (context.pagesCount > 1)
              'página ${context.pageNumber} de ${context.pagesCount}',
          ].where((s) => s.trim().isNotEmpty).join('  |  '),
          style: small,
        ),
      ],
    ),
  );

  pw.Widget section(int number, String title) => pw.Container(
    margin: const pw.EdgeInsets.only(top: 11, bottom: 5),
    padding: const pw.EdgeInsets.only(bottom: 4),
    decoration: pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: rule, width: .8)),
    ),
    child: pw.Row(
      children: [
        pw.Text(
          '${number.toString().padLeft(2, '0')} ',
          style: pw.TextStyle(
            fontSize: 10.5,
            color: blue,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.Text(
          title.toUpperCase(),
          style: pw.TextStyle(
            fontSize: 10.5,
            color: navy,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
      ],
    ),
  );

  pw.Widget bullet(String text) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 3),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Container(
          width: 3,
          height: 3,
          margin: const pw.EdgeInsets.only(top: 4, left: 4, right: 7),
          decoration: pw.BoxDecoration(color: blue, shape: pw.BoxShape.circle),
        ),
        pw.Expanded(child: pw.Text(clean(text), style: body)),
      ],
    ),
  );

  pw.Widget signature(String label) => pw.Expanded(
    child: pw.Column(
      children: [
        pw.Container(height: .8, color: gray),
        pw.SizedBox(height: 4),
        pw.Text(label, style: small, textAlign: pw.TextAlign.center),
      ],
    ),
  );
}
