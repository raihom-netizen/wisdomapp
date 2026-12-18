import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../constants/color_palette.dart';
import '../services/compromisso_reminder_service.dart';
import '../utils/fifty_two_weeks_plan.dart';
import '../widgets/color_palette_tabs_dialog.dart';
import 'raio_acoes.dart';
import 'raio_intencao.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

enum RaioPreviaEstado { pendente, gravando, cancelado }

const _azulRaio = Color(0xFF0C2D6B);

Color raioCorDaAcao(RaioIntencao i) {
  if (i.acao == RaioAcao.excluirCompromisso || i.acao == RaioAcao.limparAgenda || i.acao == RaioAcao.excluirLancamento) {
    return const Color(0xFFDC2626);
  }
  if (i.ehCompromisso) return const Color(0xFF2563EB);
  if (i.ehMeta) return const Color(0xFF16A34A);
  return i.receita ? const Color(0xFF16A34A) : const Color(0xFFEA580C);
}

String raioTituloPrevia(RaioIntencao i) => switch (i.acao) {
      RaioAcao.compromisso => i.todasAsDatas.length > 1 ? 'Gravar ${i.todasAsDatas.length} compromissos?' : 'Gravar este compromisso?',
      RaioAcao.editarCompromisso => 'Editar compromisso',
      RaioAcao.duplicarCompromisso => 'Duplicar este compromisso?',
      RaioAcao.corCompromisso => 'Trocar a cor do compromisso?',
      RaioAcao.excluirCompromisso => 'Mandar para a Lixeira?',
      RaioAcao.limparAgenda => 'Limpar a agenda ${i.periodoRotulo}?',
      RaioAcao.lancamento => i.fixaMensal
          ? (i.receita ? 'Cadastrar receita fixa?' : 'Cadastrar despesa fixa?')
          : (i.receita ? 'Lançar esta receita?' : 'Lançar esta despesa?'),
      RaioAcao.duplicarLancamento => 'Duplicar este lançamento?',
      RaioAcao.excluirLancamento => 'Excluir este lançamento?',
      RaioAcao.depositoMeta => 'Guardar no objetivo?',
      RaioAcao.semanas52 => 'Pagar semana(s) do Projeto 52?',
      RaioAcao.abrir52 => 'Projeto 52 semanas',
    };

String raioEmojiPrevia(RaioIntencao i) => switch (i.acao) {
      RaioAcao.compromisso || RaioAcao.editarCompromisso => '📅',
      RaioAcao.duplicarCompromisso || RaioAcao.duplicarLancamento => '📄',
      RaioAcao.corCompromisso => '🎨',
      RaioAcao.excluirCompromisso || RaioAcao.limparAgenda || RaioAcao.excluirLancamento => '🗑️',
      RaioAcao.lancamento => i.fixaMensal ? '🔁' : (i.receita ? '💵' : '💸'),
      RaioAcao.depositoMeta || RaioAcao.semanas52 || RaioAcao.abrir52 => '🐷',
    };

/// PRÉVIA da ação no chat: cartão moderno com os dados e Confirmar · Editar ·
/// Cancelar. O que faltar (conta, categoria, objetivo, cor) vira chips para
/// tocar — o Confirmar só acende quando está tudo certo.
class RaioPreviaCartao extends StatelessWidget {
  const RaioPreviaCartao({
    super.key,
    required this.intencao,
    required this.estado,
    required this.onConfirmar,
    required this.onEditar,
    required this.onCancelar,
    required this.onMudou,
    required this.onEscolherCor,
    required this.onVerLista,
  });

  final RaioIntencao intencao;
  final RaioPreviaEstado estado;
  final VoidCallback onConfirmar;
  final VoidCallback onEditar;
  final VoidCallback onCancelar;
  final VoidCallback onMudou;
  final VoidCallback onEscolherCor;
  final VoidCallback onVerLista;

