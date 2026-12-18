import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../constants/currency_formats.dart';
import '../../constants/date_time_formats.dart';
import '../../models/finance_account.dart';
import '../../models/user_profile.dart';
import '../../screens/mp_extrato_detalhe_page.dart';
import '../../services/delegate_access_service.dart';
import '../../services/mp_extrato_service.dart';
import '../../services/mp_split_partner_service.dart';
import '../../theme/theme_context.dart';
import '../../utils/firestore_user_doc_id.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

const Color kMpAzul = Color(0xFF009EE3);
const Color kMpAzulEscuro = Color(0xFF0568D4);
const Color kMpAmarelo = Color(0xFFFFE600);
const Color kMpVerde = Color(0xFF16A34A);
const Color kMpVermelho = Color(0xFFDC2626);

/// Sempre mensagem amigável (nunca `deadline-exceeded` & cia.) — ver [mpErroAmigavel].
String mpMsgErro(Object e) => mpErroAmigavel(e);

/// «14:30» (hoje) ou «14:30 de 28/11/2026» — hora do saldo real.
String mpHoraSaldo(DateTime d) {
  final h = DateTime.now();
  final hoje = d.year == h.year && d.month == h.month && d.day == h.day;
  final hm = DateTimeFormats.time24.format(d);
  return hoje ? hm : '$hm de ${DateTimeFormats.dateBR.format(d)}';
}

/// Texto do saldo real (verde quando há valor) — mesma frase em todo lugar.
String mpSaldoRealTexto(MpExtratoResumo r) => r.saldoRealTexto(CurrencyFormats.formatBRL, mpHoraSaldo);

/// Linha «Saldo real no Mercado Pago: R$ X · atualizado às HH:mm».
class MpSaldoRealLinha extends StatelessWidget {
  const MpSaldoRealLinha({super.key, required this.resumo, this.sobreFundoAzul = false});

  final MpExtratoResumo resumo;

  /// Na faixa azul: pílula verde com texto branco.
  final bool sobreFundoAzul;

  @override
  Widget build(BuildContext context) {
    final temValor = resumo.saldoRealValor != null;
    final cor = temValor ? kMpVerde : (sobreFundoAzul ? Colors.white : context.appTextMuted);
    final texto = Text(
      trv(mpSaldoRealTexto(resumo)),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: temValor ? FontWeight.w900 : FontWeight.w700,
        color: sobreFundoAzul ? Colors.white : cor,
      ),
    );
    final icone = Icon(
      resumo.saldoRealGerando ? Icons.hourglass_top_rounded : Icons.account_balance_rounded,
      size: 15,
      color: sobreFundoAzul ? Colors.white : cor,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: sobreFundoAzul
            ? (temValor ? kMpVerde : Colors.white.withValues(alpha: 0.16))
            : cor.withValues(alpha: context.isDarkMode ? 0.18 : 0.09),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [icone, const SizedBox(width: 6), Expanded(child: texto)]),
    );
  }
}

