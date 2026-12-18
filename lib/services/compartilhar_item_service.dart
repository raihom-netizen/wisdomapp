import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../constants/currency_formats.dart';
import '../constants/date_time_formats.dart';
import '../theme/app_colors.dart';
import '../utils/finance_vencimento.dart';
import '../utils/whatsapp_link.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Compartilhar um item — **sempre com prévia em tela cheia** (padrão
/// Controle Total, adaptado ao WISDOMAPP).
/// ============================================================================
/// Um componente só, com um construtor de texto POR TIPO (financeiro, meta,
/// relatório, genérico). Compartilhar manda dado para FORA do app: nada sai
/// sem a pessoa ver exatamente o texto que vai.
///
/// A prévia é uma tela inteira, colorida, com «Retornar» no topo e, embaixo,
/// Copiar · WhatsApp · Compartilhar (e PDF quando quem chama oferece).
///
/// Formato: emoji e quebras de linha; `*negrito*` é o do WhatsApp — na prévia
/// ele aparece em negrito de verdade.
abstract final class CompartilharItem {
  CompartilharItem._();

  /// Abre a prévia em tela cheia. Copiar, WhatsApp e Compartilhar agem sem
  /// fechar a prévia; «Retornar» volta para a tela de onde veio.
  ///
  /// [onPdf] mostra o botão PDF (quem chama gera e abre a prévia do PDF).
  /// [onEnviar] substitui a folha do sistema no botão «Compartilhar».
  static Future<void> abrirPrevia(
    BuildContext context, {
    required String titulo,
    required String texto,
    String? subtitulo,
    String? assunto,
    IconData icone = Icons.share_rounded,
    Future<void> Function()? onPdf,
    Future<void> Function()? onEnviar,
    Color? cor,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PreviaCompartilharScreen(
          titulo: titulo,
          // Partes fixas do texto no idioma do app (dado do usuário intacto).
          texto: trvLinhas(texto),
          subtitulo: subtitulo,
          assunto: trv(assunto ?? titulo),
          icone: icone,
          cor: cor ?? kCompartilharNavy,
          onPdf: onPdf,
          onEnviar: onEnviar,
        ),
      ),
    );
  }

  /// Vários itens de uma vez, cada um separado e inteiro.
  static String deVarios(String cabecalho, List<String> textos) {
    final itens = textos.where((e) => e.trim().isNotEmpty).toList();
    if (itens.isEmpty) return cabecalho;
    if (itens.length == 1) return itens.first;
    return [
      '$cabecalho · ${itens.length} itens',
      '',
      itens.join('\n\n$_kRisco\n\n'),
    ].join('\n');
  }

  static const String _kRisco = '━━━━━━━━━━━━━━━━━━━';

  /// Junta as linhas descartando as vazias, para não sobrar rótulo sem valor.
  static String _montar(String cabecalho, List<String?> linhas) {
    final corpo = linhas
        .where((e) => e != null && e.trim().isNotEmpty)
        .cast<String>()
        .toList();
    return '$cabecalho\n\n${corpo.join('\n')}';
  }

  /// Lançamento financeiro (doc `transactions`).
  static String deFinanceiro(
    Map<String, dynamic> d, {
    String contaNome = '',
    String parceiroNome = '',
  }) {
    final receita = d['type'] == 'income';
    final valor = ((d['amount'] ?? 0) as num).toDouble().abs();
    final pendente = (d['status'] ?? 'paid').toString() == 'pending';
    final data = financeDataDoLancamento(d);
    final venc =
        financeMostrarVencimento(d) ? financeVencimentoEfetivo(d) : null;
    final desc = (d['description'] ?? '').toString().trim();
    final cat = (d['category'] ?? '').toString().trim();
    final codigo = (d['barcode'] ?? d['codigoBarras'] ?? d['linhaDigitavel'] ?? '')
        .toString()
        .trim();
    return _montar(
      '${receita ? '🟢' : '🔴'} *${receita ? 'Receita' : 'Despesa'}*',
      [
        if (desc.isNotEmpty) '📝 $desc',
        '💰 ${CurrencyFormats.formatBRL(valor)}',
        if (cat.isNotEmpty) '🏷️ $cat',
        if (data != null) '📅 Lançamento: ${DateTimeFormats.formatDate(data)}',
        if (venc != null) '⏳ Vencimento: ${DateTimeFormats.formatDate(venc)}',
        pendente
            ? '🔸 Situação: *a ${receita ? 'receber' : 'pagar'}*'
            : '✅ Situação: ${receita ? 'recebido' : 'pago'}',
        if (contaNome.trim().isNotEmpty) '🏦 ${contaNome.trim()}',
        if (parceiroNome.trim().isNotEmpty) '👤 ${parceiroNome.trim()}',
        if (codigo.isNotEmpty)
          '\n🔢 *Código de barras* (toque e segure para copiar):\n```$codigo```',
      ],
    );
  }

  /// Meta / objetivo financeiro.
  static String deMeta({
    required String nome,
    required double alvo,
    required double guardado,
    DateTime? prazo,
    String observacao = '',
  }) {
    final falta = (alvo - guardado).clamp(0, double.infinity).toDouble();
    final pct = alvo <= 0 ? 0 : (guardado / alvo * 100).clamp(0, 999);
    return _montar(
      '🎯 *${nome.trim().isEmpty ? 'Meta financeira' : nome.trim()}*',
      [
        '💰 Objetivo: ${CurrencyFormats.formatBRL(alvo)}',
        '🏦 Guardado: ${CurrencyFormats.formatBRL(guardado)} (${pct.toStringAsFixed(0)}%)',
        if (falta > 0) '⏳ Falta: ${CurrencyFormats.formatBRL(falta)}',
        if (falta <= 0 && alvo > 0) '✅ *Meta alcançada!*',
        if (prazo != null) '📅 Prazo: ${DateTimeFormats.formatDate(prazo)}',
        if (observacao.trim().isNotEmpty) '📝 ${observacao.trim()}',
      ],
    );
  }

  /// Genérico: para os módulos sem formato próprio ainda.
  static String deLinhas(String titulo, List<String?> linhas) =>
      _montar(titulo, linhas);
}

