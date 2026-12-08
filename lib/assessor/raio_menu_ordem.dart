import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 🔠 Botões do Raio SEMPRE legíveis e menu em ordem (padrão Controle Total,
/// dono 08/12/2026): no celular um botão por linha; rótulo nunca miúdo; menu de
/// boas-vindas em A→Z, cada botão com a sua cor; «✋ Organizar a ordem».

/// Celular (largura < 520): UM botão por linha.
const double kRaioLarguraCelular = 520;

/// Chave para ordenar A→Z: sem acento, minúscula, sem emoji/símbolo no início.
String raioChaveAz(String t) {
  const de = 'áàâãäéèêëíìîïóòôõöúùûüçÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ';
  const para = 'aaaaaeeeeiiiiooooouuuucAAAAAEEEEIIIIOOOOOUUUUC';
  final b = StringBuffer();
  for (final c in t.split('')) {
    final i = de.indexOf(c);
    b.write(i < 0 ? c : para[i]);
  }
  final s = b.toString().toLowerCase();
  // Ignora emoji/símbolos antes da primeira letra ou número.
  final m = RegExp(r'[a-z0-9]').firstMatch(s);
  return (m == null ? s : s.substring(m.start)).trim();
}

/// Um item do menu de boas-vindas do Raio: emoji, texto (o que é enviado) e cor.
class RaioItemMenu {
  const RaioItemMenu(this.emoji, this.texto, this.cor);

  final String emoji;
  final String texto;
  final Color cor;

  /// Chave estável da ordem gravada.
  String get id => texto;
}

/// Ordem própria do menu do Raio, gravada no aparelho (vazia = A→Z).
class RaioMenuOrdem {
  RaioMenuOrdem._();

  static const chave = 'raio_menu_ordem_v1';

  static Future<List<String>> ler() async {
    try {
      return (await SharedPreferences.getInstance()).getStringList(chave) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// Lista vazia = «A→Z» (sem ordem própria; itens novos entram no lugar certo).
  static Future<void> gravar(List<String> ordem) async {
    try {
      final sp = await SharedPreferences.getInstance();
      if (ordem.isEmpty) {
        await sp.remove(chave);
      } else {
        await sp.setStringList(chave, ordem);
      }
    } catch (_) {}
  }

  /// Itens em A→Z; com ordem salva, nessa ordem (os que não estão nela vão
  /// para o fim, em A→Z). [primeiro] (ex.: login/entrar) fica sempre no topo.
  static List<RaioItemMenu> ordenar(List<RaioItemMenu> itens, List<String> ordem,
      {bool Function(RaioItemMenu)? primeiro}) {
    final az = [...itens]..sort((a, b) => raioChaveAz(a.texto).compareTo(raioChaveAz(b.texto)));
    var out = az;
    if (ordem.isNotEmpty) {
      int pos(RaioItemMenu b) {
        final i = ordem.indexOf(b.id);
        return i < 0 ? 1 << 20 : i;
      }

      final idx = {for (var i = 0; i < az.length; i++) az[i]: i};
      out = [...az]
        ..sort((a, b) {
          final c = pos(a).compareTo(pos(b));
          return c != 0 ? c : idx[a]!.compareTo(idx[b]!);
        });
    }
    if (primeiro != null) {
      final topo = out.where(primeiro).toList();
      if (topo.isNotEmpty) out = [...topo, ...out.where((b) => !primeiro(b))];
    }
    return out;
  }
}

/// 🔠 Rótulo de botão SEMPRE legível (dono, 08/12/2026: «letra tão pequena que
/// nem dá para ler»). Cabe numa linha encolhendo no máximo 12% → uma linha;
/// senão quebra em até 2 linhas entre palavras, no tamanho normal.
class RaioRotuloLegivel extends StatelessWidget {
  const RaioRotuloLegivel(this.texto, {super.key, required this.style, this.textAlign = TextAlign.center});

  final String texto;
  final TextStyle style;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final tp = TextPainter(
        text: TextSpan(text: texto, style: style),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      if (!c.maxWidth.isFinite || tp.width * 0.88 <= c.maxWidth) {
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(texto, maxLines: 1, softWrap: false, textAlign: textAlign, style: style),
        );
      }
      return Text(texto, textAlign: textAlign, maxLines: 2, softWrap: true, style: style.copyWith(height: 1.15));
    });
  }
}

/// Botão do menu do Raio com a SUA cor: fundo claro (cor a 12% sobre branco),
/// borda da cor e letra azul-marinho.
class RaioBotaoColorido extends StatelessWidget {
  const RaioBotaoColorido({super.key, required this.emoji, required this.texto, required this.cor, this.onTap});