/// Abre o link do Mercado Pago: na web, outra aba; no celular, o navegador
/// do próprio app (se não der, o navegador do aparelho).
Future<bool> mpAbrirLink(String url) async {
  final uri = Uri.parse(url);
  if (kIsWeb) return launchUrl(uri, webOnlyWindowName: '_blank');
  try {
    if (await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) return true;
  } catch (_) {}
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Card da conta «Mercado Pago» no Financeiro, ligado ao Mercado Pago do
/// PRÓPRIO usuário (OAuth oficial, sem custo).
///
/// A conta do dono recebe também de OUTROS projetos: o card separa «vendas do
/// WisdomApp» de «outros projetos (não lançados)». O saldo real vem do
/// relatório de liberações do Mercado Pago (`mpExtrato.saldoReal`, servidor).
class MpExtratoCard extends StatefulWidget {
  const MpExtratoCard({
    super.key,
    required this.uid,
    required this.account,
    required this.saldoApp,
    this.profile,
  });

  final String uid;
  final FinanceAccount account;

  /// Saldo da conta calculado pelos lançamentos do app (o mesmo da fileira).
  final double saldoApp;
  final UserProfile? profile;

  @override
  State<MpExtratoCard> createState() => _MpExtratoCardState();
}

/// Lógica comum de conexão do Mercado Pago (stream da conta, divisão do
/// sócio, conectar/desconectar/sincronizar/detalhe) — usada pelo card do
/// Financeiro e pela faixa da tela de detalhe da conta, sem duplicar código.
mixin _MpConexaoAcoes<T extends StatefulWidget> on State<T> {
  String get mpUid;
  FinanceAccount get mpAccount;
  double get mpSaldoApp;
  UserProfile? get mpProfile;

  late Stream<DocumentSnapshot<Map<String, dynamic>>> _doc;
  bool _ocupado = false;
  StatusDivisaoMp? _divisao;

  @override
  void initState() {
    super.initState();
    _abrirStream();
    unawaited(_carregarDivisao());
  }

  void _abrirStream() {
    _doc = FirebaseFirestore.instance
        .collection('users')
        .doc(firestoreUserDocIdForAppShell(mpUid))
        .collection('finance_accounts')
        .doc(mpAccount.id)
        .snapshots();
  }

  Future<void> _carregarDivisao() async {
    try {
      final s = await MpSplitPartnerService.statusDivisao();
      if (mounted) setState(() => _divisao = s);
    } catch (_) {}
  }

  bool get _socio => _divisao != null && _divisao!.permitido && _divisao!.ehSocio;

  void _snack(String t, {Color? cor}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trv(t)), backgroundColor: cor));
  }

  Future<void> _sincronizar() async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    try {
      final r = await MpExtratoService.instance.sincronizar(contaId: mpAccount.id);
      if (r['ok'] != true) {
        _snack('O Mercado Pago pediu nova autorização — toque em «Reconectar».', cor: const Color(0xFFB45309));
      } else {
        final n = r['novos'] is num ? (r['novos'] as num).toInt() : 0;
        final gerando = r['saldoReal'] == 'gerando';
        _snack(n > 0
            ? '$n despesa(s) nova(s) lançada(s) do Mercado Pago.'
            : (gerando
                ? 'Pagamentos em dia. O saldo real ainda está sendo gerado pelo Mercado Pago — aparece aqui sozinho.'
                : 'Tudo em dia com o Mercado Pago.'));
      }
    } catch (e) {
      // Demora/rede: não é erro para o usuário — o servidor segue e o card
      // (snapshot de finance_accounts/{id}) mostra o saldo sozinho.
      if (mpErroEhDemora(e)) {
        _snack('⏳ $kMpMsgDemorando', cor: kMpAzulEscuro);
      } else {
        _snack(mpMsgErro(e), cor: kMpVermelho);
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _abrirConectar() async {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => MpConectarPage(contaId: mpAccount.id, titulo: mpAccount.displayName, divisao: _divisao),
    ));
    if (mounted) unawaited(_carregarDivisao());
  }

  Future<void> _abrirDesconectar() async {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => MpDesconectarPage(account: mpAccount, socio: _socio),
    ));
    if (mounted) unawaited(_carregarDivisao());
  }

  void _abrirDetalhe() {
    Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => MpExtratoDetalhePage(
        uid: mpUid,
        account: mpAccount,
        saldoApp: mpSaldoApp,
        profile: mpProfile,
      ),
    ));
  }

  Widget _linhaDivisao(BuildContext context, StatusDivisaoMp d) {
    final ok = d.conectada && !d.precisaAutorizar;
    final cor = ok ? kMpVerde : const Color(0xFFF59E0B);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cor.withValues(alpha: 0.5)),
      ),
      child: Row(children: [
        Icon(ok ? Icons.call_split_rounded : Icons.hourglass_top_rounded, color: ok ? kMpVerde : const Color(0xFFB45309)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            trv(ok
                ? 'Divisão automática ativa${d.diasRestantes != null ? ' · renova em ${d.diasRestantes} dias' : ''}'
                : 'Divisão automática pendente — autorize no Mercado Pago'),
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: context.appTextPrimary),
          ),
        ),
        if (!ok) TextButton(onPressed: _abrirConectar, child: Text(tr('Autorizar'))),
      ]),
    );
  }
}

class _MpExtratoCardState extends State<MpExtratoCard> with _MpConexaoAcoes<MpExtratoCard> {
  @override
  String get mpUid => widget.uid;
  @override
  FinanceAccount get mpAccount => widget.account;
  @override
  double get mpSaldoApp => widget.saldoApp;
  @override
  UserProfile? get mpProfile => widget.profile;

