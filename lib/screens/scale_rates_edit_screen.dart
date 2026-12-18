import 'package:flutter/material.dart';

import '../constants/currency_formats.dart';
import '../models/scale_rates.dart';
import '../widgets/brl_amount_text_field.dart';
import '../services/logs_service.dart';
import '../services/scale_rates_service.dart';
import '../theme/theme_context.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

/// Tela para o usuário personalizar valores padrão de hora diurna/noturna por dia da semana.
/// Base: AC4 Goiás. Os valores são usados no cálculo automático dos plantões.
class ScaleRatesEditScreen extends StatefulWidget {
  final String uid;

  const ScaleRatesEditScreen({super.key, required this.uid});

  @override
  State<ScaleRatesEditScreen> createState() => _ScaleRatesEditScreenState();
}

class _ScaleRatesEditScreenState extends State<ScaleRatesEditScreen> {
  static const _weekdayLabels = ['Domingo', 'Segunda', 'Terça', 'Quarta', 'Quinta', 'Sexta', 'Sábado'];
  late List<TextEditingController> _diurnoControllers;
  late List<TextEditingController> _noturnoControllers;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _diurnoControllers = List.generate(7, (_) => TextEditingController());
    _noturnoControllers = List.generate(7, (_) => TextEditingController());
    _loadRates();
  }

  @override
  void dispose() {
    for (final c in _diurnoControllers) {
      c.dispose();
    }
    for (final c in _noturnoControllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadRates() async {
    final ScaleRates rates;
    try {
      rates = await ScaleRatesService()
          .getRates(uid: widget.uid)
          .timeout(const Duration(seconds: 12));
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              tr('Não foi possível carregar os valores salvos. Verifique a conexão antes de salvar.')),
        ),
      );
      return;
    }
    if (!mounted) return;
    for (int i = 0; i < 7; i++) {
      _diurnoControllers[i].text = CurrencyFormats.formatBRLInput(rates.valueDiurno[i]);
      _noturnoControllers[i].text = CurrencyFormats.formatBRLInput(rates.valueNoturno[i]);
    }
    setState(() => _loading = false);
  }

  ScaleRates _ratesFromControllers() {
    double parse(TextEditingController c) =>
        CurrencyFormats.parseBRLInput(c.text) ?? 0;
    return ScaleRates(
      valueDiurno: _diurnoControllers.map((c) => parse(c)).toList(),
      valueNoturno: _noturnoControllers.map((c) => parse(c)).toList(),
    );
  }

  void _applyRates(ScaleRates rates) {
    for (int i = 0; i < 7; i++) {
      _diurnoControllers[i].text = CurrencyFormats.formatBRLInput(rates.valueDiurno[i]);
      _noturnoControllers[i].text = CurrencyFormats.formatBRLInput(rates.valueNoturno[i]);
    }
    setState(() {});
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ScaleRatesService().setUserRates(widget.uid, _ratesFromControllers());
      ScaleRatesService().invalidateMemory(widget.uid);
      await LogsService().saveLog(
        modulo: 'Escalas',
        acao: 'Atualizou valores da hora extra',
        detalhes: 'Personalização de diurno/noturno salva',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Valores salvos. Os cálculos usarão sua personalização.'))),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Erro ao salvar: {0}', [erroAmigavel(e)])), backgroundColor: Colors.red.shade700),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).pop(),
          tooltip: tr('Voltar'),
        ),
        title: Text(tr('Valor da hora extra')),
        actions: [
          if (!_loading)
            TextButton(
              onPressed: _saving ? null : _save,
              child: _saving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr('Salvar')),
            ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Valores de hora diurna e noturna por dia da semana. Base: AC4 (Goiás). Personalize conforme sua realidade.'),
                            style: TextStyle(fontSize: 14, color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade700),
                          ),
                          const SizedBox(height: 16),
                          OutlinedButton.icon(
                            onPressed: () => _applyRates(ScaleRates.defaultRates),
                            icon: const Icon(Icons.restore_rounded, size: 20),
                            label: Text(tr('Restaurar padrão Goiás (AC4)')),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Table(
                    columnWidths: const {
                      0: FlexColumnWidth(1.2),
                      1: FlexColumnWidth(1),
                      2: FlexColumnWidth(1),
                    },
                    children: [
                      TableRow(
                        decoration: BoxDecoration(color: context.isDarkMode ? context.appSurfaceHigh : Colors.grey.shade200),
                        children: [
                          Padding(padding: const EdgeInsets.all(8), child: Text(tr('Dia'), style: TextStyle(fontWeight: FontWeight.w700, color: context.isDarkMode ? context.appTextPrimary : Colors.grey.shade800))),
                          Padding(padding: const EdgeInsets.all(8), child: Text(tr('Diurno (R\$)'), style: TextStyle(fontWeight: FontWeight.w700, color: context.isDarkMode ? context.appTextPrimary : Colors.grey.shade800))),
                          Padding(padding: const EdgeInsets.all(8), child: Text(tr('Noturno (R\$)'), style: TextStyle(fontWeight: FontWeight.w700, color: context.isDarkMode ? context.appTextPrimary : Colors.grey.shade800))),
                        ],
                      ),
                      ...List.generate(7, (i) => TableRow(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(trv(_weekdayLabels[i]), style: const TextStyle(fontWeight: FontWeight.w500)),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(4),
                            child: BrlAmountTextField(
                              controller: _diurnoControllers[i],
                              useNativeAndroidKeypad: false,
                              decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(4),
                            child: BrlAmountTextField(
                              controller: _noturnoControllers[i],
                              useNativeAndroidKeypad: false,
                              decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                        ],
                      )),
                    ],
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save_rounded),
                    label: Text(trv(_saving ? tr('Salvando...') : tr('Salvar minha personalização'))),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      backgroundColor: const Color(0xFF2D5BFF),
                    ),
                  ),
                ],
              ),
            ),
        ),
    );
  }
}
