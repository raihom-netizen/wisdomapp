import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../utils/firestore_user_doc_id.dart';
import 'raio_cartao.dart';
import 'raio_modelo.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/traducao_conteudo.dart';

/// «O Raio ⚡ avisa o usuário» (02/12/2026) — mesmo pacote do Controle
/// Total / MoovaUp / Gestão Yahweh.
///
/// Caixa de entrada no servidor: `users/{uid}/raio_mensagens/{id}` (o
/// servidor cria — `functions/raio_mensagens.js`; o app só marca `lida` /
/// `lidaEm`) e o contador `users/{uid}/raio_estado/contador` (`naoLidas` +
/// prévia da última), mantido SÓ pelo servidor. O app escuta UM doc para
/// piscar o botão do Raio e mostrar o cartão do Início.

/// Mensagem da caixa de entrada do Raio.
@immutable
class RaioAviso {
  const RaioAviso({
    required this.id,
    required this.titulo,
    this.corpo = const [],
    this.emoji = '⚡',
    this.cor = const Color(0xFF2563EB),
    this.tipo = '',
    this.criadaEm,
    this.lida = false,
    this.acaoRota = '',
    this.acaoRotulo = '',
    this.acaoArgs = const {},
    this.jaNoIdioma = false,
  });

  factory RaioAviso.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    final acao = m['acao'] is Map ? Map<String, dynamic>.from(m['acao'] as Map) : const <String, dynamic>{};
    final args = acao['args'] is Map ? Map<String, dynamic>.from(acao['args'] as Map) : const <String, dynamic>{};
    final c = m['criadaEm'];
    final emoji = (m['emoji'] ?? '').toString().trim();
    // 🌐 Mensagem montada pelo servidor já no idioma da pessoa (`idioma`): vai
    // como está — não passa pelo tradutor (pode ter dado do usuário).
    final pronto = (m['idioma'] ?? '').toString().isNotEmpty;
    return RaioAviso(
      id: d.id,
      jaNoIdioma: pronto,
      titulo: trv(pronto ? (m['titulo'] ?? '').toString().trim() : trc((m['titulo'] ?? '').toString().trim())),
      corpo: [
        for (final l in (m['corpo'] is List ? m['corpo'] as List : const []))
          if ((l ?? '').toString().trim().isNotEmpty) l.toString().trim(),
      ],
      emoji: emoji.isEmpty ? '⚡' : emoji,
      cor: raioCorHex((m['cor'] ?? '').toString()),
      tipo: (m['tipo'] ?? '').toString(),
      criadaEm: c is Timestamp ? c.toDate() : null,
      lida: m['lida'] == true,
      acaoRota: (acao['rota'] ?? '').toString().trim(),
      acaoRotulo: (acao['rotulo'] ?? '').toString().trim(),
      acaoArgs: {for (final e in args.entries) e.key: (e.value ?? '').toString()},
    );
  }

  final String id;
  final String titulo;
  final List<String> corpo;
  final bool jaNoIdioma;
  final String emoji;
  final Color cor;
  final String tipo;
  final DateTime? criadaEm;
  final bool lida;
  final String acaoRota;
  final String acaoRotulo;
  final Map<String, String> acaoArgs;

  /// Comando do botão do cartão, tratado pelo chat (`RaioChatPage._comando`).
  String get comando {
    switch (acaoRota) {
      case '':
        return '';
      case 'financeiro':
        return 'financeiro_conta:${acaoArgs['financeAccountId'] ?? ''}';
      case 'admin_mercadopago':
        return 'admin:mercadopago';
      case 'planos':
      case 'licenca_renovar':
        return 'rota:/escolha-plano';
      default:
        // Rota do app (`/algo`) ou comando/módulo já pronto (`admin:x`, `agenda`).
        return acaoRota.startsWith('/') ? 'rota:$acaoRota' : acaoRota;
    }
  }

  /// «02/12 às 14:35» no relógio de Brasília.
  String get quando {
    final c = criadaEm;
    if (c == null) return '';
    final b = c.toUtc().subtract(const Duration(hours: 3));
    String d2(int v) => v.toString().padLeft(2, '0');
    return '${d2(b.day)}/${d2(b.month)} às ${d2(b.hour)}:${d2(b.minute)}';
  }

  /// Cartão colorido do Raio (padrão de todos os projetos).
  RaioCard toCard() => RaioCard(
        tipo: 'aviso',
        titulo: trv(jaNoIdioma ? titulo : trc(titulo.isEmpty ? 'Mensagem do Raio' : titulo)),
        emoji: emoji,
        cor: cor,
        subtitulo: trc(quando.isEmpty ? tr('📬 Mensagem do Raio') : tr('📬 Mensagem do Raio · {0}', [quando])),
        linhas: [for (final l in corpo) RaioCardLinha(texto: trv(jaNoIdioma ? l : trc(l)))],
        acaoRotulo: acaoRotulo,
        acaoModulo: comando,
      );
}

