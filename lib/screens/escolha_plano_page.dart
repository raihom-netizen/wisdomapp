import 'package:flutter/material.dart';

import 'planos/planos_page.dart';

/// Rota `/escolha-plano` (botão «Planos», menu «Adquirir planos», paywalls):
/// abre a tela de planos moderna em tela cheia ([PlanosPage]) — Premium
/// Mensal × Anual, comparativo e pagamento PIX/cartão dentro do app.
///
/// Argumentos aceitos (compatíveis com a versão anterior):
/// `{'promoId': 'id', 'openMpCheckoutAfterPromoLoad': true}`; na web também `?promo=`.
class EscolhaPlanoPage extends StatelessWidget {
  const EscolhaPlanoPage({super.key});

  @override
  Widget build(BuildContext context) {
    final args = ModalRoute.of(context)?.settings.arguments;
    String? promoId;
    var abrirPagamento = false;
    if (args is Map) {
      final id = args['promoId']?.toString().trim();
      if (id != null && id.isNotEmpty) promoId = id;
      abrirPagamento = args['openMpCheckoutAfterPromoLoad'] == true;
    }
    return PlanosPage(promoId: promoId, abrirPagamentoAoCarregarPromo: abrirPagamento);
  }
}
