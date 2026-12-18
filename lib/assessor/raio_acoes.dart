import 'package:cloud_functions/cloud_functions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/finance_account.dart';
import '../screens/compromisso_form_page.dart';
import '../services/agenda_scale_mirror_service.dart';
import '../services/compromisso_reminder_service.dart';
import '../services/finance_accounts_service.dart';
import '../services/finance_month_cache.dart';
import '../services/finance_opening_balance_service.dart';
import '../services/finance_service.dart';
import '../services/fixed_expense_preferences_service.dart';
import '../services/fixed_expense_service.dart';
import '../services/fixed_income_preferences_service.dart';
import '../services/fixed_income_service.dart';
import '../services/goal_deposit_service.dart';
import '../services/smart_category_hints_service.dart';
import '../services/user_categories_service.dart';
import '../constants/commitment_presets.dart';
import '../constants/commitment_symbols.dart';
import '../utils/fifty_two_weeks_plan.dart';
import '../utils/finance_account_balance_utils.dart';
import '../utils/finance_transactions_hub.dart';
import '../utils/finance_transactions_realtime.dart';
import '../utils/firestore_user_doc_id.dart';
import '../widgets/commitment_description_picker.dart';
import 'raio_intencao.dart';
import 'raio_modelo.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Resolve e GRAVA as ações do Raio ⚡ com os serviços que o app já usa —
/// mesmo formato de dados, espelhos (`scales/agenda_*`), notificações,
/// Google/Apple Agenda, Lixeira e offline (escrita do Firestore no aparelho,
/// com o usuário logado e as regras atuais).
class RaioAcoesService {
  RaioAcoesService._();
  static final RaioAcoesService instance = RaioAcoesService._();

  /// Conta usada por último no chat (sugestão quando a frase não cita banco).
  static const _chaveConta = 'raio_ultima_conta_v1';

  /// Conta especial: «💵 Dinheiro (Cofre pessoal)» — criada na hora se faltar.
  static const String contaCofre = '__cofre__';

  String get uid => firestoreUserDocIdForAppShell(FirebaseAuth.instance.currentUser?.uid ?? '');

  DocumentReference<Map<String, dynamic>> get _user => FirebaseFirestore.instance.collection('users').doc(uid);

  // ── resolução ────────────────────────────────────────────────────────────

  Future<void> resolver(RaioIntencao i) async {
    if (uid.isEmpty) {
      i.aviso = 'Entre na sua conta para eu gravar.';
      i.resolvido = true;
      return;
    }
    try {
      if (i.acao == RaioAcao.lancamento) await _resolverLancamento(i);
      if (i.ehCompromisso && i.acao != RaioAcao.compromisso) await _resolverAlvoAgenda(i);
      if (i.acao == RaioAcao.compromisso) _resolverCor(i, i.titulo);
      if (i.acao == RaioAcao.duplicarLancamento || i.acao == RaioAcao.excluirLancamento) {
        await _resolverAlvoLancamento(i);
        if (i.acao == RaioAcao.duplicarLancamento) await _carregarContasECategorias(i);
      }
      if (i.ehMeta) await _resolverMeta(i);
    } catch (e) {
      i.aviso = 'Não consegui buscar seus dados agora (${erroAmigavel(e)}).';
    }
    i.resolvido = true;
  }

  void _resolverCor(RaioIntencao i, String titulo) {
    if ((i.corHex ?? '').isNotEmpty) return;
    i.corHex = hexFromCommitmentColor(resolveCommitmentVisual(titulo).color);
  }

  Future<void> _carregarContasECategorias(RaioIntencao i) async {
    final contas = await FinanceAccountsService().listOnce(uid).timeout(const Duration(seconds: 12), onTimeout: () => const []);
    i.contas = contas;
    final cats = await UserCategoriesService().load(uid).timeout(const Duration(seconds: 10));
    final lista = i.receita ? cats.income : cats.expense;
    i.categorias = [for (final c in lista) if (c != UserCategoriesService.kIncluirNova) c];
  }

  Future<void> _resolverLancamento(RaioIntencao i) async {
    await _carregarContasECategorias(i);
    final n = raioSemAcento(i.frase);

    // Categoria: léxico → categorias do usuário → dicas aprendidas.
    String? casar(String? c) {
      if (c == null) return null;
      for (final x in i.categorias) {
        if (raioSemAcento(x) == raioSemAcento(c)) return x;
      }
      return null;
    }

    var cat = casar(i.categoria);
    cat ??= SmartCategoryHintsService.matchAllowedCategoryInDescription(i.titulo.isEmpty ? i.frase : i.titulo, i.categorias);
    if (cat == null && i.titulo.isNotEmpty) {
      try {
        cat = await SmartCategoryHintsService.suggestCategory(uid, i.titulo, i.categorias).timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    i.categoria = casar(cat) ?? cat;

    // Conta: citada na frase → última usada no chat → única conta.
    final elegiveis = contasElegiveis(i);
    FinanceAccount? citada;
    for (final c in elegiveis) {
      final nome = raioSemAcento(c.displayName);
      final preset = raioSemAcento(c.preset?.name ?? '');
      if ((nome.length >= 3 && RegExp('\\b${RegExp.escape(nome)}\\b').hasMatch(n)) ||
          (preset.length >= 3 && RegExp('\\b${RegExp.escape(preset)}\\b').hasMatch(n))) {
        citada = c;
        break;
      }
    }
    if (citada != null) {
      // Tira o banco da descrição («gastei 50 no nubank»).
      final nome = citada.displayName;
      i.titulo = i.titulo
          .replaceAll(RegExp('\\s*(?:no|na|pelo|pela|do|da|com o|com a|cartao|cartão)?\\s*${RegExp.escape(nome)}\\s*', caseSensitive: false), ' ')
          .trim();
      if (i.titulo.isEmpty) i.titulo = i.categoria ?? '';
    } else {
      try {
        final p = await SharedPreferences.getInstance();
        final ult = p.getString('$_chaveConta$uid');
        for (final c in elegiveis) {
          if (c.id == ult) citada = c;
        }
      } catch (_) {}
      if (citada == null && elegiveis.length == 1) citada = elegiveis.first;
    }
    if (citada != null) {
      i.contaId = citada.id;
      i.contaNome = citada.displayName;
      if (!i.receita && citada.isCreditCardProduct && !i.fixaMensal) i.pendente = true;
    }
  }

  List<FinanceAccount> contasElegiveis(RaioIntencao i) =>
      [for (final c in i.contas) if (!i.receita || !c.isCreditCardProduct) c];

  Future<void> lembrarConta(String? id) async {
    if (id == null || id.isEmpty || id == contaCofre) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('$_chaveConta$uid', id);
    } catch (_) {}
  }

  /// Compromissos que casam com a busca (mais próximo primeiro).
  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> buscarCompromissos({
    required DateTime de,
    required DateTime ate,
    String busca = '',
  }) async {
    final snap = await _user
        .collection('reminders')
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(DateTime(de.year, de.month, de.day)))
        .where('date', isLessThanOrEqualTo: Timestamp.fromDate(DateTime(ate.year, ate.month, ate.day, 23, 59, 59)))
        .limit(800)
        .get()
        .timeout(const Duration(seconds: 15));
    final termos = raioSemAcento(busca).split(RegExp(r'\s+')).where((w) => w.length >= 2).toList();
    final hoje = DateTime(raioAgoraBrasilia().year, raioAgoraBrasilia().month, raioAgoraBrasilia().day);
    final l = snap.docs.where((d) {
      final x = d.data();
      if (!CompromissoReminderService.isCompromissoDoc(x) || x['deleted'] == true) return false;
      if (termos.isEmpty) return true;
      final t = raioSemAcento('${x['title'] ?? ''} ${x['notes'] ?? ''}');
      return termos.every(t.contains);
    }).toList();
    int ordem(QueryDocumentSnapshot<Map<String, dynamic>> d) {
      final dt = CompromissoReminderService.dateFromDoc(d.data()) ?? hoje;
      final dif = DateTime(dt.year, dt.month, dt.day).difference(hoje).inDays;
      return dif >= 0 ? dif : 100000 - dif;
    }

    l.sort((a, b) {
      final o = ordem(a).compareTo(ordem(b));
      if (o != 0) return o;
      return '${a.data()['time'] ?? ''}'.compareTo('${b.data()['time'] ?? ''}');
    });
    return l;
  }

