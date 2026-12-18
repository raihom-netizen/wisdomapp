import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'cursos_acessos_service.dart';
import 'relatorio_service.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Relatório dos ACESSOS dos Cursos — PDF (gráficos + tabelas) e TEXTO para
/// WhatsApp/compartilhar (29/11/2026).
///
/// Texto: só símbolos do plano básico do Unicode (▶ • ✔ ★ ━), sem emoji de
/// 4 bytes — no WhatsApp pela web/Windows esses viravam «�». O envio passa
/// por `WhatsAppLink` (encodeComponent + WhatsApp Web direto).
abstract final class CursosAcessosRelatorio {
  CursosAcessosRelatorio._();

  static final _data = DateFormat('dd/MM/yyyy HH:mm', 'pt_BR');
  static final _dia = DateFormat('dd/MM/yyyy', 'pt_BR');

  static String _pct(double f) => '${(f * 100).round()}%';

  static String _quando(int ms) => ms <= 0
      ? '—'
      : _dia.format(DateTime.fromMillisecondsSinceEpoch(ms));

  // ── TEXTO ──────────────────────────────────────────────────────────────

  static String texto(CursosAcessosDados d, {int maxCursos = 10, int maxUsuarios = 15}) {
    final b = StringBuffer()
      ..writeln('*WISDOMAPP - Acessos dos Cursos*')
      ..writeln('${d.periodoRotulo} · gerado em ${_data.format(d.geradoEm)}')
      ..writeln('━━━━━━━━━━━━')
      ..writeln('• Alunos: *${d.alunos}*')
      ..writeln('• Reproduções: *${d.reproducoes}*')
      ..writeln('• Tempo assistido: *${formatarTempoAcesso(d.tempoSeg)}*')
      ..writeln('• Progresso médio: *${_pct(d.progressoMedio)}*')
      ..writeln('• Cursos concluídos: *${d.concluidos}*')
      ..writeln('━━━━━━━━━━━━')
      ..writeln('*▶ Por curso*');
    for (final c in d.cursos.take(maxCursos)) {
      b.writeln('• ${c.titulo}: ${c.alunos} aluno(s), '
          '${c.reproducoesPeriodo} reprod., '
          '${formatarTempoAcesso(c.tempoPeriodoSeg)}, '
          'progresso ${_pct(c.progressoMedio)}'
          '${c.concluidos > 0 ? ', ✔ ${c.concluidos} concluído(s)' : ''}');
    }
    if (d.cursos.length > maxCursos) {
      b.writeln('… e mais ${d.cursos.length - maxCursos} curso(s).');
    }
    b
      ..writeln('━━━━━━━━━━━━')
      ..writeln('*★ Quem está assistindo*');
    for (final u in d.usuarios.take(maxUsuarios)) {
      b.writeln('• ${u.nome}: ${u.cursos.length} curso(s), '
          '${_pct(u.progressoMedio)}, '
          '${formatarTempoAcesso(u.tempoSeg)}, '
          'último acesso ${_quando(u.ultimoAcessoMs)}');
    }
    if (d.usuarios.length > maxUsuarios) {
      b.writeln('… e mais ${d.usuarios.length - maxUsuarios} aluno(s).');
    }
    if (d.parcial) {
      b.writeln('(Leitura parcial: muitos registros — números aproximados.)');
    }
    return b.toString().trimRight();
  }

  /// Texto de UM aluno (prévia do usuário).
  static String textoUsuario(UsuarioAcesso u) {
    final b = StringBuffer()
      ..writeln('*${u.nome}* - Cursos no WISDOMAPP')
      ..writeln('Último acesso: ${_quando(u.ultimoAcessoMs)}')
      ..writeln('Tempo assistido: ${formatarTempoAcesso(u.tempoSeg)}')
      ..writeln('Progresso médio: ${_pct(u.progressoMedio)}')
      ..writeln('━━━━━━━━━━━━');
    for (final c in u.cursos) {
      b.writeln('${c.concluido ? '✔' : '▶'} ${c.titulo}: ${_pct(c.progresso)} '
          '(${c.aulasConcluidas}/${c.aulasTotal} aulas), '
          '${formatarTempoAcesso(c.tempoSeg)}');
    }
    return b.toString().trimRight();
  }

  // ── PDF ────────────────────────────────────────────────────────────────

  static const _azul = PdfColor.fromInt(0xFF0B1F4B);
  static const _azul2 = PdfColor.fromInt(0xFF1E5BD6);
  static const _dourado = PdfColor.fromInt(0xFFD4AF37);
  static const _verde = PdfColor.fromInt(0xFF16A34A);
  static const _roxo = PdfColor.fromInt(0xFF7C3AED);
  static const _vermelho = PdfColor.fromInt(0xFFDC2626);
  static const _cinza = PdfColor.fromInt(0xFF64748B);
  static const _linha = PdfColor.fromInt(0xFFE2E8F0);

