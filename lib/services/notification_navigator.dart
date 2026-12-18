import 'package:flutter/material.dart';

import '../assessor/raio_avisos.dart';
import '../constants/admin_master_config.dart';
import '../screens/notification_center_screen.dart';
import '../utils/finance_shell_navigation.dart';
import 'ios_payments_gate.dart';

/// Serviço leve de navegação para abrir a Central de Notificações a partir
/// de toques em push (FCM) ou notificações locais — Android e iOS.
///
/// Registre o [navigatorKey] no MaterialApp e chame [openNotificationCenter]
/// quando o usuário tocar na notificação (app em background ou encerrado).
abstract final class NotificationNavigator {
  NotificationNavigator._();

  /// GlobalKey do Navigator raiz — definido no MaterialApp (main.dart).
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  /// Abre a Central de Notificações (push após frame para evitar conflito
  /// com build em andamento quando o app volta do background/terminated).
  static void openNotificationCenter({
    NotificationCenterTab? initialTab,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = navigatorKey.currentContext;
      if (ctx == null) return;
      Navigator.of(ctx).push(
        MaterialPageRoute<void>(
          builder: (_) => NotificationCenterScreen(
            initialTab: initialTab,
          ),
        ),
      );
    });
  }

  /// Push do Raio ⚡ (`data.type = raio`, criado por `raioEnviarMensagem` em
  /// `functions/raio_mensagens.js` — vendas, estornos, sócio do Mercado
  /// Pago…): abre o chat do Raio DIRETO na mensagem `data.mensagemId` (o
  /// shell atende o pedido; app fechado → atende assim que o shell existir).
  /// Devolve true se tratou.
  static bool openRaioSeMensagem(Map<String, dynamic> data) {
    if ((data['type'] ?? '').toString() != 'raio') return false;
    final id = (data['mensagemId'] ?? '').toString().trim();
    RaioAvisosService.instance.pedirAbrir(id.isEmpty ? null : id);
    return true;
  }

  /// Push de cobrança do plano (`data.type = license_renewal`, enviado por
  /// `license_renewal_alerts.js`): abre a tela de planos/pagamento no app.
  /// Bloqueado (carência acabou) → a rota `/escolha-plano` fica fora do
  /// LicenseGate, então o usuário consegue pagar. Devolve true se tratou.
  static bool openPlanosSeCobranca(Map<String, dynamic> data) {
    if ((data['type'] ?? '').toString() != 'license_renewal') return false;
    // 18/12/2026: o aviso agora é uma mensagem do Raio ⚡ (cartão de
    // renovação) — abre o chat já nela. Sem mensagem: planos (Android/web)
    // ou a tela neutra de renovação (iPhone, Apple 3.1.1).
    final id = (data['mensagemId'] ?? '').toString().trim();
    if (id.isNotEmpty) {
      RaioAvisosService.instance.pedirAbrir(id);
      return true;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = navigatorKey.currentContext;
      if (ctx == null) return;
      IosPaymentsGate.pushEscolhaPlano(ctx);
    });
    return true;
  }

  /// Push de venda/estorno do Mercado Pago (`data.type = mp_sale | mp_refund`,
  /// enviado por `functions/mp_sale_finance.js`): abre o Financeiro já
  /// filtrado na conta «Mercado Pago» (`data.financeAccountId`). Devolve true
  /// se tratou.
  static bool openFinanceiroSeVenda(Map<String, dynamic> data) {
    final type = (data['type'] ?? '').toString();
    if (type != 'mp_sale' && type != 'mp_refund') return false;
    final accountId = (data['financeAccountId'] ?? '').toString().trim();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final nav = navigatorKey.currentState;
      // Volta ao shell (fecha telas abertas por cima) antes de trocar o módulo.
      nav?.popUntil((r) => r.isFirst);
      FinanceShellNavigation.requestOpenFinanceiroFromOutside(
        accountId: accountId.isEmpty ? null : accountId,
      );
    });
    return true;
  }

  /// Push da divisão do Mercado Pago com o sócio (`data.type =
  /// mp_partner_connected | mp_partner_connect_failed | mp_partner_disconnected
  /// | mp_split_failed | mp_partner_expiring`, enviado por
  /// `functions/mp_split_oauth.js`): admin (dono/Isabelle) → Admin › Mercado
  /// Pago; quem não é admin (o sócio) → Financeiro. Devolve true se tratou.
  static bool openMpDivisaoSeConexao(Map<String, dynamic> data) {
    const tipos = {
      'mp_partner_connected',
      'mp_partner_connect_failed',
      'mp_partner_disconnected',
      'mp_split_failed',
      'mp_partner_expiring',
    };
    final type = (data['type'] ?? '').toString();
    if (!tipos.contains(type)) return false;
    final paraAdmin = (data['target'] ?? '').toString() == 'admin' ||
        AdminMasterConfig.currentUserIsMaster();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final nav = navigatorKey.currentState;
      if (paraAdmin && AdminMasterConfig.currentUserIsMaster()) {
        nav?.pushNamed('/admin', arguments: const {'item': 'mercadopago'});
        return;
      }
      nav?.popUntil((r) => r.isFirst);
      FinanceShellNavigation.requestOpenFinanceiroFromOutside();
    });
    return true;
  }

  /// Extrai a aba alvo a partir do `channelKind` no payload FCM/local.
  static NotificationCenterTab? tabFromChannelKind(String? kind) {
    switch ((kind ?? '').toLowerCase().trim()) {
      case 'escala':
      case 'folga':
        return NotificationCenterTab.escalas;
      case 'compromisso':
        return NotificationCenterTab.compromissos;
      case 'audiencia':
        return NotificationCenterTab.compromissos;
      case 'financeiro':
        return NotificationCenterTab.contas;
      default:
        return null;
    }
  }
}
