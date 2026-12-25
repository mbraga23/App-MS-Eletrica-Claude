import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'download.dart';

const pdfMime = 'application/pdf';

/// Nome de arquivo sem acento nem símbolo que o celular recuse.
String fileName(List<String> parts, String extension) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüçñ', to = 'aaaaaeeeeiiiiooooouuuucn';
  var text = parts.where((s) => s.trim().isNotEmpty).join('-').toLowerCase();
  for (var i = 0; i < from.length; i++) {
    text = text.replaceAll(from[i], to[i]);
  }
  text = text
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  if (text.length > 80) text = text.substring(0, 80);
  return '$text.$extension';
}

/// No navegador baixa o arquivo; no celular mostra antes de compartilhar.
Future<void> deliverPdf(
  BuildContext context,
  Uint8List bytes,
  String name,
) async {
  if (kIsWeb) return download(bytes, name, pdfMime);
  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Conferir PDF')),
        body: PdfPreview(
          build: (_) async => bytes,
          pdfFileName: name,
          canChangePageFormat: false,
          canChangeOrientation: false,
          canDebug: false,
        ),
      ),
    ),
  );
}