  Future<void> _resolverAlvoAgenda(RaioIntencao i) async {
    final h = DateTime(raioAgoraBrasilia().year, raioAgoraBrasilia().month, raioAgoraBrasilia().day);
    if (i.acao == RaioAcao.limparAgenda) {
      final de = i.periodoDe ?? h, ate = i.periodoAte ?? h;
      i.alvos = await buscarCompromissos(de: de, ate: ate, busca: i.busca);
      i.alvos.sort((a, b) =>
          (CompromissoReminderService.dateFromDoc(a.data()) ?? h).compareTo(CompromissoReminderService.dateFromDoc(b.data()) ?? h));
      return;
    }
    if (i.busca.isEmpty && i.data == null) {
      i.aviso = 'Diga qual compromisso: por exemplo «${_exemploAlvo(i.acao)}».';
      return;
    }
    // Na duplicação a data da frase é o DESTINO, não o filtro.
    final filtroDia = i.acao == RaioAcao.duplicarCompromisso ? null : i.data;
    final de = filtroDia ?? h.subtract(const Duration(days: 60));
    final ate = filtroDia ?? h.add(const Duration(days: 400));
    i.alvos = await buscarCompromissos(de: de, ate: ate, busca: i.busca);
    if (i.alvos.isEmpty) {
      i.aviso = 'Não achei compromisso${i.busca.isEmpty ? '' : ' «${i.busca}»'}'
          '${filtroDia == null ? '' : ' em ${raioRotuloDia(filtroDia)}'}.';
      return;
    }
    i.alvo = i.alvos.first;
    final dados = i.alvo!.data();
    i.titulo = '${dados['title'] ?? ''}';
    if (i.acao == RaioAcao.duplicarCompromisso) {
      final orig = CompromissoReminderService.dateFromDoc(dados) ?? h;
      i.data ??= orig.add(const Duration(days: 7));
    }
    if (i.acao == RaioAcao.corCompromisso && i.todos) {
      final t = raioSemAcento(i.titulo);
      i.alvos = [
        for (final d in await buscarCompromissos(de: h, ate: h.add(const Duration(days: 800)), busca: ''))
          if (raioSemAcento('${d.data()['title'] ?? ''}') == t) d,
      ];
      if (i.alvos.isEmpty) i.alvos = [i.alvo!];
    }
  }

  String _exemploAlvo(RaioAcao a) => switch (a) {
        RaioAcao.duplicarCompromisso => 'duplica o dentista para sexta',
        RaioAcao.corCompromisso => 'muda a cor do dentista para verde',
        RaioAcao.editarCompromisso => 'editar o dentista de sexta',
        _ => 'apaga o dentista de sexta',
      };

  Future<void> _resolverAlvoLancamento(RaioIntencao i) async {
    final snap = await _user
        .collection('transactions')
        .orderBy('createdAt', descending: true)
        .limit(120)
        .get()
        .timeout(const Duration(seconds: 15));
    final termos = raioSemAcento(i.busca).split(RegExp(r'\s+')).where((w) => w.length >= 2 && !{'ultimo', 'ultima'}.contains(w)).toList();
    final l = snap.docs.where((d) {
      final x = d.data();
      if ((x['transferPairId'] ?? '').toString().isNotEmpty) return false;
      if (x[GoalDepositService.kGoalReserve] == true) return false;
      if (termos.isEmpty) return true;
      final t = raioSemAcento('${x['description'] ?? ''} ${x['category'] ?? ''}');
      return termos.every(t.contains);
    }).toList();
    if (l.isEmpty) {
      i.aviso = 'Não achei lançamento${termos.isEmpty ? '' : ' «${i.busca}»'} entre os últimos registrados.';
      return;
    }
    i.alvos = l.take(20).toList();
    i.alvo = l.first;
    final x = i.alvo!.data();
    i.receita = '${x['type']}' == 'income';
    i.valor = ((x['amount'] as num?) ?? 0).toDouble().abs();
    i.titulo = '${x['description'] ?? ''}';
    i.categoria = '${x['category'] ?? ''}';
    i.contaId = '${x['financeAccountId'] ?? ''}';
    i.pendente = '${x['status'] ?? 'paid'}' == 'pending';
  }

  Future<void> _resolverMeta(RaioIntencao i) async {
    final snap = await _user.collection('goals').where('status', isEqualTo: 'active').get().timeout(const Duration(seconds: 15));
    i.metas = snap.docs;
    final termos = raioSemAcento(i.busca).split(RegExp(r'\s+')).where((w) => w.length >= 2).toList();
    QueryDocumentSnapshot<Map<String, dynamic>>? achada;
    if (i.busca == '52') {
      for (final g in snap.docs) {
        if (FiftyTwoWeeksPlan.is52WeeksGoal(g.data())) achada ??= g;
      }
    } else if (termos.isNotEmpty) {
      for (final g in snap.docs) {
        final t = raioSemAcento('${g.data()['title'] ?? ''}');
        if (termos.every(t.contains)) achada ??= g;
      }
    }
    if (achada == null && snap.docs.length == 1) achada = snap.docs.first;
    i.meta = achada;
    if (achada == null) {
      i.aviso = snap.docs.isEmpty
          ? 'Você ainda não tem objetivo ativo. Crie em Objetivos Financeiros › Novo objetivo.'
          : 'Em qual objetivo? Toque num deles abaixo.';
    }
    if (i.acao != RaioAcao.abrir52) {
      i.contas = await FinanceAccountsService().listOnce(uid).timeout(const Duration(seconds: 12), onTimeout: () => const []);
      final contaMeta = '${achada?.data()['financeAccountId'] ?? ''}'.trim();
      if (contaMeta.isNotEmpty && i.contas.any((c) => c.id == contaMeta)) {
        i.contaId = contaMeta;
      } else {
        final bancos = [for (final c in i.contas) if (!c.isCreditCardProduct) c];
        if (bancos.length == 1) i.contaId = bancos.first.id;
      }
      i.contaNome = nomeConta(i, i.contaId);
    }
    atualizarValor52(i);
  }