  static Future<Uint8List> pdf(CursosAcessosDados d) async {
    final theme = await RelatorioService.pdfLatinTheme();
    final logo = await RelatorioService.loadPdfLogoBytesOnce();
    final doc = pw.Document(theme: theme, title: tr('Acessos dos Cursos'));

    pw.Widget kpi(String rotulo, String valor, PdfColor cor) => pw.Expanded(
          child: pw.Container(
            margin: const pw.EdgeInsets.symmetric(horizontal: 3),
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              color: PdfColors.white,
              borderRadius: pw.BorderRadius.circular(8),
              border: pw.Border(left: pw.BorderSide(color: cor, width: 4)),
              boxShadow: const [
                pw.BoxShadow(color: PdfColors.grey300, blurRadius: 2),
              ],
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(trv(rotulo),
                    style: const pw.TextStyle(fontSize: 8, color: _cinza)),
                pw.SizedBox(height: 3),
                pw.Text(trv(valor),
                    style: pw.TextStyle(
                        fontSize: 14, fontWeight: pw.FontWeight.bold, color: cor)),
              ],
            ),
          ),
        );

    // Gráfico de colunas por dia (desenhado com caixas: leve e sem depender
    // do motor de gráficos do pacote).
    pw.Widget graficoDias() {
      final dias = d.porDia.length > 31
          ? d.porDia.sublist(d.porDia.length - 31)
          : d.porDia;
      if (dias.isEmpty) {
        return pw.Text(tr('Sem reproduções no período.'),
            style: const pw.TextStyle(fontSize: 9, color: _cinza));
      }
      final maxV = dias.map((e) => e.reproducoes).fold<int>(1, (a, b) => a > b ? a : b);
      return pw.Container(
        height: 110,
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            for (final e in dias)
              pw.Expanded(
                child: pw.Column(
                  mainAxisAlignment: pw.MainAxisAlignment.end,
                  children: [
                    if (e.reproducoes > 0)
                      pw.Text(trv('${e.reproducoes}'),
                          style: const pw.TextStyle(fontSize: 5.5, color: _cinza)),
                    pw.Container(
                      height: 80.0 * e.reproducoes / maxV + 1,
                      margin: const pw.EdgeInsets.symmetric(horizontal: 1),
                      decoration: const pw.BoxDecoration(
                        gradient: pw.LinearGradient(
                          begin: pw.Alignment.bottomCenter,
                          end: pw.Alignment.topCenter,
                          colors: [_azul, _azul2],
                        ),
                        borderRadius: pw.BorderRadius.vertical(
                            top: pw.Radius.circular(2)),
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(trv(e.dia.length >= 10 ? e.dia.substring(8, 10) : e.dia),
                        style: const pw.TextStyle(fontSize: 5.5, color: _cinza)),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    pw.Widget barrasCursos() {
      final top = d.cursos.take(10).toList();
      if (top.isEmpty) return pw.SizedBox();
      final maxA = top.map((c) => c.alunos).fold<int>(1, (a, b) => a > b ? a : b);
      return pw.Column(children: [
        for (final c in top)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
            child: pw.Row(children: [
              pw.SizedBox(
                width: 150,
                child: pw.Text(trv(c.titulo),
                    maxLines: 1,
                    overflow: pw.TextOverflow.clip,
                    style: const pw.TextStyle(fontSize: 8)),
              ),
              pw.Expanded(
                child: pw.Container(
                  height: 9,
                  decoration: pw.BoxDecoration(
                      color: _linha, borderRadius: pw.BorderRadius.circular(4)),
                  child: pw.Row(children: [
                    pw.Expanded(
                      flex: (1000 * c.alunos / maxA).round().clamp(1, 1000),
                      child: pw.Container(
                        decoration: pw.BoxDecoration(
                          gradient: const pw.LinearGradient(colors: [_roxo, _azul2]),
                          borderRadius: pw.BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    if ((1000 * c.alunos / maxA).round() < 1000)
                      pw.Expanded(
                        flex: 1000 - (1000 * c.alunos / maxA).round().clamp(1, 1000),
                        child: pw.SizedBox(),
                      ),
                  ]),
                ),
              ),
              pw.SizedBox(
                width: 60,
                child: pw.Text(trv('  ${c.alunos} aluno(s)'),
                    style: const pw.TextStyle(fontSize: 7.5, color: _cinza)),
              ),
            ]),
          ),
      ]);
    }

    pw.Widget titulo(String t, PdfColor cor) => pw.Container(
          margin: const pw.EdgeInsets.only(top: 12, bottom: 6),
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: pw.BoxDecoration(
            gradient: pw.LinearGradient(colors: [cor, _azul]),
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Text(trv(t),
              style: pw.TextStyle(
                  color: PdfColors.white, fontSize: 10, fontWeight: pw.FontWeight.bold)),
        );

    final cabecalhoTabela =
        pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white);
    const celula = pw.TextStyle(fontSize: 7.5);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(28, 26, 28, 26),
        header: (ctx) => pw.Container(
          padding: const pw.EdgeInsets.all(10),
          margin: const pw.EdgeInsets.only(bottom: 8),
          decoration: pw.BoxDecoration(
            gradient: const pw.LinearGradient(colors: [_azul, _azul2]),
            borderRadius: pw.BorderRadius.circular(10),
            border: pw.Border.all(color: _dourado, width: 0.8),
          ),
          child: pw.Row(children: [
            if (logo != null)
              pw.Container(
                width: 28,
                height: 28,
                margin: const pw.EdgeInsets.only(right: 8),
                child: pw.Image(pw.MemoryImage(logo)),
              ),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(tr('Acessos dos Cursos'),
                      style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 14,
                          fontWeight: pw.FontWeight.bold)),
                  pw.Text(trv('${d.periodoRotulo} · gerado em ${_data.format(d.geradoEm)}'),
                      style: const pw.TextStyle(color: _dourado, fontSize: 8)),
                ],
              ),
            ),
            pw.Text(tr('WISDOMAPP'),
                style: pw.TextStyle(
                    color: _dourado, fontSize: 10, fontWeight: pw.FontWeight.bold)),
          ]),
        ),
        footer: (ctx) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(trv('Página ${ctx.pageNumber} de ${ctx.pagesCount}'),
              style: const pw.TextStyle(fontSize: 7, color: _cinza)),
        ),
        build: (ctx) => [
          pw.Row(children: [
            kpi('Alunos', '${d.alunos}', _azul2),
            kpi('Reproduções', '${d.reproducoes}', _vermelho),
            kpi('Tempo assistido', formatarTempoAcesso(d.tempoSeg), _roxo),
            kpi('Progresso médio', _pct(d.progressoMedio), _verde),
            kpi('Concluídos', '${d.concluidos}', _dourado),
          ]),
          titulo('Reproduções por dia', _azul2),
          graficoDias(),
          titulo('Alunos por curso', _roxo),
          barrasCursos(),
          titulo('Cursos', _vermelho),
          pw.TableHelper.fromTextArray(
            headerDecoration: const pw.BoxDecoration(color: _azul),
            headerStyle: cabecalhoTabela,
            cellStyle: celula,
            oddRowDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF1F5F9)),
            cellAlignments: {
              for (var i = 1; i <= 5; i++) i: pw.Alignment.centerRight,
            },
            headers: ['Curso', 'Alunos', 'Reprod.', 'Tempo', 'Progresso', 'Concluídos'].map(tr).toList(),
            data: [
              for (final c in d.cursos)
                [
                  c.titulo,
                  '${c.alunos}',
                  '${c.reproducoesPeriodo}',
                  formatarTempoAcesso(c.tempoPeriodoSeg),
                  _pct(c.progressoMedio),
                  '${c.concluidos}',
                ],
            ],
          ),
          titulo('Alunos', _verde),
          pw.TableHelper.fromTextArray(
            headerDecoration: const pw.BoxDecoration(color: _azul),
            headerStyle: cabecalhoTabela,
            cellStyle: celula,
            oddRowDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF1F5F9)),
            cellAlignments: {
              for (var i = 2; i <= 5; i++) i: pw.Alignment.centerRight,
            },
            headers: ['Aluno', 'E-mail', 'Cursos', 'Progresso', 'Tempo', 'Último acesso'].map(tr).toList(),
            data: [
              for (final u in d.usuarios)
                [
                  u.nome,
                  u.email,
                  '${u.cursos.length}',
                  _pct(u.progressoMedio),
                  formatarTempoAcesso(u.tempoSeg),
                  _quando(u.ultimoAcessoMs),
                ],
            ],
          ),
          if (d.parcial)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 8),
              child: pw.Text(
                tr('Leitura parcial (muitos registros): números aproximados.'),
                style: const pw.TextStyle(fontSize: 7.5, color: _cinza),
              ),
            ),
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 8),
            child: pw.Text(
              trv('Tempo assistido é registrado desde 29/11/2026; antes disso, '
              'usa-se a posição do vídeo como estimativa.'),
              style: const pw.TextStyle(fontSize: 7, color: _cinza),
            ),
          ),
        ],
      ),
    );
    return Uint8List.fromList(await doc.save());
  }
}