  @override
  Widget build(BuildContext context) {
    final i = intencao;
    final svc = RaioAcoesService.instance;
    final cor = raioCorDaAcao(i);
    final escuro = Color.lerp(cor, _azulRaio, 0.45)!;
    final falta = svc.falta(i);
    final cancelado = estado == RaioPreviaEstado.cancelado;
    final gravando = estado == RaioPreviaEstado.gravando;

    final linhas = <Widget>[];
    void l(String emoji, String texto, {String valor = '', bool alerta = false}) =>
        linhas.add(_linha(emoji, texto, valor: valor, cor: alerta ? const Color(0xFFDC2626) : cor));

    switch (i.acao) {
      case RaioAcao.compromisso:
        l('📌', i.titulo.isEmpty ? '(sem nome)' : i.titulo, alerta: i.titulo.isEmpty);
        final ds = i.todasAsDatas;
        if (ds.length > 1) {
          l('📅', '${ds.length} datas', valor: '${raioDataCurta(ds.first)} → ${raioDataCurta(ds.last)}');
        } else if (ds.isNotEmpty) {
          l('📅', raioRotuloDia(ds.first));
        }
        final h = i.hora ?? const TimeOfDay(hour: 9, minute: 0);
        l('⏰', '${raioHora(h)} às ${raioHora(i.horaFim ?? raioMaisUmaHora(h))}${i.hora == null ? ' (padrão)' : ''}');
        if (i.anual) l('🔁', 'Repete todo ano');
        linhas.add(_linhaCor(i.corHex, i.corNome.isEmpty ? 'Cor do compromisso' : i.corNome, onEscolherCor));
      case RaioAcao.editarCompromisso:
      case RaioAcao.duplicarCompromisso:
      case RaioAcao.corCompromisso:
      case RaioAcao.excluirCompromisso:
        final a = i.alvo;
        if (a != null) {
          final x = a.data();
          l('📌', '${x['title'] ?? ''}');
          l('📅', raioRotuloDia(CompromissoReminderService.dateFromDoc(x) ?? DateTime.now()),
              valor: '${x['time'] ?? ''}');
          if (i.acao == RaioAcao.duplicarCompromisso && i.data != null) {
            l('➡️', 'Cópia em ${raioRotuloDia(i.data!)}', valor: i.hora == null ? '' : raioHora(i.hora!));
          }
          if (i.acao == RaioAcao.corCompromisso) {
            linhas.add(_linhaCor(i.corHex, i.corNome.isEmpty ? 'Toque para escolher a cor' : i.corNome, onEscolherCor));
            if (i.alvos.length > 1) l('🔁', 'Em ${i.alvos.length} compromissos com este nome');
          }
          if (i.acao == RaioAcao.excluirCompromisso) l('♻️', 'Vai para a Lixeira da agenda (30 dias)');
          if (i.alvos.length > 1 && i.acao != RaioAcao.corCompromisso) {
            linhas.add(_escolherAlvo(context, i));
          }
        }
      case RaioAcao.limparAgenda:
        l('🗓️', 'Período', valor: i.periodoDe == null ? '' : _faixa(i.periodoDe!, i.periodoAte ?? i.periodoDe!));
        l('📋', '${i.alvos.length} compromisso(s) vão para a Lixeira');
        for (final d in i.alvos.take(4)) {
          final x = d.data();
          l('❌', '${x['title'] ?? ''}', valor: raioRotuloDia(CompromissoReminderService.dateFromDoc(x) ?? DateTime.now()));
        }
        if (i.alvos.length > 4) {
          linhas.add(Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onVerLista,
              icon: const Icon(Icons.list_alt_rounded),
              label: Text(tr('Ver os {0} em tela cheia', [i.alvos.length])),
            ),
          ));
        }
      case RaioAcao.lancamento:
      case RaioAcao.duplicarLancamento:
      case RaioAcao.excluirLancamento:
        if (i.acao != RaioAcao.lancamento && i.alvo == null) break;
        l('📝', i.titulo.isEmpty ? (i.categoria ?? '') : i.titulo);
        l('🏷️', (i.categoria ?? '').isEmpty ? 'Categoria: escolha abaixo' : i.categoria!, alerta: (i.categoria ?? '').isEmpty);
        if (i.acao != RaioAcao.excluirLancamento) {
          final nomeConta = svc.nomeConta(i, i.contaId);
          l('🏦', nomeConta.isEmpty ? (i.receita ? 'Sem conta (opcional)' : 'Conta: escolha abaixo') : nomeConta,
              alerta: nomeConta.isEmpty && !i.receita);
          if (i.fixaMensal) {
            l('🔁', 'Todo mês, dia ${i.diaDoMes ?? (i.data ?? DateTime.now()).day}');
          } else {
            l('📅', raioRotuloDia(i.data ?? DateTime.now()),
                valor: i.pendente ? (i.receita ? 'A receber' : 'A pagar') : (i.receita ? 'Recebido' : 'Pago'));
          }
          if (i.anualFinanceiro) l('🔁', 'Todo ano — 5 lançamentos (os próximos ficam pendentes)');
        }
        if (i.acao == RaioAcao.excluirLancamento) l('⚠️', 'O Financeiro não tem lixeira', alerta: true);
        if (i.acao != RaioAcao.lancamento && i.alvos.length > 1) linhas.add(_escolherAlvo(context, i));
        if (i.acao == RaioAcao.lancamento && (i.categoria ?? '').isEmpty) {
          linhas.add(_chips(
            [for (final c in i.categorias.take(14)) (c, c)],
            null,
            (c) {
              i.categoria = c;
              onMudou();
            },
          ));
        }
        if (i.acao != RaioAcao.excluirLancamento && (i.contaId ?? '').isEmpty && !i.receita) {
          linhas.add(_chips(
            [
              for (final c in svc.contasElegiveis(i)) (c.id, '${c.isCreditCardProduct ? '💳' : '🏦'} ${c.displayName}'),
              if (!i.contas.any((c) => c.isVaultProduct)) (RaioAcoesService.contaCofre, '💵 Dinheiro (Cofre pessoal)'),
            ],
            i.contaId,
            (id) {
              i.contaId = id;
              i.contaNome = svc.nomeConta(i, id);
              final c = i.contas.where((x) => x.id == id).firstOrNull;
              if (c != null && c.isCreditCardProduct && !i.receita) i.pendente = true;
              onMudou();
            },
          ));
        }
      case RaioAcao.depositoMeta:
      case RaioAcao.semanas52:
      case RaioAcao.abrir52:
        final g = i.meta;
        if (g != null) {
          l('🎯', '${g.data()['title'] ?? 'Objetivo'}');
          if (i.semanas.isNotEmpty) l('🗓️', 'Semana(s) ${i.semanas.join(', ')}');
          if (i.acao != RaioAcao.abrir52) {
            final n = svc.nomeConta(i, i.contaId);
            l('🏦', n.isEmpty ? 'Sem conta (só a meta)' : 'Sai de $n');
          }
        } else if (i.metas.isNotEmpty) {
          linhas.add(_chips(
            [for (final m in i.metas) (m.id, '🎯 ${m.data()['title'] ?? 'Objetivo'}')],
            null,
            (id) {
              i.meta = i.metas.firstWhere((m) => m.id == id);
              i.aviso = '';
              final cm = '${i.meta!.data()['financeAccountId'] ?? ''}'.trim();
              if (cm.isNotEmpty && i.contas.any((c) => c.id == cm)) {
                i.contaId = cm;
                i.contaNome = svc.nomeConta(i, cm);
              }
              svc.atualizarValor52(i);
              onMudou();
            },
          ));
        }
    }

    final topoValor = (i.valor ?? 0) > 0 && !i.ehCompromisso;
    return Opacity(
      opacity: cancelado ? 0.55 : 1,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: cor.withValues(alpha: 0.4), width: 1.4),
          boxShadow: [BoxShadow(color: cor.withValues(alpha: 0.16), blurRadius: 18, offset: const Offset(0, 6))],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(gradient: LinearGradient(colors: [cor, escuro])),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(trv(raioEmojiPrevia(i)), style: const TextStyle(fontSize: 22)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    trv(cancelado ? 'Cancelado — nada foi gravado' : raioTituloPrevia(i)),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15.5),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(999)),
                  child: Text(tr('PRÉVIA'), style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w900)),
                ),
              ]),
              if (topoValor) ...[
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(trv(raioBrl(i.valor!)),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 30)),
                ),
              ],
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ...linhas,
              if (falta.isNotEmpty && !cancelado)
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF8E1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0x73F5B301)),
                  ),
                  child: Text(trv('👉 $falta'), style: const TextStyle(fontSize: 13, color: Color(0xFF5B4A0E))),
                ),
            ]),
          ),
          if (!cancelado)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              margin: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                border: Border(top: BorderSide(color: cor.withValues(alpha: 0.18))),
              ),
              child: gravando
                  ? Row(children: [
                      SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2)),
                      SizedBox(width: 10),
                      Flexible(child: Text(tr('Gravando…'), style: TextStyle(fontWeight: FontWeight.w700))),
                    ])
                  : Wrap(spacing: 8, runSpacing: 8, children: [
                      FilledButton.icon(
                        onPressed: falta.isEmpty ? onConfirmar : null,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.check_rounded),
                        label: Text(trv(_rotuloConfirmar(i)), style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                      if (_temEditar(i))
                        OutlinedButton.icon(
                          onPressed: onEditar,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF2563EB),
                            side: const BorderSide(color: Color(0xFF93C5FD)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: const Icon(Icons.edit_rounded),
                          label: Text(tr('Editar'), style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      OutlinedButton.icon(
                        onPressed: onCancelar,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF64748B),
                          side: const BorderSide(color: Color(0xFFCBD5E1)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.close_rounded),
                        label: Text(tr('Cancelar'), style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ]),
            ),
        ]),
      ),
    );
  }

  static String _rotuloConfirmar(RaioIntencao i) => switch (i.acao) {
        RaioAcao.excluirCompromisso || RaioAcao.limparAgenda => 'Mandar para a Lixeira',
        RaioAcao.excluirLancamento => 'Excluir',
        RaioAcao.editarCompromisso => 'Abrir formulário',
        RaioAcao.abrir52 => 'Abrir 52 semanas',
        _ => 'Confirmar',
      };

  static bool _temEditar(RaioIntencao i) => !const {
        RaioAcao.excluirLancamento,
        RaioAcao.editarCompromisso,
        RaioAcao.abrir52,
      }.contains(i.acao);

  static String _faixa(DateTime a, DateTime b) =>
      a == b ? raioDataCurta(a) : '${raioDataCurta(a)} → ${raioDataCurta(b)}';

  Widget _linha(String emoji, String texto, {String valor = '', required Color cor}) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: cor, width: 3)),
      ),
      child: Row(children: [
        Text(trv(emoji), style: const TextStyle(fontSize: 16)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(trv(texto),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: Color(0xFF0F172A))),
        ),
        if (valor.isNotEmpty) ...[
          const SizedBox(width: 8),
          Flexible(
            flex: 0,
            child: Text(trv(valor),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: Color.lerp(cor, Colors.black, 0.3))),
          ),
        ],
      ]),
    );
  }

  Widget _linhaCor(String? hex, String nome, VoidCallback onTap) {
    final c = ColorPaletteTabsDialog.corDeHex(hex);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border(left: BorderSide(color: c, width: 3)),
        ),
        child: Row(children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(trv(nome),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: Color(0xFF0F172A))),
          ),
          const Icon(Icons.palette_rounded, size: 18, color: Color(0xFF7C3AED)),
          const SizedBox(width: 4),
          Text(tr('Paleta'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: Color(0xFF7C3AED))),
        ]),
      ),
    );
  }

  Widget _chips(List<(String, String)> itens, String? sel, void Function(String) onTap) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (id, rotulo) in itens)
          ChoiceChip(
            selected: id == sel,
            onSelected: (_) => onTap(id),
            label: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(trv(rotulo), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
      ]),
    );
  }

  Widget _escolherAlvo(BuildContext context, RaioIntencao i) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(tr('Achei {0} — mostrei o mais próximo. Toque em «Editar» para escolher outro.', [i.alvos.length]),
          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
    );
  }
}