  /// Valor das semanas escolhidas no Projeto 52 semanas.
  void atualizarValor52(RaioIntencao i) {
    if (i.acao != RaioAcao.semanas52 || i.meta == null) return;
    final alvo = ((i.meta!.data()['targetAmount'] as num?) ?? 0).toDouble();
    var soma = 0.0;
    for (final w in i.semanas) {
      soma += FiftyTwoWeeksPlan.amountForWeek(alvo, w);
    }
    i.valor = double.parse(soma.toStringAsFixed(2));
  }

  String nomeConta(RaioIntencao i, String? id) {
    if (id == null || id.isEmpty) return '';
    if (id == contaCofre) return 'Dinheiro (Cofre pessoal)';
    for (final c in i.contas) {
      if (c.id == id) return c.displayName;
    }
    return '';
  }

  /// O que falta para poder confirmar (vazio = pode gravar).
  String falta(RaioIntencao i) {
    if (i.aviso.isNotEmpty && i.alvo == null && i.meta == null && i.alvos.isEmpty && i.acao != RaioAcao.lancamento && i.acao != RaioAcao.compromisso) {
      return i.aviso;
    }
    switch (i.acao) {
      case RaioAcao.compromisso:
        if (i.titulo.trim().isEmpty) return 'Falta o nome do compromisso.';
        if (i.todasAsDatas.isEmpty) return 'Falta a data.';
        return '';
      case RaioAcao.lancamento:
        if ((i.valor ?? 0) <= 0) return 'Falta o valor.';
        if ((i.categoria ?? '').isEmpty) return 'Escolha a categoria.';
        if (!i.receita && (i.contaId ?? '').isEmpty) return 'Escolha a conta ou o cartão.';
        return '';
      case RaioAcao.duplicarLancamento:
        if (i.alvo == null) return i.aviso;
        if (!i.receita && (i.contaId ?? '').isEmpty) return 'Escolha a conta ou o cartão.';
        return '';
      case RaioAcao.depositoMeta:
      case RaioAcao.semanas52:
        if (i.meta == null) return 'Escolha o objetivo.';
        if ((i.valor ?? 0) <= 0) return 'Falta o valor.';
        return '';
      case RaioAcao.abrir52:
        return i.meta == null ? 'Escolha o objetivo.' : '';
      case RaioAcao.limparAgenda:
        return i.alvos.isEmpty ? 'Nenhum compromisso ${i.periodoRotulo} para limpar.' : '';
      case RaioAcao.corCompromisso:
        if (i.alvo == null) return i.aviso;
        if ((i.corHex ?? '').isEmpty) return 'Escolha a cor.';
        return '';
      default:
        return i.alvo == null ? i.aviso : '';
    }
  }

  // ── gravação ─────────────────────────────────────────────────────────────

  static const _azul = Color(0xFF2563EB);
  static const _verde = Color(0xFF16A34A);
  static const _vermelho = Color(0xFFDC2626);
  static const _roxo = Color(0xFF7C3AED);

  /// Botões do cartão de um compromisso (padrão do dono, 29/11/2026).
  List<RaioBotao> botoesCompromisso(String id) => [
        RaioBotao(rotulo: tr('Editar'), emoji: '✏️', comando: 'editar:$id', cor: const Color(0xFF2563EB)),
        RaioBotao(rotulo: tr('Trocar cor'), emoji: '🎨', comando: 'cor:$id', cor: const Color(0xFF7C3AED)),
        RaioBotao(rotulo: tr('Duplicar'), emoji: '📄', comando: 'duplicar:$id', cor: const Color(0xFF0D9488)),
        RaioBotao(rotulo: tr('Excluir'), emoji: '🗑️', comando: 'excluir:$id', cor: const Color(0xFFDC2626)),
      ];

  CompromissoFormResult _resultado({
    required String titulo,
    required DateTime data,
    required TimeOfDay hora,
    required TimeOfDay fim,
    required String cor,
    String notas = '',
    bool anual = false,
    List<DateTime>? datas,
    String? simbolo,
  }) =>
      CompromissoFormResult(
        title: titulo,
        notes: notas,
        date: DateTime(data.year, data.month, data.day),
        time: hora,
        endTime: fim,
        colorHex: cor,
        repeatYearly: anual,
        targetDates: datas,
        commitmentSymbol: simbolo,
      );

  TimeOfDay _horaDoTexto(Object? v, TimeOfDay padrao) {
    final p = '${v ?? ''}'.split(':');
    final h = int.tryParse(p.isNotEmpty ? p[0] : ''), m = int.tryParse(p.length > 1 ? p[1] : '');
    if (h == null || h < 0 || h > 23) return padrao;
    return TimeOfDay(hour: h, minute: (m ?? 0).clamp(0, 59));
  }

  Future<RaioCard> executar(BuildContext context, RaioIntencao i) async {
    if (uid.isEmpty) return RaioCard.texto('Entre na sua conta para eu gravar.', titulo: tr('Raio ⚡'), cor: _vermelho);
    switch (i.acao) {
      case RaioAcao.compromisso:
        return _gravarCompromisso(i);
      case RaioAcao.duplicarCompromisso:
        return _duplicarCompromisso(i);
      case RaioAcao.corCompromisso:
        return _trocarCor(i);
      case RaioAcao.excluirCompromisso:
      case RaioAcao.limparAgenda:
        return _limpar(context, i);
      case RaioAcao.lancamento:
        return _gravarLancamento(context, i);
      case RaioAcao.duplicarLancamento:
        return _duplicarLancamento(context, i);
      case RaioAcao.excluirLancamento:
        return _excluirLancamento(context, i);
      case RaioAcao.depositoMeta:
      case RaioAcao.semanas52:
        return _depositar(i);
      case RaioAcao.editarCompromisso:
      case RaioAcao.abrir52:
        return RaioCard.texto('Pronto.', titulo: tr('Raio ⚡'));
    }
  }

