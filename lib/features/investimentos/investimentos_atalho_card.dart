// Card «Investimentos» do Financeiro (topo compacto e expandido): patrimônio
// investido + quanto rendeu no mês, no padrão dos cards coloridos (Fatura em
// aberto / Pendentes); toque abre a carteira. Uma leitura por aplicação
// (stream cacheado) + os índices do BCB (cache da sessão, só com aplicação).
//
// A parte visual é [InvestimentosAtalhoVisual] (widget puro, recebe os dados
// prontos em [InvestimentosAtalhoDados]); o State só lê e memoriza.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../constants/finance_bank_presets.dart';
import '../../models/user_profile.dart';
import '../../utils/firestore_user_doc_id.dart';
import '../../utils/premium_upgrade.dart';
import '../../widgets/finance_bank_brand_thumb.dart';
import 'investimento_nova_page.dart';
import 'investimentos_calculo.dart';
import 'investimentos_origem.dart';
import 'investimentos_page.dart';
import 'investimentos_periodos.dart';
import 'investimentos_repo.dart';
import 'investimentos_ui_comum.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

class InvestimentosAtalhoCard extends StatefulWidget {
  const InvestimentosAtalhoCard({super.key, required this.uid, required this.profile, this.onAbrir});
  final String uid;
  final UserProfile profile;

  /// Abre o módulo Investimentos do painel (troca de módulo no shell). Sem
  /// isto, abre a carteira por Navigator em tela cheia (com «Retornar»).
  final VoidCallback? onAbrir;

  @override
  State<InvestimentosAtalhoCard> createState() => _InvestimentosAtalhoCardState();
}

class _InvestimentosAtalhoCardState extends State<InvestimentosAtalhoCard> {
  final _repo = InvestimentosRepo.instance;
  late final String _uidDoc = firestoreUserDocIdForAppShell(widget.uid);
  late final Stream<List<Investimento>>? _stream = _uidDoc.isEmpty ? null : _repo.stream(_uidDoc);
  IndicesBcb? _idx;

  // Totais memorizados: o cálculo da carteira anda dia a dia por aplicação
  // (centenas de ms com várias aplicações) e o card é reconstruído a cada
  // rebuild do Financeiro. Só recalcula quando chega lista nova do stream,
  // índices novos ou muda o dia. Os chips de banco entram no mesmo memo.
  List<Investimento>? _totaisFonte;
  IndicesBcb? _totaisIdx;
  String _totaisHoje = '';
  InvestimentosAtalhoDados? _dados;

  InvestimentosAtalhoDados _dadosDe(List<Investimento> fonte, List<Investimento> lista, IndicesBcb idx, String hoje) {
    final memo = _dados;
    if (memo != null && identical(fonte, _totaisFonte) && identical(idx, _totaisIdx) && hoje == _totaisHoje) {
      return memo;
    }
    final t = TotaisCarteira.de(lista, idx, hoje);
    double brutoDe(Investimento i) => t.porId[i.id]?.posicao.bruto ?? 0;
    final grupos = agruparPorBanco(lista, brutoDe: brutoDe);
    final bancos = <InvestimentosAtalhoBanco>[];
    for (final g in grupos) {
      final v = g.itens.fold(0.0, (a, i) => a + brutoDe(i));
      if (v <= 0.004) continue;
      final p = g.banco.preset;
      bancos.add(InvestimentosAtalhoBanco(
        nome: g.banco.nome,
        preset: p,
        cor: p?.color1 ?? kCoresBancos[g.chave.hashCode.abs() % kCoresBancos.length],
        valor: v,
      ));
    }
    // «Aguardando o BCB»: o job dos índices (dias úteis 21h30) ainda não
    // trouxe taxa deste mês e o rendimento do mês saiu zerado. Só exibição —
    // o cálculo é o mesmo.
    final inicioMes = '${hoje.substring(0, 7)}-01';
    final semTaxaDoMes = idx.cdi.vazia || idx.cdi.ultima.compareTo(inicioMes) < 0;
    final d = InvestimentosAtalhoDados(
      bruto: t.bruto,
      liquido: t.liquido,
      mes: t.mes,
      aguardandoIndices: semTaxaDoMes && t.mes.abs() < 0.005,
      automatico: lista.any((i) => i.automatico),
      bancos: bancos,
    );
    _totaisFonte = fonte;
    _totaisIdx = idx;
    _totaisHoje = hoje;
    _dados = d;
    return d;
  }

  bool _idxPedido = false;

