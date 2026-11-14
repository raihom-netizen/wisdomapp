import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../../theme/theme_context.dart';

/// Resultado do mês corrente por usuário (porte do Controle Total,
/// 14/11/2026). No WisdomApp a fonte é a mesma de «Receitas & Despesas»:
/// `ctAdminResultado` (meses: 1) devolve, por usuário, receita, taxa do MP,
/// custo fixo rateado e resultado. Carregado UMA vez para a lista inteira —
/// cada cartão só consulta o mapa.
class AdminResultadoMesCache {
  AdminResultadoMesCache._();

  static final ValueNotifier<Map<String, Map<String, dynamic>>> linhas = ValueNotifier(const {});
  static DateTime? _carregadoEm;
  static bool _carregando = false;

  /// Recarrega no máximo a cada 10 minutos (o servidor também guarda 10 min).
  static Future<void> garantir() async {
    final recente =
        _carregadoEm != null && DateTime.now().difference(_carregadoEm!) < const Duration(minutes: 10);
    if (_carregando || recente) return;
    _carregando = true;
    try {
      final r = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('ctAdminResultado')
          .call<Map<Object?, Object?>>({'acao': 'resumo', 'meses': 1});
      final lista = (r.data['usuarios'] as List?) ?? const [];
      linhas.value = {
        for (final e in lista)
          if (e is Map && '${e['uid'] ?? ''}'.isNotEmpty) '${e['uid']}': Map<String, dynamic>.from(e),
      };
      _carregadoEm = DateTime.now();
    } catch (_) {
      /* sem acesso ou sem cálculo: os cartões só não mostram a faixa */
    } finally {
      _carregando = false;
    }
  }
}

/// Faixa «resultado do mês» no cartão do usuário: receita, despesas e saldo.
class AdminUserResultadoStrip extends StatefulWidget {
  const AdminUserResultadoStrip({super.key, required this.uid});

  final String uid;

  @override
  State<AdminUserResultadoStrip> createState() => _AdminUserResultadoStripState();
}

class _AdminUserResultadoStripState extends State<AdminUserResultadoStrip> {
  @override
  void initState() {
    super.initState();
    AdminResultadoMesCache.garantir();
  }

  static double _n(Object? v) => v is num ? v.toDouble() : 0;

  static String _brl(double v) {
    final partes = v.abs().toStringAsFixed(2).split('.');
    final inteiro = partes[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
    return '${v < 0 ? '−' : ''}R\$ $inteiro,${partes[1]}';
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, Map<String, dynamic>>>(
      valueListenable: AdminResultadoMesCache.linhas,
      builder: (context, mapa, _) {
        final u = mapa[widget.uid];
        if (u == null) return const SizedBox.shrink();
        // Mês corrente: receita do mês; despesas = taxa do MP + custo rateado.
        final receita = _n(u['receitaMesAtual'] ?? u['receitaBruta']) - _n(u['estornos']);
        final despesas = _n(u['taxaMp']) + _n(u['custoRateado']);
        final saldo = _n(u['resultado']);
        final cor = saldo < 0
            ? const Color(0xFFDC2626)
            : (saldo > 0 ? const Color(0xFF16A34A) : const Color(0xFF64748B));
        Widget valor(String rotulo, double v, Color c) => Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: '$rotulo ', style: TextStyle(fontSize: 11, color: context.appTextSecondary)),
                TextSpan(text: _brl(v), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: c)),
              ])),
            );
        return Container(
          margin: const EdgeInsets.only(top: 6, bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: cor.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: cor.withValues(alpha: 0.28)),
          ),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 4,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Icon(saldo < 0 ? Icons.trending_down_rounded : Icons.trending_up_rounded,
                    size: 16, color: cor),
              ),
              valor('Receita', receita, const Color(0xFF2563EB)),
              valor('Despesas', despesas, const Color(0xFFDC2626)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: cor.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
                child: Text('${saldo < 0 ? 'Prejuízo' : 'Lucro'} ${_brl(saldo)}',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: cor)),
              ),
            ],
          ),
        );
      },
    );
  }
}
