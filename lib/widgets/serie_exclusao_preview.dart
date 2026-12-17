import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/serie_exclusao_service.dart';
import '../theme/theme_context.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Escolha feita na prévia da lixeira.
class SerieExclusaoEscolha {
  const SerieExclusaoEscolha({
    required this.modo,
    required this.grupo,
    required this.alvo,
  });

  final SerieExclusaoModo modo;

  /// `null` = item único (o grupo não carregou ou não é série).
  final SerieGrupo? grupo;

  /// O que vai sair (vazio no item único sem grupo).
  final List<SerieItem> alvo;

  bool get unico => grupo == null || !grupo!.serie;
}

/// Textos que mudam entre compromisso e plantão.
class SerieExclusaoTextos {
  const SerieExclusaoTextos({
    required this.singular,
    required this.plural,
    required this.rodape,
  });

  final String singular;
  final String plural;
  final String rodape;

  static const compromisso = SerieExclusaoTextos(
    singular: 'compromisso',
    plural: 'compromissos',
    rodape: 'Sai da Agenda, do Google Agenda, do calendário de Escalas e dos avisos. '
        'Compromissos comuns vão para a Lixeira da Agenda (30 dias); '
        'série anual é recriada pela própria série.',
  );

  static const plantao = SerieExclusaoTextos(
    singular: 'plantão',
    plural: 'plantões',
    rodape: 'Sai do calendário de Escalas e dos avisos (o trecho da virada '
        'do mês sai junto).',
  );

  String qtd(int n) => '$n ${n == 1 ? singular : plural}';
}

