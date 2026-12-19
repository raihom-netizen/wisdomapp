import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Descrição rica dos Cursos (29/11/2026).
///
/// O campo continua sendo TEXTO simples no Firestore (`description`) —
/// compatível com tudo o que existe. A «formatação» é por marcas leves:
/// `*negrito*`, `_itálico_`, listas com `•`/`✅`/`-`, separadores `━━━`, e
/// links `https://…`/`www.…` que viram clicáveis na exibição.

/// Limite de legenda do Instagram.
const int kLimiteInstagram = 2200;

/// Caractere invisível (Braille em branco) que o Instagram NÃO apaga —
/// mantém a linha vazia entre parágrafos.
const String kLinhaInvisivel = '⠀';

const List<String> kEmojisRapidos = [
  '📌', '✅', '💰', '📈', '🙏', '🎯', '🔥', '⭐', '👉',
];

const List<String> kEmojisMais = [
  '😀', '😃', '😊', '😍', '🤩', '😎', '🤔', '😮', '😅', '😂', '🥳', '😇',
  '👍', '👏', '🙌', '🤝', '💪', '✍️', '👇', '👆', '☝️', '✌️', '🙋', '🫶',
  '💡', '📚', '📖', '📝', '📊', '📉', '💵', '💳', '🏦', '🪙', '💎', '🧾',
  '🗓️', '⏰', '⏳', '🚀', '🏆', '🥇', '🎓', '🎁', '🎉', '✨', '💥', '⚡',
  '❤️', '💙', '💚', '💛', '🧡', '💜', '🖤', '🤍', '✝️', '🕊️', '🤲', '⛪',
  '⚠️', '❗', '❓', '🔔', '📣', '📢', '🔗', '📍', '🏠', '🌱', '🌟', '☀️',
  '1️⃣', '2️⃣', '3️⃣', '4️⃣', '5️⃣', '6️⃣', '7️⃣', '8️⃣', '9️⃣', '🔟', '➡️', '🔹',
];

const String kSeparador = '━━━━━━━━━━━━';

final RegExp _reLink = RegExp(
  r'((?:https?:\/\/|www\.)[^\s<>()]+[^\s<>().,;:!?"])',
  caseSensitive: false,
);
final RegExp _reNegrito = RegExp(r'\*([^*\n]+)\*');
final RegExp _reItalico = RegExp(r'(?<![\w])_([^_\n]+)_(?![\w])');
final RegExp _reHashtag = RegExp(r'(?<![\w#])#[\wÀ-ÿ]+', unicode: true);

/// Texto modelo de um curso/aula. Partes fixas nos 3 idiomas (tr); o título
/// é do gestor e fica como está.
String textoModeloCurso(String titulo) {
  final t = titulo.isEmpty ? tr('Nome da aula') : titulo;
  return [
    '📖 *$t*',
    '',
    tr('Neste vídeo você vai aprender, passo a passo, a cuidar melhor do seu dinheiro com sabedoria bíblica.'),
    '',
    '✅ ${tr('O que você vai ver:')}',
    '• ${tr('Primeiro ponto da aula')}',
    '• ${tr('Segundo ponto da aula')}',
    '• ${tr('Terceiro ponto da aula')}',
    '',
    '💡 ${tr('Dica: assista até o fim e marque a aula como concluída.')}',
    '',
    '🙏 «${tr('Consagre ao Senhor tudo o que você faz, e os seus planos serão bem-sucedidos.')}» — ${tr('Provérbios 16:3')}',
    '',
    '━━━━━━━━━━',
    'Wisdom App - Sabedoria Financeira',
    'Johnathan Tarley',
  ].join('\n');
}