  @override
  void didUpdateWidget(covariant MpExtratoCard old) {
    super.didUpdateWidget(old);
    if (old.account.id != widget.account.id || old.uid != widget.uid) _abrirStream();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _doc,
      builder: (context, snap) {
        final r = MpExtratoResumo.de(snap.data?.data());
        return Container(
          decoration: BoxDecoration(
            color: context.appSurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: kMpAzul.withValues(alpha: 0.35)),
            boxShadow: [BoxShadow(color: kMpAzul.withValues(alpha: 0.14), blurRadius: 16, offset: const Offset(0, 6))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _topo(context, r),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                child: r == null ? _corpoNaoConectado(context) : _corpoConectado(context, r),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _topo(BuildContext context, MpExtratoResumo? r) {
    final hora = r?.sincronizadoEm;
    final dados = <String>[
      if (r != null && r.nome.isNotEmpty) r.nome,
      if (r != null && widget.account.bankAccountNumber != null)
        'Conta ••••${_ult4(widget.account.bankAccountNumber!)}',
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [kMpAzul, kMpAzulEscuro], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
              alignment: Alignment.center,
              child: Text(tr('MP'), style: TextStyle(color: kMpAzulEscuro, fontWeight: FontWeight.w900, fontSize: 15)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(trv(widget.account.displayName),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                Text(trv(dados.isNotEmpty ? dados : 'Conecte a SUA conta Mercado Pago — grátis'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.88), fontSize: 12, fontWeight: FontWeight.w600)),
              ]),
            ),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            _pilula(Icons.insights_rounded, 'Ver detalhamento', Colors.white.withValues(alpha: 0.2), Colors.white, _abrirDetalhe),
            if (r == null)
              _pilula(Icons.link_rounded, 'Conectar ao Mercado Pago', kMpAmarelo, kMpAzulEscuro, _ocupado ? null : _abrirConectar)
            else if (r.precisaReconectar)
              _pilula(Icons.sync_problem_rounded, 'Reconectar', kMpAmarelo, kMpAzulEscuro, _ocupado ? null : _abrirConectar)
            else
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(color: kMpVerde, borderRadius: BorderRadius.circular(20)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.check_circle_rounded, size: 16, color: Colors.white),
                  const SizedBox(width: 5),
                  Text(trv(hora == null ? tr('Conectado') : tr('Conectado · {0}', [DateTimeFormats.time24.format(hora)])),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
                ]),
              ),
            if (r != null)
              _pilula(Icons.link_off_rounded, 'Desconectar', kMpVermelho, Colors.white, _ocupado ? null : _abrirDesconectar),
          ]),
        ],
      ),
    );
  }

  static String _ult4(String s) {
    final d = s.replaceAll(RegExp(r'[^0-9A-Za-z]'), '');
    return d.length <= 4 ? d : d.substring(d.length - 4);
  }

  Widget _pilula(IconData icone, String rotulo, Color fundo, Color texto, VoidCallback? onTap) {
    return Material(
      color: fundo,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icone, size: 16, color: texto),
            const SizedBox(width: 6),
            Text(trv(rotulo), style: TextStyle(color: texto, fontWeight: FontWeight.w800, fontSize: 12.5)),
          ]),
        ),
      ),
    );
  }

  Widget _aviso(BuildContext context) => Text(
        tr('ℹ️ A conta Mercado Pago pode receber também de outros projetos. Aqui entram só os SEUS gastos '
        'pagos com o Mercado Pago (como despesa, na categoria certa) — as vendas do WisdomApp já são lançadas '
        'pelas vendas e as entradas de outros projetos nunca entram no Financeiro.'),
        style: TextStyle(fontSize: 11.5, height: 1.35, color: context.appTextMuted, fontWeight: FontWeight.w600),
      );

  Widget _corpoNaoConectado(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
        tr('Conecte a sua conta Mercado Pago (login no próprio Mercado Pago). O que você pagar com ela '
        'passa a entrar sozinho no Financeiro, já categorizado.'),
        style: TextStyle(fontSize: 13, height: 1.4, color: context.appTextPrimary, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 8),
      _aviso(context),
      const SizedBox(height: 10),
      _tile(context, 'No WisdomApp (lançado nesta conta)', CurrencyFormats.formatBRL(widget.saldoApp), 'Saldo desta conta no app', kMpVerde),
      const SizedBox(height: 12),
      FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: kMpAzulEscuro,
          padding: const EdgeInsets.symmetric(vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        onPressed: _ocupado ? null : _abrirConectar,
        icon: const Icon(Icons.account_balance_wallet_rounded),
        label: Text(tr('Conectar ao Mercado Pago'), style: TextStyle(fontWeight: FontWeight.w800)),
      ),
    ]);
  }

  Widget _corpoConectado(BuildContext context, MpExtratoResumo r) {
    final desde = r.importarDesde;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(builder: (context, c) {
        final v = r.saldoRealValor;
        final em = r.saldoRealEm;
        final a = v != null
            ? _tile(context, 'Saldo real no Mercado Pago', CurrencyFormats.formatBRL(v),
                r.saldoRealGerando ? 'Atualizando…' : (em == null ? 'Saldo disponível' : 'Atualizado às ${mpHoraSaldo(em)}'),
                kMpVerde)
            : _tile(context, 'Saldo real no Mercado Pago', r.saldoRealGerando ? 'Gerando…' : '—',
                r.saldoRealGerando ? 'O Mercado Pago está gerando o relatório' : 'Sincronize na tela da conta', Colors.blueGrey);
        final b = _tile(context, 'Recebido/lançado no WisdomApp', CurrencyFormats.formatBRL(widget.saldoApp),
            'Saldo desta conta no app', kMpAzulEscuro);
        if (c.maxWidth < 420) return Column(children: [a, const SizedBox(height: 8), b]);
        return Row(children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]);
      }),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        _chip(context, '🟢 Vendas WisdomApp (35 dias)',
            '${CurrencyFormats.formatBRL(r.conc('entradasWisdom'))} · ${r.concQtd('qtdWisdom')}', kMpVerde),
        _chip(context, '⚪ Outros projetos (não lançados)',
            '${CurrencyFormats.formatBRL(r.conc('entradasOutras'))} · ${r.concQtd('qtdOutras')}', Colors.blueGrey),
        _chip(context, '🔴 Pagamentos feitos (35 dias)',
            '${CurrencyFormats.formatBRL(r.conc('saidas'))} · ${r.concQtd('qtdSaidas')}', kMpVermelho),
      ]),
      const SizedBox(height: 8),
      Text(
        trv(desde == null
            ? 'Os seus pagamentos com o Mercado Pago entram sozinhos como despesa.'
            : 'Pagamentos feitos com o Mercado Pago desde ${DateTimeFormats.dateBR.format(desde)} entram sozinhos '
                'como despesa (3× ao dia). Entradas de outros projetos nunca entram aqui.'),
        style: TextStyle(fontSize: 11.5, height: 1.35, color: context.appTextMuted, fontWeight: FontWeight.w600),
      ),
      if (r.erro.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(trv('⚠️ ${r.erro}'), style: const TextStyle(fontSize: 12, color: Color(0xFFB45309), fontWeight: FontWeight.w700)),
      ],
      if (_socio) ...[
        const SizedBox(height: 10),
        _linhaDivisao(context, _divisao!),
      ],
      const SizedBox(height: 12),
      // Sincronizar fica SÓ na faixa da conta (MpConexaoFaixa) — ponto único.
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        onPressed: _abrirDetalhe,
        icon: const Icon(Icons.receipt_long_rounded),
        label: Text(tr('Extrato e gráficos'), maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    ]);
  }

  Widget _tile(BuildContext context, String titulo, String valor, String rodape, Color cor) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: context.isDarkMode ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border(left: BorderSide(color: cor, width: 4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(trv(titulo),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: context.appTextSecondary)),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(trv(valor), style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: cor)),
        ),
        Text(trv(rodape),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: context.appTextMuted, fontWeight: FontWeight.w600)),
      ]),
    );
  }

  Widget _chip(BuildContext context, String titulo, String valor, Color cor) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 260),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cor.withValues(alpha: 0.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(trv(titulo),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: context.appTextSecondary)),
        Text(trv(valor),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: context.appTextPrimary)),
      ]),
    );
  }
}

