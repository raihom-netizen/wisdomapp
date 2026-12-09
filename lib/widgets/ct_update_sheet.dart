import 'dart:async';

import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';

import '../constants/app_version.dart';
import '../services/version_check_service.dart';
import '../utils/app_update_launcher.dart';

/// Texto padrão (colorido, com emojis modernos) quando o Admin não edita a
/// mensagem. O Admin pode substituir em «Nova versão» → campo «Mensagem».
const String kMensagemAtualizacaoPadrao =
    '✨ Novidades nesta versão!\n'
    '⚡ Raio (Assessor) mais inteligente\n'
    '💰 Financeiro aprimorado\n'
    '🎨 Visual renovado e mais rápido\n\n'
    'Atualize para aproveitar as melhorias.';

/// Folha de «Atualização disponível» no VISUAL PADRÃO aprovado pelo dono
/// (09/12/2026) — idêntica em todos os projetos: marinho + filete dourado,
/// iPhone com ícone da Apple + orientação do TestFlight, Android com a Play.
/// Só aparece para quem está desatualizado (VersionCheckService.pendingUpdateVersion).
Future<void> mostrarAvisoAtualizacaoCt(BuildContext context) async {
  if (kIsWeb) return; // Web atualiza recarregando; a folha é só mobile.
  if (VersionCheckService.pendingUpdateVersion == null) return;
  if (!context.mounted) return;
  final bloqueia = VersionCheckService.forceUpdateRequired;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    isDismissible: !bloqueia,
    enableDrag: !bloqueia,
    backgroundColor: Colors.transparent,
    builder: (ctx) => PopScope(
      canPop: !bloqueia,
      child: const _CtUpdateSheet(),
    ),
  );
}

class _CtUpdateSheet extends StatelessWidget {
  const _CtUpdateSheet();

  // Mesmos hex da Escola — identidade visual única.
  static const _marinho1 = Color(0xFF071A33);
  static const _marinho2 = Color(0xFF0A2540);
  static const _marinho3 = Color(0xFF173A6E);
  static const _dourado = Color(0xFFE0B341);
  static const _douradoTxt = Color(0xFFF0CF84);
  static const _azul1 = Color(0xFF2563EB);
  static const _azul2 = Color(0xFF3B82F6);
  static const _verde1 = Color(0xFF16A34A);
  static const _verde2 = Color(0xFF15803D);

  bool get _isApple =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// iPhone usa TestFlight enquanto o app não está na App Store.
  bool get _isTestFlight => _isApple;

  IconData get _icone => _isApple ? Icons.apple : Icons.system_update_rounded;

  String get _acaoLabel =>
      _isTestFlight ? 'Abrir no TestFlight' : 'Atualizar agora';

  String get _orientacao => _isTestFlight
      ? 'No TestFlight, toque em «Atualizar» para instalar a nova versão.'
      : 'Na Play Store, toque em «Atualizar».';

  @override
  Widget build(BuildContext context) {
    final bloqueia = VersionCheckService.forceUpdateRequired;
    final versao = AppVersion.internalLabel;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Cabeçalho marinho + filete dourado.
              Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [_marinho1, _marinho2, _marinho3],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  border: Border(
                      bottom: BorderSide(color: _dourado, width: 3)),
                ),
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Row(
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [_azul1, _azul2],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: _azul1.withValues(alpha: 0.5),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Icon(_icone, color: Colors.white, size: 30),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'Atualização disponível',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              height: 1.1,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text.rich(
                            TextSpan(children: [
                              const TextSpan(
                                text: 'WISDOMAPP ',
                                style: TextStyle(
                                  color: _douradoTxt,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              TextSpan(
                                text: '· $versao',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.8),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // Corpo.
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 44,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFCBD5E1),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    Text(
                      (VersionCheckService.updateMessage?.trim().isNotEmpty ??
                              false)
                          ? VersionCheckService.updateMessage!.trim()
                          : kMensagemAtualizacaoPadrao,
                      style: const TextStyle(
                        color: Color(0xFF334155),
                        fontSize: 14.5,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      decoration: const BoxDecoration(
                        color: Color(0xFFF1F5F9),
                        border: Border(
                            left: BorderSide(color: _azul1, width: 3)),
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                      ),
                      padding:
                          const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(_icone, color: _azul1, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _orientacao,
                              style: const TextStyle(
                                color: Color(0xFF334155),
                                fontSize: 12.5,
                                height: 1.3,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                            colors: [_verde1, _verde2]),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: _verde1.withValues(alpha: 0.32),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            Navigator.of(context).maybePop();
                            unawaited(launchControleTotalAppUpdate(context));
                          },
                          child: SizedBox(
                            height: 52,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.system_update_rounded,
                                    color: Colors.white, size: 20),
                                const SizedBox(width: 8),
                                Text(
                                  _acaoLabel,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 15.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (!bloqueia) ...[
                      const SizedBox(height: 6),
                      TextButton(
                        onPressed: () {
                          unawaited(VersionCheckService.dismissUpdateNotice());
                          Navigator.of(context).maybePop();
                        },
                        child: const Text(
                          'Agora não',
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
