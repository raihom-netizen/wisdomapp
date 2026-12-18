import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart' hide showDatePicker;
import 'package:flutter/services.dart';

import '../constants/currency_formats.dart';
import '../widgets/botoes_baixa_rapida.dart';
import 'date_picker_a11y.dart';
import 'finance_line_opening.dart';
import 'firestore_offline_ext.dart';
import 'firestore_user_doc_id.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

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
          Text(tr('↩️ Voltar para pendente?'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Text(trv('$nome · ${CurrencyFormats.formatBRL(valor)}'),
              maxLines: 2, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF475569))),
          const SizedBox(height: 4),
          Text(
            trv(receita
                ? tr('Volta para «a receber» e sai do saldo do banco até você receber de novo.')
                : tr('Volta para «a pagar» e sai do saldo do banco até você pagar de novo.')),
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 16),
          BotaoBaixaModerno(
            key: const ValueKey('pendente.manter'),
            rotulo: tr('Manter vencimento · {0}', [dd(atual)]),
            icone: Icons.event_available_rounded,
            cores: const [Color(0xFFF59E0B), Color(0xFFD97706)],
            onTap: () => Navigator.pop(ctx, atual),
          ),
          const SizedBox(height: 14),
          _NovoVencimento(inicial: atual, onConfirmar: (d) => Navigator.pop(ctx, d)),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
            child: Text(tr('Cancelar'), style: TextStyle(fontWeight: FontWeight.w800)),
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
      content: Text(trv('↩️ Voltou para ${receita ? 'a receber' : 'a pagar'} · vence ${dd(escolha)}')),
    ));
    return escolha;
  } catch (e) {
    messenger.showSnackBar(SnackBar(
      content: Text(tr('Não consegui voltar para pendente agora. Tente de novo.')),
      backgroundColor: Color(0xFFDC2626),
    ));
    return null;
  }
}

/// «Alterar vencimento»: digitar dd/mm/aaaa (padrão) ou tocar no calendário
/// (opcional) — dono, 09/12/2026.
class _NovoVencimento extends StatefulWidget {
  const _NovoVencimento({required this.inicial, required this.onConfirmar});
  final DateTime inicial;
  final ValueChanged<DateTime> onConfirmar;

  @override
  State<_NovoVencimento> createState() => _NovoVencimentoState();
}

class _NovoVencimentoState extends State<_NovoVencimento> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  DateTime? get _data => dataDigitadaVencimento(_ctrl.text);

  Future<void> _calendario() async {
    final hoje = DateTime.now();
    final base = _data ?? (widget.inicial.isBefore(hoje) ? hoje : widget.inicial);
    final d = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(hoje.year - 2),
      lastDate: DateTime(hoje.year + 5, 12, 31),
      helpText: 'Novo vencimento',
    );
    if (d != null && mounted) {
      setState(() => _ctrl.text =
          '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final digitou = _ctrl.text.length == 10;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        key: const ValueKey('pendente.data'),
        controller: _ctrl,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, const _MascaraData()],
        onChanged: (_) => setState(() {}),
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        decoration: InputDecoration(
          labelText: tr('Ou digite o novo vencimento'),
          hintText: tr('dd/mm/aaaa'),
          errorText: trvN(digitou && d == null ? 'Data inválida' : null),
          prefixIcon: const Icon(Icons.edit_calendar_rounded, color: Color(0xFF7C3AED)),
          suffixIcon: IconButton(
            key: const ValueKey('pendente.calendario'),
            tooltip: tr('Abrir calendário'),
            icon: const Icon(Icons.calendar_month_rounded, color: Color(0xFF7C3AED)),
            onPressed: _calendario,
          ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      const SizedBox(height: 10),
      Opacity(
        opacity: d == null ? 0.45 : 1,
        child: IgnorePointer(
          ignoring: d == null,
          child: BotaoBaixaModerno(
            key: const ValueKey('pendente.alterar'),
            rotulo: d == null
                ? tr('Alterar vencimento')
                : tr('Alterar para {0}', [_ctrl.text]),
            icone: Icons.event_repeat_rounded,
            cores: const [Color(0xFF7C3AED), Color(0xFF6D28D9)],
            onTap: () => widget.onConfirmar(
                DateTime(d!.year, d.month, d.day, widget.inicial.hour, widget.inicial.minute)),
          ),
        ),
      ),
    ]);
  }
}

/// «09122026» → «09/12/2026».
class _MascaraData extends TextInputFormatter {
  const _MascaraData();
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final n = newValue.text.length > 8 ? newValue.text.substring(0, 8) : newValue.text;
    final b = StringBuffer();
    for (var i = 0; i < n.length; i++) {
      if (i == 2 || i == 4) b.write('/');
      b.write(n[i]);
    }
    final t = b.toString();
    return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }
}

/// «dd/mm/aaaa» válido → data; senão null (puro, testável).
DateTime? dataDigitadaVencimento(String t) {
  final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(t.trim());
  if (m == null) return null;
  final d = int.parse(m.group(1)!), mes = int.parse(m.group(2)!), a = int.parse(m.group(3)!);
  if (a < 2000 || a > 2100 || mes < 1 || mes > 12 || d < 1) return null;
  final r = DateTime(a, mes, d);
  return r.month == mes && r.day == d ? r : null;
}