/// Estado do contador (`raio_estado/contador`).
@immutable
class RaioAvisosEstado {
  const RaioAvisosEstado({this.naoLidas = 0, this.ultimaId = '', this.ultimaTitulo = '', this.ultimaPrevia = '', this.ultimaEmoji = '⚡', this.ultimaCor = const Color(0xFF2563EB), this.ultimaJaNoIdioma = false});

  factory RaioAvisosEstado.fromMap(Map<String, dynamic>? m) {
    if (m == null) return const RaioAvisosEstado();
    final u = m['ultima'] is Map ? Map<String, dynamic>.from(m['ultima'] as Map) : const <String, dynamic>{};
    final n = m['naoLidas'];
    final emoji = (u['emoji'] ?? '').toString().trim();
    return RaioAvisosEstado(
      naoLidas: n is num ? n.toInt().clamp(0, 9999) : 0,
      ultimaId: (u['id'] ?? '').toString(),
      ultimaTitulo: (u['titulo'] ?? '').toString(),
      ultimaPrevia: (u['previa'] ?? '').toString(),
      ultimaEmoji: emoji.isEmpty ? '⚡' : emoji,
      ultimaCor: raioCorHex((u['cor'] ?? '').toString()),
      ultimaJaNoIdioma: (u['idioma'] ?? '').toString().isNotEmpty,
    );
  }

  /// Última mensagem já veio no idioma da pessoa (não passa pelo tradutor).
  final bool ultimaJaNoIdioma;

  final int naoLidas;
  final String ultimaId;
  final String ultimaTitulo;
  final String ultimaPrevia;
  final String ultimaEmoji;
  final Color ultimaCor;
}

class RaioAvisosService {
  RaioAvisosService._();
  static final RaioAvisosService instance = RaioAvisosService._();

  static const _col = 'raio_mensagens';

  /// Doc do usuário na sessão (sub-login usa o do titular, como o resto do app).
  String get uid => firestoreUserDocIdForAppShell(FirebaseAuth.instance.currentUser?.uid ?? '');

  /// Contador de não lidas — UMA escuta para o app inteiro (botão do Raio e
  /// cartão do Início leem daqui).
  final ValueNotifier<RaioAvisosEstado> estado = ValueNotifier(const RaioAvisosEstado());
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _sub;
  String _uidLigado = '';

  /// Liga a escuta do contador (idempotente; troca se o usuário mudar).
  void ligar([String? uidShell]) {
    final u = (uidShell == null || uidShell.isEmpty) ? uid : firestoreUserDocIdForAppShell(uidShell);
    if (u.isEmpty || u == _uidLigado) return;
    _sub?.cancel();
    _uidLigado = u;
    estado.value = const RaioAvisosEstado();
    _sub = FirebaseFirestore.instance
        .collection('users')
        .doc(u)
        .collection('raio_estado')
        .doc('contador')
        .snapshots()
        .listen(
      (s) => estado.value = RaioAvisosEstado.fromMap(s.data()),
      onError: (_) {
        // Regra ainda não publicada / sem rede: o botão só não pisca.
      },
    );
  }

  void desligar() {
    _sub?.cancel();
    _sub = null;
    _uidLigado = '';
    estado.value = const RaioAvisosEstado();
  }

  /// Últimas mensagens (as não lidas sempre entre elas: são as mais novas).
  Stream<List<RaioAviso>> mensagens({int limite = 20}) {
    final u = uid;
    if (u.isEmpty) return const Stream.empty();
    return FirebaseFirestore.instance
        .collection('users')
        .doc(u)
        .collection(_col)
        .orderBy('criadaEm', descending: true)
        .limit(limite)
        .snapshots()
        .map((s) => [for (final d in s.docs) RaioAviso.fromDoc(d)]);
  }

  /// Marca como lidas (lote; a regra só aceita `lida`/`lidaEm`).
  Future<void> marcarLidas(Iterable<String> ids) async {
    final u = uid;
    final lista = ids.where((e) => e.isNotEmpty).toSet().toList();
    if (u.isEmpty || lista.isEmpty) return;
    final col = FirebaseFirestore.instance.collection('users').doc(u).collection(_col);
    for (var i = 0; i < lista.length; i += 400) {
      final b = FirebaseFirestore.instance.batch();
      for (final id in lista.skip(i).take(400)) {
        b.update(col.doc(id), {'lida': true, 'lidaEm': FieldValue.serverTimestamp()});
      }
      try {
        await b.commit();
      } catch (e) {
        debugPrint('RaioAvisosService.marcarLidas: $e');
      }
    }
  }

  // ── pedido para abrir o chat (push, link /raio?msg=, cartão do Início) ──

  /// O shell escuta e abre o chat do Raio na mensagem [mensagemPendente].
  final ValueNotifier<int> pedidos = ValueNotifier<int>(0);

  /// `true` até o shell atender (app aberto pelo push antes do shell existir).
  bool pendente = false;
  String? mensagemPendente;

  void pedirAbrir([String? mensagemId]) {
    final id = (mensagemId ?? '').trim();
    mensagemPendente = id.isEmpty ? null : id;
    pendente = true;
    pedidos.value++;
  }

  /// O shell chama ao atender: devolve o id (ou null) e limpa o pedido.
  String? consumirPedido() {
    final id = mensagemPendente;
    pendente = false;
    mensagemPendente = null;
    return id;
  }
}