  Future<RaioCard> _gravarCompromisso(RaioIntencao i) async {
    final datas = i.todasAsDatas;
    final hora = i.hora ?? const TimeOfDay(hour: 9, minute: 0);
    final fim = i.horaFim ?? raioMaisUmaHora(hora);
    _resolverCor(i, i.titulo);
    final r = _resultado(
      titulo: i.titulo.trim().toUpperCase(),
      data: datas.first,
      hora: hora,
      fim: fim,
      cor: i.corHex!,
      anual: i.anual,
      datas: datas.length > 1 ? datas : null,
    );
    final res = await CompromissoReminderService.create(userDocId: uid, result: r);
    final linhas = <RaioCardLinha>[
      RaioCardLinha(emoji: '📌', texto: trv(r.title)),
      RaioCardLinha(
        emoji: '📅',
        texto: trv(datas.length > 1 ? '${res.created} datas' : raioRotuloDia(datas.first)),
        detalhe: trv(datas.length > 1 ? '${raioDataCurta(datas.first)} até ${raioDataCurta(datas.last)}' : ''),
      ),
      RaioCardLinha(emoji: '⏰', texto: trv('${raioHora(hora)} às ${raioHora(fim)}')),
      if (i.anual) const RaioCardLinha(emoji: '🔁', texto: 'Repete todo ano'),
      RaioCardLinha(emoji: '🎨', texto: trv('Cor ${i.corNome.isEmpty ? 'do compromisso' : i.corNome}'), valor: i.corHex ?? ''),
    ];
    return RaioCard(
      tipo: 'feito',
      titulo: trv(datas.length > 1 ? tr('{0} compromissos gravados na Agenda', [res.created]) : tr('Compromisso gravado na Agenda')),
      emoji: '✅',
      cor: _azul,
      linhas: linhas,
      dicas: [
        if (res.googleSynced) '🔄 Também foi para o Google Agenda.',
        '⏰ O lembrete segue o que está em Configurações › Notificações.',
      ],
      acaoRotulo: 'Abrir Agenda',
      acaoModulo: 'agenda',
      botoes: res.docId.isEmpty || datas.length > 1 ? const [] : botoesCompromisso(res.docId),
    );
  }

  Future<RaioCard> _duplicarCompromisso(RaioIntencao i) async {
    final x = i.alvo!.data();
    final hora = i.hora ?? _horaDoTexto(x['time'], const TimeOfDay(hour: 9, minute: 0));
    final fim = i.horaFim ?? (i.hora != null ? raioMaisUmaHora(hora) : _horaDoTexto(x['endTime'], raioMaisUmaHora(hora)));
    final destino = i.data ?? DateTime.now();
    final r = _resultado(
      titulo: '${x['title'] ?? 'COMPROMISSO'}',
      notas: '${x['notes'] ?? ''}',
      data: destino,
      hora: hora,
      fim: fim,
      cor: '${x['colorHex'] ?? kAgendaCompromissoDefaultColor}',
      simbolo: '${x[kCommitmentSymbolField] ?? ''}'.trim().isEmpty ? null : '${x[kCommitmentSymbolField]}',
    );
    final res = await CompromissoReminderService.create(userDocId: uid, result: r);
    return RaioCard(
      tipo: 'feito',
      titulo: tr('Compromisso duplicado'),
      emoji: '📄',
      cor: _azul,
      linhas: [
        RaioCardLinha(emoji: '📌', texto: trv(r.title)),
        RaioCardLinha(emoji: '📅', texto: trv(raioRotuloDia(destino)), detalhe: trv('cópia de ${raioRotuloDia(CompromissoReminderService.dateFromDoc(x) ?? destino)}')),
        RaioCardLinha(emoji: '⏰', texto: trv('${raioHora(hora)} às ${raioHora(fim)}')),
      ],
      acaoRotulo: 'Abrir Agenda',
      acaoModulo: 'agenda',
      botoes: res.docId.isEmpty ? const [] : botoesCompromisso(res.docId),
    );
  }

  Future<RaioCard> _trocarCor(RaioIntencao i) async {
    final cor = i.corHex!;
    final alvos = i.alvos.isEmpty ? [i.alvo!] : i.alvos;
    var n = 0;
    for (final d in alvos) {
      await d.reference.update({'colorHex': cor, 'updatedAt': FieldValue.serverTimestamp()});
      // Espelho do calendário (`scales/agenda_{id}`): só a cor.
      await _user
          .collection('scales')
          .doc('agenda_${d.id}')
          .update({'colorHex': cor, 'updatedAt': FieldValue.serverTimestamp()})
          .catchError((_) {});
      n++;
    }
    final x = i.alvo!.data();
    return RaioCard(
      tipo: 'feito',
      titulo: trv(n > 1 ? tr('Cor trocada em {0} compromissos', [n]) : tr('Cor do compromisso trocada')),
      emoji: '🎨',
      cor: raioCorHex(cor, _roxo),
      linhas: [
        RaioCardLinha(emoji: '📌', texto: trv('${x['title'] ?? ''}')),
        RaioCardLinha(emoji: '🎨', texto: trv(i.corNome.isEmpty ? 'Nova cor' : i.corNome), valor: cor),
        if (n == 1) RaioCardLinha(emoji: '📅', texto: trv(raioRotuloDia(CompromissoReminderService.dateFromDoc(x) ?? DateTime.now()))),
      ],
      acaoRotulo: 'Abrir Agenda',
      acaoModulo: 'agenda',
      botoes: n == 1 ? botoesCompromisso(i.alvo!.id) : const [],
    );
  }

  Future<RaioCard> _limpar(BuildContext context, RaioIntencao i) async {
    final docs = i.acao == RaioAcao.limparAgenda ? i.alvos : [i.alvo!];
    final titulos = [for (final d in docs.take(8)) '${d.data()['title'] ?? ''}'];
    final n = await CompromissoReminderService.clearDay(
      context: context,
      userDocId: uid,
      day: i.periodoDe ?? DateTime.now(),
      docs: docs,
      skipConfirm: true,
    );
    return RaioCard(
      tipo: 'feito',
      titulo: trv(n == 1 ? tr('Compromisso enviado para a Lixeira') : tr('{0} compromissos enviados para a Lixeira', [n])),
      emoji: '🗑️',
      cor: _vermelho,
      linhas: [
        for (final t in titulos) RaioCardLinha(emoji: '❌', texto: trv(t)),
        if (docs.length > titulos.length) RaioCardLinha(emoji: '…', texto: trv('e mais ${docs.length - titulos.length}')),
      ],
      dicas: const ['♻️ Ficam 30 dias na Lixeira da agenda — dá para restaurar em Agenda › Lixeira.'],
      acaoRotulo: 'Abrir Agenda',
      acaoModulo: 'agenda',
    );
  }

  Future<String?> _contaFinal(String? id) async {
    if (id == contaCofre) return FinanceAccountsService().ensureVaultAccount(uid);
    return id;
  }

