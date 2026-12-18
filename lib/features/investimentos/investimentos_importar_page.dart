// Importar aplicações de um print/PDF do extrato de investimentos do banco.
// Usa o OCR/leitor de PDF que o app já tem (ExtratoImportService.extrairTexto
// → SmartInputImageOcrService / SmartInputPdfTextService) e as regras do texto
// rápido (`lerExtratoInvestimentos`). Nada é gravado sem a pessoa revisar.

import 'package:flutter/material.dart';

import '../../services/extrato_import_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/theme_context.dart';
import 'investimentos_calculo.dart';
import 'investimentos_graficos.dart';
import 'investimentos_repo.dart';
import 'investimentos_texto.dart';
import 'investimentos_ui_comum.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:controle_total_premium/l10n/erro_amigavel.dart';

class InvestimentosImportarPage extends StatefulWidget {
  const InvestimentosImportarPage({super.key, required this.uid, required this.uidDoc});
  final String uid, uidDoc;

  @override
  State<InvestimentosImportarPage> createState() => _InvestimentosImportarPageState();
}

class _InvestimentosImportarPageState extends State<InvestimentosImportarPage> {
  bool _lendo = false;
  bool _salvando = false;
  String? _erro;
  List<ItemExtratoInvestimento> _itens = const [];
  final Set<int> _marcados = {};
  String _data = hojeBrasilia();

  Future<void> _ler(Future<ExtratoArquivo?> Function() escolher) async {
    final arq = await escolher();
    if (arq == null || !mounted) return;
    setState(() {
      _lendo = true;
      _erro = null;
      _itens = const [];
      _marcados.clear();
    });
    try {
      final texto = await ExtratoImportService.extrairTexto(arq);
      final itens = lerExtratoInvestimentos(texto);
      if (!mounted) return;
      setState(() {
        _lendo = false;
        _itens = itens;
        _marcados.addAll(List.generate(itens.length, (i) => i));
        if (itens.isEmpty) {
          _erro = 'Não achei aplicações nesse arquivo. Use o print da tela «Investimentos» do banco, '
              'onde aparecem o tipo (CDB, LCI, Tesouro…) e o valor.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _lendo = false;
        _erro = 'Não foi possível ler o arquivo: ${erroAmigavel(e)}';
      });
    }
  }

  Future<void> _importar() async {
    final repo = InvestimentosRepo.instance;
    setState(() => _salvando = true);
    var n = 0;
    try {
      for (final k in _marcados.toList()..sort()) {
        final it = _itens[k];
        final info = infoTipo(it.tipo);
        final ix = it.taxa?.indexador ?? info.indexador;
        final manual = ix == 'manual';
        final inv = Investimento(
          nome: [info.rotulo.split(' / ').first, if (it.banco.isNotEmpty) it.banco].join(' · '),
          tipo: it.tipo,
          indexadorGravado: ix,
          taxa: manual || ix == 'poupanca' ? 0 : (it.taxa?.taxa ?? (ix == 'cdi' ? 100 : 0)),
          banco: it.banco,
          vencimento: it.vencimento,
          liquidezDiaria: it.tipo == 'caixinha' || it.tipo == 'poupanca' || it.tipo == 'tesouro_selic',
          valorAtual: manual ? it.valor : 0,
          valorAtualEm: manual ? hojeBrasilia() : '',
        );
        // Sem conta: só entra na carteira (o dinheiro já está investido).
        await repo.salvarCadastro(widget.uidDoc, inv, valorInicial: it.valor, dataInicial: _data);
        n++;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('{0} aplicação(ões) importada(s).', [n]))));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _salvando = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(trv('Parou em $n: ${erroAmigavel(e)}'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Importar do extrato'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            InvPainel(
              icone: Icons.document_scanner_rounded,
              cor: AppColors.primary,
              titulo: tr('Print ou PDF dos investimentos'),
              subtitulo: tr('Lido no aparelho (o mesmo leitor do lançamento por foto). Você revisa antes de salvar.'),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(
                  onPressed: _lendo ? null : () => _ler(() => ExtratoImportService.escolherImagem()),
                  icon: const Icon(Icons.image_rounded),
                  label: Text(tr('Print da galeria')),
                ),
                OutlinedButton.icon(
                  onPressed: _lendo ? null : () => _ler(ExtratoImportService.escolherArquivo),
                  icon: const Icon(Icons.picture_as_pdf_rounded),
                  label: Text(tr('PDF / arquivo')),
                ),
                OutlinedButton.icon(
                  onPressed: _lendo ? null : () => _ler(ExtratoImportService.fotografar),
                  icon: const Icon(Icons.photo_camera_rounded),
                  label: Text(tr('Fotografar')),
                ),
              ]),
            ),
            if (_lendo)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_erro != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(trv(_erro!), style: TextStyle(color: Colors.orange.shade800)),
              ),
            if (_itens.isNotEmpty) ...[
              const SizedBox(height: 12),
              InvPainel(
                icone: Icons.fact_check_rounded,
                cor: AppColors.accent,
                titulo: tr('{0} aplicação(ões) encontrada(s)', [_itens.length]),
                subtitulo: tr('O valor do extrato entra como aplicado na data abaixo; o rendimento conta daí em diante.'),
                child: Column(children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.event_rounded, size: 18),
                    label: Text(tr('Data: {0}', [dataBr(_data)])),
                    onPressed: () async {
                      final r = await escolherData(context, _data);
                      if (r != null) setState(() => _data = r);
                    },
                  ),
                  for (var k = 0; k < _itens.length; k++)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _marcados.contains(k),
                      onChanged: (v) => setState(() => v == true ? _marcados.add(k) : _marcados.remove(k)),
                      secondary: Icon(iconeDoTipo(_itens[k].tipo), color: kCorPorTipo[_itens[k].tipo]),
                      title: Text(trv('${infoTipo(_itens[k].tipo).rotulo} · ${brl(_itens[k].valor)}'),
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text(
                        trv([
                          if (_itens[k].taxa != null)
                            rotuloTaxa(
                                Investimento(indexadorGravado: _itens[k].taxa!.indexador, taxa: _itens[k].taxa!.taxa)),
                          if (_itens[k].banco.isNotEmpty) _itens[k].banco,
                          if (_itens[k].vencimento.isNotEmpty) 'vence ${dataBr(_itens[k].vencimento)}',
                          _itens[k].descricao,
                        ].join(' · ')),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                      ),
                    ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: _salvando || _marcados.isEmpty ? null : _importar,
                    icon: const Icon(Icons.download_done_rounded),
                    label: Text(tr('Importar {0}', [_marcados.length])),
                  ),
                ]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
