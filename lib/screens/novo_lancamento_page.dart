import 'dart:async';

import 'package:flutter/material.dart' hide showDatePicker;
import '../theme/theme_context.dart';
import '../widgets/despertar_item_card.dart';
import '../widgets/fast_text_field.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../constants/currency_formats.dart';
import '../theme/app_colors.dart';
import '../utils/premium_upgrade.dart';
import '../services/user_categories_service.dart';
import '../services/finance_accounts_service.dart';
import '../services/finance_advanced_settings_service.dart';
import '../services/finance_month_cache.dart';
import '../services/finance_receipt_upload_service.dart';
import '../services/goal_deposit_service.dart';
import '../services/logs_service.dart';
import '../utils/finance_goal_tx_delete.dart';
import '../utils/finance_line_opening.dart';
import '../utils/finance_transaction_status_resolver.dart';
import '../utils/finance_transactions_hub.dart';
import '../utils/firestore_user_doc_id.dart';
import '../models/despertar_item.dart';
import '../models/finance_account.dart';
import '../widgets/fixed_flow_finance_account_field.dart';
import '../widgets/brl_amount_text_field.dart';
import '../utils/date_picker_a11y.dart';
import '../constants/finance_category_visuals.dart';
import '../widgets/finance_category_picker.dart';
import '../widgets/finance_quick_category_row.dart';
import '../constants/app_business_rules.dart';
import '../utils/keyboard_form_scaffold.dart';
import '../utils/finance_transaction_datetime.dart';
import '../widgets/modern_module_ui.dart';
import '../widgets/finance_premium_ui.dart';
import '../widgets/color_palette_tabs_dialog.dart';
import '../widgets/finance_calendar_color_picker.dart';
import '../services/transaction_save_service.dart';
import '../services/open_finance_aprender_service.dart';
import '../utils/parcelas_plano_wisdom.dart';
import '../utils/boleto_codigo_barras.dart';
import '../utils/codigo_barras_lancamento.dart';
import '../utils/finance_vencimento.dart';
import 'leitor_documento_fiscal.dart';
import '../services/finance_parceiros_service.dart';
import '../widgets/finance_parceiro_picker.dart';
import '../widgets/parcelas_previa.dart';
import '../utils/receipt_attachment_utils.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

class NovoLancamentoPage extends StatefulWidget {
  final String uid;
  final String initialType;
  final bool canAttachReceipt;

  /// Se false (licença vencida), bloqueia o salvamento mesmo se a página for aberta por outro caminho.
  final bool hasActiveLicense;

  /// Se preenchido, a página entra em modo edição de um lançamento existente.
  final String? editingTransactionId;
  final Map<String, dynamic>? editingData;

  /// Botão "Duplicar": mesmos campos de um lançamento existente, mas a
  /// página continua em modo "novo" (cria um documento novo, sem botão
  /// excluir). Mesmo formato de [editingData]. Ignorado se
  /// [editingTransactionId] for informado.
  final Map<String, dynamic>? duplicateFromData;

  const NovoLancamentoPage({
    super.key,
    required this.uid,
    required this.initialType,
    this.canAttachReceipt = true,
    this.hasActiveLicense = true,
    this.editingTransactionId,
    this.editingData,
    this.duplicateFromData,
  });

  @override
  State<NovoLancamentoPage> createState() => _NovoLancamentoPageState();
}

class _NovoLancamentoPageState extends State<NovoLancamentoPage> {
  bool _isIncome = true;
  bool _loadingCategories = true;
  List<String> _incomeCategories = [];
  List<String> _expenseCategories = [];
  bool _hasReceipt = false;
  String _receiptName = '';
  Uint8List? _receiptBytes;
  String? _receiptMime;

  /// No modo edição: indica que havia comprovante no Firestore (para exibir nome).
  bool _hasExistingReceipt = false;
  bool _removeExistingReceipt = false;

  final _amountCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _amountFocus = FocusNode();
  final _descFocus = FocusNode();
  final _categoryCtrl = TextEditingController();
  final _installmentsCtrl = TextEditingController(text: '1');
  final _installmentStartCtrl = TextEditingController(text: '1');

  /// false = à vista (1 lançamento); true = parcelado (total de parcelas do plano + parcela inicial).
  bool _installmentMode = false;

  /// Com 2+ parcelas: [false] = valor digitado é o **total** do plano (÷ parcelas); [true] = valor de **cada** parcela.
  bool _installmentValueIsPerParcel = false;

  String _selectedCategory = '';
  String _status = 'paid';

  /// Vencimento (2ª data, só no pendente) e código de barras do boleto —
  /// igual ao Controle Total.
  DateTime? _dueDate;
  final _codigoCtrl = TextEditingController();

  /// Pessoa ou empresa do lançamento (opcional).
  FinanceParceiro? _parceiro;
  StreamSubscription<List<FinanceParceiro>>? _parceirosSub;
  String get _codigoBarras => _codigoCtrl.text.replaceAll(RegExp(r'\D'), '');
  DateTime _date = DateTime.now();

  /// null = saldo geral (sem conta vinculada).
  String? _selectedFinanceAccountId;

  /// Contas do usuário (cache) — usado para reaplicar o status padrão ao trocar a conta.
  List<FinanceAccount> _accounts = const [];

  /// Cor que o lançamento exibirá no calendário (hex, ex.: '#E53935'). Null = padrão (vermelho/verde).
  String? _calendarColorHex;

  /// Se true e o status for pendente, o lançamento aparece no calendário Agenda/Escala.
  /// Padrão: DESLIGADO (regra do dono 01/10/2026) — a pessoa liga se quiser.
  bool _addToCalendar = false;

  /// «Despertar» da conta PENDENTE (padrão desligado): o aviso de vencimento
  /// chega como despertador. Paga não desperta.
  DespertarItem _despertar = DespertarItem.desligado;

  /// Última descrição aplicada automaticamente (categoria + mês/ano). Se o usuário editar o campo, zera e não sobrescreve ao mudar só a data.
  String? _lastAutoDescription;
  bool _settingDescProgrammatically = false;
  Timer? _categoryCustomDebounce;

  bool get _isEditing =>
      widget.editingTransactionId != null && widget.editingData != null;

  @override
  void initState() {
    super.initState();
    _isIncome = widget.initialType == 'income';
    _descCtrl.addListener(_onDescriptionFieldChanged);
    _initCategoriesAndDefaultAccount();
    // Cadastro de pessoas/empresas em memória (o leitor de boleto procura nele).
    _parceirosSub = FinanceParceirosService.stream(widget.uid).listen((_) {}, onError: (_) {});
    _installmentsCtrl.addListener(_syncPendingIfParcelado);
    // A prévia das parcelas acompanha o valor e as parcelas digitadas.
    _amountCtrl.addListener(_onParcelasMudou);
    _installmentsCtrl.addListener(_onParcelasMudou);
    _installmentStartCtrl.addListener(_onParcelasMudou);
  }

  void _onParcelasMudou() {
    if (_installmentMode && mounted) setState(() {});
  }

  void _onDescriptionFieldChanged() {
    if (_settingDescProgrammatically) return;
    if (_descCtrl.text != _lastAutoDescription) {
      _lastAutoDescription = null;
    }
  }

  /// Rótulo do mês do lançamento (data escolhida), ex.: MAIO/2026.
  String _transactionMonthYearLabel(DateTime d) {
    final m = dataNoIdioma('MMMM').format(d);
    return '${m.toUpperCase()}/${d.year}';
  }

  String _displayCategoryForDescription() {
    final incluirNova = UserCategoriesService.kIncluirNova;
    if (_selectedCategory == '__outra__') {
      return _categoryCtrl.text.trim();
    }
    if (_selectedCategory.isEmpty || _selectedCategory == incluirNova) {
      return '';
    }
    return _selectedCategory.trim();
  }

  void _setDescriptionProgrammatically(String text) {
    _settingDescProgrammatically = true;
    _descCtrl.text = text;
    _lastAutoDescription = text;
    _settingDescProgrammatically = false;
  }

  /// Descrição sugerida: [categoria ]MÊS/ANO conforme a data do lançamento.
  void _applyAutoDescriptionFromContext() {
    final label = _transactionMonthYearLabel(_date);
    final cat = _displayCategoryForDescription();
    final text = cat.isEmpty ? label : '$cat $label';
    _setDescriptionProgrammatically(text);
  }

  /// Parcelado com 2+ parcelas fica sempre pendente até confirmar no Financeiro.
  void _syncPendingIfParcelado() {
    final n = int.tryParse(_installmentsCtrl.text.trim()) ?? 1;
    if (_installmentMode && n > 1 && _status != 'pending' && mounted) {
      setState(() => _status = 'pending');
    }
  }