  /// Índices do BCB (6 séries diárias) só quando há aplicação ativa para
  /// calcular — quem não tem carteira não paga essa leitura ao abrir o
  /// Financeiro. Sem aplicação o card não usa os índices.
  void _pedirIndices() {
    if (_idxPedido) return;
    _idxPedido = true;
    _repo.indices().then((i) {
      if (mounted) setState(() => _idx = i);
    }).catchError((_) {});
  }

  void _abrir() {
    final abrirNoPainel = widget.onAbrir;
    if (abrirNoPainel != null) {
      abrirNoPainel();
      return;
    }
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => InvestimentosPage(uid: widget.uid, profile: widget.profile)));
  }

  void _cadastrar() {
    if (!widget.profile.hasActiveLicense || _uidDoc.isEmpty) {
      if (!widget.profile.hasActiveLicense) {
        mostrarAvisoSeLicencaInativa(context, widget.profile);
      } else {
        _abrir();
      }
      return;
    }
    Navigator.of(context).push(
        MaterialPageRoute<bool>(builder: (_) => InvestimentoNovaPage(uid: widget.uid, uidDoc: _uidDoc, idx: _idx)));
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Investimento>>(
      stream: _stream,
      builder: (context, snap) {
        InvestimentosAtalhoDados dados;
        if (!snap.hasData) {
          dados = InvestimentosAtalhoDados.carregando;
        } else {
          final fonte = snap.data!;
          // Manual vinculada a uma automática não soma (sem dupla contagem).
          final lista = fonte.where((i) => i.contaNaCarteira).toList();
          if (lista.isEmpty) {
            dados = InvestimentosAtalhoDados.vazio;
          } else {
            _pedirIndices();
            final idx = _idx;
            dados = idx == null ? InvestimentosAtalhoDados.carregando : _dadosDe(fonte, lista, idx, hojeBrasilia());
          }
        }
        return InvestimentosAtalhoVisual(dados: dados, onTap: _abrir, onCadastrar: _cadastrar);
      },
    );
  }
}

/// Banco do mini-chip (já somado).
class InvestimentosAtalhoBanco {
  const InvestimentosAtalhoBanco({required this.nome, required this.preset, required this.cor, required this.valor});
  final String nome;
  final FinanceBankPreset? preset;
  final Color cor;
  final double valor;
}

/// O que o card mostra, já calculado.
class InvestimentosAtalhoDados {
  const InvestimentosAtalhoDados({
    this.bruto = 0,
    this.liquido = 0,
    this.mes = 0,
    this.aguardandoIndices = false,
    this.automatico = false,
    this.bancos = const [],
    this.estado = InvestimentosAtalhoEstado.carteira,
  });

  static const carregando = InvestimentosAtalhoDados(estado: InvestimentosAtalhoEstado.carregando);
  static const vazio = InvestimentosAtalhoDados(estado: InvestimentosAtalhoEstado.vazio);

  final double bruto, liquido, mes;
  final bool aguardandoIndices, automatico;
  final List<InvestimentosAtalhoBanco> bancos;
  final InvestimentosAtalhoEstado estado;
}

enum InvestimentosAtalhoEstado { carregando, vazio, carteira }

/// Visual do card (puro: sem Firestore).
class InvestimentosAtalhoVisual extends StatelessWidget {
  const InvestimentosAtalhoVisual({super.key, required this.dados, required this.onTap, this.onCadastrar});
  final InvestimentosAtalhoDados dados;
  final VoidCallback onTap;
  final VoidCallback? onCadastrar;

  static const _c1 = Color(0xFF059669);
  static const _c2 = Color(0xFF0D9488);
  static const _c3 = Color(0xFF0E7490);

  static String _pct(double v) {
    final s = v.abs().toStringAsFixed(2).replaceAll('.', ',');
    return '$s%';
  }

  /// «R$ 60,5 mil» / «R$ 1,2 mi» — só para o mini-chip.
  static String _compacto(double v) {
    String um(double x) {
      final s = x.toStringAsFixed(x >= 100 ? 0 : 1);
      return s.endsWith('.0') ? s.substring(0, s.length - 2) : s.replaceAll('.', ',');
    }

    if (v >= 1e6) return 'R\$ ${um(v / 1e6)} mi';
    if (v >= 1e3) return 'R\$ ${um(v / 1e3)} mil';
    return brl(v);
  }