/// Abre a prévia moderna da lixeira (bottom sheet grande).
///
/// [carregar] lê o grupo; enquanto lê, aparece «Conferindo a série…». Se não
/// for série (ou falhar), mostra a confirmação simples modernizada.
/// Devolve `null` quando a pessoa cancela.
Future<SerieExclusaoEscolha?> showSerieExclusaoPreview(
  BuildContext context, {
  required String titulo,
  required String hora,
  required DateTime dia,
  required Future<SerieGrupo?> Function() carregar,
  Color? cor,
  IconData icon = Icons.event_note_rounded,
  SerieExclusaoTextos textos = SerieExclusaoTextos.compromisso,
}) {
  // Tela cheia (padrão Controle Total): «Retornar» no topo, opções coloridas.
  return Navigator.of(context, rootNavigator: true).push<SerieExclusaoEscolha>(
    MaterialPageRoute<SerieExclusaoEscolha>(
      fullscreenDialog: true,
      builder: (ctx) => Scaffold(
        backgroundColor: ctx.appScaffold,
        body: SafeArea(
          child: SingleChildScrollView(
            child: SerieExclusaoPreview(
              titulo: titulo,
              hora: hora,
              dia: dia,
              carregar: carregar,
              cor: cor,
              icon: icon,
              textos: textos,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Corpo da prévia (público para testes).
class SerieExclusaoPreview extends StatefulWidget {
  const SerieExclusaoPreview({
    super.key,
    required this.titulo,
    required this.hora,
    required this.dia,
    required this.carregar,
    this.cor,
    this.icon = Icons.event_note_rounded,
    this.textos = SerieExclusaoTextos.compromisso,
  });

  final String titulo;
  final String hora;
  final DateTime dia;
  final Future<SerieGrupo?> Function() carregar;
  final Color? cor;
  final IconData icon;
  final SerieExclusaoTextos textos;

  @override
  State<SerieExclusaoPreview> createState() => _SerieExclusaoPreviewState();
}

class _Opcao {
  _Opcao(this.modo, this.alvo);
  final SerieExclusaoModo modo;
  final List<SerieItem> alvo;
}

class _SerieExclusaoPreviewState extends State<SerieExclusaoPreview> {
  bool _carregando = true;
  SerieGrupo? _grupo;
  final Map<SerieExclusaoModo, _Opcao> _opcoes = {};
  SerieExclusaoModo _modo = SerieExclusaoModo.somenteEste;
  bool _verDatas = false;
  String _freq = '';
  final DateTime _hoje = SerieExclusao.soDia(DateTime.now());

  static final _ddmm = DateFormat('dd/MM', 'pt_BR');
  static final _ddmmaa = DateFormat('dd/MM/yyyy', 'pt_BR');
  static DateFormat get _diaSemana => dataNoIdioma('EEE');

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    SerieGrupo? g;
    try {
      g = await widget.carregar();
    } catch (_) {
      g = null;
    }
    if (!mounted) return;
    // Contagens calculadas UMA vez (nada de recalcular no build).
    if (g != null && g.serie) {
      for (final m in SerieExclusaoModo.values) {
        _opcoes[m] = _Opcao(m, SerieExclusao.alvo(g, m, widget.dia));
      }
      if (_opcoes[SerieExclusaoModo.somenteEste]!.alvo.isEmpty) {
        _modo = SerieExclusaoModo.aPartir;
      }
      _freq = SerieExclusao.frequencia(g);
    }
    setState(() {
      _grupo = g;
      _carregando = false;
    });
  }

  bool get _ehSerie => _grupo != null && _grupo!.serie;

  Color get _cor => widget.cor ?? const Color(0xFF14B8A6);

  String _periodo(List<SerieItem> l) {
    if (l.isEmpty) return 'nada para remover';
    final a = l.first.dia;
    final b = l.last.dia;
    if (a == b) return _ddmm.format(a);
    final fmtB = a.year == b.year ? _ddmm : _ddmmaa;
    return '${a.year == b.year ? _ddmm.format(a) : _ddmmaa.format(a)} a ${fmtB.format(b)}';
  }

  void _confirmar() {
    final g = _grupo;
    if (_ehSerie) {
      final op = _opcoes[_modo]!;
      if (op.alvo.isEmpty) return;
      Navigator.of(context).pop(
        SerieExclusaoEscolha(modo: _modo, grupo: g, alvo: op.alvo),
      );
      return;
    }
    Navigator.of(context).pop(SerieExclusaoEscolha(
      modo: SerieExclusaoModo.somenteEste,
      grupo: g,
      alvo: g?.itens ?? const [],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final altura = mq.size.height;
    final Widget corpo;
    if (_carregando) {
      corpo = _blocoCarregando(context);
    } else if (_ehSerie) {
      corpo = SizedBox(height: altura * 0.9, child: _serie(context));
    } else {
      corpo = _unico(context);
    }
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: corpo,
    );
  }

  // ── Partes ───────────────────────────────────────────────────────────────

  Widget _topo(BuildContext context) {
    final cor = context.isDarkMode ? context.appNeon : const Color(0xFF2563EB);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Row(
        children: [
          TextButton.icon(
            key: const ValueKey('serie_exclusao_retornar'),
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(Icons.arrow_back_rounded, color: cor, size: 20),
            label: Text(
              tr('Retornar'),
              style: TextStyle(
                color: cor,
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
            style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
          ),
          const Spacer(),
        ],
      ),
    );
  }

  Widget _cabecalho(BuildContext context, {String? linhaExtra}) {
    final cor = _cor;
    final dark = context.isDarkMode;
    final partes = <String>[
      '${_ddmm.format(widget.dia)} ${_diaSemana.format(widget.dia)}',
      if (widget.hora.trim().isNotEmpty) widget.hora.trim(),
      if (_freq.isNotEmpty) _freq == 'série' ? 'em série' : 'repete: $_freq',
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: context.appPanelDecoration(
        radius: 18,
        borderAccent: cor,
        borderAlpha: 0.35,
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color.lerp(cor, Colors.white, 0.18)!,
                  Color.lerp(cor, Colors.black, 0.2)!,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: cor.withValues(alpha: dark ? 0.4 : 0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Icon(widget.icon, color: Colors.white, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trv(widget.titulo),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    height: 1.15,
                    color: context.appTextPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  trv(partes.join(' · ')),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: context.appTextSecondary,
                  ),
                ),
                if (linhaExtra != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    trv(linhaExtra),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: cor,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _rodape(BuildContext context,
      {required String rotulo, required VoidCallback? onConfirmar}) {
    return Container(
      padding: EdgeInsets.fromLTRB(
          16, 10, 16, 12 + MediaQuery.paddingOf(context).bottom),
      decoration: BoxDecoration(
        color: context.appScaffold,
        border: Border(top: BorderSide(color: context.appBorderSubtle)),
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('serie_exclusao_cancelar'),
              onPressed: () => Navigator.of(context).pop(),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              child: Text(
                tr('Cancelar'),
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              key: const ValueKey('serie_exclusao_confirmar'),
              onPressed: onConfirmar,
              icon: const Icon(Icons.delete_forever_rounded, size: 20),
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  trv(rotulo),
                  maxLines: 1,
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 48),
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _nota(BuildContext context, String texto) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline_rounded,
            size: 16, color: context.appTextSecondary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            trv(texto),
            style: TextStyle(
              fontSize: 12,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: context.appTextSecondary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _blocoCarregando(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _topo(context),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          child: Column(
            children: [
              _cabecalho(context),
              const SizedBox(height: 22),
              const SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(strokeWidth: 2.6),
              ),
              const SizedBox(height: 10),
              Text(
                tr('Conferindo a série…'),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: context.appTextSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Item único: confirmação simples, no mesmo visual.
  Widget _unico(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _topo(context),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Remover este {0}?', [widget.textos.singular]),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: context.appTextPrimary,
                ),
              ),
              const SizedBox(height: 12),
              _cabecalho(context),
              const SizedBox(height: 12),
              _nota(context, widget.textos.rodape),
            ],
          ),
        ),
        _rodape(context, rotulo: tr('Remover'), onConfirmar: _confirmar),
      ],
    );
  }

  Widget _serie(BuildContext context) {
    final g = _grupo!;
    final op = _opcoes[_modo]!;
    final n = op.alvo.length;
    final textos = widget.textos;
    final d = _ddmm.format(widget.dia);
    final itens = <(SerieExclusaoModo, String, String)>[
      (SerieExclusaoModo.somenteEste, 'Somente este dia ($d)', 'Só a data tocada'),
      (
        SerieExclusaoModo.aPartir,
        'A partir desta data ($d em diante)',
        'As anteriores ficam no histórico'
      ),
      (SerieExclusaoModo.todos, 'Todos', 'Inclusive os passados'),
    ];
    final notaAnual = g.tipo == 'a' && _modo != SerieExclusaoModo.somenteEste
        ? ' A repetição anual é encerrada.'
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _topo(context),
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        tr('Remover da série'),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: context.appTextPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _cabecalho(
                        context,
                        linhaExtra:
                            '${textos.qtd(g.itens.length)} na série · ${_periodo(g.itens)}',
                      ),
                      const SizedBox(height: 16),
                      Text(
                        tr('O que você quer remover?'),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: context.appTextPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final (modo, titulo, apoio) in itens) ...[
                        _cardOpcao(
                          context,
                          modo: modo,
                          titulo: trv(titulo),
                          apoio: apoio,
                          alvo: _opcoes[modo]!.alvo,
                        ),
                        const SizedBox(height: 8),
                      ],
                      const SizedBox(height: 4),
                      _toggleDatas(context, n),
                    ],
                  ),
                ),
              ),
              if (_verDatas && n > 0)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  sliver: SliverList.builder(
                    itemCount: n,
                    itemBuilder: (context, i) => _linhaData(context, op.alvo[i]),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                sliver: SliverToBoxAdapter(
                  child: _nota(context, '${textos.rodape}$notaAnual'),
                ),
              ),
            ],
          ),
        ),
        _rodape(
          context,
          rotulo: tr('Confirmar remoção ({0})', [n]),
          onConfirmar: n > 0 ? _confirmar : null,
        ),
      ],
    );
  }

  Widget _cardOpcao(
    BuildContext context, {
    required SerieExclusaoModo modo,
    required String titulo,
    required String apoio,
    required List<SerieItem> alvo,
  }) {
    final sel = _modo == modo;
    final vazio = alvo.isEmpty;
    final cor = modo == SerieExclusaoModo.todos
        ? const Color(0xFFDC2626)
        : (modo == SerieExclusaoModo.aPartir
            ? const Color(0xFFF97316)
            : const Color(0xFF2563EB));
    final dark = context.isDarkMode;
    final resumo = vazio
        ? 'Nada para remover'
        : '${widget.textos.qtd(alvo.length)} · ${_periodo(alvo)}';
    return Opacity(
      opacity: vazio ? 0.5 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('serie_exclusao_${modo.name}'),
          borderRadius: BorderRadius.circular(16),
          onTap: vazio ? null : () => setState(() => _modo = modo),
          child: Ink(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            decoration: BoxDecoration(
              color: sel
                  ? Color.alphaBlend(cor.withValues(alpha: dark ? 0.22 : 0.08),
                      context.appSurface)
                  : (dark ? context.appDarkModuleSurface : context.appSurface),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: sel ? cor : context.appBorderSubtle,
                width: sel ? 2 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: sel
                        ? LinearGradient(
                            colors: [Color.lerp(cor, Colors.white, 0.2)!, cor],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          )
                        : null,
                    color: sel ? null : cor.withValues(alpha: 0.12),
                  ),
                  child: Icon(
                    sel
                        ? Icons.check_rounded
                        : switch (modo) {
                            SerieExclusaoModo.somenteEste =>
                              Icons.event_rounded,
                            SerieExclusaoModo.aPartir =>
                              Icons.fast_forward_rounded,
                            SerieExclusaoModo.todos => Icons.delete_sweep_rounded,
                          },
                    size: 19,
                    color: sel ? Colors.white : cor,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trv(titulo),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          height: 1.15,
                          color: context.appTextPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        trv(resumo),
                        key: ValueKey('serie_exclusao_resumo_${modo.name}'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: dark
                              ? Color.lerp(cor, Colors.white, 0.35)
                              : Color.lerp(cor, Colors.black, 0.2),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        trv(apoio),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: context.appTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _toggleDatas(BuildContext context, int n) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('serie_exclusao_ver_datas'),
        borderRadius: BorderRadius.circular(12),
        onTap: n == 0 ? null : () => setState(() => _verDatas = !_verDatas),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Row(
            children: [
              Icon(Icons.calendar_month_rounded,
                  size: 18, color: context.appTextSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  trv(n == 0
                      ? 'Nenhuma data nesta opção'
                      : (_verDatas
                          ? 'Esconder as datas'
                          : 'Ver as $n ${n == 1 ? 'data' : 'datas'} que saem')),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: context.appTextPrimary,
                  ),
                ),
              ),
              if (n > 0)
                Icon(
                  _verDatas
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  color: context.appTextSecondary,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _linhaData(BuildContext context, SerieItem it) {
    final passado = it.dia.isBefore(_hoje);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: context.appChipIdleBg,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(
              passado ? Icons.history_rounded : Icons.event_rounded,
              size: 16,
              color: context.appTextSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                trv('${_ddmmaa.format(it.dia)} · ${_diaSemana.format(it.dia)}'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: context.appTextPrimary,
                ),
              ),
            ),
            if (passado)
              Text(
                'passado',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: context.appTextSecondary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Cor em hex («#RRGGBB», «AARRGGBB», «0xff…») → [Color]; inválida = null.
Color? serieExclusaoCorDoHex(String? hex) {
  var h = (hex ?? '').trim().replaceAll('#', '').replaceAll('0x', '');
  if (h.isEmpty) return null;
  if (h.length == 6) h = 'FF$h';
  if (h.length > 8) h = h.substring(h.length - 8);
  final v = int.tryParse(h, radix: 16);
  return v == null ? null : Color(v);
}