  void _loadEditingData(Map<String, dynamic> d) {
    _isIncome = (d['type'] ?? 'expense').toString() == 'income';
    final amount = (d['amount'] as num?)?.toDouble() ?? 0;
    _amountCtrl.text = CurrencyFormats.formatBRLInput(amount);
    _descCtrl.text = (d['description'] ?? '').toString();
    _status = (d['status'] ?? 'paid').toString();
    final dateTs = d['date'];
    if (dateTs is Timestamp) {
      _date = dateTs.toDate();
    } else if (dateTs is DateTime) {
      _date = dateTs;
    }
    _selectedFinanceAccountId = (d['financeAccountId'] ?? '').toString().trim();
    if (_selectedFinanceAccountId!.isEmpty) _selectedFinanceAccountId = null;
    _calendarColorHex = d['calendarColorHex']?.toString();
    final st = (d['status'] ?? 'paid').toString();
    // Reflete o gravado: só ligado com opt-in explícito (ausente = desligado).
    _addToCalendar =
        st == 'pending' && FinanceCalendarColorPicker.calendarioLigado(d);
    _despertar = DespertarItem.doDocumento(d);
    _dueDate = financeVencimentoGravado(d);
    _codigoCtrl.text = codigoBarrasDoLancamento(d);
    _parceiro = FinanceParceirosService.doLancamento(d);

    final receipt = Map<String, dynamic>.from(d['receipt'] ?? {});
    final receiptName = (receipt['name'] ?? '').toString();
    _hasExistingReceipt = receiptName.isNotEmpty;
    _hasReceipt = _hasExistingReceipt;
    _receiptName = receiptName;
    _receiptBytes = null;
    _receiptMime = null;
    _removeExistingReceipt = false;

    final currentCat = (d['category'] ?? '').toString().trim();
    final list = _isIncome ? _incomeCategories : _expenseCategories;
    final incluirNova = UserCategoriesService.kIncluirNova;
    final match =
        list.where((c) => c.toLowerCase() == currentCat.toLowerCase()).toList();
    if (currentCat.isNotEmpty && match.isNotEmpty) {
      _selectedCategory = match.first;
      _categoryCtrl.text = _selectedCategory;
    } else if (currentCat.isNotEmpty) {
      _selectedCategory = '__outra__';
      _categoryCtrl.text = currentCat;
    } else {
      _selectedCategory = list.length > 1 && list.first == incluirNova
          ? list[1]
          : (list.isNotEmpty ? list.first : '__outra__');
      _categoryCtrl.text =
          _selectedCategory == '__outra__' || _selectedCategory == incluirNova
              ? ''
              : _selectedCategory;
    }

    final installments = (d['installments'] as num?)?.toInt() ?? 1;
    _installmentMode = installments > 1;
    _installmentsCtrl.text = installments.clamp(1, 999).toString();
    final startIdx = (d['installmentStartIndex'] as num?)?.toInt() ?? 1;
    _installmentStartCtrl.text = startIdx.clamp(1, installments).toString();
    _installmentValueIsPerParcel = d['installmentValueIsPerParcel'] == true;
  }

  Future<void> _initCategoriesAndDefaultAccount() async {
    final isEditing =
        widget.editingTransactionId != null && widget.editingData != null;
    final precisaDaLista = isEditing || widget.duplicateFromData != null;
    // Lançamento NOVO não espera as categorias (WISDOMAPP ebf13c4, 02/10/2026):
    // começa em «Escolher categoria» e o seletor relê a lista ao abrir —
    // esperar a leitura deixava a tela em spinner para sempre na Web quando o
    // Firestore demorava. Editar/duplicar precisa da lista para casar a
    // categoria gravada, então espera no máximo 4 s (sem ela, a categoria
    // aparece como «Outra» com o nome gravado — nada se perde).
    final loadFuture = UserCategoriesService().load(widget.uid);
    ({List<String> income, List<String> expense})? c;
    if (precisaDaLista) {
      try {
        final r = await loadFuture.timeout(const Duration(seconds: 4));
        c = (income: List<String>.from(r.income), expense: List<String>.from(r.expense));
      } catch (e) {
        debugPrint('NovoLancamentoPage: categorias não carregaram: $e');
      }
    } else {
      unawaited(loadFuture.then<void>((_) {}, onError: (Object e) {
        debugPrint('NovoLancamentoPage: categorias não carregaram: $e');
      }));
    }
    if (!mounted) return;
    setState(() {
      if (c != null) {
        _incomeCategories = c.income;
        _expenseCategories = c.expense;
      }
      if (isEditing) {
        _loadEditingData(widget.editingData!);
      } else if (widget.duplicateFromData != null) {
        _loadEditingData(widget.duplicateFromData!);
        // Comprovante pertence ao lançamento original — não copia a
        // referência; o usuário anexa de novo se precisar.
        _hasExistingReceipt = false;
        _hasReceipt = false;
        _receiptName = '';
      } else {
        // Lançamento novo começa em «Escolher categoria» (pedido do dono,
        // 30/09/2026): antes vinha a 1ª da lista (Alimentação) e o gasto
        // entrava na categoria errada quando a pessoa não trocava.
        _selectedCategory = '';
        _categoryCtrl.text = '';
        _applyAutoDescriptionFromContext();
      }
      _loadingCategories = false;
    });

    // Contas da sessão primeiro (abre na hora); servidor com prazo. Sem
    // resposta, segue sem conta escolhida — a pessoa escolhe no campo.
    List<FinanceAccount> accounts =
        FinanceAccountsService.peekLastKnown(widget.uid) ?? const <FinanceAccount>[];
    if (accounts.isEmpty) {
      try {
        accounts = await FinanceAccountsService().listOnce(widget.uid);
      } catch (e) {
        debugPrint('NovoLancamentoPage: contas não carregaram: $e');
      }
    }
    if (!mounted) return;
    _accounts = accounts;

    if (isEditing) {
      // Mantém conta carregada; se não existir mais, o dropdown mostrará vínculo antigo.
      setState(() {});
    } else {
      final defId = await FinanceAdvancedSettingsService()
          .getDefaultFinanceAccountId(widget.uid);
      String? pick;
      if (defId != null && accounts.any((a) => a.id == defId)) {
        pick = defId;
      } else if (accounts.isNotEmpty) {
        // Receita também já abre com uma conta — como as fixas fazem. Sem
        // conta, a receita não entra no saldo de banco nenhum e o «Receber
        // via Pix» não sabe de qual chave gerar o QR. O usuário troca se
        // precisar.
        // O cofre (reserva) não é conta de movimento: fica por último.
        final movimento = accounts.where((a) => !a.isVaultProduct).toList();
        pick = (movimento.isNotEmpty ? movimento : accounts).first.id;
      }
      setState(() {
        _selectedFinanceAccountId = pick;
        _applyStatusDefaultForAccount(accounts);
      });
    }
  }

  /// Cartão de crédito: despesa com pagamento futuro → pendente. Conta/débito → pago.
  void _applyStatusDefaultForAccount(List<FinanceAccount> accounts) {
    if (_isIncome) return;
    final id = _selectedFinanceAccountId;
    if (id == null || id.isEmpty) return;
    FinanceAccount? acc;
    for (final a in accounts) {
      if (a.id == id) {
        acc = a;
        break;
      }
    }
    if (acc == null) return;
    if (acc.expenseDefaultsToPending) {
      _status = 'pending';
    } else if (acc.isDebitBankProduct) {
      _status = 'paid';
    }
  }

  void _onCategoryCustomChanged() {
    _categoryCustomDebounce?.cancel();
    _categoryCustomDebounce = Timer(
      const Duration(milliseconds: AppBusinessRules.searchDebounceMs),
      () {
        if (!mounted) return;
        if (_selectedCategory != '__outra__') return;
        final stillAuto = _lastAutoDescription != null &&
            _descCtrl.text == _lastAutoDescription;
        if (stillAuto) _applyAutoDescriptionFromContext();
      },
    );
  }

  @override
  void dispose() {
    _categoryCustomDebounce?.cancel();
    _installmentsCtrl.removeListener(_syncPendingIfParcelado);
    _amountCtrl.removeListener(_onParcelasMudou);
    _installmentsCtrl.removeListener(_onParcelasMudou);
    _installmentStartCtrl.removeListener(_onParcelasMudou);
    _descCtrl.removeListener(_onDescriptionFieldChanged);
    _amountFocus.dispose();
    _descFocus.dispose();
    _amountCtrl.dispose();
    _descCtrl.dispose();
    _codigoCtrl.dispose();
    _parceirosSub?.cancel();
    _categoryCtrl.dispose();
    _installmentsCtrl.dispose();
    _installmentStartCtrl.dispose();
    super.dispose();
  }

