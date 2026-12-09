import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart' hide showDatePicker;

import '../constants/currency_formats.dart';
import '../widgets/botoes_baixa_rapida.dart';
import 'date_picker_a11y.dart';
import 'finance_line_opening.dart';
import 'firestore_offline_ext.dart';
import 'firestore_user_doc_id.dart';

/// ↩️ Lançamento PAGO volta a ficar EM ABERTO (padrão Controle Total,
/// 09/12/2026, origem `utils/finance_voltar_pendente.dart`, d9a0c701): um
/// toque, pergunta «manter o vencimento» ou «alterar», e grava.
/// O WisdomApp não tem Vendas, então não há o caminho `desfazerBaixa`.
///
/// Devolve o vencimento gravado (null = cancelou ou falhou).
Future<DateTime?> voltarLancamentoParaPendente(
  BuildContext context, {
  required String uid,
  required String docId,
  required Map<String, dynamic> dados,
}) async {
  final receita = (dados['type'] ?? '') == 'income';
  final atual = (dados['date'] as Timestamp?)?.toDate() ?? DateTime.now();
  final valor = ((dados['amount'] as num?)?.toDouble() ?? 0).abs();
  final nome = [(dados['description'] ?? '').toString().trim(), (dados['category'] ?? '').toString().trim()]
      .firstWhere((s) => s.isNotEmpty, orElse: () => receita ? 'Receita' : 'Despesa');
  String dd(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  // null = cancelou; data = vencimento escolhido.
  final escolha = await showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => SafeArea(
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
        decoration: BoxDecoration(color: Theme.of(ctx).colorScheme.surface, borderRadius: BorderRadius.circular(24)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('↩️ Voltar para pendente?', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Text('$nome · ${CurrencyFormats.formatBRL(valor)}',
              maxLines: 2, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF475569))),
          const SizedBox(height: 4),
          Text(
            receita
                ? 'Volta para «a receber» e sai do saldo do banco até você receber de novo.'
                : 'Volta para «a pagar» e sai do saldo do banco até você pagar de novo.',
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 16),
          BotaoBaixaModerno(
            key: const ValueKey('pendente.manter'),
            rotulo: 'Manter vencimento · ${dd(atual)}',
            icone: Icons.event_available_rounded,
            cores: const [Color(0xFFF59E0B), Color(0xFFD97706)],
            onTap: () => Navigator.pop(ctx, atual),
          ),
          const SizedBox(height: 10),
          BotaoBaixaModerno(
            key: const ValueKey('pendente.alterar'),
            rotulo: 'Alterar vencimento',
            icone: Icons.edit_calendar_rounded,
            cores: const [Color(0xFF7C3AED), Color(0xFF6D28D9)],
            onTap: () async {
              final hoje = DateTime.now();
              final d = await showDatePicker(
                context: ctx,
                initialDate: atual.isBefore(hoje) ? hoje : atual,
                firstDate: DateTime(hoje.year - 2),
                lastDate: DateTime(hoje.year + 5, 12, 31),
                helpText: 'Novo vencimento',
              );
              if (d != null && ctx.mounted) {
                Navigator.pop(ctx, DateTime(d.year, d.month, d.day, atual.hour, atual.minute));
              }
            },
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
            child: const Text('Cancelar', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
    ),
  );
  if (escolha == null || !context.mounted) return null;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await FirebaseFirestore.instance
        .collection('users')
        .doc(firestoreUserDocIdForAppShell(uid))
        .collection('transactions')
        .doc(docId)
        .update({
      'status': 'pending',
      'paidAt': FieldValue.delete(),
      'date': Timestamp.fromDate(escolha),
      'effectiveDate': FinanceLineOpening.effectiveTimestampForWrite(date: escolha, paidAt: null),
      'updatedAt': FieldValue.serverTimestamp(),
    }).semEsperarServidor();
    messenger.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text('↩️ Voltou para ${receita ? 'a receber' : 'a pagar'} · vence ${dd(escolha)}'),
    ));
    return escolha;
  } catch (e) {
    messenger.showSnackBar(const SnackBar(
      content: Text('Não consegui voltar para pendente agora. Tente de novo.'),
      backgroundColor: Color(0xFFDC2626),
    ));
    return null;
  }
}