/// Azul-marinho do WISDOMAPP — padrão quando o módulo não manda a cor dele.
const Color kCompartilharNavy = AppColors.deepBlue;

/// Dourado do WISDOMAPP (detalhes da prévia).
const Color kCompartilharDourado = Color(0xFFD4A537);

/// Verde do WhatsApp/«ok».
const Color kCompartilharVerde = Color(0xFF16A34A);

/// `*negrito*` e `_itálico_` do WhatsApp → spans da prévia.
List<InlineSpan> compartilharTextoSpans(String texto, TextStyle base) {
  final spans = <InlineSpan>[];
  final re = RegExp(r'\*([^*\n]+)\*|(?<=^|\s)_([^_\n]+)_(?=\s|$)|```([^`]+)```',
      multiLine: true);
  var i = 0;
  for (final m in re.allMatches(texto)) {
    if (m.start > i) spans.add(TextSpan(text: texto.substring(i, m.start)));
    if (m.group(1) != null) {
      spans.add(TextSpan(
          text: m.group(1),
          style: const TextStyle(fontWeight: FontWeight.w900)));
    } else if (m.group(2) != null) {
      spans.add(TextSpan(
          text: m.group(2),
          style: const TextStyle(fontStyle: FontStyle.italic)));
    } else {
      spans.add(TextSpan(
          text: m.group(3),
          style: const TextStyle(
              fontFamily: 'monospace', fontWeight: FontWeight.w700)));
    }
    i = m.end;
  }
  if (i < texto.length) spans.add(TextSpan(text: texto.substring(i)));
  return [TextSpan(style: base, children: spans)];
}

/// Prévia do texto em TELA CHEIA: cabeçalho colorido com «Retornar» no topo,
/// cartão do texto e botões coloridos embaixo.
class PreviaCompartilharScreen extends StatelessWidget {
  const PreviaCompartilharScreen({
    super.key,
    required this.titulo,
    required this.texto,
    this.subtitulo,
    this.assunto,
    this.icone = Icons.share_rounded,
    this.cor = kCompartilharNavy,
    this.onPdf,
    this.onEnviar,
  });

  final String titulo;
  final String texto;
  final String? subtitulo;
  final String? assunto;
  final IconData icone;
  final Color cor;
  final Future<void> Function()? onPdf;
  final Future<void> Function()? onEnviar;

  /// Texto sem a marcação do WhatsApp (para «Copiar» em qualquer lugar).
  String get _textoLimpo => texto;

