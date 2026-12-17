import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../widgets/fast_text_field.dart';
import 'package:intl/intl.dart';

import '../utils/admin_user_search.dart';
import '../services/user_client_telemetry_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_context.dart';
import '../widgets/shell_keyboard_bottom_pad.dart';
import '../widgets/home_start_module_picker.dart';
import '../widgets/module_header_premium.dart';
import '../widgets/admin/admin_page_shell.dart';
import '../widgets/admin_delegate_email_section.dart';
import '../widgets/admin/admin_user_360_extras.dart';
import '../utils/admin_load_guard.dart';
import '../utils/admin_users_pager.dart';
import '../widgets/admin/admin_ui_kit.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Painel admin WISDOMAPP: visão 360° por utilizador (uso, versão do cliente, convênio, MP, mensagem push).
class AdminUsuariosInteligenciaTab extends StatefulWidget {
  final bool adminCanEdit;

  const AdminUsuariosInteligenciaTab({
    super.key,
    this.adminCanEdit = true,
  });

  @override
  State<AdminUsuariosInteligenciaTab> createState() =>
      _AdminUsuariosInteligenciaTabState();
}

class _AdminUsuariosInteligenciaTabState
    extends State<AdminUsuariosInteligenciaTab> {
  final _searchCtrl = TextEditingController();
  String? _selectedUid;
  String _filter = '';
  Timer? _filterDebounce;
  // 02/10/2026: lista em PÁGINAS (`.get()` + cursor, «Carregar mais») e
  // busca por prefixo no servidor — antes escutava até 2000 docs ao vivo.
  final AdminUsersPager _pager = AdminUsersPager();
  String _buscaServidorPara = '';
  bool _buscandoServidor = false;
  Object? _erroBuscaServidor;

  @override
  void initState() {
    super.initState();
    _pager.addListener(_onPager);
    unawaited(_pager.reload());
  }

  void _onPager() {
    if (mounted) setState(() {});
  }

  Future<void> _buscarNoServidor() async {
    final q = _filter.trim();
    if (q.length < 2 || q == _buscaServidorPara) return;
    _buscaServidorPara = q;
    setState(() {
      _buscandoServidor = true;
      _erroBuscaServidor = null;
    });
    try {
      final achados = await adminSearchUsersServer(q);
      if (!mounted) return;
      _pager.merge(achados);
    } catch (e) {
      _buscaServidorPara = '';
      if (mounted) setState(() => _erroBuscaServidor = e);
    } finally {
      if (mounted) setState(() => _buscandoServidor = false);
    }
  }

  void _onSearchChanged(String v) {
    _filterDebounce?.cancel();
    _filterDebounce = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      setState(() => _filter = v);
      unawaited(_buscarNoServidor());
    });
  }

  void _applySearchNow() {
    _filterDebounce?.cancel();
    setState(() => _filter = _searchCtrl.text);
    unawaited(_buscarNoServidor());
  }

  @override
  void dispose() {
    _pager.removeListener(_onPager);
    _pager.dispose();
    _filterDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  String _userLabel(Map<String, dynamic> d, String id) {
    final name = adminUserDisplayName(d);
    final email = (d['email'] ?? '').toString().trim();
    if (name.isNotEmpty) return name;
    if (email.isNotEmpty) return email;
    return id;
  }

  String _userSubtitle(Map<String, dynamic> d) {
    final email = (d['email'] ?? '').toString().trim();
    final plan = (d['plan'] ?? d['licensePlan'] ?? '').toString().trim();
    final pid = (d['partnershipId'] ?? '').toString().trim();
    final pname = (d['partnershipName'] ?? '').toString().trim();
    final bits = <String>[];
    if (email.isNotEmpty) bits.add(email);
    final delegate = (d['authorizedDelegateEmail'] ?? '').toString().trim();
    if (delegate.isNotEmpty) bits.add('Autorizado: $delegate');
    if (plan.isNotEmpty) bits.add(plan);
    if (pid.isNotEmpty) {
      bits.add(pname.isNotEmpty ? 'Convênio: $pname' : 'Convênio: $pid');
    }
    return bits.join(' · ');
  }

  /// Valor bruto de `users.data.clientTelemetry.platform` (web, android, ios, …).
  String? _telemetryPlatformRaw(Map<String, dynamic> d) {
    final t = d['clientTelemetry'];
    if (t is! Map) return null;
    final p = t['platform'];
    final s = (p ?? '').toString().trim();
    return s.isEmpty ? null : s;
  }

  String _telemetryPlatformTooltip(Map<String, dynamic> d) {
    final raw = _telemetryPlatformRaw(d);
    if (raw == null) {
      return 'Última plataforma: ainda não registada (utilizador não abriu o app recentemente).';
    }
    return 'Última plataforma: ${UserClientTelemetryService.platformDisplayPt(raw)}';
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _filterDocs(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final q = _filter.trim();
    if (q.isEmpty) return docs;
    return docs
        .where((doc) => adminUserHasCompleteEmail(doc.data()))
        .where((doc) => adminUserMatchesSearch(doc.data(), doc.id, q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final narrow = w < 900;
    final phoneDetail = narrow && _selectedUid != null;
    final pad = AdminPageShell.listPadding(
      context,
      top: phoneDetail ? 4 : 8,
    );

    return Padding(
      padding: pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!phoneDetail) ...[
            ModuleHeaderPremium(
              title: tr('WISDOMAPP 360°'),
              icon: Icons.hub_rounded,
              dense: narrow,
              subtitleFontSize: narrow ? 11.5 : null,
              subtitle:
                  tr('WISDOMAPP — uso estimado, plataforma (Web / Android / iPhone), versão, tela inicial, convênio, Mercado Pago e push individual.'),
            ),
            SizedBox(height: narrow ? 10 : 16),
            FastTextField(
              controller: _searchCtrl,
              textInputAction: TextInputAction.search,
              enableSuggestions: false,
              autocorrect: false,
              smartDashesType: SmartDashesType.disabled,
              smartQuotesType: SmartQuotesType.disabled,
              scrollPadding: EdgeInsets.only(
                bottom: 80 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              onSubmitted: (_) {
                _applySearchNow();
                FocusManager.instance.primaryFocus?.unfocus();
              },
              onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
              decoration: InputDecoration(
                hintText: tr('Buscar por nome, e-mail ou UID…'),
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                fillColor: context.isDarkMode ? context.appInputFill : Colors.white,
                isDense: narrow,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: narrow ? 12 : 14,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: context.isDarkMode ? context.appChipIdleBorder : Colors.grey.shade300),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: context.isDarkMode ? context.appChipIdleBorder : Colors.grey.shade300),
                ),
              ),
              onChanged: _onSearchChanged,
            ),
            SizedBox(height: narrow ? 8 : 12),
          ],
          Expanded(
            child: Builder(
              builder: (context) {
                if (_pager.error != null && _pager.docs.isEmpty) {
                  return ListView(
                    children: [
                      AdminErroCard(
                        erro: _pager.error,
                        onTentar: () => unawaited(_pager.reload()),
                      ),
                    ],
                  );
                }
                if (!_pager.loadedOnce) {
                  return const Center(
                    child: AdminCarregando(texto: 'Carregando os usuários…'),
                  );
                }
                final filtered = _filterDocs(_pager.docs);
                if (narrow) {
                  if (_selectedUid == null) {
                    return _buildUserList(filtered, narrow: true);
                  }
                  return _Usuario360Detail(
                    canEdit: widget.adminCanEdit,
                    uid: _selectedUid!,
                    onBack: () => setState(() => _selectedUid = null),
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: (w * 0.34).clamp(280.0, 420.0),
                      child: _buildUserList(filtered, narrow: false),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _selectedUid == null
                          ? _emptyDetail()
                          : _Usuario360Detail(
                              uid: _selectedUid!,
                              onBack: null,
                              canEdit: widget.adminCanEdit,
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyDetail() {
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AdminUi.cardOf(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AdminUi.bordaOf(context)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.touch_app_rounded,
              size: 48, color: context.isDarkMode ? context.appTextMuted : Colors.grey.shade400),
          const SizedBox(height: 12),
          Text(
            tr('Selecione um utilizador à esquerda'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tr('Verá gráficos de volume, último lançamento, versão do app, convênio e totais de pagamento.'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AdminUi.apoioOf(context), height: 1.35),
          ),
        ],
      ),
    );
  }

  /// Fim da lista: busca no servidor, erro da página e «Carregar mais».
  Widget _rodapeLista() {
    final itens = <Widget>[];
    if (_buscandoServidor) {
      itens.add(const LinearProgressIndicator(minHeight: 2));
    }
    if (_erroBuscaServidor != null) {
      itens.add(AdminErroCard(
        erro: _erroBuscaServidor,
        titulo: tr('A busca no servidor falhou'),
        onTentar: () => unawaited(_buscarNoServidor()),
      ));
    }
    if (_pager.error != null && _pager.docs.isNotEmpty) {
      itens.add(AdminErroCard(
        erro: _pager.error,
        titulo: tr('Não deu para carregar mais'),
        onTentar: () => unawaited(_pager.loadMore()),
      ));
    } else if (_pager.loading) {
      itens.add(const Padding(
        padding: EdgeInsets.all(12),
        child: Center(child: CircularProgressIndicator()),
      ));
    } else if (_pager.hasMore) {
      itens.add(Center(
        child: TextButton.icon(
          onPressed: () => unawaited(_pager.loadMore()),
          icon: const Icon(Icons.expand_more_rounded, size: 18),
          label: Text('Carregar mais (${_pager.docs.length}'
              '${_pager.total == null ? '' : ' de ${_pager.total}'})'),
        ),
      ));
    } else {
      itens.add(Center(
        child: Text(tr('{0} usuário(s) carregado(s).', [_pager.docs.length]),
            style: TextStyle(fontSize: 12, color: AdminUi.apoioOf(context))),
      ));
    }
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(mainAxisSize: MainAxisSize.min, children: itens),
    );
  }

  Widget _buildUserList(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs, {
    required bool narrow,
  }) {
    if (docs.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 24),
          Center(
            child: Text(
              tr('Nenhum utilizador neste filtro.'),
              style: TextStyle(color: AdminUi.apoioOf(context)),
            ),
          ),
          _rodapeLista(),
        ],
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: AdminUi.cardOf(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AdminUi.bordaOf(context)),
      ),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: docs.length + 1,
        separatorBuilder: (_, __) => Divider(height: 1, color: context.isDarkMode ? context.appBorderSubtle : Colors.grey.shade100),
        itemBuilder: (context, i) {
          if (i == docs.length) return _rodapeLista();
          final doc = docs[i];
          final d = doc.data();
          final sel = _selectedUid == doc.id;
          final platformRaw = _telemetryPlatformRaw(d);
          return Material(
            color: sel ? AppColors.primary.withValues(alpha: 0.08) : Colors.transparent,
            child: InkWell(
              onTap: () => setState(() => _selectedUid = doc.id),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: narrow ? 14 : 12,
                ),
                child: Row(
                  children: [
                    if ((d['partnershipId'] ?? '').toString().trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Tooltip(
                          message: tr('Utilizador com convênio vinculado'),
                          child: Icon(
                            Icons.handshake_rounded,
                            size: 22,
                            color: Colors.indigo.shade600,
                          ),
                        ),
                      ),
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: AppColors.deepBlue.withValues(alpha: 0.12),
                      child: Text(
                        _userLabel(d, doc.id).isNotEmpty
                            ? _userLabel(d, doc.id)[0].toUpperCase()
                            : '?',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppColors.deepBlue,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _userLabel(d, doc.id),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: context.isDarkMode ? context.appTextPrimary : Colors.grey.shade900,
                            ),
                          ),
                          if (_userSubtitle(d).isNotEmpty)
                            Text(
                              _userSubtitle(d),
                              maxLines: narrow ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: AdminUi.apoioOf(context),
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              platformRaw == null
                                  ? tr('App: sem telemetria ainda')
                                  : tr('App: {0}', [UserClientTelemetryService.platformDisplayPt(platformRaw)]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: platformRaw == null
                                    ? FontWeight.w500
                                    : FontWeight.w700,
                                color: platformRaw == null
                                    ? (context.isDarkMode ? context.appTextMuted : Colors.grey.shade500)
                                    : (context.isDarkMode ? context.appTextSecondary : Colors.grey.shade700),
                                fontStyle: platformRaw == null
                                    ? FontStyle.italic
                                    : FontStyle.normal,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Tooltip(
                      message: _telemetryPlatformTooltip(d),
                      child: Icon(
                        UserClientTelemetryService.platformIcon(platformRaw),
                        size: 22,
                        color: platformRaw == null
                            ? (context.isDarkMode ? context.appTextMuted : Colors.grey.shade400)
                            : AppColors.primary,
                      ),
                    ),
                    if (narrow)
                      Icon(Icons.chevron_right_rounded, color: context.isDarkMode ? context.appTextMuted : Colors.grey.shade400),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Usuario360Detail extends StatefulWidget {
  final String uid;
  final VoidCallback? onBack;
  final bool canEdit;

  const _Usuario360Detail({
    required this.uid,
    this.onBack,
    this.canEdit = true,
  });

  @override
  State<_Usuario360Detail> createState() => _Usuario360DetailState();
}

class _Usuario360DetailState extends State<_Usuario360Detail> {
  bool _sendingPush = false;
  late Future<_UsageBundle> _usageFuture;

  /// Escutas guardadas por uid (antes `.snapshots()` dentro do build: a cada
  /// rebuild uma escuta nova — no Firestore Web isso trava e fica girando).
  late Stream<DocumentSnapshot<Map<String, dynamic>>> _userStream;
  late Stream<DocumentSnapshot<Map<String, dynamic>>> _planStream;

  void _bindStreams() {
    _userStream = AdminLoadGuard.primeiroDadoComPrazo(
      FirebaseFirestore.instance.collection('users').doc(widget.uid).snapshots(),
      oQue: 'o usuário',
    );
    _planStream = homePlanningRef(widget.uid).snapshots();
  }

  @override
  void initState() {
    super.initState();
    _usageFuture = _loadUsage(widget.uid);
    _bindStreams();
  }

  @override
  void didUpdateWidget(covariant _Usuario360Detail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid) {
      _usageFuture = _loadUsage(widget.uid);
      _bindStreams();
    }
  }

  void _refreshUsage() {
    setState(() => _usageFuture = _loadUsage(widget.uid));
  }

  Future<void> _openMessageSheet() async {
    final titleCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();
    final urlCtrl = TextEditingController();

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final inset = AppKeyboardInsets.of(ctx);
        final maxH = MediaQuery.sizeOf(ctx).height * 0.88;
        return Padding(
          padding: EdgeInsets.only(bottom: inset),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxH),
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                decoration: BoxDecoration(
                  color: AdminUi.cardOf(ctx),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                Row(
                  children: [
                    const Icon(Icons.notifications_active_rounded,
                        color: AppColors.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        tr('Mensagem + push'),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                Text(
                  tr('Cria um documento em notifications — a Cloud Function envia FCM se houver deviceTokens.'),
                  style: TextStyle(fontSize: 12, height: 1.35, color: ctx.isDarkMode ? ctx.appTextSecondary : Colors.black54),
                ),
                const SizedBox(height: 14),
                FastTextField(
                  controller: titleCtrl,
                  textInputAction: TextInputAction.next,
                  enableSuggestions: false,
                  autocorrect: false,
                  scrollPadding: EdgeInsets.only(bottom: 120 + inset),
                  onSubmitted: (_) => FocusScope.of(ctx).nextFocus(),
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                  decoration: InputDecoration(
                    labelText: tr('Título'),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                FastTextField(
                  controller: bodyCtrl,
                  maxLines: 4,
                  minLines: 2,
                  textInputAction: TextInputAction.newline,
                  enableSuggestions: false,
                  autocorrect: false,
                  scrollPadding: EdgeInsets.only(bottom: 120 + inset),
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                  decoration: InputDecoration(
                    labelText: tr('Mensagem'),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                FastTextField(
                  controller: urlCtrl,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.done,
                  enableSuggestions: false,
                  autocorrect: false,
                  scrollPadding: EdgeInsets.only(bottom: 120 + inset),
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                  decoration: InputDecoration(
                    labelText: tr('URL (opcional, ex. /financeiro)'),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.send_rounded),
                  label: Text(tr('Enviar')),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 48),
                  ),
                ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    if (ok != true || !mounted) {
      titleCtrl.dispose();
      bodyCtrl.dispose();
      urlCtrl.dispose();
      return;
    }

    final title = titleCtrl.text.trim();
    final body = bodyCtrl.text.trim();
    final url = urlCtrl.text.trim();
    titleCtrl.dispose();
    bodyCtrl.dispose();
    urlCtrl.dispose();

    if (title.isEmpty || body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Preencha título e mensagem.'))),
      );
      return;
    }

    setState(() => _sendingPush = true);
    try {
      await AdminLoadGuard.comPrazo(FirebaseFirestore.instance
          .collection('users')
          .doc(widget.uid)
          .collection('notifications')
          .add({
        'title': title,
        'body': body,
        if (url.isNotEmpty) 'url': url,
        'fromAdmin': true,
        'createdAt': FieldValue.serverTimestamp(),
      }), oQue: 'a gravação');
      if (mounted) {
        _refreshUsage();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Notificação criada. Push será enviado se o utilizador tiver tokens.')),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Erro: {0}', [e]))),
        );
      }
    } finally {
      if (mounted) setState(() => _sendingPush = false);
    }
  }

  /// Com prazo: sem resposta vira erro com «Tentar de novo» (não gira para sempre).
  Future<_UsageBundle> _loadUsage(String uid) => AdminLoadGuard.comPrazo(
        _loadUsageSemPrazo(uid),
        prazo: AdminLoadGuard.longo,
        oQue: 'o uso do usuário',
      );

  Future<_UsageBundle> _loadUsageSemPrazo(String uid) async {
    final db = FirebaseFirestore.instance;
    final uref = db.collection('users').doc(uid);

    Future<int> count(String col) async {
      final c = await uref.collection(col).count().get();
      return c.count ?? 0;
    }

    // Último lançamento, contagens e pagamentos em paralelo (antes em fila).
    final leituras = await Future.wait<Object>([
      uref.collection('transactions').orderBy('date', descending: true).limit(1).get(),
      db.collection('mp_payments').where('uid', isEqualTo: uid).get(),
      Future.wait<int>([
        count('transactions'),
        count('finance_accounts'),
        count('reminders'),
        count('goals'),
        count('bank_connections'),
      ]),
    ]);
    final lastTxSnap = leituras[0] as QuerySnapshot<Map<String, dynamic>>;

    DateTime? lastTxDate;
    if (lastTxSnap.docs.isNotEmpty) {
      final t = lastTxSnap.docs.first.data()['date'];
      if (t is Timestamp) lastTxDate = t.toDate();
    }

    final counts = leituras[2] as List<int>;
    final tx = counts[0];
    final financeAccounts = counts[1];
    final reminders = counts[2];
    final goals = counts[3];
    final bankConnections = counts[4];

    final mpSnap = leituras[1] as QuerySnapshot<Map<String, dynamic>>;
    double mpTotal = 0;
    int mpApproved = 0;
    for (final d in mpSnap.docs) {
      final data = d.data();
      if ((data['status'] ?? '').toString() != 'approved') continue;
      if (data['isOutgoing'] == true) continue;
      mpApproved++;
      final raw = data['raw'];
      if (raw is Map) {
        final amt = raw['transaction_amount'];
        if (amt is num) mpTotal += amt.toDouble();
      }
    }

    Map<String, dynamic>? partnership;
    final userSnap = await uref.get();
    final userData = userSnap.data() ?? {};
    final pid = (userData['partnershipId'] ?? '').toString().trim();
    if (pid.isNotEmpty) {
      try {
        final pSnap = await db.collection('partnerships').doc(pid).get();
        if (pSnap.exists) partnership = pSnap.data();
      } catch (_) {
        // Convênio é só detalhe: sem ele o 360 abre igual.
      }
    }

    return _UsageBundle(
      transactions: tx,
      financeAccounts: financeAccounts,
      reminders: reminders,
      goals: goals,
      bankConnections: bankConnections,
      lastTransactionAt: lastTxDate,
      mpTotalApproved: mpTotal,
      mpApprovedCount: mpApproved,
      partnership: partnership,
      partnershipId: pid,
    );
  }

  double _estimateStorageKb(_UsageBundle b) {
    return b.transactions * 2.8 +
        b.financeAccounts * 1.5 +
        b.reminders * 1.2 +
        b.goals * 1.0 +
        b.bankConnections * 0.8 +
        48;
  }

  @override
  Widget build(BuildContext context) {
    final onBack = widget.onBack;
    return Container(
      decoration: BoxDecoration(
        color: AdminUi.cardOf(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AdminUi.bordaOf(context)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (onBack != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: onBack,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  icon: const Icon(Icons.arrow_back_rounded),
                  label: Text(tr('Lista de utilizadores')),
                ),
              ),
            ),
          Expanded(
            child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: _userStream,
              builder: (context, userSnap) {
                if (userSnap.hasError && !userSnap.hasData) {
                  return ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      AdminErroCard(
                        erro: userSnap.error,
                        onTentar: () => setState(_bindStreams),
                      ),
                    ],
                  );
                }
                if (!userSnap.hasData) {
                  return const Center(
                    child: AdminCarregando(texto: 'Carregando o usuário…'),
                  );
                }
                if (!userSnap.data!.exists) {
                  return Center(child: Text(tr('Utilizador não encontrado.')));
                }
                final u = userSnap.data!.data() ?? {};
                final tel = u['clientTelemetry'];
                Map<String, dynamic>? telMap;
                if (tel is Map) telMap = Map<String, dynamic>.from(tel);

                return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  stream: _planStream,
                  builder: (context, planSnap) {
                    int? startIdx;
                    if (planSnap.hasData && planSnap.data!.exists) {
                      final p = planSnap.data!.data() ?? {};
                      final v = p[kHomeDefaultStartModuleField];
                      if (v is int) {
                        startIdx = normalizeHomeStartModuleIndex(v);
                      } else if (v is num) {
                        startIdx = normalizeHomeStartModuleIndex(v.toInt());
                      }
                    }
                    final startLabel = startIdx != null
                        ? (kHomeDefaultStartModuleLabels[startIdx] ??
                            'Índice $startIdx')
                        : 'Padrão (Financeiro)';

                    return FutureBuilder<_UsageBundle>(
                      future: _usageFuture,
                      builder: (context, usageSnap) {
                        final usage = usageSnap.data;
                        final df = DateFormat('dd/MM/yyyy HH:mm');

                        return LayoutBuilder(
                          builder: (context, constraints) {
                            final compactHeader = constraints.maxWidth < 520;
                            return ListView(
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              padding: EdgeInsets.fromLTRB(
                                compactHeader ? 12 : 18,
                                8,
                                compactHeader ? 12 : 18,
                                24 + MediaQuery.paddingOf(context).bottom,
                              ),
                              children: [
                                _buildDetailHeader(
                                  u: u,
                                  compact: compactHeader,
                                ),
                            _metricRow(
                              'Plano',
                              (u['plan'] ?? u['licensePlan'] ?? '—').toString(),
                              Icons.verified_rounded,
                            ),
                            if ((u['app'] ?? '').toString().trim().isNotEmpty)
                              _metricRow(
                                'Sistema (app)',
                                (u['app'] ?? '').toString(),
                                Icons.apps_rounded,
                              ),
                            _metricRow(
                              'Tela inicial',
                              startLabel,
                              Icons.home_work_rounded,
                            ),
                            _metricRow(
                              'Último lançamento (financeiro)',
                              usage?.lastTransactionAt != null
                                  ? df.format(usage!.lastTransactionAt!)
                                  : (usageSnap.connectionState ==
                                          ConnectionState.waiting
                                      ? '…'
                                      : 'Sem lançamentos'),
                              Icons.event_available_rounded,
                            ),
                            _metricRow(
                              'Onde usa o app',
                              telMap == null
                                  ? 'Ainda sem ping (Web / Android / iPhone)'
                                  : UserClientTelemetryService.platformDisplayPt(
                                      telMap['platform'],
                                    ),
                              UserClientTelemetryService.platformIcon(
                                telMap == null ? null : telMap['platform'],
                              ),
                            ),
                            _metricRow(
                              'Versão no cliente (telemetria)',
                              telMap == null
                                  ? 'Ainda sem ping'
                                  : '${telMap['appVersion'] ?? '?'} · build ${telMap['buildNumber'] ?? '?'}',
                              Icons.system_update_rounded,
                            ),
                            _metricRow(
                              'Último ping',
                              _formatTs(telMap?['lastPingAt'], df),
                              Icons.schedule_rounded,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              tr('Gráfico: volume de dados (proxy por contagens de documentos).'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (usage != null) ...[
                              LayoutBuilder(
                                builder: (context, chartBox) {
                                  if (chartBox.maxWidth < 360) {
                                    return _VolumeMetricsCompact(usage);
                                  }
                                  return SizedBox(
                                    height: chartBox.maxWidth < 480 ? 220 : 200,
                                    child: _VolumeBarChart(
                                      usage,
                                      compact: chartBox.maxWidth < 520,
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(height: 16),
                              _financeCard(usage, u, compact: compactHeader),
                              const SizedBox(height: 12),
                              _storageCard(usage),
                            ] else if (usageSnap.hasError)
                              Text(tr('Erro ao carregar métricas: {0}', [usageSnap.error]))
                            else
                              const Padding(
                                padding: EdgeInsets.all(24),
                                child: Center(child: CircularProgressIndicator()),
                              ),
                            const SizedBox(height: 20),
                            AdminUser360ExtrasPanel(
                              uid: widget.uid,
                              userEmail: (u['email'] ?? '').toString(),
                              canEdit: widget.canEdit,
                            ),
                              ],
                            );
                          },
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailHeader({
    required Map<String, dynamic> u,
    required bool compact,
  }) {
    final name = (u['name'] ?? widget.uid).toString();
    final email = (u['email'] ?? '').toString();
    final delegateEmail = ((u['authorizedDelegateEmail'] ?? '') as String)
        .trim()
        .toLowerCase();
    final delegateSection = AdminDelegateEmailSection(
      principalUid: widget.uid,
      principalEmail: email,
      authorizedEmail: delegateEmail.isEmpty ? null : delegateEmail,
    );
    final nameBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: TextStyle(
            fontSize: compact ? 18 : 20,
            fontWeight: FontWeight.w800,
          ),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        if (email.isNotEmpty)
          Text(
            email,
            style: TextStyle(
              color: AdminUi.apoioOf(context),
              fontSize: compact ? 12 : 13,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        delegateSection,
        const SizedBox(height: 6),
        Text(
          tr('UID: {0}', [widget.uid]),
          style: TextStyle(
            fontSize: 10,
            color: context.isDarkMode ? context.appTextMuted : Colors.grey.shade500,
            fontFamily: 'monospace',
            height: 1.35,
          ),
          softWrap: true,
        ),
      ],
    );
    final refreshBtn = IconButton(
      tooltip: tr('Atualizar métricas'),
      onPressed: _refreshUsage,
      style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      icon: const Icon(Icons.refresh_rounded),
    );
    final msgBtn = FilledButton.tonalIcon(
      onPressed: _sendingPush ? null : _openMessageSheet,
      style: FilledButton.styleFrom(
        minimumSize: Size(compact ? double.infinity : 0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
      icon: _sendingPush
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.campaign_rounded),
      label: Text(tr('Mensagem + push')),
    );
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: nameBlock),
              refreshBtn,
            ],
          ),
          const SizedBox(height: 10),
          msgBtn,
          const SizedBox(height: 16),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: nameBlock),
            refreshBtn,
            const SizedBox(width: 4),
            msgBtn,
          ],
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  String _formatTs(dynamic t, DateFormat df) {
    if (t is Timestamp) return df.format(t.toDate());
    return '—';
  }

  Widget _metricRow(String label, String value, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AdminUi.apoioOf(context),
                    letterSpacing: 0.2,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                  softWrap: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _financeCard(_UsageBundle b, Map<String, dynamic> u, {bool compact = false}) {
    final currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final cost = (b.partnership?['costPerUser'] as num?)?.toDouble();
    final rev = (b.partnership?['revenuePerUser'] as num?)?.toDouble();
    final margin = (cost != null && rev != null) ? rev - cost : null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF0F172A),
            AppColors.deepBlue.withValues(alpha: 0.95),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Receita Mercado Pago (aprovados)'),
            style: TextStyle(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            currency.format(b.mpTotalApproved),
            style: TextStyle(
              color: Colors.white,
              fontSize: compact ? 20 : 22,
              fontWeight: FontWeight.w800,
            ),
            softWrap: true,
          ),
          Text(
            tr('{0} pagamento(s) aprovado(s) · sem saídas admin', [b.mpApprovedCount]),
            style: const TextStyle(color: Colors.white54, fontSize: 11),
          ),
          const SizedBox(height: 14),
          if (b.partnershipId.isNotEmpty) ...[
            const Divider(color: Colors.white24),
            Text(
              tr('Convênio: {0}', [b.partnershipId]),
              style: const TextStyle(
                color: Colors.white70,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              cost != null
                  ? tr('Custo ref. / usuário: {0}', [currency.format(cost)])
                  : tr('Custo ref. / usuário: —'),
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
            Text(
              rev != null
                  ? tr('Receita ref. / usuário: {0}', [currency.format(rev)])
                  : tr('Receita ref. / usuário: —'),
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
            if (margin != null)
              Text(
                tr('Margem ref. (contrato): {0}', [currency.format(margin)]),
                style: const TextStyle(
                  color: Color(0xFF6EE7B7),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            const SizedBox(height: 6),
            Text(
              tr('Valores de convênio são referência do cadastro — não substituem o somatório MP acima.'),
              style: TextStyle(color: Colors.white38, fontSize: 10, height: 1.3),
            ),
          ] else
            Text(
              tr('Sem partnershipId neste utilizador.'),
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
        ],
      ),
    );
  }

  Widget _storageCard(_UsageBundle b) {
    final kb = _estimateStorageKb(b);
    final mb = kb / 1024;
    final label = mb >= 1
        ? '~${mb.toStringAsFixed(2)} MB (estimativa Firestore)'
        : '~${kb.toStringAsFixed(0)} KB (estimativa Firestore)';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.appChipIdleBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AdminUi.bordaOf(context)),
      ),
      child: Row(
        children: [
          Icon(Icons.storage_rounded, color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade700),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Espaço estimado no banco'),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: context.isDarkMode ? context.appTextPrimary : Colors.grey.shade800,
                  ),
                ),
                Text(
                  label,
                  style: TextStyle(fontSize: 12, color: AdminUi.apoioOf(context)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _UsageBundle {
  final int transactions;
  final int financeAccounts;
  final int reminders;
  final int goals;
  final int bankConnections;
  final DateTime? lastTransactionAt;
  final double mpTotalApproved;
  final int mpApprovedCount;
  final Map<String, dynamic>? partnership;
  final String partnershipId;

  _UsageBundle({
    required this.transactions,
    required this.financeAccounts,
    required this.reminders,
    required this.goals,
    required this.bankConnections,
    required this.lastTransactionAt,
    required this.mpTotalApproved,
    required this.mpApprovedCount,
    required this.partnership,
    required this.partnershipId,
  });
}

class _VolumeBarChart extends StatelessWidget {
  final _UsageBundle b;
  final bool compact;

  const _VolumeBarChart(this.b, {this.compact = false});

  @override
  Widget build(BuildContext context) {
    final maxV = [
      b.transactions,
      b.financeAccounts,
      b.reminders,
      b.goals,
      b.bankConnections,
    ].reduce((a, c) => a > c ? a : c).toDouble().clamp(1, 999999);

    final data = [
      (compact ? 'Trans.' : 'Transações', b.transactions.toDouble(), const Color(0xFF2563EB)),
      (compact ? 'Contas' : 'Contas fin.', b.financeAccounts.toDouble(), const Color(0xFF0D9488)),
      (compact ? 'Lembr.' : 'Lembretes', b.reminders.toDouble(), const Color(0xFFEA580C)),
      (compact ? 'Obj.' : 'Objetivos', b.goals.toDouble(), const Color(0xFF7C3AED)),
      (compact ? 'O. Fin.' : 'Open Finance', b.bankConnections.toDouble(), const Color(0xFF64748B)),
    ];

    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        maxY: maxV * 1.15,
        barTouchData: BarTouchData(enabled: true),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: compact ? 32 : 36,
              getTitlesWidget: (v, m) => Text(
                v >= 1000 ? '${(v / 1000).toStringAsFixed(1)}k' : v.toInt().toString(),
                style: TextStyle(fontSize: 10, color: AdminUi.apoioOf(context)),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: compact ? 36 : 28,
              getTitlesWidget: (v, m) {
                final i = v.round().clamp(0, data.length - 1);
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    data[i].$1,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: compact ? 9 : 10, color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade700),
                  ),
                );
              },
            ),
          ),
        ),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: maxV > 10 ? (maxV / 4).ceilToDouble() : 1,
          getDrawingHorizontalLine: (v) => FlLine(
            color: AdminUi.bordaOf(context),
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        barGroups: [
          for (int i = 0; i < data.length; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: data[i].$2,
                  width: compact ? 14 : 18,
                  borderRadius: BorderRadius.circular(6),
                  gradient: LinearGradient(
                    colors: [data[i].$3, data[i].$3.withValues(alpha: 0.75)],
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Lista compacta de volume — legível em telemóveis estreitos (evita gráfico cortado).
class _VolumeMetricsCompact extends StatelessWidget {
  final _UsageBundle b;

  const _VolumeMetricsCompact(this.b);

  @override
  Widget build(BuildContext context) {
    final maxV = [
      b.transactions,
      b.financeAccounts,
      b.reminders,
      b.goals,
      b.bankConnections,
    ].reduce((a, c) => a > c ? a : c).toDouble().clamp(1, 999999);

    final rows = [
      ('Transações', b.transactions, const Color(0xFF2563EB)),
      ('Contas financeiras', b.financeAccounts, const Color(0xFF0D9488)),
      ('Lembretes', b.reminders, const Color(0xFFEA580C)),
      ('Objetivos', b.goals, const Color(0xFF7C3AED)),
      ('Open Finance', b.bankConnections, const Color(0xFF64748B)),
    ];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.appChipIdleBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AdminUi.bordaOf(context)),
      ),
      child: Column(
        children: [
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 88,
                    child: Text(
                      row.$1,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: row.$2 / maxV,
                        minHeight: 10,
                        backgroundColor: AdminUi.bordaOf(context),
                        color: row.$3,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${row.$2}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: row.$3,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Pré-visualização 360° a partir da lista **Usuários** do admin (olho).
Future<void> openAdminUser360Preview(
  BuildContext context, {
  required String uid,
  String displayName = '',
  String email = '',
  bool canEdit = true,
}) {
  final name = displayName.trim();
  final mail = email.trim();
  final title = name.isNotEmpty ? name : (mail.isNotEmpty ? mail : uid);

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Fechar visão 360°',
    barrierColor: Colors.black.withValues(alpha: 0.52),
    transitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (ctx, _, __) {
      final pad = MediaQuery.paddingOf(ctx);
      final size = MediaQuery.sizeOf(ctx);
      final insetH = size.width < 600 ? 8.0 : 20.0;
      final insetV = size.height < 700 ? 8.0 : 16.0;
      return SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            insetH,
            insetV + pad.top * 0.15,
            insetH,
            insetV + pad.bottom,
          ),
          child: Material(
            color: Colors.transparent,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Container(
                constraints: BoxConstraints(maxHeight: size.height * 0.94),
                decoration: BoxDecoration(
                  color: ctx.isDarkMode ? ctx.appScaffold : const Color(0xFFF4F7FA),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.deepBlue.withValues(alpha: 0.22),
                      blurRadius: 32,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _AdminUser360PreviewHeader(
                      title: title,
                      subtitle: mail.isNotEmpty ? mail : uid,
                      onClose: () => Navigator.of(ctx).pop(),
                    ),
                    Expanded(
                      child: _Usuario360Detail(
                        uid: uid,
                        onBack: null,
                        canEdit: canEdit,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (ctx, anim, _, child) {
      final curve = CurvedAnimation(
        parent: anim,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curve,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1).animate(curve),
          child: child,
        ),
      );
    },
  );
}

class _AdminUser360PreviewHeader extends StatelessWidget {
  const _AdminUser360PreviewHeader({
    required this.title,
    required this.subtitle,
    required this.onClose,
  });

  final String title;
  final String subtitle;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 8, 14),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0F172A), Color(0xFF1E3A8A), Color(0xFF2563EB)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
            ),
            child: const Icon(
              Icons.hub_rounded,
              color: Colors.white,
              size: 26,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('WISDOMAPP · Visão 360°'),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.88),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.82),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: tr('Fechar'),
            onPressed: onClose,
            icon: const Icon(Icons.close_rounded, color: Colors.white),
          ),
        ],
      ),
    );
  }
}