/// Faixa de conexão do Mercado Pago para o TOPO da tela de detalhe da conta.
/// Não conectado → botão grande «Conectar ao Mercado Pago»; conectado →
/// pílula verde «Conectado · HH:mm» + «Desconectar» (vermelho) +
/// «Sincronizar agora» + «Ver detalhamento». Sócio: mesmo fluxo (divisão +
/// extrato) da [MpConectarPage]. Mesma lógica do [MpExtratoCard].
class MpConexaoFaixa extends StatefulWidget {
  const MpConexaoFaixa({
    super.key,
    required this.uid,
    required this.account,
    required this.saldoApp,
    this.profile,
  });

  final String uid;
  final FinanceAccount account;
  final double saldoApp;
  final UserProfile? profile;

  /// A conta é a «Mercado Pago» do Financeiro (não o cartão).
  static bool ehContaMp(FinanceAccount? a) =>
      a != null &&
      !a.isCreditCardProduct &&
      (a.id == 'mercadopago_vendas' || MpExtratoService.ehContaMercadoPago(a));

  @override
  State<MpConexaoFaixa> createState() => _MpConexaoFaixaState();
}

class _MpConexaoFaixaState extends State<MpConexaoFaixa> with _MpConexaoAcoes<MpConexaoFaixa> {
  @override
  String get mpUid => widget.uid;
  @override
  FinanceAccount get mpAccount => widget.account;
  @override
  double get mpSaldoApp => widget.saldoApp;
  @override
  UserProfile? get mpProfile => widget.profile;