  final String emoji;
  final String texto;
  final Color cor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: Material(
        color: Color.alphaBlend(cor.withValues(alpha: 0.12), Colors.white),
        shape: RoundedRectangleBorder(borderRadius: radius, side: BorderSide(color: cor.withValues(alpha: 0.75), width: 1.6)),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              if (emoji.isNotEmpty) ...[Text(emoji, style: const TextStyle(fontSize: 20)), const SizedBox(width: 8)],
              Flexible(
                child: RaioRotuloLegivel(texto,
                    style: const TextStyle(color: Color(0xFF0A2540), fontWeight: FontWeight.w800, fontSize: 14)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Distribui botões: no celular (< 520) UM por linha, na largura toda; web larga
/// em `Wrap`.
class RaioBotoesLegiveis extends StatelessWidget {
  const RaioBotoesLegiveis({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final largura = c.maxWidth.isFinite ? c.maxWidth : MediaQuery.sizeOf(context).width;
      if (largura < kRaioLarguraCelular) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            children[i],
          ],
        ]);
      }
      return Wrap(spacing: 8, runSpacing: 8, children: children);
    });
  }
}

/// ✋ Organizar a ordem dos botões do menu do Raio (padrão CT, 08/12/2026):
/// tela cheia, arrasta para mudar, «Ordem A→Z», Cancelar · Gravar embaixo.
/// Devolve a nova ordem (ids); lista vazia = A→Z; `null` = cancelou.
class RaioOrganizarMenuPage extends StatefulWidget {
  const RaioOrganizarMenuPage({super.key, required this.itens});

  final List<RaioItemMenu> itens;

  @override
  State<RaioOrganizarMenuPage> createState() => _RaioOrganizarMenuPageState();
}

class _RaioOrganizarMenuPageState extends State<RaioOrganizarMenuPage> {
  late final List<RaioItemMenu> _l = [...widget.itens];
  bool _az = false;

  void _ordemAz() {
    setState(() {
      _l.sort((a, b) => raioChaveAz(a.texto).compareTo(raioChaveAz(b.texto)));
      _az = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FB),
      appBar: AppBar(
        foregroundColor: Colors.white,
        automaticallyImplyLeading: false,
        leadingWidth: 120,
        leading: TextButton.icon(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          label: const Text('Retornar', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
        ),
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Text('✋ Ordem dos botões', style: TextStyle(fontWeight: FontWeight.w900, color: Colors.white)),
        ),
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xFF071A33), Color(0xFF0A2540), Color(0xFF173A6E)]),
            border: Border(bottom: BorderSide(color: Color(0xB3D4AF37), width: 2)),
          ),
        ),
      ),
      body: Column(children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          color: const Color(0xFFFFF8E1),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Segure ☰ e arraste para mudar a ordem do menu do Raio.',
                  style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0A2540))),
              ActionChip(
                avatar: const Icon(Icons.sort_by_alpha_rounded, size: 18, color: Color(0xFF0A2540)),
                label: const Text('Ordem A→Z', style: TextStyle(fontWeight: FontWeight.w800)),
                backgroundColor: Colors.white,
                side: const BorderSide(color: Color(0xFFD4AF37)),
                onPressed: _ordemAz,
              ),
            ],
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            buildDefaultDragHandles: false,
            itemCount: _l.length,
            onReorderItem: (a, b) => setState(() {
              _l.insert(b, _l.removeAt(a));
              _az = false;
            }),
            itemBuilder: (context, i) {
              final b = _l[i];
              final cor = b.cor;
              return Padding(
                key: ValueKey(b.id),
                padding: const EdgeInsets.only(bottom: 8),
                child: ReorderableDelayedDragStartListener(
                  index: i,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
                    decoration: BoxDecoration(
                      color: Color.alphaBlend(cor.withValues(alpha: 0.12), Colors.white),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: cor.withValues(alpha: 0.75), width: 1.6),
                    ),
                    child: Row(children: [
                      if (b.emoji.isNotEmpty) ...[
                        Text(b.emoji, style: const TextStyle(fontSize: 24)),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Text(b.texto,
                            maxLines: 2,
                            style:
                                const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Color(0xFF0A2540))),
                      ),
                      ReorderableDragStartListener(
                        index: i,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Icon(Icons.drag_handle_rounded, color: cor),
                        ),
                      ),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Row(children: [
              Expanded(
                child: FilledButton.icon(
                  style:
                      FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626), minimumSize: const Size(0, 50)),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                  label: const RaioRotuloLegivel('Cancelar', style: TextStyle(fontWeight: FontWeight.w900)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style:
                      FilledButton.styleFrom(backgroundColor: const Color(0xFF15803D), minimumSize: const Size(0, 50)),
                  // A→Z gravado = sem ordem própria (novos botões entram no lugar certo).
                  onPressed: () => Navigator.pop(context, _az ? <String>[] : [for (final b in _l) b.id]),
                  icon: const Icon(Icons.check_rounded),
                  label: const RaioRotuloLegivel('Gravar', style: TextStyle(fontWeight: FontWeight.w900)),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