/// Formata o texto para colar no Instagram: tira espaços no fim das linhas,
/// junta linhas vazias repetidas, divide parágrafos longos, põe o caractere
/// invisível nas linhas vazias e manda as hashtags para o fim.
String formatarParaInstagram(String texto) {
  var t = texto.replaceAll('\r\n', '\n').replaceAll(kLinhaInvisivel, '');
  // Hashtags espalhadas → fim (sem repetir).
  final tags = <String>[];
  final vistos = <String>{};
  for (final m in _reHashtag.allMatches(t)) {
    final tag = m.group(0)!;
    if (vistos.add(tag.toLowerCase())) tags.add(tag);
  }
  // Remove as linhas que eram SÓ hashtags; as hashtags no meio do texto
  // ficam (fazem parte da frase) mas também entram na lista final.
  final linhas = <String>[];
  for (final l in t.split('\n')) {
    final limpa = l.replaceAll(RegExp(r'[ \t]+$'), '');
    final semTags = limpa.replaceAll(_reHashtag, '').trim();
    if (limpa.trim().isNotEmpty && semTags.isEmpty) continue;
    linhas.add(limpa.replaceAll(RegExp(r'^[ \t]+'), ''));
  }
  // Parágrafos curtos: quebra os longos em frases (~280 caracteres).
  final paragrafos = <String>[];
  var atual = <String>[];
  void fechar() {
    if (atual.isEmpty) return;
    paragrafos.add(atual.join('\n'));
    atual = [];
  }

  for (final l in linhas) {
    if (l.trim().isEmpty) {
      fechar();
      continue;
    }
    if (l.length > 280 && !_eItemDeLista(l)) {
      fechar();
      paragrafos.addAll(_quebrarEmFrases(l, 280));
      continue;
    }
    atual.add(l);
  }
  fechar();
  final corpo = paragrafos.join('\n$kLinhaInvisivel\n');
  if (tags.isEmpty) return corpo.trim();
  final tagsJaNoFim = paragrafos.isNotEmpty &&
      _reHashtag.hasMatch(paragrafos.last) &&
      paragrafos.last.replaceAll(_reHashtag, '').trim().isEmpty;
  if (tagsJaNoFim) return corpo.trim();
  return '${corpo.trim()}\n$kLinhaInvisivel\n${tags.join(' ')}';
}

bool _eItemDeLista(String l) {
  final s = l.trimLeft();
  return s.startsWith('•') ||
      s.startsWith('✅') ||
      s.startsWith('- ') ||
      s.startsWith('👉') ||
      RegExp(r'^\d+[.)]\s').hasMatch(s);
}

List<String> _quebrarEmFrases(String l, int max) {
  final frases = l.split(RegExp(r'(?<=[.!?…])\s+'));
  final out = <String>[];
  var buf = StringBuffer();
  for (final f in frases) {
    if (buf.isNotEmpty && buf.length + f.length + 1 > max) {
      out.add(buf.toString().trim());
      buf = StringBuffer();
    }
    buf.write(buf.isEmpty ? f : ' $f');
  }
  if (buf.isNotEmpty) out.add(buf.toString().trim());
  return out;
}

/// Texto pronto para COLAR no Instagram: formata e troca `*negrito*` e
/// `_itálico_` por letras em negrito/itálico Unicode (o Instagram não
/// entende marcas). Letras acentuadas ficam como estão.
String textoParaInstagram(String texto) {
  var t = formatarParaInstagram(texto);
  t = t.replaceAllMapped(_reNegrito, (m) => _unicode(m.group(1)!, true));
  t = t.replaceAllMapped(_reItalico, (m) => _unicode(m.group(1)!, false));
  return t;
}