  @override
  void didUpdateWidget(covariant MpConexaoFaixa old) {
    super.didUpdateWidget(old);
    if (old.account.id != widget.account.id || old.uid != widget.uid) _abrirStream();
  }

  Widget _botao(IconData icone, String rotulo, Color fundo, Color texto, VoidCallback? onTap, {bool carregando = false}) {
    // Compacto (29/11/2026): a faixa fica abaixo dos saldos e não pode
    // empurrar o cabeçalho; botões pequenos, toque ainda confortável.
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: fundo,
        foregroundColor: texto,
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      onPressed: onTap,
      icon: carregando
          ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: texto))
          : Icon(icone, size: 15),
      label: Text(trv(rotulo), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
    );
  }

  /// Botão grande: altura 50, texto 15,5 negrito, ícone 22, cantos 16.
  Widget _botaoGrande(IconData icone, String rotulo, Color fundo, Color texto, VoidCallback? onTap,
      {bool carregando = false}) {
    return SizedBox(
      height: 50,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: fundo,
          foregroundColor: texto,
          // Desabilitado (sincronizando): a mesma cor, um pouco apagada — não some.
          disabledBackgroundColor: fundo.withValues(alpha: 0.75),
          disabledForegroundColor: texto.withValues(alpha: 0.85),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          elevation: 2,
        ),
        onPressed: onTap,
        icon: carregando
            ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: texto))
            : Icon(icone, size: 22),
        label: Text(trv(rotulo),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5)),
      ),
    );
  }

  Widget _pilulaConectado(DateTime? hora) {
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: kMpVerde, borderRadius: BorderRadius.circular(16)),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.check_circle_rounded, size: 22, color: Colors.white),
        const SizedBox(width: 8),
        Flexible(
          child: Text(trv(hora == null ? tr('Conectado') : tr('Conectado · {0}', [DateTimeFormats.time24.format(hora)])),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15.5)),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _doc,
      builder: (context, snap) {
        final r = MpExtratoResumo.de(snap.data?.data());
        final hora = r?.sincronizadoEm;
        final conectado = r != null && !r.precisaReconectar;
        return Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
                colors: [kMpAzul, kMpAzulEscuro], begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(7)),
                alignment: Alignment.center,
                child: Text(tr('MP'), style: TextStyle(color: kMpAzulEscuro, fontWeight: FontWeight.w900, fontSize: 11)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  trv(r == null
                      ? 'Conecte a SUA conta Mercado Pago — os pagamentos entram sozinhos no Financeiro.'
                      : r.precisaReconectar
                          ? 'O Mercado Pago pediu nova autorização.'
                          : (r.nome.isNotEmpty ? 'Mercado Pago conectado · ${r.nome}' : 'Mercado Pago conectado')),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            if (r == null)
              _botaoGrande(Icons.link_rounded, 'Conectar ao Mercado Pago', kMpAmarelo, kMpAzulEscuro,
                  _ocupado ? null : _abrirConectar)
            else ...[
              // Botões GRANDES (dono, 29/11/2026): um por linha no celular, lado
              // a lado na web larga. Ponto ÚNICO de sincronizar do app.
              LayoutBuilder(builder: (context, c) {
                final principais = <Widget>[
                  if (conectado)
                    _pilulaConectado(hora)
                  else
                    _botaoGrande(Icons.sync_problem_rounded, 'Reconectar ao Mercado Pago', kMpAmarelo, kMpAzulEscuro,
                        _ocupado ? null : _abrirConectar),
                  if (conectado)
                    _botaoGrande(Icons.sync_rounded, _ocupado ? 'Sincronizando…' : 'Sincronizar com o Mercado Pago',
                        kMpAmarelo, kMpAzulEscuro, _ocupado ? null : _sincronizar,
                        carregando: _ocupado),
                  _botaoGrande(Icons.link_off_rounded, 'Desconectar', kMpVermelho, Colors.white,
                      _ocupado ? null : _abrirDesconectar),
                ];
                if (c.maxWidth >= 640) {
                  return Row(children: [
                    for (var i = 0; i < principais.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(flex: conectado && i == 1 ? 3 : 2, child: principais[i]),
                    ],
                  ]);
                }
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var i = 0; i < principais.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    principais[i],
                  ],
                ]);
              }),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: _botao(Icons.insights_rounded, 'Ver detalhamento', Colors.white.withValues(alpha: 0.2),
                    Colors.white, _abrirDetalhe),
              ),
            ],
            if (conectado) ...[
              const SizedBox(height: 8),
              MpSaldoRealLinha(resumo: r, sobreFundoAzul: true),
            ],
            if (r != null && r.erro.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(trv('⚠️ ${r.erro}'),
                  style: const TextStyle(fontSize: 12, color: kMpAmarelo, fontWeight: FontWeight.w700)),
            ],
            if (_socio) ...[
              const SizedBox(height: 10),
              DecoratedBox(
                decoration: BoxDecoration(color: context.appSurface, borderRadius: BorderRadius.circular(12)),
                child: _linhaDivisao(context, _divisao!),
              ),
            ],
          ]),
        );
      },
    );
  }
}