/// Pulso leve (escala) enquanto [ativo]; parado com «reduzir movimento».
class RaioPulsante extends StatefulWidget {
  const RaioPulsante({super.key, required this.ativo, required this.child, this.escala = 0.09});

  final bool ativo;
  final Widget child;
  final double escala;

  @override
  State<RaioPulsante> createState() => _RaioPulsanteState();
}

class _RaioPulsanteState extends State<RaioPulsante> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  bool _reduzir(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  void _sincronizar() {
    if (!mounted) return;
    final animar = widget.ativo && !_reduzir(context);
    if (animar && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!animar && (_c.isAnimating || _c.value != 0)) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sincronizar();
  }

  @override
  void didUpdateWidget(covariant RaioPulsante oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sincronizar();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_c.value);
        return Transform.scale(scale: 1 + widget.escala * t, child: child);
      },
    );
  }
}

/// Selo vermelho com o número de não lidas (canto do Raio).
class RaioSeloNaoLidas extends StatelessWidget {
  const RaioSeloNaoLidas({super.key, required this.n});

  final int n;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFDC2626),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Text(
        trc(n > 99 ? '99+' : '$n'),
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11, height: 1.1),
      ),
    );
  }
}

/// Botão do Raio com pulso + selo de não lidas (Raio SOLTO, sem bolinha).
class RaioAvatarComAvisos extends StatelessWidget {
  const RaioAvatarComAvisos({super.key, this.tamanho = 58});

  final double tamanho;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<RaioAvisosEstado>(
      valueListenable: RaioAvisosService.instance.estado,
      builder: (context, e, _) {
        final n = e.naoLidas;
        return Semantics(
          label: trvN(n > 0 ? 'Raio: $n mensagem${n == 1 ? '' : 's'} nova${n == 1 ? '' : 's'}' : null),
          child: SizedBox(
            width: tamanho + 8,
            height: tamanho + 8,
            child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
              RaioPulsante(ativo: n > 0, child: RaioAvatar(tamanho: tamanho)),
              if (n > 0) Positioned(right: -2, top: -2, child: RaioSeloNaoLidas(n: n)),
            ]),
          ),
        );
      },
    );
  }
}

/// Cartão do TOPO do Início: «⚡ Raio — você tem N mensagem(ns) nova(s)» com a
/// prévia da última; pisca enquanto houver não lida; some quando não houver.
class RaioAvisosCartaoInicio extends StatefulWidget {
  const RaioAvisosCartaoInicio({super.key});

  @override
  State<RaioAvisosCartaoInicio> createState() => _RaioAvisosCartaoInicioState();
}

class _RaioAvisosCartaoInicioState extends State<RaioAvisosCartaoInicio> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void initState() {
    super.initState();
    RaioAvisosService.instance.ligar();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _animar(bool ativo) {
    final reduzir = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (ativo && !reduzir) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else if (_c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<RaioAvisosEstado>(
      valueListenable: RaioAvisosService.instance.estado,
      builder: (context, e, _) {
        final n = e.naoLidas;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _animar(n > 0);
        });
        if (n <= 0) return const SizedBox.shrink();
        final titulo = n == 1 ? 'você tem 1 mensagem nova' : 'você tem $n mensagens novas';
        final previa = [
          if (e.ultimaTitulo.isNotEmpty) '${e.ultimaEmoji} ${e.ultimaTitulo}',
          if (e.ultimaPrevia.isNotEmpty) e.ultimaPrevia,
        ].join(' — ');
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, child) {
              final t = Curves.easeInOut.transform(_c.value);
              return DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFF5B301).withValues(alpha: 0.20 + 0.35 * t),
                      blurRadius: 10 + 14 * t,
                      spreadRadius: 1 + 2 * t,
                    ),
                  ],
                ),
                child: child,
              );
            },
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => RaioAvisosService.instance.pedirAbrir(e.ultimaId),
                child: Ink(
                  padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    gradient: const LinearGradient(colors: [Color(0xFF08214F), Color(0xFF0C2D6B), Color(0xFF1E5BD6)]),
                    border: Border.all(color: const Color(0xFFF5B301), width: 1.6),
                  ),
                  child: Row(children: [
                    Stack(clipBehavior: Clip.none, children: [
                      const RaioAvatar(tamanho: 46),
                      Positioned(right: -6, top: -6, child: RaioSeloNaoLidas(n: n)),
                    ]),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text.rich(
                          TextSpan(children: [
                            const TextSpan(text: '⚡ Raio', style: TextStyle(color: Color(0xFFF5B301), fontWeight: FontWeight.w900)),
                            TextSpan(text: trv(' — ${trv(titulo)}')),
                          ]),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14.5),
                        ),
                        if (previa.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            trv(e.ultimaJaNoIdioma ? previa : trc(previa)),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.88), fontSize: 12.5, height: 1.3),
                          ),
                        ],
                      ]),
                    ),
                    const SizedBox(width: 8),
                    const Icon(Icons.chevron_right_rounded, color: Color(0xFFFFE08A), size: 26),
                  ]),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