  Future<RaioCard> _gravarLancamento(BuildContext context, RaioIntencao i) async {
    final tipo = i.receita ? 'income' : 'expense';
    final conta = await _contaFinal(i.contaId) ?? '';
    final desc = i.titulo.trim().isEmpty ? (i.categoria ?? '') : i.titulo.trim();
    final data = i.data ?? DateTime.now();
    final valor = i.valor!;
    final cat = i.categoria!;
    final cor = i.receita ? _verde : _vermelho;
    unawaitedSafe(lembrarConta(i.contaId));

    if (i.fixaMensal) {
      final dia = i.diaDoMes ?? data.day;
      final inicio = DateTime(data.year, data.month, data.day);
      int criados;
      if (i.receita) {
        await FixedIncomeService().add(
            uid: uid, description: desc, category: cat, amount: valor, dayOfMonth: dia, startDate: inicio, financeAccountId: conta);
        final meses = await FixedIncomePreferencesService().getPendingMonthsAhead(uid);
        criados = await FixedIncomeService().ensureMonthlyEntries(uid, monthsAhead: meses);
      } else {
        await FixedExpenseService().add(
            uid: uid, description: desc, category: cat, amount: valor, dayOfMonth: dia, startDate: inicio, financeAccountId: conta);
        final meses = await FixedExpensePreferencesService().getPendingMonthsAhead(uid);
        criados = await FixedExpenseService().ensureMonthlyEntries(uid, monthsAhead: meses);
      }
      FinanceMonthCache.clearUid(uid);
      FinanceTransactionsHub.notifyMutated(uid: uid);
      return RaioCard(
        tipo: 'feito',
        titulo: trv(i.receita ? tr('Receita fixa cadastrada') : tr('Despesa fixa cadastrada')),
        emoji: '🔁',
        cor: cor,
        topoGrande: raioBrl(valor),
        topoEmoji: i.receita ? '💵' : '🧾',
        topoTexto: 'todo mês, dia $dia',
        linhas: [
          RaioCardLinha(emoji: '📝', texto: trv(desc)),
          RaioCardLinha(emoji: '🏷️', texto: trv(cat)),
          if (conta.isNotEmpty) RaioCardLinha(emoji: '🏦', texto: trv(nomeConta(i, i.contaId))),
          if (criados > 0) RaioCardLinha(emoji: '📆', texto: trv('$criados lançamento(s) pendente(s) já criados no Financeiro')),
        ],
        acaoRotulo: 'Abrir Financeiro',
        acaoModulo: 'financeiro',
      );
    }

    final anos = i.anualFinanceiro ? 5 : 1;
    final lote = i.anualFinanceiro ? 'raio_anual_${DateTime.now().millisecondsSinceEpoch}' : null;
    final ids = <String>[];
    for (var k = 0; k < anos; k++) {
      if (!context.mounted) break;
      final d = DateTime(data.year + k, data.month, data.day);
      final id = await FinanceService.saveSmartPasteTransaction(
        uid: uid,
        context: context,
        type: tipo,
        amount: valor,
        category: cat,
        description: desc,
        date: d,
        financeAccountId: conta,
        rawSnippet: i.frase,
        saveLearnedMapping: k == 0,
        status: (k > 0 || i.pendente) ? 'pending' : 'paid',
        showFeedback: false,
        smartPasteBatchId: lote,
      );
      if (id != null) ids.add(id);
    }
    if (ids.isEmpty) {
      return RaioCard.texto('Não consegui gravar o lançamento agora. Confira a internet e tente de novo.',
          titulo: tr('Não gravou'), emoji: '⚠️', cor: _vermelho);
    }
    final status = i.pendente ? (i.receita ? 'A receber' : 'A pagar') : (i.receita ? 'Recebido' : 'Pago');
    return RaioCard(
      tipo: 'feito',
      titulo: trv(i.receita ? tr('Receita lançada') : tr('Despesa lançada')),
      emoji: i.receita ? '💵' : '💸',
      cor: cor,
      topoGrande: raioBrl(valor),
      topoEmoji: i.receita ? '⬇️' : '⬆️',
      topoTexto: status,
      topoDetalhe: raioRotuloDia(data),
      linhas: [
        RaioCardLinha(emoji: '📝', texto: trv(desc)),
        RaioCardLinha(emoji: '🏷️', texto: trv(cat)),
        if (conta.isNotEmpty) RaioCardLinha(emoji: '🏦', texto: trv(nomeConta(i, i.contaId))),
        if (anos > 1) RaioCardLinha(emoji: '🔁', texto: trv('Todo ano: $anos lançamentos (${data.year}–${data.year + anos - 1})')),
      ],
      dicas: [if (i.pendente) '🧾 Está em Pendentes — dê baixa quando ${i.receita ? 'receber' : 'pagar'}.'],
      acaoRotulo: 'Abrir Financeiro',
      acaoModulo: 'financeiro',
    );
  }

  Future<RaioCard> _duplicarLancamento(BuildContext context, RaioIntencao i) async {
    final x = i.alvo!.data();
    final conta = await _contaFinal(i.contaId) ?? '';
    if (!context.mounted) return RaioCard.texto('Cancelado.');
    final data = i.data ?? DateTime.now();
    final id = await FinanceService.saveSmartPasteTransaction(
      uid: uid,
      context: context,
      type: '${x['type']}' == 'income' ? 'income' : 'expense',
      amount: i.valor ?? ((x['amount'] as num?) ?? 0).toDouble().abs(),
      category: i.categoria ?? '${x['category'] ?? ''}',
      description: i.titulo.isEmpty ? '${x['description'] ?? ''}' : i.titulo,
      date: data,
      financeAccountId: conta,
      status: i.pendente ? 'pending' : 'paid',
      showFeedback: false,
    );
    if (id == null) {
      return RaioCard.texto('Não consegui duplicar agora. Tente de novo.', titulo: tr('Não gravou'), emoji: '⚠️', cor: _vermelho);
    }
    return RaioCard(
      tipo: 'feito',
      titulo: tr('Lançamento duplicado'),
      emoji: '📄',
      cor: i.receita ? _verde : _vermelho,
      topoGrande: raioBrl(i.valor ?? 0),
      topoTexto: i.pendente ? 'Pendente' : (i.receita ? 'Recebido' : 'Pago'),
      topoDetalhe: raioRotuloDia(data),
      linhas: [
        RaioCardLinha(emoji: '📝', texto: trv(i.titulo)),
        RaioCardLinha(emoji: '🏷️', texto: trv(i.categoria ?? '')),
        if (conta.isNotEmpty) RaioCardLinha(emoji: '🏦', texto: trv(nomeConta(i, i.contaId))),
      ],
      acaoRotulo: 'Abrir Financeiro',
      acaoModulo: 'financeiro',
    );
  }

  Future<RaioCard> _excluirLancamento(BuildContext context, RaioIntencao i) async {
    final x = i.alvo!.data();
    final ok = await FinanceService.deleteTransactionsByDocumentIds(uid: uid, context: context, documentIds: [i.alvo!.id]);
    if (!ok) {
      return RaioCard.texto('Não consegui excluir agora. Tente de novo no Financeiro.', titulo: tr('Não excluiu'), emoji: '⚠️', cor: _vermelho);
    }
    return RaioCard(
      tipo: 'feito',
      titulo: tr('Lançamento excluído'),
      emoji: '🗑️',
      cor: _vermelho,
      topoGrande: raioBrl(((x['amount'] as num?) ?? 0).toDouble().abs()),
      linhas: [
        RaioCardLinha(emoji: '📝', texto: trv('${x['description'] ?? ''}')),
        RaioCardLinha(emoji: '🏷️', texto: trv('${x['category'] ?? ''}')),
      ],
      dicas: const ['⚠️ O Financeiro não tem lixeira: para voltar, lance de novo.'],
      acaoRotulo: 'Abrir Financeiro',
      acaoModulo: 'financeiro',
    );
  }