/// Convite compacto para quem ainda NÃO tem a conta «Mercado Pago» no
/// Financeiro: a conta só é criada quando a pessoa conecta (não cria banco vazio).
class MpConectarConvite extends StatelessWidget {
  const MpConectarConvite({super.key});

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [kMpAzul, kMpAzulEscuro]),
        ),
        child: InkWell(
          onTap: () => Navigator.of(context).push<void>(MaterialPageRoute<void>(
            fullscreenDialog: true,
            builder: (_) => const MpConectarPage(),
          )),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                alignment: Alignment.center,
                child: Text(tr('MP'), style: TextStyle(color: kMpAzulEscuro, fontWeight: FontWeight.w900, fontSize: 13)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('Usa Mercado Pago? Conecte e os seus pagamentos entram sozinhos no Financeiro.'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: kMpAmarelo, borderRadius: BorderRadius.circular(20)),
                child: Text(tr('Conectar'),
                    style: TextStyle(color: kMpAzulEscuro, fontWeight: FontWeight.w900, fontSize: 12)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Tela cheia: conectar (extrato + divisão do sócio num fluxo só)
// ═══════════════════════════════════════════════════════════════════════════

class MpConectarPage extends StatefulWidget {
  const MpConectarPage({super.key, this.contaId, this.titulo = 'Mercado Pago', this.divisao});

  /// Conta do Financeiro; null = o servidor usa/cria a conta «Mercado Pago».
  final String? contaId;
  final String titulo;
  final StatusDivisaoMp? divisao;

  @override
  State<MpConectarPage> createState() => _MpConectarPageState();
}

class _MpConectarPageState extends State<MpConectarPage> {
  bool _ocupado = false;
  String? _link;
  StatusDivisaoMp? _divisao;

  bool get _socio => _divisao != null && _divisao!.permitido && _divisao!.ehSocio;
  bool get _divisaoOk => _divisao != null && _divisao!.conectada && !_divisao!.precisaAutorizar;

  @override
  void initState() {
    super.initState();
    _divisao = widget.divisao;
    if (_divisao == null) unawaited(_recarregarDivisao());
  }

  Future<void> _recarregarDivisao() async {
    try {
      final s = await MpSplitPartnerService.statusDivisao();
      if (mounted) setState(() => _divisao = s);
    } catch (_) {}
  }

  void _snack(String t, {Color? cor}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trv(t)), backgroundColor: cor));
  }

  Future<void> _rodar(Future<void> Function() f) async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    try {
      await f();
    } catch (e) {
      _snack(mpMsgErro(e), cor: kMpVermelho);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _conectar() => _rodar(() async {
        final url = await MpExtratoService.instance.gerarLinkConexao(contaId: widget.contaId);
        if (mounted) setState(() => _link = url);
        final ok = await mpAbrirLink(url);
        _snack(ok
            ? 'Entre na SUA conta do Mercado Pago e toque em «Permitir». Depois volte ao app.'
            : 'Não consegui abrir — use «Copiar» ou «WhatsApp» abaixo.');
      });

  Future<void> _usarDivisao() => _rodar(() async {
        final r = await MpExtratoService.instance.conectarComAutorizacaoDaDivisao(contaId: widget.contaId);
        _snack(r['ok'] == true ? '✅ Mercado Pago conectado com a autorização da divisão.' : 'Não deu certo agora.',
            cor: r['ok'] == true ? kMpVerde : null);
        if (r['ok'] == true && mounted) Navigator.of(context).maybePop();
      });

  Future<void> _autorizarDivisao() => _rodar(() async {
        final url = await MpSplitPartnerService.gerarLinkAutorizacaoDivisao();
        await mpAbrirLink(url);
        _snack('Conclua a autorização no Mercado Pago e volte — depois toque em «Já autorizei — conferir».');
      });

  String get _textoLink =>
      '🔗 WisdomApp — conectar a conta Mercado Pago\n'
      'Abra, entre na SUA conta do Mercado Pago e toque em «Permitir» (vale 15 min, uma vez só):\n$_link';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appScaffold,
      body: Column(children: [
        MpTopoTelaCheia(titulo: tr('Conectar ao Mercado Pago'), subtitulo: widget.titulo),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: [
            if (DelegateAccessService.isActingAsDelegate) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: kMpAzul.withValues(alpha: 0.5)),
                ),
                child: Text(
                  trv('👥 Você usa o Financeiro de ${DelegateAccessService.principalName ?? DelegateAccessService.principalEmail ?? 'outro titular'}. '
                  'A conexão do Mercado Pago é a DELE (uma só): se já estiver conectada, basta usar «Sincronizar com o Mercado Pago» na tela da conta. '
                  'Se for conectar agora, entre na conta Mercado Pago do titular — não na sua.'),
                  style: const TextStyle(fontSize: 13, height: 1.4, color: Color(0xFF1E3A8A), fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (_socio)
              _passo(
                context,
                numero: '1',
                titulo: tr('Divisão automática 50/50'),
                feito: _divisaoOk,
                texto: _divisaoOk
                    ? 'Divisão automática ativa — cada venda já cai dividida na sua conta Mercado Pago.'
                    : 'Autorize no Mercado Pago para as vendas caírem divididas direto na sua conta. '
                        'A mesma autorização serve para o extrato (passo 2) — um login só.',
                filhos: [
                  if (!_divisaoOk)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: kMpVerde),
                      onPressed: _ocupado ? null : _autorizarDivisao,
                      icon: const Icon(Icons.call_split_rounded),
                      label: Text(tr('Autorizar divisão automática')),
                    ),
                  TextButton.icon(
                    onPressed: _recarregarDivisao,
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(tr('Já autorizei — conferir')),
                  ),
                ],
              ),
            if (_socio) const SizedBox(height: 14),
            _passo(
              context,
              numero: _socio ? '2' : '1',
              titulo: tr('Seus pagamentos no Financeiro'),
              feito: false,
              texto: 'Login no PRÓPRIO Mercado Pago (oficial e gratuito). O WisdomApp só LÊ os pagamentos — '
                  'não movimenta dinheiro. O que você pagar com o Mercado Pago entra como despesa, na categoria '
                  'certa; entradas de outros projetos nunca entram. O saldo real vem do relatório do Mercado Pago.',
              filhos: [
                if (_socio && _divisaoOk) ...[
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: kMpVerde,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: _ocupado ? null : _usarDivisao,
                    icon: const Icon(Icons.bolt_rounded),
                    label: Text(tr('Usar a autorização da divisão (sem novo login)'),
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 8),
                ],
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: kMpAzulEscuro,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _ocupado ? null : _conectar,
                  icon: _ocupado
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.login_rounded),
                  label: Text(tr('Entrar no Mercado Pago e permitir'), style: TextStyle(fontWeight: FontWeight.w800)),
                ),
                if (_link != null) ...[
                  const SizedBox(height: 10),
                  Text(tr('Abrir noutro aparelho:'),
                      style: TextStyle(fontWeight: FontWeight.w800, color: context.appTextSecondary, fontSize: 12.5)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    ActionChip(
                      avatar: const Icon(Icons.copy_rounded, size: 18),
                      label: Text(tr('Copiar link')),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: _link!));
                        _snack('Link copiado.');
                      },
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.chat_rounded, size: 18, color: Color(0xFF25D366)),
                      label: const Text('WhatsApp'),
                      onPressed: () => launchUrl(
                        Uri.parse('https://wa.me/?text=${Uri.encodeComponent(trvLinhas(_textoLink))}'),
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: Text(tr('Abrir de novo')),
                      onPressed: () => mpAbrirLink(_link!),
                    ),
                  ]),
                ],
              ],
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _passo(BuildContext context,
      {required String numero,
      required String titulo,
      required bool feito,
      required String texto,
      required List<Widget> filhos}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border(left: BorderSide(color: feito ? kMpVerde : kMpAzul, width: 5)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 3))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: feito ? kMpVerde : kMpAzul,
            child: feito
                ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                : Text(trv(numero), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(trv(titulo), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5, color: context.appDeepTitle)),
          ),
        ]),
        const SizedBox(height: 8),
        Text(trv(texto), style: TextStyle(fontSize: 13, height: 1.4, color: context.appTextSecondary)),
        const SizedBox(height: 12),
        ...filhos,
      ]),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Tela cheia: desconectar (explica o que acontece)