String _unicode(String s, bool negrito) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x41 && r <= 0x5A) {
      b.writeCharCode((negrito ? 0x1D5D4 : 0x1D608) + (r - 0x41));
    } else if (r >= 0x61 && r <= 0x7A) {
      b.writeCharCode((negrito ? 0x1D5EE : 0x1D622) + (r - 0x61));
    } else if (negrito && r >= 0x30 && r <= 0x39) {
      b.writeCharCode(0x1D7EC + (r - 0x30));
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

/// Mostra a descrição com negrito/itálico/listas renderizados e links
/// clicáveis. Aceita [maxLines] (recolhido «Mostrar mais»).
class DescricaoRicaTexto extends StatefulWidget {
  const DescricaoRicaTexto(
    this.texto, {
    super.key,
    this.style,
    this.maxLines,
    this.corLink,
    this.selecionavel = false,
  });

  final String texto;
  final TextStyle? style;
  final int? maxLines;
  final Color? corLink;
  final bool selecionavel;

  @override
  State<DescricaoRicaTexto> createState() => _DescricaoRicaTextoState();
}

class _DescricaoRicaTextoState extends State<DescricaoRicaTexto> {
  final List<TapGestureRecognizer> _toques = [];

  @override
  void dispose() {
    _limpar();
    super.dispose();
  }

  void _limpar() {
    for (final t in _toques) {
      t.dispose();
    }
    _toques.clear();
  }

  Future<void> _abrir(String link) async {
    final url = link.toLowerCase().startsWith('www.') ? 'https://$link' : link;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  List<InlineSpan> _linha(String linha, TextStyle base, Color corLink) {
    var l = linha;
    // Listas: «- item» / «* item» viram «• item».
    final lista = RegExp(r'^(\s*)[-*]\s+').firstMatch(l);
    if (lista != null) l = '${lista.group(1)}•  ${l.substring(lista.end)}';
    if (l.trim() == kLinhaInvisivel) l = '';

    final spans = <InlineSpan>[];
    // Ordem: links, depois negrito/itálico dentro do resto.
    var pos = 0;
    for (final m in _reLink.allMatches(l)) {
      if (m.start > pos) spans.addAll(_estilos(l.substring(pos, m.start), base));
      final link = m.group(0)!;
      final toque = TapGestureRecognizer()..onTap = () => _abrir(link);
      _toques.add(toque);
      spans.add(TextSpan(
        text: trv(link),
        style: base.copyWith(
          color: corLink,
          decoration: TextDecoration.underline,
          decorationColor: corLink,
          fontWeight: FontWeight.w700,
        ),
        recognizer: toque,
      ));
      pos = m.end;
    }
    if (pos < l.length) spans.addAll(_estilos(l.substring(pos), base));
    return spans;
  }

  List<InlineSpan> _estilos(String s, TextStyle base) {
    final out = <InlineSpan>[];
    // Negrito primeiro; itálico dentro de cada pedaço.
    var pos = 0;
    for (final m in _reNegrito.allMatches(s)) {
      if (m.start > pos) out.addAll(_italico(s.substring(pos, m.start), base));
      out.addAll(_italico(
          m.group(1)!, base.copyWith(fontWeight: FontWeight.w800)));
      pos = m.end;
    }
    if (pos < s.length) out.addAll(_italico(s.substring(pos), base));
    return out;
  }

  List<InlineSpan> _italico(String s, TextStyle base) {
    final out = <InlineSpan>[];
    var pos = 0;
    for (final m in _reItalico.allMatches(s)) {
      if (m.start > pos) out.add(TextSpan(text: trv(s.substring(pos, m.start)), style: base));
      out.add(TextSpan(
          text: trv(m.group(1) ?? ''), style: base.copyWith(fontStyle: FontStyle.italic)));
      pos = m.end;
    }
    if (pos < s.length) out.add(TextSpan(text: trv(s.substring(pos)), style: base));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    _limpar();
    final base = DefaultTextStyle.of(context).style.merge(widget.style);
    final corLink = widget.corLink ??
        (Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF3EA6FF)
            : const Color(0xFF065FD4));
    final linhas = widget.texto.replaceAll('\r\n', '\n').split('\n');
    final filhos = <InlineSpan>[];
    for (var i = 0; i < linhas.length; i++) {
      if (i > 0) filhos.add(TextSpan(text: '\n', style: base));
      filhos.addAll(_linha(linhas[i], base, corLink));
    }
    final span = TextSpan(style: base, children: filhos);
    if (widget.selecionavel && widget.maxLines == null) {
      return SelectableText.rich(span);
    }
    return Text.rich(
      span,
      maxLines: widget.maxLines,
      overflow: widget.maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}

/// Editor da descrição: emojis rápidos (+ seletor), negrito/itálico, listas,
/// separador, «Formatar para Instagram», «Copiar para Instagram», contador
/// 2.200 e prévia (no app e estilo Instagram).
class DescricaoRicaEditor extends StatefulWidget {
  const DescricaoRicaEditor({
    super.key,
    required this.controller,
    this.titulo = 'Descrição',
    this.dica,
    this.tituloDoConteudo,
  });

  final TextEditingController controller;
  final String titulo;
  final String? dica;

  /// Título do vídeo (aparece na prévia).
  final String? tituloDoConteudo;

  @override
  State<DescricaoRicaEditor> createState() => _DescricaoRicaEditorState();
}

class _DescricaoRicaEditorState extends State<DescricaoRicaEditor> {
  final _foco = FocusNode();
  int _previa = 0; // 0 = editar, 1 = no app, 2 = Instagram

  TextEditingController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_mudou);
  }

  @override
  void didUpdateWidget(covariant DescricaoRicaEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_mudou);
      widget.controller.addListener(_mudou);
    }
  }

  @override
  void dispose() {
    _c.removeListener(_mudou);
    _foco.dispose();
    super.dispose();
  }

  void _mudou() {
    if (mounted) setState(() {});
  }

  TextSelection get _sel {
    final s = _c.selection;
    if (!s.isValid) {
      return TextSelection.collapsed(offset: _c.text.length);
    }
    return s;
  }

  void _inserir(String s) {
    final sel = _sel;
    final t = _c.text.replaceRange(sel.start, sel.end, s);
    _c.value = TextEditingValue(
      text: t,
      selection: TextSelection.collapsed(offset: sel.start + s.length),
    );
    _foco.requestFocus();
  }

  void _envolver(String marca) {
    final sel = _sel;
    if (sel.isCollapsed) {
      final t = _c.text.replaceRange(sel.start, sel.end, '$marca$marca');
      _c.value = TextEditingValue(
        text: t,
        selection: TextSelection.collapsed(offset: sel.start + marca.length),
      );
    } else {
      final dentro = _c.text.substring(sel.start, sel.end);
      final t = _c.text
          .replaceRange(sel.start, sel.end, '$marca${dentro.trim()}$marca');
      _c.value = TextEditingValue(
        text: t,
        selection: TextSelection.collapsed(
            offset: sel.start + dentro.trim().length + marca.length * 2),
      );
    }
    _foco.requestFocus();
  }

  /// Prefixa as linhas selecionadas (ou a linha atual) com [marca].
  void _lista(String marca) {
    final sel = _sel;
    final texto = _c.text;
    final ini = texto.lastIndexOf('\n', sel.start == 0 ? 0 : sel.start - 1) + 1;
    var fim = texto.indexOf('\n', sel.end);
    if (fim < 0) fim = texto.length;
    final bloco = texto.substring(ini, fim);
    final novo = bloco
        .split('\n')
        .map((l) {
          final s = l.replaceFirst(RegExp(r'^\s*(•|✅|-|\*)\s*'), '');
          return '$marca $s';
        })
        .join('\n');
    final t = texto.replaceRange(ini, fim, novo);
    _c.value = TextEditingValue(
      text: t,
      selection: TextSelection.collapsed(offset: ini + novo.length),
    );
    _foco.requestFocus();
  }

  void _separador() {
    final sel = _sel;
    final antes = _c.text.substring(0, sel.start);
    final precisaQuebra = antes.isNotEmpty && !antes.endsWith('\n');
    _inserir('${precisaQuebra ? '\n' : ''}$kSeparador\n');
  }

  void _formatarInstagram() {
    final novo = formatarParaInstagram(_c.text);
    if (novo == _c.text) {
      _aviso('Texto já está no formato do Instagram.');
      return;
    }
    _c.value = TextEditingValue(
      text: novo,
      selection: TextSelection.collapsed(offset: novo.length),
    );
    _aviso('Pronto! Parágrafos e hashtags ajustados para o Instagram.');
  }

  Future<void> _copiarInstagram() async {
    final t = textoParaInstagram(_c.text);
    await Clipboard.setData(ClipboardData(text: t));
    _aviso(t.characters.length > kLimiteInstagram
        ? 'Copiado — mas passa de 2.200 caracteres; o Instagram vai cortar.'
        : 'Copiado! É só colar na legenda do Instagram.');
  }

  void _aviso(String msg) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content: Text(trv(msg)),
      behavior: SnackBarBehavior.floating,
    ));
  }

  /// Texto modelo (dono, 19/12/2026): explica o vídeo em blocos, com emojis,
  /// pronto para Instagram (sem quebras perdidas) e assinado no fim com
  /// «Wisdom App - Sabedoria Financeira» e o nome do Tarley. Se já houver
  /// texto, pergunta antes de trocar.
  Future<void> _textoModelo() async {
    if (_c.text.trim().isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(tr('Usar o texto modelo?')),
          content: Text(tr('O texto atual da descrição será trocado pelo modelo.')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(d, false),
                child: Text(tr('Cancelar'))),
            FilledButton(
                onPressed: () => Navigator.pop(d, true),
                child: Text(tr('Usar modelo'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    final titulo = (widget.tituloDoConteudo ?? '').trim();
    _c.text = textoModeloCurso(titulo);
    _c.selection = TextSelection.collapsed(offset: _c.text.length);
    setState(() {});
  }

  Future<void> _maisEmojis() async {
    final e = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: GridView.count(
            shrinkWrap: true,
            crossAxisCount: 8,
            children: [
              for (final e in kEmojisMais)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => Navigator.pop(ctx, e),
                  child: Center(
                      child: Text(trv(e), style: const TextStyle(fontSize: 24))),
                ),
            ],
          ),
        ),
      ),
    );
    if (e != null) _inserir(e);
  }

  @override
  Widget build(BuildContext context) {
    final escuro = Theme.of(context).brightness == Brightness.dark;
    final n = _c.text.characters.length;
    final passou = n > kLimiteInstagram;
    final corContador = passou
        ? const Color(0xFFDC2626)
        : (n > kLimiteInstagram * 0.9
            ? const Color(0xFFD97706)
            : const Color(0xFF16A34A));
    final borda = escuro ? Colors.white24 : const Color(0xFFE2E8F0);

    return Container(
      decoration: BoxDecoration(
        color: escuro ? const Color(0xFF111827) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borda),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                  colors: [Color(0xFF7C3AED), Color(0xFFDB2777)]),
            ),
            child: Row(
              children: [
                const Icon(Icons.edit_note_rounded, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    trv(widget.titulo),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w900),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    trv('$n/2.200'),
                    style: TextStyle(
                      color: corContador,
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Emojis rápidos.
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              children: [
                for (final e in kEmojisRapidos)
                  _BotaoEmoji(emoji: e, onTap: () => _inserir(e)),
                _BotaoFerramenta(
                  icone: Icons.add_reaction_outlined,
                  rotulo: tr('Mais'),
                  cor: const Color(0xFFF59E0B),
                  onTap: _maisEmojis,
                ),
              ],
            ),
          ),
          // Formatação.
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              children: [
                _BotaoFerramenta(
                    icone: Icons.format_bold_rounded,
                    rotulo: tr('Negrito'),
                    cor: const Color(0xFF2563EB),
                    onTap: () => _envolver('*')),
                _BotaoFerramenta(
                    icone: Icons.format_italic_rounded,
                    rotulo: tr('Itálico'),
                    cor: const Color(0xFF0891B2),
                    onTap: () => _envolver('_')),
                _BotaoFerramenta(
                    icone: Icons.format_list_bulleted_rounded,
                    rotulo: tr('Lista •'),
                    cor: const Color(0xFF7C3AED),
                    onTap: () => _lista('•')),
                _BotaoFerramenta(
                    icone: Icons.checklist_rounded,
                    rotulo: tr('Lista ✅'),
                    cor: const Color(0xFF16A34A),
                    onTap: () => _lista('✅')),
                _BotaoFerramenta(
                    icone: Icons.horizontal_rule_rounded,
                    rotulo: tr('Separador'),
                    cor: const Color(0xFF64748B),
                    onTap: _separador),
              ],
            ),
          ),
          // Alternar: editar / prévia no app / prévia Instagram.
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final o in const [
                  (0, 'Editar', Icons.edit_rounded),
                  (1, 'Prévia no app', Icons.phone_android_rounded),
                  (2, 'Prévia Instagram', Icons.camera_alt_rounded),
                ])
                  ChoiceChip(
                    avatar: Icon(o.$3, size: 16),
                    label: Text(trv(o.$2)),
                    selected: _previa == o.$1,
                    onSelected: (_) => setState(() => _previa = o.$1),
                  ),
              ],
            ),
          ),
          if (_previa == 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              child: TextField(
                controller: _c,
                focusNode: _foco,
                minLines: 5,
                maxLines: 14,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: trv(widget.dica ??
                      'Conte do que se trata o vídeo. Use *negrito*, '
                          '_itálico_, listas e emojis.'),
                  filled: true,
                  fillColor: escuro
                      ? Colors.white.withValues(alpha: 0.04)
                      : const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: borda),
                  ),
                ),
              ),
            )
          else if (_previa == 1)
            _PreviaApp(texto: trv(_c.text), titulo: trvN(widget.tituloDoConteudo))
          else
            _PreviaInstagram(texto: trv(textoParaInstagram(_c.text))),
          if (passou)
            Padding(
              padding: EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Text(
                tr('Passou de 2.200 caracteres: no app aparece tudo, mas o '
                'Instagram corta o excesso.'),
                style: TextStyle(
                    color: Color(0xFFDC2626),
                    fontWeight: FontWeight.w700,
                    fontSize: 12),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _textoModelo,
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0A2540)),
                  icon: const Icon(Icons.article_rounded, size: 18),
                  label: Text(tr('Texto modelo')),
                ),
                FilledButton.icon(
                  onPressed: _c.text.trim().isEmpty ? null : _formatarInstagram,
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFDB2777)),
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                  label: Text(tr('Formatar para Instagram')),
                ),
                OutlinedButton.icon(
                  onPressed: _c.text.trim().isEmpty ? null : _copiarInstagram,
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: Text(tr('Copiar para Instagram')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BotaoEmoji extends StatelessWidget {
  const _BotaoEmoji({required this.emoji, required this.onTap});

  final String emoji;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          width: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(trv(emoji), style: const TextStyle(fontSize: 20)),
        ),
      ),
    );
  }
}

