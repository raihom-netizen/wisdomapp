import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../constants/app_brand.dart';
import '../../constants/currency_formats.dart';
import 'admin_ui_kit.dart';
import '../../utils/whatsapp_link.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Divisão automática REAL do Mercado Pago (marketplace por OAuth) — 29/11/2026.
///
/// O pagamento é criado com o token OAuth do sócio e o dono recebe o
/// `marketplace_fee`/`application_fee`, calculado para o LÍQUIDO ficar meio a
/// meio (a tarifa do MP é descontada do vendedor). Tokens ficam só no
/// servidor; esta tela só vê status, percentuais e o resumo por pagamento.
/// Servidor: `functions/mp_split_oauth.js`. Passo a passo: `docs/MERCADO_PAGO_SPLIT.md`.
class AdminMpSplitCard extends StatefulWidget {
  const AdminMpSplitCard({super.key});

  @override
  State<AdminMpSplitCard> createState() => AdminMpSplitCardState();
}

class AdminMpSplitCardState extends State<AdminMpSplitCard> {
  final _fn = FirebaseFunctions.instanceFor(region: 'us-central1');

  bool _loading = true;
  bool _saving = false;
  bool _gerandoLink = false;
  String? _erro;
  Map<String, dynamic> _status = const {};

  bool _enabled = false;
  final _ownerPct = TextEditingController();
  final _feePix = TextEditingController();
  final _feeCard = TextEditingController();
  final _feeCardInst = TextEditingController();
  // Usuário do sócio NO WISDOMAPP: recebe a venda no Financeiro dele e pode
  // gerar o próprio link de autorização (o servidor resolve o uid pelo Auth).
  final _partnerEmail = TextEditingController();