  Future<RaioCard> _depositar(RaioIntencao i) async {
    final g = i.meta!;
    final titulo = '${g.data()['title'] ?? 'Objetivo'}';
    final conta = await _contaFinal(i.contaId);
    await GoalDepositService.saveDeposit(
      uid: uid,
      goalRef: g.reference,
      goalId: g.id,
      goalTitle: titulo,
      amount: i.valor!,
      date: i.data ?? DateTime.now(),
      financeAccountId: conta,
      weekNumbers: i.semanas.isEmpty ? null : i.semanas,
    );
    FinanceTransactionsHub.notifyMutated(uid: uid);
    return RaioCard(
      tipo: 'feito',
      titulo: tr('Depósito guardado no objetivo'),
      emoji: '🐷',
      cor: _verde,
      topoGrande: raioBrl(i.valor!),
      topoEmoji: '🎯',
      topoTexto: titulo,
      linhas: [
        if (i.semanas.isNotEmpty) RaioCardLinha(emoji: '🗓️', texto: trv('Semana(s) ${i.semanas.join(', ')} do Projeto 52 semanas')),
        if ((conta ?? '').isNotEmpty) RaioCardLinha(emoji: '🏦', texto: trv('Saiu de ${nomeConta(i, i.contaId)}')),
      ],
      dicas: const ['🙏 «O sábio guarda» (Pv 21:20) — continue assim!'],
      acaoRotulo: 'Abrir Objetivos',
      acaoModulo: 'objetivos',
      botoes: FiftyTwoWeeksPlan.is52WeeksGoal(g.data())
          ? [RaioBotao(rotulo: tr('Ver 52 semanas'), emoji: '🗓️', comando: 'semanas52:${g.id}', cor: const Color(0xFFD97706))]
          : const [],
    );
  }

  // ── consultas no aparelho ────────────────────────────────────────────────

  /// «Meus bancos e saldos» — a MESMA regra do carrossel «Saldos por conta»
  /// do Financeiro ([GoalDepositService.accountBalanceFromMaps]).
  Future<RaioCard> cardBancos() async {
    if (uid.isEmpty) return RaioCard.texto('Entre na sua conta para eu ver seus bancos.');
    final contas = await FinanceAccountsService().listOnce(uid).timeout(const Duration(seconds: 15));
    if (contas.isEmpty) {
      return RaioCard(
        tipo: 'bancos',
        titulo: tr('Seus bancos'),
        emoji: '🏦',
        cor: Color(0xFF0C2D6B),
        mensagem: 'Nenhum banco cadastrado. Cadastre em Financeiro › Cadastrar bancos.',
        acaoRotulo: 'Abrir Financeiro',
        acaoModulo: 'financeiro',
      );
    }
    final agora = raioAgoraBrasilia();
    final ini = DateTime(agora.year, agora.month, 1);
    final fim = DateTime(agora.year, agora.month + 1, 0);
    final cartoes = FinanceAccountBalanceUtils.creditCardAccountIds(contas);
    final abertura = await FinanceOpeningBalanceService.load(uid: uid, periodStart: ini, loadAccounts: true);
    final docs = await financePeriodMergedDocumentsCollect(uid: uid, from: ini, to: fim, statusFilter: 'paid');
    final itens = [for (final d in docs) d.data()];
    var total = 0.0;
    final linhas = <RaioCardLinha>[];
    for (final c in contas) {
      if (c.isCreditCardProduct) {
        final fatura = c.faturaAtualBanco ?? c.cardBillBalance;
        linhas.add(RaioCardLinha(
          emoji: '💳',
          texto: trv(c.displayName),
          detalhe: trv('Cartão${fatura == null ? '' : ' · fatura do banco'}'),
          valor: fatura == null ? '' : raioBrl(fatura.abs()),
          secao: 'Cartões',
        ));
        continue;
      }
      final saldo = c.bankBalance ??
          GoalDepositService.accountBalanceFromMaps(
            opening: abertura.byAccount[c.id] ?? 0,
            monthItems: itens,
            from: ini,
            to: fim,
            accountId: c.id,
            creditCardIds: cartoes,
          );
      total += saldo;
      linhas.add(RaioCardLinha(
        emoji: c.isVaultProduct ? '💵' : '🏦',
        texto: trv(c.displayName),
        detalhe: trv(c.bankBalance != null ? '${c.productTypeLabel} · saldo do banco' : c.productTypeLabel),
        valor: raioBrl(saldo),
        destaque: saldo < 0,
        secao: 'Contas',
      ));
    }
    return RaioCard(
      tipo: 'bancos',
      titulo: tr('Seus bancos e saldos'),
      emoji: '🏦',
      cor: const Color(0xFF0C2D6B),
      topoGrande: raioBrl(total),
      topoEmoji: '💰',
      topoTexto: 'Total nas contas',
      topoDetalhe: 'Hoje, ${raioDataCurta(agora)}',
      linhas: linhas,
      acaoRotulo: 'Abrir Financeiro',
      acaoModulo: 'financeiro',
    );
  }

  /// Cartão de um compromisso (para «editar o dentista»).
  RaioCard cardCompromisso(QueryDocumentSnapshot<Map<String, dynamic>> d, {String titulo = 'Compromisso'}) {
    final x = d.data();
    final dia = CompromissoReminderService.dateFromDoc(x) ?? DateTime.now();
    return RaioCard(
      tipo: 'compromisso',
      titulo: trv(titulo),
      emoji: '📅',
      cor: raioCorHex('${x['colorHex'] ?? ''}', _azul),
      linhas: [
        RaioCardLinha(emoji: '📌', texto: trv('${x['title'] ?? ''}')),
        RaioCardLinha(emoji: '📅', texto: trv(raioRotuloDia(dia))),
        RaioCardLinha(emoji: '⏰', texto: trv('${x['time'] ?? ''}${'${x['endTime'] ?? ''}'.isEmpty ? '' : ' às ${x['endTime']}'}')),
        if ('${x['notes'] ?? ''}'.trim().isNotEmpty) RaioCardLinha(emoji: '🗒️', texto: trv('${x['notes']}')),
      ],
      acaoRotulo: 'Abrir Agenda',
      acaoModulo: 'agenda',
      botoes: botoesCompromisso(d.id),
    );
  }

  /// Um compromisso pelo id (botões dos cartões).
  Future<QueryDocumentSnapshot<Map<String, dynamic>>?> compromissoPorId(String id) async {
    final q = await _user.collection('reminders').where(FieldPath.documentId, isEqualTo: id).limit(1).get();
    return q.docs.isEmpty ? null : q.docs.first;
  }

