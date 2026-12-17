// Padrão do app (igual Controle Total): o texto e o PDF dos relatórios abrem
// PRIMEIRO a prévia em tela cheia — o texto colorido (com emojis) e o PDF —
// e só lá a pessoa manda, salva ou compartilha.
import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';

import '../screens/report_preview_screen.dart';
import '../services/compartilhar_item_service.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Prévia do TEXTO (Retornar no topo · Copiar · WhatsApp · Compartilhar · PDF).
Future<void> relatorioAbrirPreviaTexto(
  BuildContext context, {
  required String titulo,
  required String texto,
  String? assunto,
  Color? cor,
  Future<void> Function()? onPdf,
}) =>
    CompartilharItem.abrirPrevia(
      context,
      titulo: trv(titulo),
      texto: trv(texto),
      assunto: assunto,
      cor: cor,
      icone: Icons.insert_chart_outlined_rounded,
      onPdf: onPdf,
    );

/// Prévia do PDF em tela cheia (tela de prévia de relatórios do app).
Future<void> relatorioAbrirPreviaPdf(
  BuildContext context, {
  required Uint8List bytes,
  required String nomeArquivo,
}) =>
    Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => ReportPreviewScreen(bytes: bytes, filename: nomeArquivo),
    ));
