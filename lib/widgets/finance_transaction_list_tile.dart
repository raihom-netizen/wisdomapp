import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../constants/currency_formats.dart';
import '../constants/date_time_formats.dart';
import '../services/compartilhar_item_service.dart';
import '../models/finance_account.dart';
import '../models/user_profile.dart';
import '../screens/finance_lancamento_detalhe_page.dart';
import '../theme/app_colors.dart';
import '../theme/theme_context.dart';
import '../utils/anexo_viewer_helper.dart';
import '../utils/finance_fora_dos_totais.dart';
import '../utils/finance_vencimento.dart';
import '../services/finance_parceiros_service.dart';
import '../utils/receipt_attachment_utils.dart';
import 'acoes_card.dart';
import 'finance_pix_sheets.dart';
import '../utils/finance_line_opening.dart';
import '../utils/premium_upgrade.dart';

/// Evita chip/valor duplicados quando a descrição já inclui o sufixo «· N/Total» (despesas fixas por parcelas).
bool financeDescriptionEndsWithParcelSuffix(
    String description, int index, int total) {
  if (total <= 1) return false;
  final t = description.trim();
  final m = RegExp(r'·\s*(\d+)/(\d+)\s*$').firstMatch(t);
  if (m == null) return false;
  final a = int.tryParse(m.group(1) ?? '', radix: 10);
  final b = int.tryParse(m.group(2) ?? '', radix: 10);
  return a == index && b == total;
}

String? financeAccountLabelForTx(
    List<FinanceAccount> accounts, Map<String, dynamic> d) {
  final aid = (d['financeAccountId'] ?? '').toString().trim();
  if (aid.isEmpty) return null;
  for (final a in accounts) {
    if (a.id == aid) return a.displayName;
  }
  return 'Conta removida';
}

/// Cartão de lançamento (receita/despesa) — usado na lista principal e na vista em tela cheia.
class FinanceTransactionListTile extends StatelessWidget {
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;
  final Map<String, dynamic>? overrideData;
  final UserProfile profile;
  final List<FinanceAccount> financeAccounts;
  final bool gridSelectionMode;
  final bool isSelected;
  final Set<String> optimisticPaidIds;
  final Future<void> Function(BuildContext context, String docId,
      Map<String, dynamic> data, String type) onEdit;
  final Future<void> Function(BuildContext context, String docId) onDelete;
  /// Confirma pagamento/recebimento. Pode devolver `true` quando confirmou
  /// (o «Receber via Pix» fecha sozinho depois da baixa).
  final Future<Object?> Function(BuildContext context, String docId)
      onConfirmPayment;
  final Future<void> Function(BuildContext context, String docId)
      onAttachReceipt;

  /// No modo seleção, alterna inclusão deste lançamento na seleção múltipla.
  final VoidCallback? onToggleSelection;

  const FinanceTransactionListTile({
    super.key,
    required this.doc,
    this.overrideData,
    required this.profile,
    required this.financeAccounts,
    required this.gridSelectionMode,
    required this.isSelected,
    required this.optimisticPaidIds,
    required this.onEdit,
    required this.onDelete,
    required this.onConfirmPayment,
    required this.onAttachReceipt,
    this.onToggleSelection,
  });

