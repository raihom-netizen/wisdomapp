import 'package:controle_total_premium/utils/texto_ios.dart';
import '../constants/app_verse.dart';
import 'dart:async';

import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';

import '../constants/app_version.dart';
import '../services/version_check_service.dart';
import '../utils/app_update_launcher.dart';
import 'logos_app_raio.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/traducao_conteudo.dart';

/// Texto padrão (colorido, com emojis modernos) quando o Admin não edita a
/// mensagem. O Admin pode substituir em «Nova versão» → campo «Mensagem».
const String kMensagemAtualizacaoPadrao =
    'Olá! Uma nova versão do WisdomApp já está disponível. 🚀\n\n'
    '✨ Mais rapidez e estabilidade em todo o app\n'
    '⚡ Raio, seu Assessor Digital, ainda mais inteligente\n'
    '💰 Financeiro e relatórios aprimorados\n'
    '🛡️ Correções e melhorias de segurança\n\n'
    'Atualize agora para aproveitar todas as novidades.';

/// Texto antigo gravado no servidor antes de 13/12/2026 → troca pelo novo.
const String _mensagemAntiga =
    '✨ Novidades nesta versão!\n'
    '⚡ Raio (Assessor) mais inteligente\n'
    '💰 Financeiro aprimorado\n'
    '🎨 Visual renovado e mais rápido\n\n'
    'Atualize para aproveitar as melhorias.';

/// Aviso de «Nova versão» em TELA CHEIA moderna (dono, 13/12/2026): «← Retornar»
/// no topo e «OK» embaixo (um toque e some), logo do app + do Raio, mensagem
/// profissional assinada «Equipe WisdomApp» (igual Controle Total) e o botão da loja do próprio
/// aparelho (iPhone → TestFlight/App Store · Android → Google Play).
/// Só aparece para quem está desatualizado (VersionCheckService.pendingUpdateVersion).
/// Versão já mostrada nesta sessão (a faixa do rodapé e o diálogo central
/// pedem o mesmo aviso — abre UMA vez).
String? _mostradoPara;

Future<void> mostrarAvisoAtualizacaoCt(BuildContext context) async {
  if (kIsWeb) return; // Web atualiza recarregando; o aviso é só mobile.
  final v = VersionCheckService.pendingUpdateVersion;
  if (v == null || v == _mostradoPara) return;
  if (!context.mounted) return;
  _mostradoPara = v;
  await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => PopScope(
      canPop: !VersionCheckService.forceUpdateRequired,
      child: const CtUpdateTela(),
    ),
  ));
}

class CtUpdateTela extends StatelessWidget {
  const CtUpdateTela({super.key, this.appleTeste, this.bloqueiaTeste});

  /// Só para prints/testes: força iPhone (true) ou Android (false).
  final bool? appleTeste;
  final bool? bloqueiaTeste;

  static const _marinho1 = Color(0xFF071A33);
  static const _marinho2 = Color(0xFF0A2540);
  static const _marinho3 = Color(0xFF173A6E);
  static const _dourado = Color(0xFFE0B341);
  static const _douradoTxt = Color(0xFFF0CF84);
  static const _verde1 = Color(0xFF16A34A);
  static const _verde2 = Color(0xFF15803D);