  /// Copia o conteúdo inteiro do campo — mesmo botão usado em outros
  /// formulários do app, não depende de selecionar texto na mão (toque e
  /// segure no iPhone).
  Future<void> _copyWholeField(TextEditingController ctrl) async {
    final text = ctrl.text;
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(tr('Copiado.')), duration: Duration(seconds: 1)),
      );
    }
  }

  String _amountFieldLabel() {
    if (!_installmentMode) return 'Valor do lançamento';
    final n = int.tryParse(_installmentsCtrl.text.trim()) ?? 1;
    if (n <= 1) return 'Valor do lançamento';
    return _installmentValueIsPerParcel
        ? 'Valor de cada parcela'
        : 'Valor total do plano (÷ $n parcelas)';
  }

  /// Vencimento é HOJE: só quem lançou sabe se já pagou.
  Future<bool> _perguntarPagoOuPendente() async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Vence hoje')),
        content: Text(
          tr('Este documento vence hoje. Você já pagou ou ainda vai pagar?'),
        ),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.pop(ctx, false),
            icon: const Icon(Icons.schedule_rounded, size: 18),
            label: Text(tr('Ainda vou pagar')),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.check_circle_rounded, size: 18),
            label: Text(tr('Já paguei')),
          ),
        ],
      ),
    );
    // Fechou sem escolher: fica PENDENTE (o lado seguro).
    return r ?? false;
  }

  /// Campo de VENCIMENTO — a segunda data, só no lançamento pendente.
  Widget _campoVencimento() {
    const cor = Color(0xFFF59E0B);
    final tem = _dueDate != null;
    final label = tem
        ? dataNoIdioma("d 'de' MMM. y").format(_dueDate!)
        : 'Toque para escolher';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _pickDueDate,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: context.appPanelDecoration(radius: 16, borderAccent: cor),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.event_available_rounded,
                  color: cor, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Vencimento'),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: context.appTextSecondary,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    trv(label),
                    style: TextStyle(
                      color: tem ? cor : context.appTextMuted,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            if (tem)
              IconButton(
                tooltip: tr('Tirar o vencimento'),
                onPressed: () => setState(() => _dueDate = null),
                icon: Icon(Icons.close_rounded,
                    color: context.appTextMuted, size: 20),
              )
            else
              Icon(Icons.chevron_right_rounded,
                  color: context.appTextMuted, size: 28),
          ],
        ),
      ),
    );
  }

  /// Campo do CÓDIGO DE BARRAS / linha digitável — digitar, colar ou ler o
  /// boleto. Copiar só os dígitos (o app do banco recusa espaço e ponto).
  Widget _campoCodigoBarras() {
    const cor = Color(0xFF6366F1);
    final boleto = BoletoCodigoBarras.interpretar(_codigoBarras);
    final n = _codigoBarras.length;
    String? ajuda;
    if (boleto != null) {
      ajuda = [
        boleto.arrecadacao ? 'Conta de consumo/tributo' : 'Boleto válido',
        if (boleto.valor != null) CurrencyFormats.formatBRL(boleto.valor!),
        if (boleto.vencimento != null)
          'vence ${DateFormat('dd/MM/yyyy').format(boleto.vencimento!)}',
      ].join(' · ');
    } else if (n > 0 && n < 44) {
      ajuda = '$n dígitos — o boleto tem 44 (código) ou 47/48 (linha digitável).';
    }
    final podeUsar = boleto != null &&
        ((boleto.valor != null && (CurrencyFormats.parseBRLInput(_amountCtrl.text) ?? 0) <= 0) ||
            (boleto.vencimento != null && _dueDate == null));
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 6),
      decoration: context.appPanelDecoration(radius: 16, borderAccent: cor),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: cor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.qr_code_2_rounded, color: cor, size: 22),
              ),
              Expanded(
                child: FastTextField(
                  controller: _codigoCtrl,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  enableSuggestions: false,
                  autocorrect: false,
                  minLines: 1,
                  maxLines: 2,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9 .\-]')),
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: tr('Código de barras / linha digitável'),
                    hintText: tr('Digite, cole ou leia o boleto'),
                    border: InputBorder.none,
                    labelStyle: TextStyle(
                        color: context.appTextSecondary,
                        fontWeight: FontWeight.w600),
                    hintStyle: TextStyle(color: Colors.grey.shade400),
                    contentPadding: const EdgeInsets.fromLTRB(8, 12, 4, 12),
                  ),
                ),
              ),
              IconButton(
                tooltip: tr('Colar'),
                icon: const Icon(Icons.content_paste_rounded, size: 19),
                color: cor,
                onPressed: () async {
                  final dado = await Clipboard.getData(Clipboard.kTextPlain);
                  final t = (dado?.text ?? '').replaceAll(RegExp(r'\D'), '');
                  if (t.isEmpty) return;
                  setState(() => _codigoCtrl.text = t);
                },
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              ),
              IconButton(
                tooltip: tr('Copiar'),
                icon: const Icon(Icons.copy_rounded, size: 18),
                color: cor,
                onPressed: _codigoBarras.isEmpty
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: _codigoBarras));
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(tr('Código copiado — cole no app do banco.')),
                          duration: Duration(seconds: 2),
                        ));
                      },
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              ),
            ],
          ),
          if (ajuda != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(46, 0, 8, 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      trv(ajuda),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: boleto != null ? cor : context.appTextMuted,
                      ),
                    ),
                  ),
                  if (podeUsar)
                    TextButton(
                      onPressed: () => setState(() {
                        if (boleto.valor != null && (CurrencyFormats.parseBRLInput(_amountCtrl.text) ?? 0) <= 0) {
                          _amountCtrl.text = CurrencyFormats.formatBRLInput(boleto.valor);
                        }
                        final v = boleto.vencimento;
                        final hoje = DateTime.now();
                        if (v != null && _dueDate == null &&
                            v.isAfter(DateTime(hoje.year, hoje.month, hoje.day))) {
                          _status = 'pending';
                          _dueDate = v;
                        }
                      }),
                      child: Text(tr('Usar valor e vencimento')),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _pickDueDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueDate ?? _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) setState(() => _dueDate = picked);
  }

  /// Botão «Ler boleto ou nota fiscal»: câmera, foto ou PDF.
  Widget _botaoLerDocumento() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          final lido = await lerDocumentoFiscal(context);
          if (lido == null) return;
          await _aplicarDocumentoLido(lido);
        },
        child: Ink(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(
                colors: [Color(0xFF4F46E5), Color(0xFF0EA5E9)]),
          ),
          child: Row(children: [
            Icon(Icons.qr_code_scanner_rounded, color: Colors.white, size: 24),
            SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Ler boleto ou nota fiscal'),
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14.5)),
                SizedBox(height: 2),
                Text(tr('Câmera, foto ou PDF — preenche valor, vencimento e código'),
                    style: TextStyle(color: Colors.white70, fontSize: 11.5)),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: Colors.white),
          ]),
        ),
      ),
    );
  }

  /// Preenche o formulário com o que foi lido do papel (igual ao Controle
  /// Total). A data do lançamento fica HOJE; o vencimento é o do boleto.
  Future<void> _aplicarDocumentoLido(DocumentoFiscalCapturado lido) async {
    if (!mounted) return;
    final feito = <String>[];
    // Boleto e nota são SAÍDA: quem fotografa um boleto está pagando.
    if (_isIncome) {
      _isIncome = false;
      feito.add('despesa');
    }
    if (lido.doc.valor != null && lido.doc.valor! > 0) {
      _amountCtrl.text = CurrencyFormats.formatBRLInput(lido.doc.valor);
      feito.add('valor');
    }
    //  • vencimento a partir de AMANHÃ → nasce pendente;
    //  • vencimento HOJE → pergunta: pago ou pendente?
    //  • já vencido → entra como pago hoje.
    final venc = lido.doc.vencimento;
    if (venc != null) {
      _dueDate = venc;
      feito.add('vencimento');
      final hoje = DateTime.now();
      final soData = DateTime(venc.year, venc.month, venc.day);
      final soHoje = DateTime(hoje.year, hoje.month, hoje.day);
      if (soData.isAfter(soHoje)) {
        _status = 'pending';
      } else if (soData.isAtSameMomentAs(soHoje)) {
        final pago = await _perguntarPagoOuPendente();
        if (!mounted) return;
        _status = pago ? 'paid' : 'pending';
        if (pago) _dueDate = null;
      } else {
        _status = 'paid';
        _dueDate = null;
      }
    } else if (lido.doc.emissao != null) {
      // Nota de mês passado: cai no mês certo; do mês corrente fica hoje.
      final e = lido.doc.emissao!;
      final hoje = DateTime.now();
      if (e.year < hoje.year || (e.year == hoje.year && e.month < hoje.month)) {
        _date = FinanceTransactionDatetime.mergeCalendarDayWithExistingTime(e, _date);
        feito.add('mês da nota');
      }
      _status = 'paid';
      _dueDate = null;
    }
    if (lido.doc.digitos.isNotEmpty) {
      _codigoCtrl.text = lido.doc.digitos;
      feito.add('código');
    }
    // Fornecedor do boleto/nota: acha no cadastro (CNPJ ou nome) ou inclui
    // como empresa. Escolhido à mão antes não é trocado.
    if (_parceiro == null) {
      var nome = lido.beneficiarioNome.trim();
      var cnpj = lido.doc.cnpjEmitente.isNotEmpty ? lido.doc.cnpjEmitente : lido.beneficiarioCnpj;
      if (nome.isEmpty && cnpj.isEmpty && !lido.doc.ehNota) {
        final b = await beneficiarioDoAnexo(lido);
        nome = b.nome.trim();
        cnpj = b.cnpj;
      }
      if (!mounted) return;
      if (nome.isNotEmpty || cnpj.isNotEmpty) {
        final cad = FinanceParceirosService.ultimo(widget.uid) ?? const <FinanceParceiro>[];
        final soDigitos = cnpj.replaceAll(RegExp(r'\D'), '');
        FinanceParceiro? achado;
        for (final p in cad) {
          final d = p.documento.replaceAll(RegExp(r'\D'), '');
          if ((soDigitos.isNotEmpty && d == soDigitos) ||
              (nome.isNotEmpty && p.nome.toLowerCase() == nome.toLowerCase())) {
            achado = p;
            break;
          }
        }
        achado ??= await FinanceParceirosService.criar(widget.uid,
            nome: nome.isNotEmpty ? nome : 'CNPJ $cnpj',
            tipo: FinanceParceirosService.kEmpresa,
            documento: cnpj);
        _parceiro = achado;
        feito.add('fornecedor');
      }
    }
    if (lido.temAnexo) {
      _receiptBytes = lido.anexoBytes;
      _receiptName = lido.anexoNome.isEmpty ? 'documento' : lido.anexoNome;
      _receiptMime = lido.anexoMime;
      _hasReceipt = true;
      feito.add('comprovante');
    }
    setState(() {});
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(trv(feito.isEmpty
            ? '${lido.doc.rotuloTipo} lido, mas sem dados para preencher.'
            : '${lido.doc.rotuloTipo} lido — ${feito.join(', ')}.')),
        duration: const Duration(seconds: 6),
      ),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      final keepSync = _lastAutoDescription != null &&
          _descCtrl.text == _lastAutoDescription;
      setState(() {
        _date = FinanceTransactionDatetime.mergeCalendarDayWithExistingTime(
          picked,
          _date,
        );
      });
      if (keepSync) {
        _applyAutoDescriptionFromContext();
      }
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _date.hour, minute: _date.minute),
      helpText: 'Horário do lançamento',
      hourLabelText: 'Hora',
      minuteLabelText: 'Minuto',
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
    if (picked == null) return;
    setState(() {
      _date = FinanceTransactionDatetime.mergeCalendarDayWithTimeOfDay(
        _date,
        picked.hour,
        picked.minute,
      );
    });
  }

  /// Seleção de comprovante: câmera, galeria ou PDF/imagem (JPEG, PNG, PDF;
  /// até 5 MB) — utilitário do WISDOMAPP. Retém bytes para envio ao Firebase.
  Future<void> _pickFile() async {
    final picked = await ReceiptAttachmentUtils.pickValidated(context);
    if (picked == null || !mounted) return;
    setState(() {
      _hasReceipt = true;
      _hasExistingReceipt = false;
      _removeExistingReceipt = false;
      _receiptName = picked.name;
      _receiptBytes = picked.bytes;
      _receiptMime = picked.mime;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('Arquivo anexado: {0}', [picked.name]))),
    );
  }

  Future<void> _submit() async {
    if (!widget.hasActiveLicense) {
      mostrarAvisoLicencaVencida(context);
      return;
    }
    final amount = CurrencyFormats.parseBRLInput(_amountCtrl.text) ?? 0;
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Informe um valor válido.'))));
      return;
    }

    final incluirNova = UserCategoriesService.kIncluirNova;
    String categoryFinal =
        (_selectedCategory == '__outra__' || _selectedCategory == incluirNova)
            ? _categoryCtrl.text.trim()
            : _selectedCategory;
    // Sem categoria escolhida: pede a escolha (abre a lista) em vez de gravar
    // como «Despesa»/«Receita» genérica. Na edição de um lançamento antigo
    // sem categoria, mantém o comportamento de antes.
    if (categoryFinal.isEmpty && !_isEditing) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('Escolha a categoria do lançamento.'))));
      await _openFinanceCategoryPicker();
      return;
    }
    if (categoryFinal.isEmpty) {
      categoryFinal = _isIncome ? 'Receita' : 'Despesa';
    }

    var financeAid = (_selectedFinanceAccountId ?? '').trim();
    // Conta não é mais obrigatória — lança sem vínculo se não houver.
    if (financeAid.isEmpty && !_isIncome) {
      try {
        final list = _accounts.isNotEmpty
            ? _accounts
            : await FinanceAccountsService().listOnce(widget.uid);
        if (list.isNotEmpty) financeAid = list.first.id;
      } catch (_) {
        // Sem conta: lança sem vínculo (como já era permitido).
      }
    }

    if (_isEditing) {
      await _updateEditingTransaction(
        amount: amount,
        categoryFinal: categoryFinal,
        financeAid: financeAid,
      );
      return;
    }

    final installmentsTotal = _installmentMode
        ? (int.tryParse(_installmentsCtrl.text.trim()) ?? 12).clamp(1, 999)
        : 1;
    final startIdx = _installmentMode
        ? (int.tryParse(_installmentStartCtrl.text.trim()) ?? 1)
            .clamp(1, installmentsTotal)
        : 1;

    // Só envia comprovante se tiver bytes válidos (evita erro no upload).
    final bool hasValidReceipt = _hasReceipt &&
        _receiptBytes != null &&
        _receiptBytes!.lengthInBytes > 0 &&
        _receiptName.isNotEmpty &&
        _receiptMime != null;

    final parceladoReal = _installmentMode && installmentsTotal > 1;
    final Map<String, dynamic> result = {
      'type': _isIncome ? 'income' : 'expense',
      'amount': amount,
      'category': categoryFinal,
      'description': _descCtrl.text.trim(),
      'status': parceladoReal ? 'pending' : _status,
      'date': _date,
      // O horário escolhido na tela vale (sem trocar pelo relógio ao salvar).
      'useExplicitTime': true,
      'recurrence': 'none',
      'installments': installmentsTotal,
      if (parceladoReal) 'installmentStartIndex': startIdx,
      if (parceladoReal && _installmentValueIsPerParcel)
        'installmentValueIsPerParcel': true,
      if (_isIncome && financeAid.isNotEmpty) 'financeAccountId': financeAid,
      if (!_isIncome) 'financeAccountId': financeAid,
      'addToCalendar': _status == 'pending' && _addToCalendar,
      'hideFromCalendar': _status == 'pending' && !_addToCalendar,
      if (_status == 'pending' &&
          _addToCalendar &&
          _calendarColorHex != null &&
          _calendarColorHex!.isNotEmpty)
        'calendarColorHex': _calendarColorHex,
      if (parceladoReal || _status == 'pending') ..._despertar.campos,
      // Código do boleto / chave da nota: fica no lançamento para copiar no
      // dia de pagar.
      if (_codigoBarras.isNotEmpty) 'codigoBarras': _codigoBarras,
      ...FinanceParceirosService.camposNovos(_parceiro),
      if (!parceladoReal)
        ...financeCamposVencimento(
            status: _status, vencimento: _dueDate, edicao: false),
    };
    if (hasValidReceipt) {
      result['receipt'] = {
        'bytes': _receiptBytes,
        'name': _receiptName,
        'mime': _receiptMime,
      };
    }

    if (!mounted) return;
    Navigator.of(context).pop(result);
  }

  /// Atualiza o lançamento existente no Firestore (modo edição full-screen).
  Future<void> _updateEditingTransaction({
    required double amount,
    required String categoryFinal,
    required String financeAid,
  }) async {
    final docId = widget.editingTransactionId!;
    final current = widget.editingData!;

    final dateWithoutSeconds = FinanceTransactionDatetime.withoutSeconds(_date);
    final resolvedStatus = FinanceTransactionStatusResolver.resolveByDateTime(
      dateWithoutSeconds,
      preferredStatus: _status,
      respeitarPendente: true,
    );
    final paidForEffective = resolvedStatus == 'paid'
        ? (current['paidAt'] is Timestamp
            ? current['paidAt'] as Timestamp
            : FinanceTransactionStatusResolver.paidAtForAutoPaid(
                dateWithoutSeconds))
        : null;

    final updateData = <String, dynamic>{
      'amount': amount,
      'category': categoryFinal,
      'description': _descCtrl.text.trim(),
      'status': resolvedStatus,
      'date': Timestamp.fromDate(dateWithoutSeconds),
      'updatedAt': FieldValue.serverTimestamp(),
      'effectiveDate': FinanceLineOpening.effectiveTimestampForWrite(
        date: dateWithoutSeconds,
        paidAt: paidForEffective,
      ),
    };

    if (financeAid.isEmpty) {
      updateData['financeAccountId'] = FieldValue.delete();
    } else {
      updateData['financeAccountId'] = financeAid;
    }


    // Pessoa/empresa: tirar apaga os três campos.
    final antes = FinanceParceirosService.doLancamento(current);
    if (antes?.id != _parceiro?.id || antes?.nome != _parceiro?.nome) {
      updateData.addAll(FinanceParceirosService.camposEdicao(_parceiro));
    }
    // Virou pago? O vencimento é APAGADO (igual ao Controle Total).
    updateData.addAll(financeCamposVencimento(
        status: resolvedStatus, vencimento: _dueDate, edicao: true));
    // Código de barras editável: só grava se mudou (vazio = tirar).
    if (_codigoBarras != codigoBarrasDoLancamento(current)) {
      updateData['codigoBarras'] =
          _codigoBarras.isEmpty ? FieldValue.delete() : _codigoBarras;
    }

    updateData['addToCalendar'] = _status == 'pending' && _addToCalendar;
    updateData['hideFromCalendar'] = _status == 'pending' && !_addToCalendar;
    if (_status == 'pending') updateData.addAll(_despertar.campos);
    if (_status == 'pending' &&
        _addToCalendar &&
        _calendarColorHex != null &&
        _calendarColorHex!.isNotEmpty) {
      updateData['calendarColorHex'] = _calendarColorHex;
    } else {
      updateData['calendarColorHex'] = FieldValue.delete();
    }

    try {
      if (widget.canAttachReceipt) {
        if (_removeExistingReceipt) {
          updateData['receipt'] = FieldValue.delete();
          updateData['hasReceipt'] = false;
        } else if (_receiptBytes != null &&
            _receiptBytes!.isNotEmpty &&
            _receiptName.isNotEmpty &&
            _receiptMime != null) {
          await FinanceReceiptUploadService.attachToTransaction(
            uid: widget.uid,
            txDocId: docId,
            bytes: _receiptBytes!,
            filename: _receiptName,
            mimeType: _receiptMime!,
            context: context,
          );
          updateData['hasReceipt'] = true;
        }
      }

      // Local primeiro (padrão WISDOMAPP): vale no cache na hora; não espera o
      // servidor confirmar para fechar. Sem Finance Pro: nada de «controle».
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      await TransactionSaveService.writeLocalFirst(
        () => FirebaseFirestore.instance
            .collection('users')
            .doc(firestoreUserDocIdForAppShell(widget.uid))
            .collection('transactions')
            .doc(docId)
            .update(updateData),
        messenger: messenger,
        failureMessage: 'Não foi possível sincronizar a edição',
      );

      // «Aprender» do banco/Mercado Pago (porte CT, 08/12/2026): categoria e
      // pessoa/empresa valem para os iguais e os próximos. Chave
      // kConexoesBancariasLigadas desligada → lista vazia, nada é chamado.
      unawaited(OpenFinanceAprenderService.enviar(
        OpenFinanceAprenderService.pedidosDaEdicao(
          txId: docId,
          antes: current,
          categoriaNova: categoryFinal,
          parceiroIdNovo: _parceiro?.id,
          parceiroNomeNovo: _parceiro?.nome,
          parceiroTipoNovo: _parceiro?.tipo,
        ),
      ));

      final goalId = (current['goalId'] ?? '').toString().trim();
      // Depósito antigo (receita) ou reserva/resgate de meta (despesa/receita).
      if (goalId.isNotEmpty) {
        unawaited(
          GoalDepositService.syncFromTransaction(
            uid: widget.uid,
            goalId: goalId,
            txId: docId,
            amount: amount,
            date: dateWithoutSeconds,
            financeAccountId: financeAid.isEmpty ? null : financeAid,
          ).catchError((_) {}),
        );
      }

      unawaited(
        LogsService()
            .saveLog(
              modulo: 'Agenda/Escala',
              acao: _isIncome ? 'Editou receita' : 'Editou despesa',
              detalhes: '$categoryFinal • ${CurrencyFormats.formatBRL(amount)}',
            )
            .catchError((_) {}),
      );

      FinanceMonthCache.clearUid(widget.uid);
      FinanceTransactionsHub.notifyMutated(uid: widget.uid);

      if (mounted) {
        HapticFeedback.lightImpact();
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('Lançamento atualizado.'))));
        Navigator.of(context).pop(true);
      }
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text(trv('Erro ao atualizar: ${erroAmigavel(err)}')),
          backgroundColor: AppColors.error,
        ));
      }
    }
  }

  /// Confirma e executa a exclusão do lançamento em edição.
  Future<void> _confirmDeleteEditing() async {
    final current = widget.editingData!;
    final metaInfo = await GoalDepositService.linkedInfoForTransaction(
      uid: widget.uid,
      txId: widget.editingTransactionId!,
      txData: current,
    );
    if (!mounted) return;
    final confirmed = await confirmFinanceTransactionDelete(
      context: context,
      metaInfo: metaInfo,
      txData: current,
    );
    if (confirmed != true || !mounted) return;

    try {
      final txCol = FirebaseFirestore.instance
          .collection('users')
          .doc(firestoreUserDocIdForAppShell(widget.uid))
          .collection('transactions');
      await deleteFinanceTransactionRecord(
        uid: widget.uid,
        docId: widget.editingTransactionId!,
        txData: current,
        txCol: txCol,
      );

      final typeLog = (current['type'] ?? 'expense').toString();
      final amountLog = (current['amount'] ?? 0).toDouble();
      final categoryLog = (current['category'] ?? '').toString();

      unawaited(
        LogsService()
            .saveLog(
              modulo: 'Agenda/Escala',
              acao: typeLog == 'income' ? 'Excluiu receita' : 'Excluiu despesa',
              detalhes:
                  '${categoryLog.isEmpty ? 'Categoria' : categoryLog} • ${CurrencyFormats.formatBRL(amountLog)}',
            )
            .catchError((_) {}),
      );

      FinanceMonthCache.clearUid(widget.uid);
      FinanceTransactionsHub.notifyMutated(uid: widget.uid);

      if (mounted) {
        final extra = metaInfo?.hasWeeksImpact == true
            ? ' Semanas da meta atualizadas.'
            : '';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Lançamento excluído.{0}', [extra]))),
        );
        Navigator.of(context).pop(true);
      }
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(trv('Erro ao excluir: ${erroAmigavel(err)}')),
          backgroundColor: AppColors.error,
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final padBottom = KeyboardFormInsets.scrollBottomExtra(
      context,
      extra: 16,
      standaloneFullPageForm: true,
    );
    final fieldScrollPad = KeyboardFormInsets.fieldScrollPadding(
      context,
      standaloneFullPageForm: true,
    );
    final narrow = mq.size.width < 420;
    final amountFont = narrow ? 30.0 : 34.0;

    final scaffold = Scaffold(
      resizeToAvoidBottomInset: scaffoldKeyboardResizeToAvoidBottomInset(
          standaloneFullPageForm: true),
      backgroundColor: ModernModuleUI.scaffoldBgOf(context),
      extendBodyBehindAppBar: true,
      appBar: financePremiumGradientAppBar(
        title: _isEditing ? tr('Editar Lançamento') : tr('Novo Lançamento'),
        onBack: () => Navigator.maybePop(context),
        gradientColors: _isIncome
            ? const [
                Color(0xFF14532D),
                Color(0xFF15803D),
                Color(0xFF22C55E),
                AppColors.accent
              ]
            : const [
                Color(0xFF7F1D1D),
                Color(0xFFDC2626),
                Color(0xFFEF4444),
                AppColors.logoOrange
              ],
        actions: [
          if (_isEditing)
            IconButton(
              tooltip: tr('Excluir lançamento'),
              onPressed: _confirmDeleteEditing,
              icon: const Icon(Icons.delete_outline_rounded,
                  color: Colors.white, size: 24),
            ),
          TextButton(
            onPressed: () => Navigator.maybePop(context),
            child: Text(tr('Cancelar'),
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
      bottomNavigationBar: _loadingCategories
          ? null
          : KeyboardAwareFormBar(
              standaloneFullPageForm: true,
              backgroundColor: context.appScaffold,
              child: FinancePremiumFormFooterActions(
                onCancel: () => Navigator.maybePop(context),
                onSave: _submit,
                saveLabel:
                    _isEditing ? 'Salvar alterações' : 'Confirmar lançamento',
                saveIcon: Icons.check_rounded,
                accent: _isIncome
                    ? const Color(0xFF15803D)
                    : const Color(0xFFDC2626),
              ),
            ),
      body: keyboardScaffoldBody(
        standaloneFullPageForm: true,
        SafeArea(
          bottom: false,
          child: _loadingCategories
              ? Center(child: CircularProgressIndicator())
              : RepaintBoundary(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(16, 72, 16, padBottom),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildTypeToggle(),
                        SizedBox(height: 12),
                        FinanceQuickCategoryRow(
                          isIncome: _isIncome,
                          currentCategory: _selectedCategory == '__outra__'
                              ? ''
                              : _selectedCategory,
                          onPick: (preset) {
                            final cur = _selectedCategory == '__outra__'
                                ? ''
                                : _selectedCategory;
                            final same = cur.trim().toLowerCase() ==
                                    preset.categoryName.trim().toLowerCase() &&
                                cur.isNotEmpty;
                            if (same) {
                              _openFinanceCategoryPicker();
                              return;
                            }
                            setState(() {
                              _selectedCategory = preset.categoryName;
                              _categoryCtrl.text = preset.categoryName;
                            });
                            _applyAutoDescriptionFromContext();
                          },
                        ),
                        SizedBox(height: 14),
                        // Valor em destaque: cartão no gradiente do tipo
                        // (Despesa vermelho→laranja, Receita verde→teal).
                        RepaintBoundary(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOutCubic,
                            width: double.infinity,
                            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: _typeGradient,
                              ),
                              borderRadius: BorderRadius.circular(24),
                              boxShadow: [
                                BoxShadow(
                                  color: _typeGradient.first.withValues(
                                      alpha: context.isDarkMode ? 0.45 : 0.32),
                                  blurRadius: 18,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(6),
                                      decoration: BoxDecoration(
                                        color: Colors.white
                                            .withValues(alpha: 0.22),
                                        borderRadius:
                                            BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        _isIncome
                                            ? Icons.south_west_rounded
                                            : Icons.north_east_rounded,
                                        color: Colors.white,
                                        size: 16,
                                      ),
                                    ),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: ListenableBuilder(
                                        listenable: Listenable.merge([
                                          _installmentsCtrl,
                                          _installmentStartCtrl
                                        ]),
                                        builder: (_, __) => Text(
                                          trv(_amountFieldLabel()),
                                          style: TextStyle(
                                              color: Colors.white
                                                  .withValues(alpha: 0.92),
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 8),
                                BrlAmountTextField(
                                  controller: _amountCtrl,
                                  focusNode: _amountFocus,
                                  textInputAction: TextInputAction.next,
                                  onSubmitted: (_) =>
                                      _descFocus.requestFocus(),
                                  scrollPadding: fieldScrollPad,
                                  style: TextStyle(
                                    fontSize: amountFont + 4,
                                    fontWeight: FontWeight.w900,
                                    height: 1.05,
                                    letterSpacing: -0.5,
                                    color: Colors.white,
                                  ),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    filled: false,
                                    contentPadding: EdgeInsets.zero,
                                    prefixText: 'R\$ ',
                                    prefixStyle: TextStyle(
                                      fontSize: amountFont - 6,
                                      fontWeight: FontWeight.w800,
                                      color:
                                          Colors.white.withValues(alpha: 0.85),
                                    ),
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    hintText: '0,00',
                                    hintStyle: TextStyle(
                                      fontSize: amountFont + 4,
                                      fontWeight: FontWeight.w900,
                                      color:
                                          Colors.white.withValues(alpha: 0.55),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        SizedBox(height: 14),
                        // Ler boleto/nota: preenche ESTE formulário (igual ao
                        // Controle Total). Só no lançamento novo.
                        if (widget.editingTransactionId == null) ...[
                          _botaoLerDocumento(),
                          SizedBox(height: 12),
                        ],
                        _formSection(
                          title: tr('Categoria e descrição'),
                          icon: Icons.category_rounded,
                          color: const Color(0xFF6366F1),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildPremiumCategorySelector(),
                              SizedBox(height: 10),
                              _buildPremiumDescField(),
                              SizedBox(height: 10),
                              FinanceParceiroField(
                                uid: widget.uid,
                                receita: _isIncome,
                                selecionado: _parceiro,
                                onChanged: (p) => setState(() => _parceiro = p),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: 12),
                        _formSection(
                          title: tr('Conta, data e hora'),
                          icon: Icons.account_balance_wallet_rounded,
                          color: const Color(0xFF0EA5E9),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FixedFlowFinanceAccountField(
                                uid: widget.uid,
                                selectedAccountId: _selectedFinanceAccountId,
                                onChanged: (v) => setState(() {
                                  _selectedFinanceAccountId = v;
                                  _applyStatusDefaultForAccount(_accounts);
                                }),
                              ),
                              SizedBox(height: 12),
                              ListenableBuilder(
                                listenable: Listenable.merge(
                                    [_installmentsCtrl, _installmentStartCtrl]),
                                builder: (_, __) => _buildDateField(),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: 12),
                        _formSection(
                          title: tr('Situação e repetição'),
                          icon: Icons.flag_circle_rounded,
                          color: const Color(0xFFF59E0B),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildStatusRecurrenceRow(),
                              // Vencimento: SÓ quando é pendente (num pago não
                              // há vencimento a discutir).
                              if (_status == 'pending') ...[
                                SizedBox(height: 8),
                                _campoVencimento(),
                              ],
                              SizedBox(height: 8),
                              _campoCodigoBarras(),
                              SizedBox(height: 10),
                              ListenableBuilder(
                                listenable: Listenable.merge(
                                    [_installmentsCtrl, _installmentStartCtrl]),
                                builder: (_, __) => _buildInstallmentsField(),
                              ),
                            ],
                          ),
                        ),
                        if (_status == 'pending') ...[
                          SizedBox(height: 14),
                          DespertarItemCard(
                            value: _despertar,
                            descricaoItem: _isIncome
                                ? 'esta conta a receber (enquanto pendente)'
                                : 'esta conta a pagar (enquanto pendente)',
                            onChanged: (v) => setState(() => _despertar = v),
                          ),
                          SizedBox(height: 14),
                          _buildAddToCalendarToggle(),
                          if (_addToCalendar) ...[
                            SizedBox(height: 10),
                            _buildCalendarColorRow(),
                          ],
                        ],
                        if (widget.canAttachReceipt) ...[
                          SizedBox(height: 18),
                          Text(
                            tr('Comprovante (JPEG, PNG ou PDF)'),
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: context.appDeepTitle,
                                fontSize: 14),
                          ),
                          SizedBox(height: 8),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: widget.canAttachReceipt
                                ? _pickFile
                                : () => mostrarAvisoUpgrade(context),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 14),
                              decoration:
                                  context.appPanelDecoration(radius: 16),
                              child: Stack(
                                children: [
                                  Column(
                                    children: [
                                      Icon(
                                        _hasReceipt
                                            ? Icons.check_circle_rounded
                                            : Icons.cloud_upload_outlined,
                                        size: 40,
                                        color: !widget.canAttachReceipt
                                            ? Colors.grey
                                            : (_hasReceipt
                                                ? Colors.green
                                                : Colors.blue.shade400),
                                      ),
                                      SizedBox(height: 10),
                                      Text(
                                        trv(_hasReceipt
                                            ? _receiptName
                                            : 'Clique para anexar comprovante'),
                                        style: TextStyle(
                                          color: !widget.canAttachReceipt
                                              ? Colors.grey
                                              : (_hasReceipt
                                                  ? Colors.blue.shade700
                                                  : Colors.grey),
                                          fontWeight: _hasReceipt
                                              ? FontWeight.w600
                                              : FontWeight.normal,
                                          fontSize: 14,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                  if (_hasExistingReceipt)
                                    Positioned(
                                      top: 0,
                                      right: 0,
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => setState(() {
                                          _removeExistingReceipt = true;
                                          _hasExistingReceipt = false;
                                          _hasReceipt = false;
                                          _receiptName = '';
                                          _receiptBytes = null;
                                          _receiptMime = null;
                                        }),
                                        child: Container(
                                          padding: const EdgeInsets.all(6),
                                          decoration: const BoxDecoration(
                                            color: Color(0xFFEF4444),
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Icon(Icons.close_rounded,
                                              color: Colors.white, size: 16),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
    return scaffold;
  }

  /// Gradiente do tipo: Despesa vermelho→laranja, Receita verde→teal.
  List<Color> get _typeGradient => _isIncome
      ? const [Color(0xFF15803D), Color(0xFF16A34A), Color(0xFF0D9488)]
      : const [Color(0xFFDC2626), Color(0xFFEF4444), Color(0xFFF97316)];

  /// Seção do formulário em card arredondado com título e ícone colorido.
  Widget _formSection({
    required String title,
    required IconData icon,
    required Color color,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: context.appPanelDecoration(
        radius: 22,
        borderAccent: color,
        borderAlpha: 0.22,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [color, Color.lerp(color, Colors.black, 0.18)!],
                  ),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: Colors.white, size: 17),
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  trv(title),
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                    color: context.appTextPrimary,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _buildTypeToggle() {
    return FinancePremiumTypeToggle(
      isIncome: _isIncome,
      onChanged: (income) {
        setState(() {
          _isIncome = income;
          // Trocou Receita/Despesa: a categoria volta para «Escolher
          // categoria» (a lista é outra; nada de pré-selecionar a 1ª).
          _selectedCategory = '';
          _categoryCtrl.text = '';
        });
        _applyAutoDescriptionFromContext();
      },
    );
  }

  Widget _buildCustomField(
    String label,
    IconData icon,
    TextEditingController? controller, {
    String? hint,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    TextCapitalization textCapitalization = TextCapitalization.sentences,
    ValueChanged<String>? onChanged,
    bool showCopyButton = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      decoration: context.appPanelDecoration(radius: 14),
      child: FastTextField(
        controller: controller,
        keyboardType: keyboardType,
        inputFormatters: inputFormatters,
        enableSuggestions: false,
        autocorrect: false,
        textCapitalization: textCapitalization,
        onChanged: onChanged,
        decoration: InputDecoration(
          icon: Icon(icon,
              color: context.isDarkMode
                  ? context.appTextSecondary
                  : AppColors.deepBlueDark,
              size: 22),
          labelText: trv(label),
          hintText: trvN(hint),
          border: InputBorder.none,
          labelStyle: TextStyle(color: context.appTextSecondary),
          hintStyle: TextStyle(color: Colors.grey.shade400),
          suffixIcon: (showCopyButton && controller != null)
              ? IconButton(
                  tooltip: tr('Copiar'),
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  color: AppColors.primary,
                  onPressed: () => _copyWholeField(controller),
                  splashRadius: 22,
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                )
              : null,
        ),
      ),
    );
  }

  Widget _buildPremiumDescField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('Descrição'),
          style: TextStyle(
              fontWeight: FontWeight.w700,
              color: context.appTextPrimary,
              fontSize: 12.5),
        ),
        SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: context.isDarkMode
                  ? [
                      context.appDarkModuleSurface,
                      context.appSurfaceHigh,
                    ]
                  : [
                      const Color(0xFFE3F2FD),
                      Colors.white,
                    ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: const Color(0xFF2563EB).withValues(alpha: 0.22)),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2563EB).withValues(alpha: 0.08),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 8, top: 10, bottom: 8),
                child: Tooltip(
                  message: tr('Abrir lista de categorias'),
                  child: FilledButton.tonal(
                    onPressed: _openFinanceCategoryPicker,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      foregroundColor: context.isDarkMode
                          ? const Color(0xFF93C5FD)
                          : const Color(0xFF0D47A1),
                      backgroundColor: context.isDarkMode
                          ? const Color(0xFF2563EB).withValues(alpha: 0.22)
                          : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.list_alt_rounded, size: 20),
                        SizedBox(width: 6),
                        Text(tr('LISTA'),
                            style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 12,
                                letterSpacing: 0.3)),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 4, top: 14),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        const Color(0xFF2563EB).withValues(alpha: 0.18),
                        const Color(0xFF1976D2).withValues(alpha: 0.12),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.edit_note_rounded,
                      color: context.isDarkMode
                          ? const Color(0xFF93C5FD)
                          : const Color(0xFF0D47A1),
                      size: 24),
                ),
              ),
              Expanded(
                child: FastTextField(
                  controller: _descCtrl,
                  focusNode: _descFocus,
                  scrollPadding: KeyboardFormInsets.fieldScrollPadding(
                    context,
                    standaloneFullPageForm: true,
                  ),
                  textInputAction: TextInputAction.done,
                  keyboardType: TextInputType.text,
                  enableSuggestions: false,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: tr('Detalhe do lançamento'),
                    hintText:
                        tr('Padrão: categoria + mês do lançamento (ex.: Supermercado MAIO/2026). Edite se quiser.'),
                    border: InputBorder.none,
                    labelStyle: TextStyle(
                        color: context.appTextSecondary,
                        fontWeight: FontWeight.w600),
                    hintStyle: TextStyle(color: Colors.grey.shade400),
                    contentPadding: const EdgeInsets.fromLTRB(8, 14, 14, 14),
                    suffixIcon: IconButton(
                      tooltip: tr('Copiar'),
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      color: AppColors.primary,
                      onPressed: () => _copyWholeField(_descCtrl),
                      splashRadius: 22,
                      constraints:
                          const BoxConstraints(minWidth: 44, minHeight: 44),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openFinanceCategoryPicker() async {
    final picked = await showFinanceCategoryPicker(
      context: context,
      uid: widget.uid,
      isIncome: _isIncome,
      initialQuery: _selectedCategory == '__outra__'
          ? _categoryCtrl.text.trim()
          : (_selectedCategory.isEmpty ? '' : _selectedCategory),
    );
    if (picked == null || !mounted) return;
    if (picked != '__outra__') {
      final c = await UserCategoriesService().load(widget.uid);
      if (!mounted) return;
      setState(() {
        _incomeCategories = List<String>.from(c.income);
        _expenseCategories = List<String>.from(c.expense);
        _selectedCategory = picked;
        _categoryCtrl.text = picked;
      });
      _applyAutoDescriptionFromContext();
      return;
    }
    setState(() {
      _selectedCategory = '__outra__';
    });
    _applyAutoDescriptionFromContext();
  }

  Widget _buildPremiumCategorySelector() {
    final incluirNova = UserCategoriesService.kIncluirNova;
    final label = _selectedCategory == '__outra__'
        ? (_categoryCtrl.text.trim().isEmpty
            ? 'Outra — digite o nome abaixo'
            : _categoryCtrl.text.trim())
        : (_selectedCategory.isEmpty || _selectedCategory == incluirNova
            ? 'Escolher categoria'
            : _selectedCategory);
    final vis = (_selectedCategory.isNotEmpty &&
            _selectedCategory != '__outra__' &&
            _selectedCategory != incluirNova)
        ? financeCategoryVisualFor(_selectedCategory, isIncome: _isIncome)
        : financeCategoryVisualFor(
            _categoryCtrl.text.trim().isEmpty
                ? 'Outros'
                : _categoryCtrl.text.trim(),
            isIncome: _isIncome,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('Categoria'),
          style: TextStyle(
              fontWeight: FontWeight.w700,
              color: context.appTextPrimary,
              fontSize: 12.5),
        ),
        SizedBox(height: 5),
        Material(
          color: context.appSurface,
          borderRadius: BorderRadius.circular(14),
          elevation: 0,
          shadowColor: Colors.black26,
          child: InkWell(
            onTap: _openFinanceCategoryPicker,
            borderRadius: BorderRadius.circular(14),
            child: Ink(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: context.appDeepTitle.withValues(alpha: 0.18)),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 10,
                      offset: const Offset(0, 3)),
                ],
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: vis.color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(vis.icon, color: vis.color, size: 21),
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        trv(label),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          color: context.appTextPrimary,
                          height: 1.2,
                        ),
                      ),
                    ),
                    if (_selectedCategory.isNotEmpty &&
                        _selectedCategory != '__outra__' &&
                        _selectedCategory != incluirNova)
                      IconButton(
                        tooltip: tr('Limpar categoria'),
                        visualDensity: VisualDensity.compact,
                        style: IconButton.styleFrom(
                          foregroundColor: context.isDarkMode
                              ? context.appTextMuted
                              : Colors.grey.shade600,
                          minimumSize: const Size(40, 40),
                        ),
                        onPressed: () {
                          setState(() {
                            _selectedCategory = '';
                            _categoryCtrl.clear();
                          });
                          _applyAutoDescriptionFromContext();
                        },
                        icon: Icon(Icons.backspace_outlined, size: 22),
                      ),
                    Icon(Icons.unfold_more_rounded,
                        color: context.appDeepTitle),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_selectedCategory == '__outra__') ...[
          SizedBox(height: 12),
          _buildCustomField(
            'Nome da categoria',
            Icons.category_outlined,
            _categoryCtrl,
            hint: 'Ex: Freelance',
            onChanged: (_) => _onCategoryCustomChanged(),
            showCopyButton: true,
          ),
        ],
      ],
    );
  }

  Widget _buildDateField() {
    final installmentsTotal =
        (int.tryParse(_installmentsCtrl.text.trim()) ?? 1).clamp(1, 999);
    final isParcelado = _installmentMode && installmentsTotal > 1;
    final isToday = _date.year == DateTime.now().year &&
        _date.month == DateTime.now().month &&
        _date.day == DateTime.now().day;
    final dateLabel = isToday
        ? 'Hoje, ${dataNoIdioma('d \'de\' MMM').format(_date)}'
        : dataNoIdioma('d \'de\' MMM yyyy').format(_date);
    final timeLabel = DateFormat('HH:mm', 'pt_BR').format(_date);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isParcelado)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              tr('Data e horário da 1ª parcela — o sistema calcula as demais mantendo a mesma hora. Retroativos e futuros ok.'),
              style: TextStyle(fontSize: 12, color: context.appTextSecondary),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Toque para escolher o dia e o horário (retroativo ou futuro).'),
                  style:
                      TextStyle(fontSize: 12, color: context.appTextSecondary),
                ),
                SizedBox(height: 4),
                Text(
                  tr('O horário já vem com a hora atual e pode ser ajustado em hora/minuto.'),
                  style: TextStyle(
                      fontSize: 11, color: context.appTextMuted, height: 1.35),
                ),
              ],
            ),
          ),
        // Data e hora em chips coloridos lado a lado (empilham no estreito).
        LayoutBuilder(
          builder: (context, c) {
            final dateChip = _dateTimeChip(
              icon: Icons.calendar_month_rounded,
              caption: 'Data do lançamento',
              value: dateLabel,
              colors: const [Color(0xFF14B8A6), Color(0xFF0F766E)],
              onTap: _pickDate,
            );
            final timeChip = _dateTimeChip(
              icon: Icons.schedule_rounded,
              caption: 'Horário',
              value: timeLabel,
              colors: const [Color(0xFF6366F1), Color(0xFF4338CA)],
              onTap: _pickTime,
            );
            if (c.maxWidth < 300) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [dateChip, SizedBox(height: 8), timeChip],
              );
            }
            return Row(
              children: [
                Expanded(flex: 3, child: dateChip),
                SizedBox(width: 8),
                Expanded(flex: 2, child: timeChip),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _dateTimeChip({
    required IconData icon,
    required String caption,
    required String value,
    required List<Color> colors,
    required VoidCallback onTap,
  }) {
    final dark = context.isDarkMode;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: context.appAccentSurface(colors.first,
                darkAlpha: 0.20, lightAlpha: 0.10),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
                color: colors.first.withValues(alpha: dark ? 0.55 : 0.35)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: colors),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: colors.first.withValues(alpha: 0.35),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Icon(icon, color: Colors.white, size: 18),
              ),
              SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trv(caption),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: context.appTextSecondary,
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        trv(value),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: dark
                              ? Colors.white
                              : Color.lerp(colors.last, Colors.black, 0.25),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.expand_more_rounded,
                  color: colors.first.withValues(alpha: 0.8), size: 20),
            ],
          ),
        ),
      ),
    );
  }

  /// Segmento Pago/Pendente colorido (grava o mesmo `_status`).
  Widget _statusPill({
    required String value,
    required String label,
    required IconData icon,
    required List<Color> colors,
  }) {
    final sel = _status == value;
    final dark = context.isDarkMode;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() {
          _status = value;
          // Calendário NÃO liga sozinho (regra 01/10/2026):
          // a pessoa ativa no switch se quiser.
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          decoration: BoxDecoration(
            gradient: sel ? LinearGradient(colors: colors) : null,
            color: sel ? null : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            boxShadow: sel
                ? [
                    BoxShadow(
                      color: colors.first.withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  size: 20,
                  color: sel
                      ? Colors.white
                      : colors.first.withValues(alpha: dark ? 0.9 : 0.75)),
              SizedBox(width: 6),
              Flexible(
                child: Text(
                  trv(label),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 14.5,
                    color: sel ? Colors.white : context.appTextSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Dropdown de status: apenas Pendente ou Pago. Parcelado (2+ parcelas) fica **sempre pendente**.
  Widget _buildStatusRecurrenceRow() {
    return ListenableBuilder(
      listenable: _installmentsCtrl,
      builder: (context, _) {
        final n =
            (int.tryParse(_installmentsCtrl.text.trim()) ?? 1).clamp(1, 999);
        final parceladoPendente = _installmentMode && n > 1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        const Color(0xFF8B5CF6).withValues(alpha: 0.15),
                        const Color(0xFFFFB74D).withValues(alpha: 0.12),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.flag_circle_rounded,
                      color: Colors.deepPurple.shade700, size: 22),
                ),
                SizedBox(width: 10),
                Text(
                  tr('Status do lançamento'),
                  style: TextStyle(
                      fontSize: 13,
                      color: context.appTextPrimary,
                      fontWeight: FontWeight.w800),
                ),
              ],
            ),
            SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: context.isDarkMode
                  ? context.appPanelDecoration(
                      radius: 16,
                      borderAccent: const Color(0xFFEAB308),
                    )
                  : BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [
                          Color(0xFFFFF8E1),
                          Colors.white,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color:
                              const Color(0xFFEAB308).withValues(alpha: 0.35)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.orange.withValues(alpha: 0.06),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
              child: parceladoPendente
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 12),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.orange.shade100,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(Icons.hourglass_top_rounded,
                                color: Colors.orange.shade900, size: 24),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              tr('Pendente (automático em parcelado)'),
                              style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: context.appTextPrimary),
                            ),
                          ),
                        ],
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          _statusPill(
                            value: 'paid',
                            label: trv(_isIncome ? tr('Recebido') : tr('Pago')),
                            icon: Icons.check_circle_rounded,
                            colors: const [
                              Color(0xFF16A34A),
                              Color(0xFF0D9488)
                            ],
                          ),
                          SizedBox(width: 6),
                          _statusPill(
                            value: 'pending',
                            label: tr('Pendente'),
                            icon: Icons.schedule_rounded,
                            colors: const [
                              Color(0xFFF59E0B),
                              Color(0xFFEA580C)
                            ],
                          ),
                        ],
                      ),
                    ),
            ),
            if (parceladoPendente)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 2),
                child: Text(
                  tr('As parcelas aparecem nas listas de pendentes até você confirmar o pagamento/recebimento.'),
                  style: TextStyle(
                      fontSize: 11,
                      color: context.appTextSecondary,
                      height: 1.35),
                ),
              ),
          ],
        );
      },
    );
  }

  /// Toggle para incluir/excluir o lançamento pendente do calendário Agenda/Escala.
  Widget _buildAddToCalendarToggle() {
    final accent =
        _isIncome ? const Color(0xFF16A34A) : const Color(0xFFEF4444);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: context.isDarkMode
            ? accent.withValues(alpha: 0.12)
            : accent.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: accent.withValues(alpha: 0.28),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Icon(
            _addToCalendar
                ? Icons.event_available_rounded
                : Icons.event_busy_rounded,
            size: 20,
            color: accent,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Mostrar no calendário'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: context.appTextPrimary,
                  ),
                ),
                Text(
                  tr('Agenda/Escala'),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: context.appTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: _addToCalendar,
            activeThumbColor: accent,
            activeTrackColor: accent.withValues(alpha: 0.5),
            onChanged: (v) async {
              setState(() => _addToCalendar = v);
              if (!v) return;
              // Ao ativar: paleta padrão já com a cor sugerida/atual.
              final hex = await FinanceCalendarColorPicker.escolherAoAtivar(
                context,
                isIncome: _isIncome,
                currentHex: _calendarColorHex,
              );
              if (!mounted) return;
              setState(() => _calendarColorHex = hex);
            },
          ),
        ],
      ),
    );
  }

  /// Linha de seleção de cor para exibição no calendário (Agenda/Escala).
  /// Padrão: vermelho para despesas, verde para receitas. Usuário pode trocar.
  /// Usa a mesma paleta de 72 cores do módulo Escalas.
  Widget _buildCalendarColorRow() {
    final defaultHex = _isIncome ? '#2E7D32' : '#E53935';
    final current = _calendarColorHex ?? defaultHex;
    final currentClean = current.replaceFirst('#', '').toUpperCase();
    final currentColor = Color(0xFF000000 +
        int.parse(
            currentClean.length > 6
                ? currentClean.substring(currentClean.length - 6)
                : currentClean,
            radix: 16));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.palette_rounded,
                size: 18, color: context.appTextSecondary),
            SizedBox(width: 8),
            Text(
              tr('Cor no calendário'),
              style: TextStyle(
                  fontSize: 13,
                  color: context.appTextPrimary,
                  fontWeight: FontWeight.w700),
            ),
          ],
        ),
        SizedBox(height: 8),
        Material(
          color: currentColor,
          borderRadius: BorderRadius.circular(14),
          elevation: 2,
          shadowColor: currentColor.withValues(alpha: 0.45),
          child: InkWell(
            onTap: _abrirSeletorCorFinancas,
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              height: 44,
              width: double.infinity,
              child: Center(
                child: Text(
                  tr('Toque para escolher a cor'),
                  style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.25,
                      fontSize: 13.5),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Seletor padrao do app: paleta completa em abas (Paleta 01/02/03).
  Future<void> _abrirSeletorCorFinancas() async {
    // Cor atual (ou o padrao do tipo) ja pre-selecionada no dialogo.
    final defaultHex = _isIncome ? '#16A34A' : '#EF4444';
    final current = (_calendarColorHex ?? defaultHex);
    final escolhida = await mostrarSeletorDeCores(
      context,
      titulo: tr('Cor no calendário'),
      selecionadaHex: current,
    );
    if (escolhida != null) {
      setState(() => _calendarColorHex = escolhida);
    }
  }

  Widget _buildInstallmentsField() {
    final n = (int.tryParse(_installmentsCtrl.text.trim()) ?? 1).clamp(1, 999);
    final start =
        (int.tryParse(_installmentStartCtrl.text.trim()) ?? 1).clamp(1, n);
    final geradas = _installmentMode && n > 1 ? (n - start + 1) : 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.payments_rounded,
                color: context.appDeepTitle.withValues(alpha: 0.85), size: 22),
            SizedBox(width: 8),
            Text(
              tr('À vista ou parcelado'),
              style: TextStyle(
                  fontSize: 13,
                  color: context.appTextPrimary,
                  fontWeight: FontWeight.w800),
            ),
          ],
        ),
        SizedBox(height: 10),
        SegmentedButton<bool>(
          segments: [
            ButtonSegment<bool>(
              value: false,
              label: Text(tr('À vista'),
                  style: TextStyle(fontWeight: FontWeight.w800)),
              icon: Icon(Icons.flash_on_rounded, size: 20),
            ),
            ButtonSegment<bool>(
              value: true,
              label: Text(tr('Parcelado'),
                  style: TextStyle(fontWeight: FontWeight.w800)),
              icon: Icon(Icons.calendar_view_month_rounded, size: 20),
            ),
          ],
          selected: {_installmentMode},
          onSelectionChanged: (Set<bool> sel) {
            setState(() {
              _installmentMode = sel.first;
              if (_installmentMode) {
                if (_installmentsCtrl.text.trim() == '1' ||
                    _installmentsCtrl.text.trim().isEmpty) {
                  _installmentsCtrl.text = '2';
                }
                if (_installmentStartCtrl.text.trim().isEmpty) {
                  _installmentStartCtrl.text = '1';
                }
                final nPar = int.tryParse(_installmentsCtrl.text.trim()) ?? 1;
                if (nPar > 1) _status = 'pending';
              } else {
                _installmentsCtrl.text = '1';
                _installmentStartCtrl.text = '1';
                _installmentValueIsPerParcel = false;
              }
            });
          },
          style: SegmentedButton.styleFrom(
            selectedBackgroundColor: const Color(0xFF3730A3),
            selectedForegroundColor: Colors.white,
            foregroundColor: context.isDarkMode
                ? context.appTextPrimary
                : const Color(0xFF3730A3),
            backgroundColor: context.appSurface,
            side: BorderSide(
                color: context.appDeepTitle.withValues(alpha: 0.35),
                width: 1.5),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
            textStyle:
                const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
          ),
        ),
        if (_installmentMode) ...[
          SizedBox(height: 14),
          // ➗ Em quantas vezes — 1 toque (padrão Controle Total, 09/12/2026).
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final q in const [2, 3, 4, 5, 6, 10, 12])
              ChoiceChip(
                key: ValueKey('lanc.parcelas.$q'),
                label: Text(trv('$q×')),
                selected: n == q,
                showCheckmark: false,
                selectedColor: const Color(0xFF3730A3),
                backgroundColor: const Color(0xFF3730A3).withValues(alpha: 0.08),
                side: BorderSide(color: const Color(0xFF3730A3).withValues(alpha: n == q ? 1 : 0.3)),
                labelStyle: TextStyle(
                    fontWeight: FontWeight.w900, fontSize: 14.5, color: n == q ? Colors.white : context.appTextPrimary),
                onSelected: (_) => setState(() {
                  _installmentsCtrl.text = '$q';
                  if ((int.tryParse(_installmentStartCtrl.text.trim()) ?? 1) > q) _installmentStartCtrl.text = '1';
                  _status = 'pending';
                }),
              ),
          ]),
          SizedBox(height: 12),
          _buildCustomField(
            'Total de parcelas (plano)',
            Icons.numbers_rounded,
            _installmentsCtrl,
            hint: '12',
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            textCapitalization: TextCapitalization.none,
          ),
          SizedBox(height: 12),
          _buildCustomField(
            'Começar na parcela nº',
            Icons.play_arrow_rounded,
            _installmentStartCtrl,
            hint: '1',
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            textCapitalization: TextCapitalization.none,
          ),
          if (n > 1) ...[
            SizedBox(height: 16),
            Text(tr('O valor no topo é:'),
                style: TextStyle(
                    fontSize: 12,
                    color: context.appTextSecondary,
                    fontWeight: FontWeight.w600)),
            SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment<bool>(
                  value: false,
                  label: Text(tr('Total a dividir')),
                  icon: Icon(Icons.pie_chart_outline_rounded, size: 16),
                ),
                ButtonSegment<bool>(
                  value: true,
                  label: Text(tr('Cada parcela')),
                  icon: Icon(Icons.view_week_rounded, size: 16),
                ),
              ],
              selected: {_installmentValueIsPerParcel},
              onSelectionChanged: (Set<bool> s) =>
                  setState(() => _installmentValueIsPerParcel = s.first),
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                padding: WidgetStateProperty.all(
                    const EdgeInsets.symmetric(vertical: 10, horizontal: 6)),
              ),
            ),
          ],
        ],
        if (_installmentMode && n > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              trv(_installmentValueIsPerParcel
                  ? tr('Cada lançamento usa o valor acima. Serão criados {0} lançamento(s) (parcelas {1} a {2}). A data acima é a da parcela {3}.', [geradas, start, n, start])
                  : tr('O total acima é dividido por {0}; cada lançamento fica com a quota mensal. Serão criados {1} lançamento(s) (parcelas {2} a {3}). A data acima é a da parcela {4}.', [n, geradas, start, n, start])),
              style: TextStyle(
                  fontSize: 12, color: context.appTextSecondary, height: 1.35),
            ),
          ),
        // Prévia das parcelas: quanto e quando, antes de gravar (igual ao
        // Controle Total), pela mesma regra de divisão da gravação.
        if (_installmentMode && n > 1) ...[
          const SizedBox(height: 14),
          ParcelasPrevia(
            inicio: start,
            plano: planoParcelasWisdom(
              valor: CurrencyFormats.parseBRLInput(_amountCtrl.text) ?? 0,
              quantidade: n,
              inicio: start,
              dataDaParcelaInicial: _date,
              valorPorParcela: _installmentValueIsPerParcel,
            ),
          ),
        ],
      ],
    );
  }
}