  @override
  Widget build(BuildContext context) {
    final base = doc.data();
    // Patch otimista é parcial; fundir com o documento para não perder `type` e outros campos.
    final d = (overrideData == null || overrideData!.isEmpty)
        ? base
        : <String, dynamic>{...base, ...overrideData!};
    final id = doc.id;
    final isIncome = d['type'] == 'income';
    final status =
        optimisticPaidIds.contains(id) || (d['status'] ?? 'paid') == 'paid'
            ? 'Pago'
            : 'Pendente';
    final postedAt = FinanceLineOpening.effectiveDateTimeFromMap(d) ??
        (d['date'] as Timestamp?)?.toDate();
    final amount = (d['amount'] ?? 0).toDouble();
    final installmentIndex = (d['installmentIndex'] as num?)?.toInt() ?? 1;
    final installmentCount = (d['installmentCount'] as num?)?.toInt() ?? 1;
    final category = (d['category'] ?? '').toString();
    final description = (d['description'] ?? '').toString();
    final descHasParcelSuffix = installmentCount > 1 &&
        financeDescriptionEndsWithParcelSuffix(
            description, installmentIndex, installmentCount);
    final parcelInfo = installmentCount > 1 && !descHasParcelSuffix
        ? ' $installmentIndex/$installmentCount'
        : '';
    final financeAccLabel = financeAccountLabelForTx(financeAccounts, d);
    // «Pagamento de fatura · Nubank» / «Transferência entre contas»: aparece na
    // lista, mas fora dos totais de receita e despesa.
    final rotuloFora = financeRotuloForaDosTotais(d, contaDoLancamento: financeAccLabel);

    final receipt = Map<String, dynamic>.from(d['receipt'] ?? {});
    final hasReceiptView = ReceiptAttachmentUtils.hasViewableReceipt(receipt);
    // «Pagamento recebido» do cartão (pagou a fatura, de outro banco): NÃO é
    // receita — só baixa a fatura em aberto (total ou parcial). Aparece
    // neutro, sem «+» e sem o selo verde de Receita (igual ao Controle Total).
    final pagamentoFatura = isIncome && d['faturaPagamento'] == true;
    final accent = pagamentoFatura
        ? const Color(0xFF7C3AED)
        : (isIncome ? AppColors.financeReceita : AppColors.financeDespesa);

    // RepaintBoundary isola o repaint deste card do resto da lista: rolagem mais leve no Android.
    return RepaintBoundary(
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: context.appSurface,
          borderRadius: BorderRadius.circular(18),
          border: Border(left: BorderSide(color: accent, width: 4)),
          boxShadow: [
            BoxShadow(
                color: Colors.black
                    .withValues(alpha: context.isDarkMode ? 0.35 : 0.04),
                blurRadius: 10,
                offset: const Offset(0, 3)),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () {
              if (gridSelectionMode) {
                onToggleSelection?.call();
              } else {
                onEdit(context, id, d, isIncome ? 'income' : 'expense');
              }
            },
            // Toque longo abre a ficha completa: todos os campos, a
            // observação e o histórico (de onde veio, se o banco confirmou,
            // se alguém trocou a categoria). O toque curto continua editando,
            // que é o que a pessoa faz o tempo todo.
            onLongPress: gridSelectionMode
                ? null
                : () => FinanceLancamentoDetalhePage.abrir(
                      context,
                      uid: profile.uid,
                      docId: id,
                      dados: d,
                    ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (gridSelectionMode) ...[
                    Checkbox(
                      value: isSelected,
                      onChanged: (_) => onToggleSelection?.call(),
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                    ),
                    SizedBox(width: 8),
                  ],
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      isIncome
                          ? (pagamentoFatura ? Icons.receipt_long_rounded : Icons.south_west_rounded)
                          : Icons.north_east_rounded,
                      color: accent,
                      size: 22,
                    ),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 100),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  pagamentoFatura
                                      ? 'Pagamento da fatura'
                                      : rotuloFora != null
                                      ? 'Fora dos totais'
                                      : (isIncome ? 'Receita' : 'Despesa'),
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: accent),
                                ),
                              ),
                              Text(
                                rotuloFora ??
                                    (category.isNotEmpty
                                        ? category
                                        : (isIncome ? 'Receita' : 'Despesa')),
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                    color: context.appTextPrimary),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                          if (financeAccLabel != null) ...[
                            SizedBox(height: 6),
                            Row(
                              children: [
                                Icon(Icons.account_balance_wallet_rounded,
                                    size: 14, color: AppColors.primary),
                                SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    financeAccLabel,
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.primary),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (description.isNotEmpty) ...[
                            SizedBox(height: 4),
                            Text(
                              description,
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: context.appTextSecondary),
                              maxLines: 6,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                          // Observação: o «por quê» do lançamento. Aparece
                          // discreta, em itálico, para não competir com a
                          // descrição — mas aparece, senão ninguém anotaria.
                          if ((d['observacao'] ?? '').toString().trim().isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.sticky_note_2_rounded,
                                    size: 13, color: context.appTextMuted),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    d['observacao'].toString().trim(),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontStyle: FontStyle.italic,
                                      color: context.appTextMuted,
                                    ),
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (installmentCount > 1 && !descHasParcelSuffix) ...[
                            SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                    color: accent.withValues(alpha: 0.22)),
                              ),
                              child: Text(
                                '$installmentIndex/$installmentCount',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: accent,
                                    letterSpacing: 0.2),
                              ),
                            ),
                          ],
                          SizedBox(height: 6),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: status == 'Pago'
                                      ? AppColors.financeReceita
                                          .withValues(alpha: 0.15)
                                      : AppColors.financePendente
                                          .withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  status,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: status == 'Pago'
                                        ? AppColors.financeReceita
                                        : AppColors.financePendente,
                                  ),
                                ),
                              ),
                              if (postedAt != null) ...[
                                SizedBox(height: 4),
                                Text(
                                  DateTimeFormats.formatDateTimeMinute(
                                      postedAt),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: context.appTextMuted,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  // Hora do financeiro sempre em HH:mm; sem segundos na grid.
                                  softWrap: true,
                                  maxLines: 2,
                                  overflow: TextOverflow.visible,
                                ),
                              ],
                              // Pessoa ou empresa do lançamento: agora no
                              // bloco «RECEBIDO DE / PAGO A», na largura toda
                              // do card (grade padrão Gestão Yahweh).
                              // A SEGUNDA data: vencimento. Só no pendente, e
                              // só quando é outro dia (igual ao Controle Total).
                              if (financeMostrarVencimento(d)) ...[
                                SizedBox(height: 3),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.event_available_rounded,
                                        size: 12,
                                        color: AppColors.financePendente),
                                    SizedBox(width: 3),
                                    Text(
                                      'Vence ${DateTimeFormats.formatDate(financeVencimentoEfetivo(d)!)}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: AppColors.financePendente,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          pagamentoFatura
                              ? '${CurrencyFormats.formatBRL(amount.abs())}$parcelInfo'
                              : '${isIncome ? '+ ' : ''}${isIncome ? CurrencyFormats.formatBRL(amount) : CurrencyFormats.formatBRL(-amount.abs())}$parcelInfo',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: accent),
                          textAlign: TextAlign.end,
                        ),
                        SizedBox(height: 6),
                        if (!gridSelectionMode)
                          Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            alignment: WrapAlignment.end,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              // Receita pendente: «Receber via Pix» (port
                              // Controle Total) — QR Code e copia e cola com a
                              // sua chave; confirmar dali já dá a baixa.
                              if (status == 'Pendente' && isIncome)
                                OutlinedButton.icon(
                                  onPressed: () => abrirCobrarPix(
                                    context,
                                    profile.uid,
                                    valor: amount.abs(),
                                    descricao: description.trim().isEmpty
                                        ? (d['category'] ?? '').toString().trim()
                                        : description.trim(),
                                    contaSugerida:
                                        (d['financeAccountId'] ?? '').toString().trim(),
                                    onConfirmarRecebimento: (c) async =>
                                        (await onConfirmPayment(c, id)) == true,
                                  ),
                                  icon: const Icon(Icons.qr_code_2_rounded, size: 16),
                                  label: const Text('Receber via Pix',
                                      style: TextStyle(
                                          fontSize: 11, fontWeight: FontWeight.w700)),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 6),
                                    minimumSize: const Size(44, 44),
                                    tapTargetSize: MaterialTapTargetSize.padded,
                                    foregroundColor: const Color(0xFF0D9488),
                                    side: const BorderSide(color: Color(0xFF0D9488)),
                                    shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12)),
                                  ),
                                ),
                              if (status == 'Pendente') ...[
                                FilledButton.icon(
                                  onPressed: () =>
                                      onConfirmPayment(context, id),
                                  icon: Icon(Icons.check_circle_rounded,
                                      size: 18),
                                  label: Text('Pagar',
                                      style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600)),
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                    minimumSize: const Size(44, 44),
                                    tapTargetSize: MaterialTapTargetSize.padded,
                                    backgroundColor: AppColors.success
                                        .withValues(alpha: 0.15),
                                    foregroundColor: AppColors.success,
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(12)),
                                  ),
                                ),
                              ],
                            ],
                          ),
                      ],
                    ),
                  ),
                  ],
                ),
                // Quem pagou / para quem foi (grade padrão Gestão Yahweh): na
                // LARGURA TODA do card, embaixo — ao lado dos botões ficava
                // espremido no celular.
                if (FinanceContraparteBloco.temDados(d))
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: FinanceContraparteBloco(dados: d, uid: profile.uid),
                  ),
                // Ações do lançamento à vista, no padrão Controle Total
                // (AcaoCard «3D»), numa linha própria: no trailing não cabiam
                // em 360 px.
                if (!gridSelectionMode) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: LinhaAcoesCard(
                      children: [
                        if (hasReceiptView && profile.temAcessoPremium)
                          AcaoCard.ver(
                            dica: 'Ver comprovante',
                            onPressed: () =>
                                mostrarComprovanteReceipt(context, receipt),
                          ),
                        AcaoCard.anexar(
                          dica: 'Anexar comprovante',
                          onPressed: profile.temAcessoPremium
                              ? () => onAttachReceipt(context, id)
                              : () => mostrarAvisoSeLicencaInativa(
                                  context, profile),
                        ),
                        AcaoCard.editar(
                          onPressed: () => onEdit(context, id, d,
                              isIncome ? 'income' : 'expense'),
                        ),
                        AcaoCard.compartilhar(
                          onPressed: () => unawaited(CompartilharItem.abrirPrevia(
                            context,
                            titulo: description.trim().isEmpty
                                ? (isIncome ? 'Receita' : 'Despesa')
                                : description.trim(),
                            texto: CompartilharItem.deFinanceiro(
                              d,
                              contaNome: financeAccLabel ?? '',
                            ),
                            icone: isIncome
                                ? Icons.trending_up_rounded
                                : Icons.trending_down_rounded,
                            cor: isIncome
                                ? const Color(0xFF15803D)
                                : const Color(0xFFB91C1C),
                          )),
                        ),
                        // Excluir pede confirmação em quem chama (onDelete).
                        AcaoCard.excluir(
                          onPressed: () => onDelete(context, id),
                        ),
                        AcaoCardMenu<String>(
                          onSelected: (v) async {
                            if (v == 'view') {
                              if (hasReceiptView) {
                                mostrarComprovanteReceipt(context, receipt);
                              } else if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                        content: Text(
                                            'Não há comprovante anexado.')));
                              }
                            }
                            if (v == 'attach') {
                              if (profile.temAcessoPremium) {
                                await onAttachReceipt(context, id);
                              } else if (context.mounted) {
                                mostrarAvisoSeLicencaInativa(context, profile);
                              }
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                                value: 'view',
                                child: AcaoCardMenuItem(
                                    Icons.visibility_rounded, 'Ver anexo',
                                    cor: AcaoCardCores.ver)),
                            PopupMenuItem(
                                value: 'attach',
                                child: AcaoCardMenuItem(
                                    Icons.attach_file_rounded,
                                    'Trocar comprovante',
                                    cor: AcaoCardCores.anexar)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bloco «RECEBIDO DE / PAGO A» (grade padrão Gestão Yahweh, 08/12/2026):
/// nome, CPF/CNPJ e chips (forma de pagamento, Pessoa física/jurídica).
///
/// No WisdomApp os dados vêm da pessoa/empresa escolhida no lançamento
/// (`parceiroNome`/`parceiroTipo`, CPF/CNPJ do cadastro já em cache) e, se um
/// dia o banco mandar, de `contraparteNome`/`contraparteDoc`. Só os dados —
/// o WisdomApp não tem a regra de «Vincular…» do Gestão Yahweh.
class FinanceContraparteBloco extends StatelessWidget {
  const FinanceContraparteBloco({super.key, required this.dados, this.uid});

  final Map<String, dynamic> dados;
  final String? uid;

  static String _t(Object? v) {
    final s = (v ?? '').toString().trim();
    return s == 'null' ? '' : s;
  }

  static bool temDados(Map<String, dynamic> d) =>
      _t(d['contraparteNome']).isNotEmpty ||
      _t(d['contraparteDocMasked']).isNotEmpty ||
      _t(d['contraparteDoc']).isNotEmpty ||
      FinanceParceirosService.doLancamento(d) != null;

  /// CPF/CNPJ formatado pelo número de dígitos; senão o texto como veio.
  static String rotuloDocumento(String bruto) {
    final m = bruto.trim();
    if (m.isEmpty) return '';
    final dig = m.replaceAll(RegExp(r'[^0-9]'), '');
    if (dig.length == 11 && !m.contains('*')) {
      return 'CPF ${dig.substring(0, 3)}.${dig.substring(3, 6)}.'
          '${dig.substring(6, 9)}-${dig.substring(9)}';
    }
    if (dig.length == 14 && !m.contains('*')) {
      return 'CNPJ ${dig.substring(0, 2)}.${dig.substring(2, 5)}.'
          '${dig.substring(5, 8)}/${dig.substring(8, 12)}-${dig.substring(12)}';
    }
    final comMascara = m.replaceAll(RegExp(r'[^0-9*]'), '');
    final cnpj = m.contains('/') || comMascara.length >= 14;
    return '${cnpj ? 'CNPJ' : 'CPF'} $m';
  }

  static IconData _iconeForma(String forma) {
    final f = forma.toLowerCase();
    if (f.contains('pix')) return Icons.pix_rounded;
    if (f.contains('boleto')) return Icons.receipt_long_rounded;
    if (f.contains('cred') || f.contains('créd') || f.contains('déb') ||
        f.contains('deb') || f.contains('cart')) {
      return Icons.credit_card_rounded;
    }
    if (f.contains('ted') || f.contains('transf')) {
      return Icons.swap_horiz_rounded;
    }
    return Icons.payments_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final parceiro = FinanceParceirosService.doLancamento(dados);
    final nomeBanco = _t(dados['contraparteNome']);
    final nome = nomeBanco.isNotEmpty ? nomeBanco : (parceiro?.nome ?? '');
    var docBruto = _t(dados['contraparteDoc']).isNotEmpty
        ? _t(dados['contraparteDoc'])
        : _t(dados['contraparteDocMasked']);
    // Sem documento no lançamento: CPF/CNPJ do cadastro da pessoa/empresa,
    // só do cache (sem ler o servidor).
    if (docBruto.isEmpty && parceiro != null && parceiro.id.isNotEmpty && uid != null) {
      for (final p in FinanceParceirosService.ultimo(uid!) ?? const <FinanceParceiro>[]) {
        if (p.id == parceiro.id) {
          docBruto = p.documento;
          break;
        }
      }
    }
    final doc = rotuloDocumento(docBruto);
    final copiavel = docBruto.isNotEmpty && !docBruto.contains('*');
    final receita = _t(dados['type']) == 'income';
    final forma = _t(dados['formaPagamentoRotulo']).isNotEmpty
        ? _t(dados['formaPagamentoRotulo'])
        : _t(dados['formaPagamento']);
    final pj = doc.startsWith('CNPJ') ||
        (doc.isEmpty &&
            (_t(dados['contraparteTipoPessoa']).toUpperCase().startsWith('PJ') ||
                (parceiro?.empresa ?? false)));

    // Verde para quem PAGOU a você, coral para quem você pagou.
    final c1 = receita ? const Color(0xFF059669) : const Color(0xFFE11D48);
    final dark = Theme.of(context).brightness == Brightness.dark;

    Widget chip(IconData icone, String texto, Color cor) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
          decoration: BoxDecoration(
            color: cor.withValues(alpha: dark ? 0.22 : 0.11),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: cor.withValues(alpha: 0.28)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icone, size: 13, color: cor),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  texto,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w700, color: cor),
                ),
              ),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
      decoration: BoxDecoration(
        color: c1.withValues(alpha: dark ? 0.20 : 0.09),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c1.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: c1,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Icon(
              pj ? Icons.storefront_rounded : Icons.person_rounded,
              size: 20,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  receita ? 'RECEBIDO DE' : 'PAGO A',
                  style: TextStyle(
                    fontSize: 10,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w700,
                    color: c1,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  nome.isNotEmpty ? nome : (pj ? 'Empresa' : 'Pessoa'),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.appTextPrimary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (doc.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    doc,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: context.appTextSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (forma.isNotEmpty) chip(_iconeForma(forma), forma, c1),
                    chip(
                      pj ? Icons.business_rounded : Icons.badge_rounded,
                      pj ? 'Pessoa jurídica' : 'Pessoa física',
                      const Color(0xFF6366F1),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (copiavel)
            IconButton(
              tooltip: 'Copiar documento',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.copy_rounded, size: 18, color: c1),
              onPressed: () {
                Clipboard.setData(ClipboardData(
                    text: docBruto.replaceAll(RegExp(r'[^0-9]'), '')));
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
                  content: Text('$doc copiado.'),
                  duration: const Duration(seconds: 2),
                ));
              },
            ),
        ],
      ),
    );
  }
}