  static const _verde = AdminUi.verde;
  static const _roxo = AdminUi.roxo;

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    _ownerPct.dispose();
    _feePix.dispose();
    _feeCard.dispose();
    _feeCardInst.dispose();
    _partnerEmail.dispose();
    super.dispose();
  }

  HttpsCallable _call(String nome) => _fn.httpsCallable(
        nome,
        options: HttpsCallableOptions(timeout: const Duration(seconds: 30)),
      );

  Future<void> reload() async {
    setState(() {
      _loading = true;
      _erro = null;
    });
    try {
      final res = await _call('ctMpSplitStatus').call();
      final data = Map<String, dynamic>.from(res.data as Map);
      if (!mounted) return;
      final cfg = Map<String, dynamic>.from((data['config'] as Map?) ?? const {});
      _status = data;
      _enabled = cfg['enabled'] == true;
      _ownerPct.text = _fmtNum(cfg['ownerNetPercent'], 50);
      _feePix.text = _fmtNum(cfg['feePixPercent'], 0.99);
      _feeCard.text = _fmtNum(cfg['feeCardUpfrontPercent'], 4.98);
      _feeCardInst.text = _fmtNum(cfg['feeCardInstallmentsPercent'], 4.98);
      _partnerEmail.text = (cfg['partnerAppEmail'] ?? '').toString();
    } on FirebaseFunctionsException catch (e) {
      _erro = e.message ?? e.code;
    } catch (e) {
      _erro = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  String _fmtNum(Object? v, double padrao) {
    final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? padrao;
    return n.toStringAsFixed(2).replaceAll('.', ',');
  }

  double _parse(TextEditingController c, double padrao) =>
      double.tryParse(c.text.trim().replaceAll(',', '.')) ?? padrao;

  void _snack(String msg, {bool erro = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: erro ? AdminUi.vermelho : null,
    ));
  }

  Future<void> _salvar() async {
    setState(() => _saving = true);
    try {
      await _call('ctMpSplitSaveConfig').call({
        'enabled': _enabled,
        'ownerNetPercent': _parse(_ownerPct, 50),
        'feePixPercent': _parse(_feePix, 0.99),
        'feeCardUpfrontPercent': _parse(_feeCard, 4.98),
        'feeCardInstallmentsPercent': _parse(_feeCardInst, 4.98),
        'partnerAppEmail': _partnerEmail.text.trim().toLowerCase(),
      });
      _snack('Divisão salva ✅');
      await reload();
    } on FirebaseFunctionsException catch (e) {
      _snack(e.message ?? e.code, erro: true);
    } catch (e) {
      _snack('$e', erro: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _gerarLink() async {
    setState(() => _gerandoLink = true);
    try {
      final res = await _call('ctMpPartnerOAuthLink').call();
      final data = Map<String, dynamic>.from(res.data as Map);
      final url = (data['url'] ?? '').toString();
      if (url.isEmpty || !mounted) return;
      final texto = 'Olá, ${AppBrand.idealizerName.split(' ').first}! Para a sua parte das '
          'assinaturas do ${AppBrand.displayName} cair direto na sua conta Mercado Pago, '
          'abra o link abaixo, entre com a SUA conta Mercado Pago e toque em «Permitir». '
          'O link vale 7 dias e só pode ser usado uma vez:\n\n$url';
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Link de autorização do sócio')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Envie para {0}. Ele precisa abrir no celular/navegador '
                  'logado na conta Mercado Pago DELE (não na sua).', [AppBrand.idealizerName]),
                  style: const TextStyle(height: 1.35),
                ),
                const SizedBox(height: 12),
                SelectableText(url, style: const TextStyle(fontSize: 11.5)),
              ],
            ),
          ),
          actions: [
            TextButton.icon(
              icon: const Icon(Icons.copy_rounded),
              label: Text(tr('Copiar')),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: url));
                if (ctx.mounted) Navigator.pop(ctx);
                _snack('Link copiado ✅');
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.chat_rounded, color: Color(0xFF16A34A)),
              label: const Text('WhatsApp'),
              onPressed: () {
                WhatsAppLink.abrirTexto(texto);
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.ios_share_rounded),
              label: Text(tr('Compartilhar')),
              onPressed: () => Share.share(texto),
            ),
          ],
        ),
      );
    } on FirebaseFunctionsException catch (e) {
      _snack(e.message ?? e.code, erro: true);
    } catch (e) {
      _snack('$e', erro: true);
    }
    if (mounted) setState(() => _gerandoLink = false);
  }

  Future<void> _desconectar() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Desconectar o sócio?')),
        content: Text(
          tr('Os próximos pagamentos caem só na sua conta e a divisão terá de ser feita à mão. '
          'Para voltar, gere um novo link de autorização.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancelar'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AdminUi.vermelho),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Desconectar')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _call('ctMpPartnerDisconnect').call();
      _snack('Sócio desconectado.');
      await reload();
    } on FirebaseFunctionsException catch (e) {
      _snack(e.message ?? e.code, erro: true);
    }
  }

  String _data(Object? ms) {
    final n = ms is num ? ms.toInt() : 0;
    if (n <= 0) return '—';
    final d = DateTime.fromMillisecondsSinceEpoch(n);
    String two(int x) => x.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const AdminCarregando();
    }
    if (_erro != null) {
      return AdminErroCard(erro: _erro, onTentar: reload);
    }
    final partner = Map<String, dynamic>.from((_status['partner'] as Map?) ?? const {});
    final connected = partner['connected'] == true;
    final ownerAppReady = _status['ownerAppReady'] == true;
    final redirectUri = (_status['redirectUri'] ?? '').toString();
    final alerts = ((_status['alerts'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final ledger = ((_status['ledger'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final totals = Map<String, dynamic>.from((_status['totals'] as Map?) ?? const {});

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminHero(
          titulo: tr('Divisão automática 50/50'),
          subtitulo: tr('Cada pagamento já cai dividido: metade líquida para '
              '{0} e metade para {1}.', [AppBrand.developerName, AppBrand.idealizerName]),
          icone: Icons.call_split_rounded,
          cores: const [Color(0xFF064E3B), Color(0xFF0D9488), Color(0xFF7C3AED)],
          onAtualizar: reload,
        ),
        const SizedBox(height: 12),
        _statusCard(connected, partner, ownerAppReady),
        AdminSecao(titulo: tr('Percentuais e taxas estimadas'), cor: AdminUi.azul, icone: Icons.percent_rounded),
        _configCard(),
        AdminSecao(titulo: tr('Redirect URL (cadastrar no painel do MP)'), cor: AdminUi.ambar, icone: Icons.link_rounded),
        _redirectCard(redirectUri),
        if (alerts.isNotEmpty) ...[
          AdminSecao(titulo: tr('Alertas'), cor: AdminUi.vermelho, icone: Icons.warning_amber_rounded),
          for (final a in alerts) _alertTile(a),
        ],
        AdminSecao(titulo: tr('Resumo por pagamento'), cor: _roxo, icone: Icons.receipt_long_rounded),
        AdminKpiGrid(maxColunas: 4, children: [
          AdminKpi(
            rotulo: tr('Bruto (aprovados)'),
            valor: CurrencyFormats.formatBRL(totals['gross'] as num?),
            icone: Icons.payments_rounded,
            cor: AdminUi.azul,
            sub: '${totals['count'] ?? 0} pagamento(s)',
          ),
          AdminKpi(
            rotulo: tr('Tarifa MP'),
            valor: CurrencyFormats.formatBRL(totals['mpFee'] as num?),
            icone: Icons.receipt_rounded,
            cor: AdminUi.ambar,
          ),
          AdminKpi(
            rotulo: 'Líquido ${AppBrand.developerName.split(' ').first}',
            valor: CurrencyFormats.formatBRL(totals['ownerNet'] as num?),
            icone: Icons.person_rounded,
            cor: AdminUi.teal,
          ),
          AdminKpi(
            rotulo: 'Líquido ${AppBrand.idealizerName.split(' ').first}',
            valor: CurrencyFormats.formatBRL(totals['partnerNet'] as num?),
            icone: Icons.person_outline_rounded,
            cor: _roxo,
            sub: _acertoTexto(totals['acerto']),
          ),
        ]),
        const SizedBox(height: 10),
        if (ledger.isEmpty)
          const AdminVazio(
            icone: Icons.call_split_rounded,
            texto: 'Nenhum pagamento dividido ainda. Ligue a divisão e conecte a conta do sócio. Cada pagamento aparece aqui com bruto, taxa e o líquido de cada um.',
          )
        else
          for (final l in ledger) _ledgerTile(l),
      ],
    );
  }

  String _acertoTexto(Object? v) {
    final n = v is num ? v.toDouble() : 0.0;
    if (n.abs() < 0.01) return 'Sem acerto pendente';
    return n > 0
        ? 'Acerto: dono repassa ${CurrencyFormats.formatBRL(n)}'
        : 'Acerto: sócio repassa ${CurrencyFormats.formatBRL(-n)}';
  }

  Widget _statusCard(bool connected, Map<String, dynamic> partner, bool ownerAppReady) {
    final cor = connected ? _verde : AdminUi.vermelho;
    final lastError = (partner['lastError'] ?? '').toString();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(colors: [cor.withValues(alpha: 0.12), cor.withValues(alpha: 0.03)]),
        border: Border.all(color: cor.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(connected ? Icons.verified_rounded : Icons.link_off_rounded, color: cor, size: 26),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                connected ? tr('Sócio conectado') : tr('Sócio não conectado'),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: cor),
              ),
            ),
            AdminSelo(_enabled ? 'Divisão ligada' : 'Divisão desligada',
                cor: _enabled ? _verde : AdminUi.cinza, icone: Icons.power_settings_new_rounded),
          ]),
          const SizedBox(height: 8),
          Text(
            connected
                ? 'Conta MP de ${AppBrand.idealizerName} (id ${partner['userId'] ?? '—'}) · conectada em '
                    '${_data(partner['connectedAtMs'])} · token válido até ${_data(partner['expiresAtMs'])} '
                    '(renova sozinho).'
                : 'Enquanto o sócio não autorizar, todo pagamento cai só na conta de '
                    '${AppBrand.developerName} (ninguém fica sem pagar) e entra no resumo como «acerto».',
            style: TextStyle(fontSize: 12.5, height: 1.35, color: AdminUi.apoioOf(context)),
          ),
          if (!ownerAppReady) ...[
            const SizedBox(height: 8),
            Text(
              tr('⚠️ Falta o Client ID / Client Secret da aplicação de Raihom (cartão acima). Sem eles não dá para gerar o link.'),
              style: TextStyle(fontSize: 12.5, color: AdminUi.vermelho, fontWeight: FontWeight.w700),
            ),
          ],
          if (lastError.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(tr('Último erro: {0}', [lastError]),
                style: const TextStyle(fontSize: 12, color: AdminUi.vermelho)),
          ],
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _roxo),
              onPressed: _gerandoLink || !ownerAppReady ? null : _gerarLink,
              icon: _gerandoLink
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.send_rounded),
              label: Text(connected
                  ? 'Gerar novo link do ${AppBrand.idealizerName.split(' ').last}'
                  : 'Gerar link de autorização do ${AppBrand.idealizerName.split(' ').last}'),
            ),
            if (connected)
              OutlinedButton.icon(
                onPressed: _desconectar,
                icon: const Icon(Icons.link_off_rounded, color: AdminUi.vermelho),
                label: Text(tr('Desconectar')),
              ),
          ]),
        ],
      ),
    );
  }

  Widget _campo(String rotulo, TextEditingController c, {String sufixo = '%'}) {
    return TextField(
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: rotulo,
        suffixText: sufixo,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Widget _configCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AdminUi.cardOf(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AdminUi.bordaOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _enabled,
            onChanged: (v) => setState(() => _enabled = v),
            title: Text(tr('Dividir automaticamente'), style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(
              tr('Liga a divisão REAL no Mercado Pago (cartão e PIX). O bloco «Divisão interna» acima é só referência de valores.'),
              style: TextStyle(fontSize: 12),
            ),
          ),
          const SizedBox(height: 8),
          _campo('% do líquido para ${AppBrand.developerName}', _ownerPct),
          const SizedBox(height: 6),
          Text(
            tr('O resto vai para {0}. 50 = meio a meio do valor que sobra depois da tarifa do MP.', [AppBrand.idealizerName]),
            style: TextStyle(fontSize: 11.5, color: AdminUi.apoioOf(context)),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, c) {
            final campos = [
              _campo('Tarifa PIX', _feePix),
              _campo('Cartão à vista', _feeCard),
              _campo('Cartão parcelado', _feeCardInst),
            ];
            if (c.maxWidth < 520) {
              return Column(children: [
                for (final w in campos) Padding(padding: const EdgeInsets.only(bottom: 8), child: w),
              ]);
            }
            return Row(children: [
              for (var i = 0; i < campos.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: campos[i]),
              ],
            ]);
          }),
          Text(
            tr('Estimativa usada na hora de cobrar (a parte do dono é fixada antes do pagamento). '
            'A tarifa REAL vem do Mercado Pago e aparece no resumo; a diferença vira «acerto».'),
            style: TextStyle(fontSize: 11.5, height: 1.3, color: AdminUi.apoioOf(context)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _partnerEmail,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: tr('E-mail do usuário do sócio no WisdomApp'),
              hintText: 'e-mail com que ${AppBrand.idealizerName.split(' ').first} entra no app',
              prefixIcon: const Icon(Icons.person_rounded),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            tr('Com este e-mail cada venda aprovada entra sozinha no Financeiro dele (conta «Mercado Pago», '
            'valor líquido dele) e ele recebe o aviso «💰 Nova venda». Ele também pode autorizar a divisão '
            'pelo próprio app. Vazio = não lança para o sócio (fica um alerta).'),
            style: TextStyle(fontSize: 11.5, height: 1.3, color: AdminUi.apoioOf(context)),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _saving ? null : _salvar,
              icon: _saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.save_rounded),
              label: Text(tr('Salvar divisão')),
            ),
          ),
        ],
      ),
    );
  }

  Widget _redirectCard(String redirectUri) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AdminUi.ambar.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AdminUi.ambar.withValues(alpha: 0.35)),
      ),
      child: Row(children: [
        Expanded(
          child: SelectableText(redirectUri, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ),
        IconButton(
          tooltip: tr('Copiar'),
          icon: const Icon(Icons.copy_rounded),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: redirectUri));
            _snack('Redirect URL copiada ✅');
          },
        ),
      ]),
    );
  }

  Widget _alertTile(Map<String, dynamic> a) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AdminUi.vermelho.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: const Border(left: BorderSide(color: AdminUi.vermelho, width: 4)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.warning_amber_rounded, color: AdminUi.vermelho, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '${a['day'] ?? ''} · ${a['count'] ?? 1}× — ${a['message'] ?? ''}',
            style: const TextStyle(fontSize: 12.5, height: 1.3),
          ),
        ),
      ]),
    );
  }

  Widget _ledgerTile(Map<String, dynamic> l) {
    final partner = l['account'] == 'partner';
    final real = l['real'] == true;
    final cor = partner ? _verde : AdminUi.ambar;
    String brl(Object? v) => v is num ? CurrencyFormats.formatBRL(v) : '—';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AdminUi.cardOf(context),
        borderRadius: BorderRadius.circular(14),
        border: Border(left: BorderSide(color: cor, width: 4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(
              '#${l['paymentId']} · ${_data(l['createdAtMs'])} · ${(l['method'] ?? '').toString().toUpperCase()}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
            ),
          ),
          AdminSelo(partner ? 'Dividido no MP' : 'Só na conta do dono', cor: cor),
          const SizedBox(width: 6),
          AdminSelo(real ? 'Real' : 'Estimado', cor: real ? AdminUi.azul : AdminUi.cinza),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 14, runSpacing: 4, children: [
          Text('Bruto ${brl(l['gross'])}', style: const TextStyle(fontSize: 12)),
          Text('Taxa ${brl(l['mpFee'])}', style: const TextStyle(fontSize: 12)),
          Text('${AppBrand.developerName.split(' ').first} ${brl(l['ownerNet'])}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AdminUi.teal)),
          Text('${AppBrand.idealizerName.split(' ').first} ${brl(l['partnerNet'])}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _roxo)),
          if (l['acerto'] is num && (l['acerto'] as num).abs() >= 0.01)
            Text(_acertoTexto(l['acerto']), style: const TextStyle(fontSize: 12, color: AdminUi.ambar)),
          if (l['status'] != null)
            Text('Status ${l['status']}', style: TextStyle(fontSize: 12, color: AdminUi.apoioOf(context))),
        ]),
      ]),
    );
  }
}