class _BotaoFerramenta extends StatelessWidget {
  const _BotaoFerramenta({
    required this.icone,
    required this.rotulo,
    required this.cor,
    required this.onTap,
  });

  final IconData icone;
  final String rotulo;
  final Color cor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Material(
        color: cor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icone, size: 18, color: cor),
                const SizedBox(width: 4),
                Text(trv(rotulo),
                    style: TextStyle(
                        color: cor, fontWeight: FontWeight.w800, fontSize: 12.5)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviaApp extends StatelessWidget {
  const _PreviaApp({required this.texto, this.titulo});

  final String texto;
  final String? titulo;

  @override
  Widget build(BuildContext context) {
    final escuro = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: escuro ? const Color(0xFF1F2937) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
        border: const Border(
            left: BorderSide(color: Color(0xFF2563EB), width: 4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if ((titulo ?? '').trim().isNotEmpty) ...[
            Text(trv(titulo!.trim()),
                style: const TextStyle(
                    fontWeight: FontWeight.w900, fontSize: 15)),
            const SizedBox(height: 6),
          ],
          texto.trim().isEmpty
              ? Text(tr('A descrição aparece aqui.'),
                  style: TextStyle(fontStyle: FontStyle.italic))
              : DescricaoRicaTexto(texto,
                  style: const TextStyle(fontSize: 13.5, height: 1.45)),
        ],
      ),
    );
  }
}

class _PreviaInstagram extends StatelessWidget {
  const _PreviaInstagram({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 6,
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [
                Color(0xFFF58529),
                Color(0xFFDD2A7B),
                Color(0xFF8134AF),
                Color(0xFF515BD4),
              ]),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: Color(0xFFDD2A7B),
                  child: Icon(Icons.person, size: 16, color: Colors.white),
                ),
                SizedBox(width: 8),
                Flexible(
                  child: Text('seu_perfil',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.w800,
                          fontSize: 13)),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Text(
              trv(texto.trim().isEmpty ? 'A legenda aparece aqui.' : texto),
              style: const TextStyle(
                  color: Colors.black, fontSize: 13.5, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
