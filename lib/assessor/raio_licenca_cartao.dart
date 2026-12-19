import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/traducoes.dart';
import '../services/ios_payments_gate.dart';
import '../widgets/rotulo_botao_uma_linha.dart';
import 'raio_avisos.dart';

/// Cartão do Raio ⚡ «Renovação do plano» (dono, 18/12/2026 — porte do
/// Gestão YAHWEH).
///
/// O servidor (`license_renewal_alerts.js`, marco de 8 dias e seguintes)
/// grava em `users/{uid}/raio_mensagens` a mensagem com `acao.rota =
/// licenca_renovar`. Título e texto já vêm NEUTROS e no idioma do usuário.
///
/// - **iPhone nativo** (Apple 3.1.1): só o texto — «Seu plano vence em 8 dias
///   (dd/mm). Enviamos as informações de renovação para o seu e-mail.» Sem
///   preço, botão, link nem site.
/// - **Android e web**: «Renovar agora» (o MESMO checkout do app: planos,
///   PIX e cartão), «💎 Consulte nossos preços» e o site oficial.
///
/// Os botões seguem a chave `config/pagamento_externo` ([IosPaymentsGate]).
class RaioLicencaCartao extends StatelessWidget {
  const RaioLicencaCartao({
    super.key,
    required this.titulo,
    required this.mensagem,
    this.subtitulo = '',
    this.urlPrecos = '',
    this.site = '',
    this.mostrarBotoes,
  });

  /// Monta a partir da mensagem da caixa de entrada do Raio.
  factory RaioLicencaCartao.doAviso(RaioAviso a, {bool? mostrarBotoes}) {
    return RaioLicencaCartao(
      titulo: trv(a.titulo),
      mensagem: trv(a.corpo.join('\n')),
      subtitulo: trv(a.acaoArgs['subtitulo'] ?? ''),
      urlPrecos: a.acaoArgs['precos'] ?? '',
      site: a.acaoArgs['site'] ?? '',
      mostrarBotoes: mostrarBotoes,
    );
  }

  final String titulo;
  final String subtitulo;
  final String mensagem;
  final String urlPrecos;
  final String site;

  /// `null` = segue [IosPaymentsGate] (iPhone sem botões; Android/web com).
  final bool? mostrarBotoes;

  static const Color _ambar = Color(0xFFD97706);
  static const Color _ambarEscuro = Color(0xFFB45309);
  static const Color _marinho = Color(0xFF0A2540);
  static const Color _verde = Color(0xFF16A34A);

  Future<void> _abrirFora(String url) async {
    final u = Uri.tryParse(url.trim());
    if (u == null || !u.hasScheme) return;
    await launchUrl(u, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final botoes = mostrarBotoes ?? IosPaymentsGate.paymentsAllowed;
    final siteUrl = site.isEmpty ? '' : (site.startsWith('http') ? site : 'https://$site');
    return Container(
      key: const ValueKey('raio.licenca.cartao'),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [BoxShadow(color: _ambar.withValues(alpha: 0.12), blurRadius: 16, offset: const Offset(0, 6))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: const BoxDecoration(gradient: LinearGradient(colors: [_ambarEscuro, _ambar])),
            child: Row(children: [
              const Text('🔑', style: TextStyle(fontSize: 22)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  // O 🔑 já está à esquerda — tira o do título do servidor.
                  Text(trv(titulo.replaceFirst(RegExp(r'^\s*🔑\s*'), '')),
                      maxLines: 2,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                  if (subtitulo.isNotEmpty)
                    Text(trv(subtitulo),
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.92), fontWeight: FontWeight.w600, fontSize: 12.5)),
                ]),
              ),
            ]),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(12),
              border: const Border(left: BorderSide(color: _ambar, width: 4)),
            ),
            child: Text(trv(mensagem),
                key: const ValueKey('raio.licenca.mensagem'),
                style: const TextStyle(color: _marinho, fontSize: 14.5, height: 1.4)),
          ),
          if (botoes) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(
                  key: const ValueKey('raio.licenca.renovar'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _verde,
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => IosPaymentsGate.pushEscolhaPlano(context),
                  icon: const Icon(Icons.autorenew_rounded, size: 20),
                  label: RotuloBotaoUmaLinha(tr('Renovar agora'),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
                if (urlPrecos.isNotEmpty)
                  OutlinedButton(
                    key: const ValueKey('raio.licenca.precos'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: const Color(0xFFFFF8E1),
                      foregroundColor: _marinho,
                      side: const BorderSide(color: Color(0xFFD4AF37)),
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => _abrirFora(urlPrecos),
                    child: RotuloBotaoUmaLinha(tr('💎 Consulte nossos preços'),
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
              ]),
            ),
            if (siteUrl.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: TextButton.icon(
                  key: const ValueKey('raio.licenca.site'),
                  onPressed: () => _abrirFora(siteUrl),
                  icon: const Icon(Icons.public_rounded, size: 18),
                  label: Text(tr('Site oficial: {0}', [site]),
                      maxLines: 2, style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
          ],
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