// ═══════════════════════════════════════════════════════════════════════════

class MpDesconectarPage extends StatefulWidget {
  const MpDesconectarPage({super.key, required this.account, this.socio = false});

  final FinanceAccount account;
  final bool socio;

  @override
  State<MpDesconectarPage> createState() => _MpDesconectarPageState();
}

class _MpDesconectarPageState extends State<MpDesconectarPage> {
  bool _desligarDivisao = false; // padrão: a divisão NÃO é mexida
  bool _ocupado = false;

  Future<void> _confirmar() async {
    setState(() => _ocupado = true);
    final msg = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      final r = await MpExtratoService.instance.desconectar(contaId: widget.account.id);
      var texto = (r['message'] ?? 'Mercado Pago desconectado.').toString();
      if (_desligarDivisao) {
        try {
          await MpExtratoService.instance.desligarDivisao();
          texto += ' Divisão automática desligada.';
        } catch (e) {
          texto += ' A divisão continua ligada (${mpMsgErro(e)}) — peça ao administrador para desligar.';
        }
      }
      msg.showSnackBar(SnackBar(content: Text(trv(texto))));
      nav.pop();
    } catch (e) {
      msg.showSnackBar(SnackBar(content: Text(trv(mpMsgErro(e))), backgroundColor: kMpVermelho));
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget item(IconData i, String t, Color c) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i, color: c, size: 22),
            const SizedBox(width: 10),
            Expanded(child: Text(trv(t), style: TextStyle(fontSize: 13.5, height: 1.4, color: context.appTextPrimary))),
          ]),
        );
    return Scaffold(
      backgroundColor: context.appScaffold,
      body: Column(children: [
        MpTopoTelaCheia(titulo: tr('Desconectar Mercado Pago'), subtitulo: widget.account.displayName, cor: kMpVermelho),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 18, 16, 32), children: [
            Text(tr('O que acontece ao desconectar'),
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: context.appDeepTitle)),
            const SizedBox(height: 12),
            item(Icons.sync_disabled_rounded, 'Os pagamentos do Mercado Pago param de sincronizar.', kMpVermelho),
            item(Icons.block_rounded, 'Os próximos gastos deixam de entrar sozinhos no Financeiro.', kMpVermelho),
            item(Icons.inventory_2_rounded, 'As despesas que já entraram CONTINUAM no Financeiro (nada é apagado).', kMpVerde),
            item(Icons.lock_rounded, 'A autorização guardada no servidor é apagada.', Colors.blueGrey),
            if (widget.socio) ...[
              const SizedBox(height: 6),
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFF59E0B)),
                ),
                child: CheckboxListTile(
                  value: _desligarDivisao,
                  onChanged: _ocupado ? null : (v) => setState(() => _desligarDivisao = v == true),
                  title: Text(tr('Também desligar a divisão automática 50/50'),
                      style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF7C2D12))),
                  subtitle: Text(
                    tr('Por padrão a divisão CONTINUA ligada. Marque só se quiser que as próximas vendas parem de '
                    'cair divididas na sua conta.'),
                    style: TextStyle(color: Color(0xFF7C2D12)),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: kMpVermelho,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _ocupado ? null : _confirmar,
              icon: _ocupado
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.link_off_rounded),
              label: Text(tr('Desconectar'), style: TextStyle(fontWeight: FontWeight.w900)),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _ocupado ? null : () => Navigator.of(context).pop(),
              child: Text(tr('Manter conectado')),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// Topo padrão das telas cheias do Mercado Pago (degradê + «Retornar»).
class MpTopoTelaCheia extends StatelessWidget {
  const MpTopoTelaCheia({
    super.key,
    required this.titulo,
    required this.subtitulo,
    this.cor = kMpAzulEscuro,
    this.acoes = const [],
  });

  final String titulo;
  final String subtitulo;
  final Color cor;
  final List<Widget> acoes;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(gradient: LinearGradient(colors: [Color.lerp(cor, Colors.black, 0.2)!, cor])),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 8, 12),
          child: Row(children: [
            TextButton.icon(
              onPressed: () => Navigator.of(context).maybePop(),
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              icon: const Icon(Icons.arrow_back_rounded),
              label: Text(tr('Retornar'), style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(trv(titulo),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                Text(trv(subtitulo),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kMpAmarelo, fontSize: 12.5, fontWeight: FontWeight.w600)),
              ]),
            ),
            ...acoes,
          ]),
        ),
      ),
    );
  }
}