  Future<void> _copiar(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: _textoLimpo));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Texto copiado.'))),
      );
    }
  }

  Future<void> _whatsApp(BuildContext context) async {
    // Link central (web/Windows → WhatsApp Web; sem «�» em acento/emoji).
    final ok = await WhatsAppLink.abrirTexto(texto);
    if (!ok && context.mounted) await _sistema(context);
  }

  Future<void> _sistema(BuildContext context) async {
    if (onEnviar != null) {
      await onEnviar!();
      return;
    }
    Rect? origem;
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      origem = box.localToGlobal(Offset.zero) & box.size;
    }
    try {
      await Share.share(texto, subject: assunto ?? titulo, sharePositionOrigin: origem);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final topo = MediaQuery.paddingOf(context).top;
    final fundo = dark ? const Color(0xFF0B1220) : const Color(0xFFEFF2F7);
    final cartao = dark ? const Color(0xFF111827) : Colors.white;
    final corTexto = dark ? const Color(0xFFE5E7EB) : const Color(0xFF111827);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: fundo,
        body: ListView(
          padding: EdgeInsets.zero,
          children: [
            PreviaCabecalho(
              titulo: titulo,
              subtitulo: subtitulo ??
                  'Confira antes de enviar — isto sai do aplicativo.',
              icone: icone,
              cor: cor,
              topo: topo,
            ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                  child: Container(
                    decoration: BoxDecoration(
                      color: cartao,
                      borderRadius: BorderRadius.circular(18),
                      border: Border(left: BorderSide(color: cor, width: 5)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.06),
                          blurRadius: 12,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.all(16),
                    child: SelectableText.rich(
                      TextSpan(
                        children: compartilharTextoSpans(
                          texto,
                          TextStyle(fontSize: 15, height: 1.45, color: corTexto),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 12),
            decoration: BoxDecoration(
              color: cartao,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 12,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Row(
              children: [
                PreviaBotaoCor(
                  rotulo: tr('Copiar'),
                  icone: Icons.copy_rounded,
                  cores: const [Color(0xFF475569), Color(0xFF64748B)],
                  onTap: () => _copiar(context),
                ),
                PreviaBotaoCor(
                  rotulo: 'WhatsApp',
                  icone: Icons.chat_rounded,
                  cores: const [Color(0xFF128C7E), Color(0xFF25D366)],
                  onTap: () => _whatsApp(context),
                ),
                Builder(
                  builder: (bctx) => PreviaBotaoCor(
                    rotulo: tr('Compartilhar'),
                    icone: Icons.ios_share_rounded,
                    cores: [cor, Color.lerp(cor, Colors.white, 0.25)!],
                    onTap: () => _sistema(bctx),
                  ),
                ),
                if (onPdf != null)
                  PreviaBotaoCor(
                    rotulo: 'PDF',
                    icone: Icons.picture_as_pdf_rounded,
                    cores: const [Color(0xFFB91C1C), Color(0xFFEF4444)],
                    onTap: () => onPdf!(),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Cabeçalho colorido das prévias: «Retornar» no topo, ícone, título e
/// subtítulo. Rola junto com o conteúdo (nada fixo por cima).
class PreviaCabecalho extends StatelessWidget {
  const PreviaCabecalho({
    super.key,
    required this.titulo,
    required this.icone,
    required this.cor,
    required this.topo,
    this.subtitulo,
    this.trailing,
  });

  final String titulo;
  final String? subtitulo;
  final IconData icone;
  final Color cor;
  final double topo;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(8, topo + 6, 16, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color.lerp(cor, Colors.black, 0.28)!,
            cor,
            Color.lerp(cor, Colors.white, 0.12)!,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TextButton.icon(
                onPressed: () => Navigator.of(context).maybePop(),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: Colors.white.withValues(alpha: 0.14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.arrow_back_rounded),
                label: Text(tr('Retornar'),
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              const Spacer(),
              if (trailing != null) trailing!,
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 0, 0),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: kCompartilharDourado.withValues(alpha: 0.7),
                        width: 1.2),
                  ),
                  child: Icon(icone, color: Colors.white, size: 26),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titulo,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w900),
                      ),
                      if ((subtitulo ?? '').isNotEmpty)
                        Text(
                          subtitulo!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.88),
                              fontSize: 12.5,
                              height: 1.25),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Botão colorido em degradê, com ícone e rótulo de uma linha (rodapé das
/// prévias). Ocupa a mesma fração da linha que os vizinhos.
class PreviaBotaoCor extends StatelessWidget {
  const PreviaBotaoCor({
    super.key,
    required this.rotulo,
    required this.icone,
    required this.cores,
    required this.onTap,
  });

  final String rotulo;
  final IconData icone;
  final List<Color> cores;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Ink(
              height: 56,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: cores),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: cores.last.withValues(alpha: 0.35),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icone, color: Colors.white, size: 21),
                  const SizedBox(height: 2),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        rotulo,
                        maxLines: 1,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
