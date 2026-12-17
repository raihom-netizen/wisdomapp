import 'package:flutter/material.dart';

import '../models/finance_account.dart';
import '../theme/theme_context.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Um dado da conta/cartão para mostrar num chip («Ag. 2289»).
class ContaDado {
  const ContaDado(this.texto, this.icone);
  final String texto;
  final IconData icone;
}

/// Dados da conta e do cartão do cadastro (igual ao Controle Total), prontos para chips: tipo, titularidade, agência, operação,
/// conta com dígito, titular; e no cartão bandeira, produto, final,
/// fechamento, vencimento e melhor dia de compra.
abstract final class FinanceContaDados {
  /// [mascarar]: a lista de contas mostra só o fim do número
  /// («Conta •••7734-9»); a ficha da conta mostra inteiro.
  static List<ContaDado> de(FinanceAccount a, {bool mascarar = true, bool incluirTitular = true}) {
    final out = <ContaDado>[];
    final ehCartao = a.productType == FinanceAccount.kCard;
    final temConta = !ehCartao && !a.isVaultProduct;

    if (temConta) {
      final tipo = a.bankAccountTypeLabel;
      if (tipo != null) out.add(ContaDado(tipo, Icons.account_balance_rounded));
      final ag = (a.bankBranchCode ?? '').trim();
      if (ag.isNotEmpty) out.add(ContaDado('Ag. $ag', Icons.store_mall_directory_rounded));
      final op = (a.bankOperationCode ?? '').trim();
      if (op.isNotEmpty) out.add(ContaDado('Op. $op', Icons.tag_rounded));
      final numero = (a.bankAccountNumber ?? '').trim();
      if (numero.isNotEmpty) {
        final dv = (a.bankAccountCheckDigit ?? '').trim();
        final corpo = mascarar && numero.length > 4 ? '•••${numero.substring(numero.length - 4)}' : numero;
        out.add(ContaDado('Conta $corpo${dv.isEmpty ? '' : '-$dv'}', Icons.numbers_rounded));
      }
    }

    if (a.isCardProduct) {
      // WisdomApp: cadastro manual (sem bandeira/produto vindos do banco).
      final finais = [
        if ((a.bankCardNumber ?? '').replaceAll(RegExp(r'\D'), '').length >= 4)
          a.bankCardNumber!.replaceAll(RegExp(r'\D'), '').substring(
              a.bankCardNumber!.replaceAll(RegExp(r'\D'), '').length - 4),
      ];
      if (finais.isNotEmpty) {
        final extra = finais.length > 1 ? ' (+${finais.length - 1})' : '';
        out.add(ContaDado('Final ${finais.first}$extra', Icons.pin_rounded));
      }
      if (a.statementClosingDay != null) {
        out.add(ContaDado('Fecha dia ${a.statementClosingDay}', Icons.event_repeat_rounded));
      }
      if (a.cardDueDay != null) out.add(ContaDado('Vence dia ${a.cardDueDay}', Icons.event_available_rounded));
      final melhor = a.melhorDiaCompra;
      if (melhor != null) out.add(ContaDado('Melhor dia $melhor', Icons.shopping_bag_rounded));
    }

    if (incluirTitular) {
      final titular = (a.holderName ?? '').trim();
      if (titular.isNotEmpty) out.add(ContaDado(titular, Icons.person_rounded));
    }
    return out;
  }
}

/// Chips compactos com os dados da conta/cartão. Quebra linha (Wrap) — nunca
/// espreme texto em 360 px. [sobreFundoEscuro] para os cabeçalhos coloridos.
class FinanceContaDadosChips extends StatelessWidget {
  const FinanceContaDadosChips({
    super.key,
    required this.account,
    this.mascarar = true,
    this.sobreFundoEscuro = false,
    this.incluirTitular = true,
    this.umaLinha = false,
  });

  /// Uma linha só (desliza para o lado): usado no card de banco de tamanho
  /// fixo — todos os cards da lista ficam da mesma altura.
  final bool umaLinha;

  final FinanceAccount account;
  final bool mascarar;
  final bool sobreFundoEscuro;
  final bool incluirTitular;

  @override
  Widget build(BuildContext context) {
    final dados = FinanceContaDados.de(account, mascarar: mascarar, incluirTitular: incluirTitular);
    if (dados.isEmpty) return const SizedBox.shrink();
    final cor = sobreFundoEscuro ? Colors.white : context.appTextPrimary;
    if (umaLinha) {
      return SizedBox(
        height: 24,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: dados.length,
          separatorBuilder: (c, i) => const SizedBox(width: 6),
          itemBuilder: (context, i) => _chip(context, dados[i], cor, solto: true),
        ),
      );
    }
    return Wrap(
      spacing: 6,
      runSpacing: 5,
      children: [for (final d in dados) _chip(context, d, cor)],
    );
  }

  Widget _chip(BuildContext context, ContaDado d, Color cor, {bool solto = false}) {
    final texto = Text(
      trv(d.texto),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: cor),
    );
    return Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: sobreFundoEscuro
                  ? Colors.white.withValues(alpha: 0.18)
                  : Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: sobreFundoEscuro
                    ? Colors.white.withValues(alpha: 0.30)
                    : Theme.of(context).colorScheme.primary.withValues(alpha: 0.18),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(d.icone, size: 12, color: cor.withValues(alpha: 0.85)),
                const SizedBox(width: 4),
                if (solto) texto else Flexible(child: texto),
              ],
            ),
          );
  }
}