  bool get _isApple => appleTeste ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);

  String get _mensagem {
    final m = VersionCheckService.updateMessage?.trim() ?? '';
    if (m.isEmpty || m == _mensagemAntiga) return kMensagemAtualizacaoPadrao;
    final limpo = textoRemotoParaPlataforma(m);
    return limpo.isEmpty ? kMensagemAtualizacaoPadrao : limpo;
  }

  void _fechar(BuildContext context) {
    unawaited(VersionCheckService.dismissUpdateNotice());
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final bloqueia = bloqueiaTeste ?? VersionCheckService.forceUpdateRequired;
    final versao = VersionCheckService.pendingUpdateVersion ?? AppVersion.internalLabel;
    const emoji = TextStyle(fontFamilyFallback: ['Emoji']);
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FB),
      body: Column(children: [
        // Topo marinho + filete dourado + «← Retornar».
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [_marinho1, _marinho2, _marinho3]),
            border: Border(bottom: BorderSide(color: _dourado, width: 3)),
          ),
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: 54,
              child: Row(children: [
                if (!bloqueia)
                  TextButton.icon(
                    key: const ValueKey('atualizacao.retornar'),
                    onPressed: () => _fechar(context),
                    icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                    label: Text(tr('Retornar'),
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                  )
                else
                  const SizedBox(width: 16),
                const Spacer(),
                Padding(
                  padding: EdgeInsets.only(right: 16),
                  child: Text(tr('NOVA VERSÃO'),
                      style: TextStyle(color: _douradoTxt, fontWeight: FontWeight.w900, letterSpacing: 1.2, fontSize: 12.5)),
                ),
              ]),
            ),
          ),
        ),
        // ⬆️ Atualizar no TOPO, fixo (dono, 22/12/2026) — igual ao Gestão YAHWEH.
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [_verde1, _verde2]),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [BoxShadow(color: _verde1.withValues(alpha: 0.32), blurRadius: 12, offset: const Offset(0, 5))],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const ValueKey('atualizacao.loja'),
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  Navigator.of(context).maybePop();
                  unawaited(launchControleTotalAppUpdate(context));
                },
                child: SizedBox(
                  height: 56,
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(_isApple ? Icons.apple : Icons.shop_rounded, color: Colors.white, size: 22),
                    const SizedBox(width: 10),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(trc(_isApple ? tr('Atualizar no iPhone') : tr('Atualizar na Google Play')),
                            maxLines: 1,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16.5)),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 12),
            children: [
              // Logos: app + Raio.
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(
                  width: 92,
                  height: 92,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [BoxShadow(color: _marinho2.withValues(alpha: 0.22), blurRadius: 16, offset: const Offset(0, 6))],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Image.asset('assets/images/icon.png', fit: BoxFit.cover),
                  ),
                ),
                const SizedBox(width: 18),
                Image.asset('assets/images/raio_assessor.png', width: 96, height: 96),
              ]),
              const SizedBox(height: 12),
              const Center(child: SeloTipoAviso(tipo: TipoAviso.melhorias, tamanho: 46)),
              const SizedBox(height: 12),
              Text(tr('Nova versão disponível'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: _marinho2)),
              const SizedBox(height: 6),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF8E1),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: _dourado),
                  ),
                  child: Text(tr('WisdomApp · versão {0}', [versao]),
                      style: const TextStyle(color: _marinho2, fontWeight: FontWeight.w800, fontSize: 12.5)),
                ),
              ),
              const SizedBox(height: 18),
              Container(
                key: const ValueKey('atualizacao.mensagem'),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  boxShadow: [BoxShadow(color: _marinho2.withValues(alpha: 0.06), blurRadius: 12, offset: const Offset(0, 4))],
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(trc(_mensagem),
                      style: emoji.copyWith(color: const Color(0xFF1E293B), fontSize: 15, height: 1.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 14),
                  const Divider(height: 1),
                  const SizedBox(height: 10),
                  Text(tr('Equipe WisdomApp 💙'),
                      style: emoji.copyWith(color: _marinho2, fontWeight: FontWeight.w900, fontSize: 14.5)),
                  const SizedBox(height: 6),
                  Text('📖 ${AppVerse.fullNoIdioma}',
                      key: const ValueKey('atualizacao.versiculo'),
                      style: emoji.copyWith(
                          color: const Color(0xFF475569), fontStyle: FontStyle.italic, fontSize: 12, height: 1.35)),
                ]),
              ),
              const SizedBox(height: 14),
              // Onde atualizar: só a loja do próprio aparelho.
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(14),
                  border: const Border(left: BorderSide(color: Color(0xFF2563EB), width: 4)),
                ),
                child: Row(children: [
                  Icon(_isApple ? Icons.apple : Icons.shop_rounded, color: const Color(0xFF2563EB)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      trc(_isApple
                          ? (VersionCheckService.effectiveTestFlightUrl.contains('testflight')
                              ? tr('iPhone: toque em «Atualizar no iPhone» e, no TestFlight, em «Atualizar».')
                              : tr('iPhone: toque em «Atualizar no iPhone» e, na App Store, em «Atualizar».'))
                          : tr('Android: toque em «Atualizar na Google Play» e, na loja, em «Atualizar».')),
                      style: const TextStyle(color: Color(0xFF1E3A8A), fontWeight: FontWeight.w700, fontSize: 13, height: 1.3),
                    ),
                  ),
                ]),
              ),
            ],
          ),
        ),
        if (!bloqueia)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  key: const ValueKey('atualizacao.ok'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _marinho2,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: () => _fechar(context),
                  child: const Text('OK', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: Colors.white)),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