  Future<QueryDocumentSnapshot<Map<String, dynamic>>?> metaPorId(String id) async {
    final q = await _user.collection('goals').where(FieldPath.documentId, isEqualTo: id).limit(1).get();
    return q.docs.isEmpty ? null : q.docs.first;
  }

  /// Grava a edição feita no formulário da Agenda (mesmo caminho da Agenda).
  Future<RaioCard> salvarEdicao(QueryDocumentSnapshot<Map<String, dynamic>> doc, CompromissoFormResult r) async {
    final res = await CompromissoReminderService.update(userDocId: uid, doc: doc, result: r);
    return RaioCard(
      tipo: 'feito',
      titulo: tr('Compromisso atualizado'),
      emoji: '✏️',
      cor: raioCorHex(r.colorHex, _azul),
      linhas: [
        RaioCardLinha(emoji: '📌', texto: trv(r.title)),
        RaioCardLinha(emoji: '📅', texto: trv(raioRotuloDia(r.date))),
        RaioCardLinha(emoji: '⏰', texto: trv('${raioHora(r.time)} às ${raioHora(r.endTime)}')),
      ],
      dicas: [res.message],
      acaoRotulo: 'Abrir Agenda',
      acaoModulo: 'agenda',
      botoes: botoesCompromisso(doc.id),
    );
  }

  // ── divisão 50/50 do Mercado Pago (sócio) ────────────────────────────────

