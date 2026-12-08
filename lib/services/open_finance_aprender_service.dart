import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import '../constants/conexoes_bancarias.dart';
import 'delegate_access_service.dart';

/// Um pedido ao servidor depois de editar um lançamento do banco/Mercado Pago.
@immutable
class PedidoAprender {
  const PedidoAprender(this.acao, this.dados);

  /// `aplicar` (categoria) ou `vincularParceiro` (pessoa/empresa).
  final String acao;
  final Map<String, dynamic> dados;

  @override
  String toString() => 'PedidoAprender($acao, $dados)';
}

/// «Aprender» do Open Finance / Mercado Pago — porte do Controle Total
/// (`OpenFinanceProService.vincularParceiro` + `mostrarAplicarCategoria`,
/// 08/12/2026).
///
/// O usuário troca a CATEGORIA ou a PESSOA/EMPRESA de um lançamento que veio
/// do banco (Pluggy) ou do Mercado Pago → o servidor (`ctOpenFinanceCategorias`,
/// `functions/open_finance_aprender.js`) aplica nos iguais (mesmo CPF/CNPJ ou
/// nome da contraparte) e nos próximos da sincronização. A chave é calculada
/// só no servidor.
///
/// Atrás da chave [ConexoesBancarias.ligadas] — DESLIGADA: nada é chamado.
class OpenFinanceAprenderService {
  OpenFinanceAprenderService._();

  static final FirebaseFunctions _fn = FirebaseFunctions.instanceFor(region: 'us-central1');

  /// O lançamento veio do banco conectado ou do Mercado Pago conectado?
  static bool ehDoBanco(Map<String, dynamic>? d) {
    if (d == null) return false;
    final src = (d['source'] ?? '').toString();
    if (src == 'open_finance' || src == 'mercadopago_extrato') return true;
    return (d['openFinanceExternalId'] ?? '').toString().trim().isNotEmpty;
  }

  /// O que pedir ao servidor depois da edição (lista vazia = nada).
  ///
  /// Puro (testável): só olha o lançamento como estava ([antes]) e o que foi
  /// escolhido agora. Com a chave desligada devolve sempre vazio.
  static List<PedidoAprender> pedidosDaEdicao({
    required String txId,
    required Map<String, dynamic> antes,
    required String categoriaNova,
    required String? parceiroIdNovo,
    required String? parceiroNomeNovo,
    required String? parceiroTipoNovo,
  }) {
    if (!ConexoesBancarias.ligadas) return const [];
    if (txId.isEmpty || !ehDoBanco(antes)) return const [];
    final out = <PedidoAprender>[];
    final catAntes = (antes['category'] ?? '').toString().trim();
    final cat = categoriaNova.trim();
    if (cat.isNotEmpty && cat != catAntes) {
      // Padrão CT (08/11/2026): sem pergunta, vale para os iguais e os próximos.
      out.add(PedidoAprender('aplicar', {'txId': txId, 'categoria': cat, 'escopo': 'sempre'}));
    }
    final pAntes = (antes['parceiroId'] ?? '').toString().trim();
    final nAntes = (antes['parceiroNome'] ?? '').toString().trim();
    final pNovo = (parceiroIdNovo ?? '').trim();
    final nNovo = (parceiroNomeNovo ?? '').trim();
    if (pNovo != pAntes || (pNovo.isNotEmpty && nNovo != nAntes)) {
      // Vazio = tirou o vínculo → o servidor esquece a regra.
      out.add(PedidoAprender('vincularParceiro', {
        'txId': txId,
        'parceiroId': pNovo,
        'parceiroNome': nNovo,
        'parceiroTipo': (parceiroTipoNovo ?? '').trim(),
      }));
    }
    return out;
  }

  /// Manda os pedidos (em sequência). Nunca lança erro para a tela: o
  /// lançamento já foi salvo; aprender é um extra. Chave desligada: não chama.
  static Future<void> enviar(List<PedidoAprender> pedidos) async {
    if (!ConexoesBancarias.ligadas || pedidos.isEmpty) return;
    final titular = DelegateAccessService.dataOwnerUid?.trim() ?? '';
    for (final p in pedidos) {
      try {
        await _fn
            .httpsCallable('ctOpenFinanceCategorias',
                options: HttpsCallableOptions(timeout: const Duration(seconds: 60)))
            .call<dynamic>({
          'acao': p.acao,
          ...p.dados,
          if (titular.isNotEmpty) 'titularUid': titular,
        });
      } catch (e) {
        debugPrint('OpenFinanceAprenderService.${p.acao}: $e');
      }
    }
  }
}