  @override
  Widget build(BuildContext context) {
    final escuro = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            HapticFeedback.lightImpact();
            onTap();
          },
          borderRadius: BorderRadius.circular(16),
          child: Ink(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: escuro ? [_c1.withValues(alpha: 0.92), _c2, _c3] : const [_c1, _c2, _c3],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: (escuro ? Colors.black : _c2).withValues(alpha: escuro ? 0.4 : 0.32),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _cabecalho(),
                ..._corpo(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cabecalho() {
    return Row(children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(Icons.trending_up_rounded, color: Colors.white, size: 22),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Row(children: [
          Flexible(
            child: Text(
              tr('Investimentos'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: Colors.white),
            ),
          ),
          if (dados.estado == InvestimentosAtalhoEstado.carteira && dados.automatico) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.sync_rounded, size: 11, color: Colors.white),
                SizedBox(width: 3),
                Text(tr('Automático'), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white)),
              ]),
            ),
          ],
        ]),
      ),
      const SizedBox(width: 6),
      Text(tr('Abrir'),
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white.withValues(alpha: 0.9))),
      Icon(Icons.arrow_forward_ios_rounded, size: 12, color: Colors.white.withValues(alpha: 0.9)),
    ]);
  }

  List<Widget> _corpo() {
    final sub = TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.88));
    switch (dados.estado) {
      case InvestimentosAtalhoEstado.carregando:
        return [
          const SizedBox(height: 10),
          Row(children: [
            const SizedBox(
                width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
            const SizedBox(width: 8),
            Expanded(child: Text(tr('Calculando a carteira…'), style: sub)),
          ]),
        ];
      case InvestimentosAtalhoEstado.vazio:
        return [
          const SizedBox(height: 10),
          Text(tr('Comece a investir: cadastre uma aplicação'),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: Colors.white)),
          const SizedBox(height: 3),
          Text(tr('CDB, Tesouro, caixinhas, poupança… com as taxas do Banco Central'),
              maxLines: 2, overflow: TextOverflow.ellipsis, style: sub),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: onCadastrar ?? onTap,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: _c3,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(tr('Cadastrar aplicação'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          ),
        ];
      case InvestimentosAtalhoEstado.carteira:
        final base = dados.bruto - dados.mes;
        final pct = base > 0.01 ? dados.mes / base * 100 : null;
        const corRend = Color(0xFFD1FAE5);
        const estiloRend = TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: corRend);
        final Widget rendeu = dados.aguardandoIndices
            ? Text(tr('Rendimento: aguardando taxas do Banco Central'), style: estiloRend)
            : Text.rich(
                TextSpan(children: [
                  TextSpan(text: trv('Rendeu no mês ${brl(dados.mes)}')),
                  if (pct != null) ...[
                    const TextSpan(text: ' ('),
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Icon(dados.mes < 0 ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                          size: 12, color: corRend),
                    ),
                    TextSpan(text: trv(' ${_pct(pct)})')),
                  ],
                ]),
                style: estiloRend,
              );
        final mostrar = dados.bancos.take(3).toList();
        final extras = dados.bancos.length - mostrar.length;
        return [
          const SizedBox(height: 8),
          Text(tr('Patrimônio bruto'), style: sub.copyWith(fontSize: 11)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(trv(brl(dados.bruto)),
                style: const TextStyle(
                    fontSize: 24, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: -0.4)),
          ),
          const SizedBox(height: 4),
          Wrap(spacing: 12, runSpacing: 2, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(dados.aguardandoIndices ? Icons.hourglass_top_rounded : Icons.show_chart_rounded,
                  size: 14, color: corRend),
              const SizedBox(width: 4),
              Flexible(child: rendeu),
            ]),
            Text(tr('Líquido {0}', [brl(dados.liquido)]), style: sub.copyWith(fontSize: 12)),
          ]),
          if (mostrar.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final b in mostrar) _chipBanco(b),
              if (extras > 0) _chip(Text(trv('+$extras'), style: _chipTexto)),
            ]),
          ],
        ];
    }
  }

  static const _chipTexto = TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white);

  Widget _chip(Widget filho) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
        ),
        child: filho,
      );

  Widget _chipBanco(InvestimentosAtalhoBanco b) {
    final logo = b.preset != null
        ? FinanceBankBrandThumb(preset: b.preset, size: 18)
        : Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: b.cor,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.6)),
            ),
            child: Text(trv(b.nome.trim().isEmpty ? '?' : b.nome.trim()[0].toUpperCase()),
                style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: Colors.white)),
          );
    return Semantics(
      label: trv('${b.nome}: ${brl(b.valor)}'),
      child: _chip(Row(mainAxisSize: MainAxisSize.min, children: [
        logo,
        const SizedBox(width: 5),
        Text(trv(_compacto(b.valor)), style: _chipTexto),
      ])),
    );
  }
}