// ── telas cheias ────────────────────────────────────────────────────────────

class _TopoTelaCheia extends StatelessWidget {
  const _TopoTelaCheia({required this.titulo, required this.subtitulo, this.cor = _azulRaio});

  final String titulo;
  final String subtitulo;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(gradient: LinearGradient(colors: [Color.lerp(cor, Colors.black, 0.25)!, cor])),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 12, 12),
          child: Row(children: [
            TextButton.icon(
              onPressed: () => Navigator.of(context).maybePop(),
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              icon: const Icon(Icons.arrow_back_rounded),
              label: Text(tr('Retornar'), style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(trv(titulo),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                Text(trv(subtitulo),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFFFFE08A), fontSize: 12.5, fontWeight: FontWeight.w600)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Paleta da Agenda (a MESMA do formulário do compromisso: [kColorPaletteHex])
/// em tela cheia com «Retornar» no topo. Devolve o hex escolhido.
Future<String?> abrirRaioPaleta(BuildContext context, {String? selecionada, String titulo = ''}) {
  return Navigator.of(context).push<String>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => _RaioPaletaPage(selecionada: selecionada, titulo: titulo),
  ));
}

class _RaioPaletaPage extends StatefulWidget {
  const _RaioPaletaPage({this.selecionada, this.titulo = ''});

  final String? selecionada;
  final String titulo;

  @override
  State<_RaioPaletaPage> createState() => _RaioPaletaPageState();
}

class _RaioPaletaPageState extends State<_RaioPaletaPage> {
  String? _sel;

  @override
  void initState() {
    super.initState();
    _sel = widget.selecionada;
  }

  @override
  Widget build(BuildContext context) {
    final cor = ColorPaletteTabsDialog.corDeHex(_sel);
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5FB),
      body: Column(children: [
        _TopoTelaCheia(
          titulo: tr('Cor no calendário'),
          subtitulo: trv(widget.titulo.isEmpty ? 'Toque numa cor da paleta da Agenda' : widget.titulo),
          cor: _sel == null ? _azulRaio : cor,
        ),
        Expanded(
          child: LayoutBuilder(builder: (context, c) {
            final colunas = (c.maxWidth / 64).floor().clamp(5, 12);
            return GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: colunas,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
              ),
              itemCount: kColorPaletteHex.length,
              itemBuilder: (_, k) {
                final hex = kColorPaletteHex[k];
                final c = ColorPaletteTabsDialog.corDeHex(hex);
                final marcada = ColorPaletteTabsDialog.mesmaCor(hex, _sel);
                return GestureDetector(
                  onTap: () => setState(() => _sel = hex),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(color: marcada ? const Color(0xFF0F172A) : Colors.white, width: marcada ? 3.5 : 2),
                      boxShadow: [BoxShadow(color: c.withValues(alpha: 0.35), blurRadius: marcada ? 12 : 4)],
                    ),
                    child: marcada ? const Icon(Icons.check_rounded, color: Colors.white) : null,
                  ),
                );
              },
            );
          }),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _sel == null ? null : () => Navigator.of(context).pop(_sel),
                style: FilledButton.styleFrom(
                  backgroundColor: _sel == null ? null : cor,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                icon: const Icon(Icons.check_rounded),
                label: Text(tr('Usar esta cor'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Lista em tela cheia do que vai para a Lixeira (limpar semana/mês/ano).
/// Devolve `true` quando a pessoa confirma.
Future<bool> abrirRaioListaLimpar(BuildContext context, RaioIntencao i) async {
  final r = await Navigator.of(context).push<bool>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (ctx) {
      final docs = i.alvos;
      return Scaffold(
        backgroundColor: const Color(0xFFF1F5FB),
        body: Column(children: [
          _TopoTelaCheia(
            titulo: tr('Limpar a agenda {0}', [i.periodoRotulo]),
            subtitulo: tr('{0} compromisso(s) vão para a Lixeira (30 dias)', [docs.length]),
            cor: const Color(0xFFDC2626),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(14),
              itemCount: docs.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, k) {
                final x = docs[k].data();
                final c = ColorPaletteTabsDialog.corDeHex('${x['colorHex'] ?? ''}');
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border(left: BorderSide(color: c, width: 4)),
                  ),
                  child: Row(children: [
                    const Text('❌', style: TextStyle(fontSize: 16)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(trv('${x['title'] ?? ''}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                        Text(
                          trv('${raioRotuloDia(CompromissoReminderService.dateFromDoc(x) ?? DateTime.now())} · ${x['time'] ?? ''}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                        ),
                      ]),
                    ),
                  ]),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                    child: Text(tr('Cancelar'), style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: docs.isEmpty ? null : () => Navigator.of(ctx).pop(true),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(Icons.delete_sweep_rounded),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(tr('Mandar {0} para a Lixeira', [docs.length]), style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      );
    },
  ));
  return r == true;
}

// ── «Editar» da prévia ─────────────────────────────────────────────────────

/// Folha de edição da prévia. Devolve `true` se algo mudou.
Future<bool> editarRaioIntencao(BuildContext context, RaioIntencao i) async {
  final r = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _EditarSheet(i: i),
  );
  return r == true;
}

class _EditarSheet extends StatefulWidget {
  const _EditarSheet({required this.i});

  final RaioIntencao i;

  @override
  State<_EditarSheet> createState() => _EditarSheetState();
}

class _EditarSheetState extends State<_EditarSheet> {
  late final TextEditingController _texto;
  late final TextEditingController _valor;
  late DateTime _data;
  TimeOfDay? _hora;
  TimeOfDay? _horaFim;
  late bool _anual;
  late bool _receita;
  late bool _pendente;
  late bool _fixa;
  late int _dia;
  String? _cat;
  String? _conta;
  String? _cor;
  QueryDocumentSnapshot<Map<String, dynamic>>? _alvo;
  QueryDocumentSnapshot<Map<String, dynamic>>? _meta;

  RaioIntencao get i => widget.i;

  @override
  void initState() {
    super.initState();
    _texto = TextEditingController(text: i.titulo);
    _valor = TextEditingController(text: i.valor == null ? '' : i.valor!.toStringAsFixed(2).replaceAll('.', ','));
    _data = i.data ?? i.periodoDe ?? DateTime.now();
    _hora = i.hora;
    _horaFim = i.horaFim;
    _anual = i.anual;
    _receita = i.receita;
    _pendente = i.pendente;
    _fixa = i.fixaMensal;
    _dia = i.diaDoMes ?? _data.day;
    _cat = i.categoria;
    _conta = i.contaId;
    _cor = i.corHex;
    _alvo = i.alvo;
    _meta = i.meta;
  }

  @override
  void dispose() {
    _texto.dispose();
    _valor.dispose();
    super.dispose();
  }

  bool get _mostraTexto => i.acao == RaioAcao.compromisso || i.acao == RaioAcao.lancamento || i.acao == RaioAcao.duplicarLancamento;
  bool get _mostraValor => i.acao == RaioAcao.lancamento || i.acao == RaioAcao.duplicarLancamento || i.acao == RaioAcao.depositoMeta;
  bool get _mostraData => i.acao != RaioAcao.corCompromisso && i.acao != RaioAcao.excluirCompromisso && i.acao != RaioAcao.semanas52 && !(i.acao == RaioAcao.lancamento && _fixa);
  bool get _mostraHora => i.acao == RaioAcao.compromisso || i.acao == RaioAcao.duplicarCompromisso;
  bool get _mostraCor => i.acao == RaioAcao.compromisso || i.acao == RaioAcao.corCompromisso;
  bool get _mostraFinanceiro => i.acao == RaioAcao.lancamento || i.acao == RaioAcao.duplicarLancamento;

  Future<void> _escolherData() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      locale: const Locale('pt', 'BR'),
    );
    if (d != null) setState(() => _data = d);
  }

  Future<void> _escolherHora(bool fim) async {
    final base = fim ? (_horaFim ?? raioMaisUmaHora(_hora ?? const TimeOfDay(hour: 9, minute: 0))) : (_hora ?? const TimeOfDay(hour: 9, minute: 0));
    final t = await showTimePicker(context: context, initialTime: base);
    if (t == null) return;
    setState(() {
      if (fim) {
        _horaFim = t;
      } else {
        _hora = t;
        _horaFim = raioMaisUmaHora(t);
      }
    });
  }

  void _salvar() {
    if (_mostraTexto) i.titulo = i.acao == RaioAcao.compromisso ? _texto.text.trim().toUpperCase() : _texto.text.trim();
    if (_mostraValor) {
      final v = double.tryParse(_valor.text.trim().replaceAll('.', '').replaceAll(',', '.'));
      if (v != null && v > 0) i.valor = v;
    }
    if (_mostraData) {
      if (i.acao == RaioAcao.limparAgenda) {
        // limpar: a data vira o dia a limpar (a lista é refeita no chat).
        i.periodoDe = _data;
        i.periodoAte = _data;
        i.periodoRotulo = 'de ${raioRotuloDia(_data)}';
      } else {
        final mudouDia = i.data == null || !DateUtils.isSameDay(i.data, _data);
        i.data = _data;
        if (mudouDia && i.datas.isNotEmpty) i.datas = [];
      }
    }
    if (_mostraHora) {
      i.hora = _hora;
      i.horaFim = _horaFim;
    }
    if (i.acao == RaioAcao.compromisso) i.anual = _anual;
    if (_mostraCor && _cor != null && _cor != i.corHex) {
      i.corHex = _cor;
      i.corNome = '';
    }
    if (_mostraFinanceiro) {
      if (i.acao == RaioAcao.lancamento) {
        if (_receita != i.receita) i.categoria = null;
        i.receita = _receita;
        i.fixaMensal = _fixa;
        i.diaDoMes = _dia;
      }
      i.pendente = _pendente;
      if (_cat != null) i.categoria = _cat;
      i.contaId = _conta;
      i.contaNome = RaioAcoesService.instance.nomeConta(i, _conta);
    }
    if (i.acao == RaioAcao.depositoMeta || i.acao == RaioAcao.semanas52) {
      i.contaId = _conta;
      i.contaNome = RaioAcoesService.instance.nomeConta(i, _conta);
      if (_meta != null) {
        i.meta = _meta;
        i.aviso = '';
      }
      RaioAcoesService.instance.atualizarValor52(i);
    }
    if (_alvo != null && _alvo != i.alvo) {
      i.alvo = _alvo;
      i.titulo = '${_alvo!.data()['title'] ?? _alvo!.data()['description'] ?? ''}';
      if (i.ehFinanceiro) {
        final x = _alvo!.data();
        i.valor = ((x['amount'] as num?) ?? 0).toDouble().abs();
        i.categoria = '${x['category'] ?? ''}';
        i.titulo = '${x['description'] ?? ''}';
      }
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final svc = RaioAcoesService.instance;
    final campos = <Widget>[];
    InputDecoration dec(String r, IconData ic) => InputDecoration(
          labelText: trv(r),
          prefixIcon: Icon(ic),
          filled: true,
          fillColor: const Color(0xFFF1F5F9),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        );
    Widget botao(String rotulo, IconData ic, VoidCallback onTap) => OutlinedButton.icon(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          icon: Icon(ic),
          label: Text(trv(rotulo), maxLines: 1, overflow: TextOverflow.ellipsis),
        );

    if (i.alvos.length > 1 && i.acao != RaioAcao.limparAgenda && i.acao != RaioAcao.corCompromisso) {
      campos.add(DropdownButtonFormField<String>(
        initialValue: _alvo?.id,
        isExpanded: true,
        decoration: dec(i.ehFinanceiro ? 'Qual lançamento' : 'Qual compromisso', Icons.search_rounded),
        items: [
          for (final d in i.alvos)
            DropdownMenuItem(
              value: d.id,
              child: Text(
                trv(i.ehFinanceiro
                    ? '${d.data()['description'] ?? ''} · ${raioBrl(((d.data()['amount'] as num?) ?? 0).toDouble().abs())}'
                    : '${d.data()['title'] ?? ''} · ${raioRotuloDia(CompromissoReminderService.dateFromDoc(d.data()) ?? DateTime.now())}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (id) => setState(() => _alvo = i.alvos.firstWhere((d) => d.id == id)),
      ));
    }
    if (_mostraFinanceiro && i.acao == RaioAcao.lancamento) {
      campos.add(SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: false, label: Text(tr('Despesa')), icon: Icon(Icons.south_east_rounded)),
          ButtonSegment(value: true, label: Text(tr('Receita')), icon: Icon(Icons.north_east_rounded)),
        ],
        selected: {_receita},
        onSelectionChanged: (s) => setState(() {
          _receita = s.first;
          _cat = null;
        }),
      ));
    }
    if (_mostraTexto) {
      campos.add(TextField(
        controller: _texto,
        textCapitalization: TextCapitalization.sentences,
        decoration: dec(i.acao == RaioAcao.compromisso ? 'Compromisso' : 'Descrição', Icons.edit_note_rounded),
      ));
    }
    if (_mostraValor) {
      campos.add(TextField(
        controller: _valor,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: dec('Valor (R\$)', Icons.attach_money_rounded),
      ));
    }
    if (_mostraFinanceiro) {
      final cats = _receita == i.receita ? i.categorias : const <String>[];
      if (cats.isNotEmpty) {
        campos.add(DropdownButtonFormField<String>(
          initialValue: cats.contains(_cat) ? _cat : null,
          isExpanded: true,
          decoration: dec('Categoria', Icons.sell_rounded),
          items: [for (final c in cats) DropdownMenuItem(value: c, child: Text(trv(c), maxLines: 1, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => setState(() => _cat = v),
        ));
      } else if (_receita != i.receita) {
        campos.add(Text(tr('A categoria será escolhida na prévia.'), style: TextStyle(color: Color(0xFF64748B))));
      }
    }
    if (_mostraFinanceiro || i.acao == RaioAcao.depositoMeta || i.acao == RaioAcao.semanas52) {
      final contas = [for (final c in i.contas) if (!_receita || !c.isCreditCardProduct || !_mostraFinanceiro) c];
      campos.add(DropdownButtonFormField<String>(
        initialValue: contas.any((c) => c.id == _conta) || _conta == RaioAcoesService.contaCofre ? _conta : null,
        isExpanded: true,
        decoration: dec('Conta / cartão', Icons.account_balance_rounded),
        items: [
          for (final c in contas)
            DropdownMenuItem(value: c.id, child: Text(trv(c.displayName), maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (!i.contas.any((c) => c.isVaultProduct))
            DropdownMenuItem(value: RaioAcoesService.contaCofre, child: Text(tr('Dinheiro (Cofre pessoal)'))),
        ],
        onChanged: (v) => setState(() => _conta = v),
      ));
    }
    if ((i.acao == RaioAcao.depositoMeta || i.acao == RaioAcao.semanas52) && i.metas.length > 1) {
      campos.add(DropdownButtonFormField<String>(
        initialValue: _meta?.id,
        isExpanded: true,
        decoration: dec('Objetivo', Icons.flag_rounded),
        items: [
          for (final m in i.metas)
            if (i.acao == RaioAcao.depositoMeta || FiftyTwoWeeksPlan.is52WeeksGoal(m.data()))
              DropdownMenuItem(value: m.id, child: Text(trv('${m.data()['title'] ?? ''}'), maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (id) => setState(() => _meta = i.metas.firstWhere((m) => m.id == id)),
      ));
    }
    if (_mostraFinanceiro && i.acao == RaioAcao.lancamento) {
      campos.add(SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _fixa,
        onChanged: (v) => setState(() => _fixa = v),
        title: Text(trv(_receita ? tr('Receita fixa (todo mês)') : tr('Despesa fixa (todo mês)'))),
      ));
      if (_fixa) {
        campos.add(DropdownButtonFormField<int>(
          initialValue: _dia,
          decoration: dec('Dia do mês', Icons.calendar_month_rounded),
          items: [for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text(tr('Dia {0}', [d])))],
          onChanged: (v) => setState(() => _dia = v ?? _dia),
        ));
      }
    }
    if (_mostraFinanceiro && !(i.acao == RaioAcao.lancamento && _fixa)) {
      campos.add(SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _pendente,
        onChanged: (v) => setState(() => _pendente = v),
        title: Text(trv(_receita ? tr('Ainda vou receber (pendente)') : tr('Ainda vou pagar (pendente)'))),
      ));
    }
    if (_mostraData || _mostraHora) {
      campos.add(Wrap(spacing: 8, runSpacing: 8, children: [
        if (_mostraData) botao(raioRotuloDia(_data), Icons.event_rounded, _escolherData),
        if (_mostraHora) ...[
          botao(_hora == null ? 'Início 09:00' : 'Início ${raioHora(_hora!)}', Icons.schedule_rounded, () => _escolherHora(false)),
          botao('Fim ${raioHora(_horaFim ?? raioMaisUmaHora(_hora ?? const TimeOfDay(hour: 9, minute: 0)))}', Icons.timelapse_rounded,
              () => _escolherHora(true)),
        ],
      ]));
      if (i.acao == RaioAcao.compromisso && i.datas.length > 1) {
        campos.add(Text(tr('Série com {0} datas — trocar o dia grava só um compromisso.', [i.datas.length]),
            style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))));
      }
    }
    if (i.acao == RaioAcao.compromisso) {
      campos.add(SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _anual,
        onChanged: (v) => setState(() => _anual = v),
        title: Text(tr('Repetir todo ano (aniversário, casamento…)')),
      ));
    }
    if (_mostraCor) {
      final c = ColorPaletteTabsDialog.corDeHex(_cor);
      campos.add(ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(backgroundColor: c),
        title: Text(tr('Cor no calendário')),
        trailing: const Icon(Icons.palette_rounded),
        onTap: () async {
          final hex = await abrirRaioPaleta(context, selecionada: _cor);
          if (hex != null) setState(() => _cor = hex);
        },
      ));
    }
    if (campos.isEmpty) {
      campos.add(Text(trv(svc.falta(i).isEmpty ? 'Nada para editar aqui.' : svc.falta(i))));
    }

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text(trv(raioEmojiPrevia(i)), style: const TextStyle(fontSize: 22)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(tr('Editar antes de gravar'),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
            ),
            IconButton(onPressed: () => Navigator.of(context).pop(false), icon: const Icon(Icons.close_rounded)),
          ]),
          const SizedBox(height: 8),
          for (final w in campos) Padding(padding: const EdgeInsets.only(top: 10), child: w),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _salvar,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              backgroundColor: const Color(0xFF16A34A),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            icon: const Icon(Icons.check_rounded),
            label: Text(tr('Aplicar na prévia'), style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
    );
  }
}
