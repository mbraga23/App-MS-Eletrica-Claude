import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

/// Abre o menu de compartilhar do Android (WhatsApp, Drive, Arquivos...).
Future<void> download(Uint8List bytes, String filename, String mime) async {
  if (mime == 'application/pdf') {
    await Printing.sharePdf(bytes: bytes, filename: filename);
    return;
  }
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$filename');
  await file.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(
    ShareParams(files: [XFile(file.path, mimeType: mime)]),
  );
}