  /// Status da divisão (`ctMpPartnerSplitStatus`, só dono/sócio — sem tokens).
  /// `null` = sem permissão; lança em erro de rede.
  Future<Map<String, dynamic>?> statusDivisaoMp() async {
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('ctMpPartnerSplitStatus', options: HttpsCallableOptions(timeout: const Duration(seconds: 20)))
          .call();
      final raw = res.data;
      return raw is Map ? Map<String, dynamic>.from(raw) : null;
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'permission-denied' || e.code == 'unauthenticated') return null;
      rethrow;
    }
  }

  static DateTime? _msData(Object? v) {
    final n = v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    return n == null || n <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(n);
  }

  static String _pct(Object? v) {
    final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
    if (n == null) return '—';
    final s = n == n.roundToDouble() ? n.toStringAsFixed(0) : n.toStringAsFixed(2);
    return '${s.replaceAll('.', ',')}%';
  }

  /// O sócio conectou nas últimas 48 h (e segue conectado)?
  static bool conexaoRecenteMp(Map<String, dynamic> d) {
    final em = _msData(d['connectedAtMs']);
    return d['connected'] == true && em != null && DateTime.now().difference(em) <= const Duration(hours: 48);
  }

  /// Destaque no topo do chat (dono/Isabelle). Prioridade: divisão PAUSADA
  /// (vermelho) → vendas sem divisão a acertar (âmbar) → sócio conectou nas
  /// últimas 48 h (verde). `null` = nada a destacar.
  RaioCard? cardDestaqueDivisaoMp(Map<String, dynamic> d) {
    const botoes = [
      RaioBotao(rotulo: 'Ver status completo', emoji: '📊', comando: 'divisao_mp:status', cor: Color(0xFF16A34A)),
      RaioBotao(rotulo: 'Ver detalhes', emoji: '💳', comando: 'admin:mercadopago', cor: Color(0xFF0568D4)),
    ];
    final ligada = d['enabled'] == true;
    final conectada = d['connected'] == true;
    final pend = d['pendingUnsplit'] is Map ? Map<String, dynamic>.from(d['pendingUnsplit'] as Map) : const <String, dynamic>{};
    final qtd = pend['count'] is num ? (pend['count'] as num).toInt() : 0;
    final socio = pend['partnerShare'] is num ? (pend['partnerShare'] as num).toDouble() : 0.0;
    if (ligada && !conectada) {
      return RaioCard(
        tipo: 'divisao_mp_destaque',
        titulo: tr('⚠️ Divisão do Mercado Pago PAUSADA'),
        emoji: '⚠️',
        cor: const Color(0xFFDC2626),
        mensagem: trv('A conta do Tarley não está conectada${'${d['disconnectReason'] ?? ''}'.isEmpty ? '' : ' (${d['disconnectReason']})'}. '
            'As próximas vendas caem inteiras na sua conta até ele reconectar (Financeiro › conta Mercado Pago).'),
        botoes: botoes,
      );
    }
    if (qtd > 0) {
      return RaioCard(
        tipo: 'divisao_mp_destaque',
        titulo: tr('⚠️ {0} venda(s) sem divisão', [qtd]),
        emoji: '⚠️',
        cor: const Color(0xFFD97706),
        mensagem: trv('Caíram inteiras na sua conta. Parte do Tarley a acertar à mão: ${raioBrl(socio)} (estimado).'),
        botoes: botoes,
      );
    }
    if (!conexaoRecenteMp(d)) return null;
    final em = _msData(d['connectedAtMs']);
    return RaioCard(
      tipo: 'divisao_mp_destaque',
      titulo: trv(ligada ? tr('🤝 Tarley conectou o Mercado Pago') : tr('🤝 Tarley conectou — falta ligar a divisão')),
      emoji: '🤝',
      cor: ligada ? const Color(0xFF16A34A) : const Color(0xFFD97706),
      mensagem: trv(ligada
          ? 'Divisão automática ativa, tudo pronto para vender. Cada venda cai metade líquida para cada um.'
          : 'A conta dele está conectada, mas a divisão automática está DESLIGADA (você desligou à mão). Ligue em Admin › Mercado Pago.'),
      rodape: em == null ? '' : 'Conectado em ${raioDataCurta(em)} às ${raioHora(TimeOfDay.fromDateTime(em))}',
      botoes: botoes,
    );
  }

  /// «O Tarley conectou?» / «a divisão está ativa?» / «posso começar a vender?»
  Future<RaioCard> cardDivisaoMp() async {
    Map<String, dynamic>? d;
    try {
      d = await statusDivisaoMp();
    } catch (_) {
      return RaioCard.texto('Não consegui consultar a divisão do Mercado Pago agora 😕. Confira a internet e pergunte de novo.',
          titulo: tr('Divisão do Mercado Pago'), emoji: '💳', cor: const Color(0xFFDC2626));
    }
    if (d == null) {
      return RaioCard.texto('A divisão das vendas do Mercado Pago só aparece para o dono e para o sócio cadastrado.',
          titulo: tr('Divisão do Mercado Pago'), emoji: '🔒', cor: const Color(0xFF64748B));
    }
    final socio = d['role'] == 'partner';
    final conectada = d['connected'] == true;
    final ligada = d['enabled'] == true;
    final pronto = conectada && ligada;
    final em = _msData(d['connectedAtMs']);
    final ate = _msData(d['expiresAtMs']);
    final dias = d['daysLeft'] is num ? (d['daysLeft'] as num).toInt() : null;
    final dono = d['ownerNetPercent'] is num ? (d['ownerNetPercent'] as num).toDouble() : 50.0;
    final nome = '${d['partnerMpNome'] ?? ''}'.trim();
    final email = '${d['partnerMpEmail'] ?? ''}'.trim();
    final venda = d['lastSplitSale'] is Map ? Map<String, dynamic>.from(d['lastSplitSale'] as Map) : null;
    double? n(Object? v) => v is num ? v.toDouble() : null;

    final linhas = <RaioCardLinha>[
      RaioCardLinha(
        emoji: conectada ? '✅' : '❌',
        texto: trv(socio ? 'Sua conta Mercado Pago' : 'Conta do Tarley'),
        valor: conectada ? 'Conectada' : (d['disconnected'] == true ? 'Desconectada' : 'Não conectada'),
        destaque: !conectada,
        secao: 'Conexão',
      ),
      if (conectada && (nome.isNotEmpty || email.isNotEmpty))
        RaioCardLinha(emoji: '👤', texto: trv(nome.isEmpty ? email : nome), detalhe: trv(nome.isEmpty ? '' : email), secao: 'Conexão'),
      if (em != null) RaioCardLinha(emoji: '📅', texto: 'Conectada desde', valor: raioDataCurta(em), secao: 'Conexão'),
      if (ate != null)
        RaioCardLinha(
          emoji: (dias ?? 99) <= 20 ? '⚠️' : '⏳',
          texto: 'Autorização válida até',
          detalhe: trv(dias == null ? '' : 'faltam $dias dia(s) — renova sozinha'),
          valor: raioDataCurta(ate),
          destaque: (dias ?? 99) <= 20,
          secao: 'Conexão',
        ),
      RaioCardLinha(
        emoji: ligada ? '🟢' : '🔴',
        texto: 'Divisão automática',
        valor: ligada ? 'LIGADA' : 'DESLIGADA',
        destaque: !ligada,
        secao: 'Divisão',
      ),
      RaioCardLinha(emoji: '⚖️', texto: 'Percentuais (líquido)', detalhe: 'Dono · Sócio', valor: '${_pct(dono)} · ${_pct(100 - dono)}', secao: 'Divisão'),
      RaioCardLinha(emoji: '💠', texto: 'Taxa PIX (estimada)', valor: _pct(d['feePixPercent']), secao: 'Taxas estimadas do Mercado Pago'),
      RaioCardLinha(emoji: '💳', texto: 'Cartão à vista (estimada)', valor: _pct(d['feeCardUpfrontPercent']), secao: 'Taxas estimadas do Mercado Pago'),
      RaioCardLinha(emoji: '🧾', texto: 'Cartão parcelado (estimada)', valor: _pct(d['feeCardInstallmentsPercent']), secao: 'Taxas estimadas do Mercado Pago'),
      if (venda == null)
        const RaioCardLinha(emoji: '🛒', texto: 'Nenhuma venda dividida ainda', secao: 'Última venda dividida')
      else ...[
        RaioCardLinha(
          emoji: '🛒',
          texto: trv('Venda ${n(venda['gross']) == null ? '' : raioBrl(n(venda['gross'])!)}'),
          detalhe: trv([
            if (_msData(venda['atMs']) != null) raioDataCurta(_msData(venda['atMs'])!),
            if ('${venda['method'] ?? ''}'.isNotEmpty) '${venda['method']}',
            venda['real'] == true ? 'valores reais' : 'estimado',
          ].join(' · ')),
          secao: 'Última venda dividida',
        ),
        if (n(venda['ownerNet']) != null)
          RaioCardLinha(emoji: '👑', texto: 'Dono recebeu', valor: raioBrl(n(venda['ownerNet'])!), secao: 'Última venda dividida'),
        if (n(venda['partnerNet']) != null)
          RaioCardLinha(emoji: '🤝', texto: 'Sócio recebeu', valor: raioBrl(n(venda['partnerNet'])!), secao: 'Última venda dividida'),
      ],
    ];
    final pend = d['pendingUnsplit'] is Map ? Map<String, dynamic>.from(d['pendingUnsplit'] as Map) : const <String, dynamic>{};
    final qtdPend = pend['count'] is num ? (pend['count'] as num).toInt() : 0;
    if (!socio && qtdPend > 0) {
      linhas.add(RaioCardLinha(
        emoji: '⚠️',
        texto: trv('$qtdPend venda(s) sem divisão'),
        detalhe: 'caíram inteiras na conta do dono · parte do sócio (acerto manual)',
        valor: n(pend['partnerShare']) == null ? '' : raioBrl(n(pend['partnerShare'])!),
        destaque: true,
        secao: 'A acertar',
      ));
    }
    for (final e in (d['events'] as List?) ?? const []) {
      if (e is! Map) continue;
      final quando = _msData(e['atMs']);
      linhas.add(RaioCardLinha(
        emoji: '${e['emoji'] ?? '•'}',
        texto: trv('${e['texto'] ?? ''}'),
        detalhe: trv(quando == null ? '' : '${raioDataCurta(quando)} ${raioHora(TimeOfDay.fromDateTime(quando))}'),
        secao: 'Histórico recente',
      ));
    }
    final String resumo;
    if (pronto) {
      resumo = 'Tudo pronto para vender ✅ — cada venda cai metade líquida para cada um.';
    } else if (!conectada) {
      resumo = socio
          ? 'Falta autorizar: Financeiro › conta Mercado Pago › «Autorizar divisão». Até lá as vendas caem só na conta do dono.'
          : 'O Tarley ainda não conectou. Até lá as vendas caem só na sua conta. Ele autoriza pelo app: Financeiro › conta Mercado Pago.';
    } else {
      resumo = socio
          ? 'Sua conta está conectada; falta o dono ligar a divisão automática.'
          : 'A conta do Tarley está conectada, mas a divisão está DESLIGADA. Ligue em Admin › Mercado Pago › «Dividir automaticamente».';
    }
    return RaioCard(
      tipo: 'divisao_mp',
      titulo: tr('Divisão do Mercado Pago'),
      emoji: '🤝',
      cor: pronto ? const Color(0xFF16A34A) : (conectada ? const Color(0xFFD97706) : const Color(0xFFDC2626)),
      topoGrande: pronto ? 'ATIVA ✅' : (conectada ? 'DESLIGADA' : 'NÃO CONECTADA'),
      topoEmoji: pronto ? '🟢' : '⚠️',
      topoTexto: pronto ? 'Pode vender' : 'Ainda não divide',
      topoDetalhe: 'Consultado em ${raioDataCurta(raioAgoraBrasilia())}',
      linhas: linhas,
      dicas: [resumo],
      botoes: [
        if (!socio) RaioBotao(rotulo: tr('Admin › Mercado Pago'), emoji: '💳', comando: 'admin:mercadopago', cor: Color(0xFF0568D4)),
        RaioBotao(rotulo: tr('Abrir Financeiro'), emoji: '💰', comando: 'financeiro', cor: Color(0xFF16A34A)),
      ],
    );
  }
}

void unawaitedSafe(Future<void> f) {
  f.catchError((_) {});
}
