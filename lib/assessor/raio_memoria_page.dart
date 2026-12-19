import 'dart:async';

import 'package:controle_total_premium/l10n/traducoes.dart';
import 'package:flutter/material.dart';

import '../widgets/acoes_card.dart';
import '../widgets/rotulo_botao_uma_linha.dart';
import 'raio_inteligente_service.dart';
import 'raio_resiliencia.dart';

/// «🧠 Memória do Raio» (dono, 18/12/2026): o que o Raio lembra de você e o
/// que aprendeu da sua rotina — ver, apagar um item, apagar tudo, esquecer a
/// rotina e ligar/desligar o aprendizado. Só a própria pessoa vê. Abre pelo
/// chat do Raio e por Configurações.
Future<void> abrirRaioMemoria(BuildContext context) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const RaioMemoriaPage()),
  );
}

class RaioMemoriaPage extends StatefulWidget {
  const RaioMemoriaPage({super.key, this.servico});

  /// Troca o serviço (testes).
  final RaioInteligenteService? servico;

  @override
  State<RaioMemoriaPage> createState() => _RaioMemoriaPageState();
}

class _RaioMemoriaPageState extends State<RaioMemoriaPage> {
  static const _azul = Color(0xFF0C2D6B);
  static const _azulEscuro = Color(0xFF08214F);

  RaioInteligenteService get _s => widget.servico ?? RaioInteligenteService.instance;
  RaioMemoriaDados? _dados;
  String? _erro;
  bool _ocupado = false;

  @override
  void initState() {
    super.initState();
    unawaited(_carregar());
  }

  Future<void> _carregar() async {
    setState(() => _erro = null);
    try {
      final d = await _s.listar();
      if (mounted) setState(() => _dados = d);
    } catch (e) {
      if (mounted) setState(() => _erro = raioMensagemAmigavel(raioClassificarErro(e)));
    }
  }

  Future<void> _fazer(Future<void> Function() acao) async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    try {
      await acao();
      await _carregar();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Pronto!'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trv(raioMensagemAmigavel(raioClassificarErro(e))))),
        );
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  /// Confirmação padrão (o diálogo já traduz título e mensagem).
  Future<bool> _confirmar(String mensagemPt) => confirmarExclusaoPadrao(
        context,
        titulo: tr('Confirmar'),
        mensagem: trv(mensagemPt),
        rotuloConfirmar: 'Confirmar',
      );

  @override
  Widget build(BuildContext context) {
    final d = _dados;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FB),
      body: Column(
        children: [
          _topo(context),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _carregar,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 40),
                children: [
                  Text(
                    tr('Aqui fica o que o Raio lembra de você — só você vê. Para guardar algo, diga no chat: «lembre que …».'),
                    style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
                  ),
                  const SizedBox(height: 12),
                  if (_erro != null)
                    _aviso(_erro!)
                  else if (d == null)
                    const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else ...[
                    _secao('🧠', tr('Coisas que você pediu para lembrar'), const Color(0xFF7C3AED), [
                      if (d.fatos.isEmpty) _vazio(tr('Ainda não guardei nada. Diga «lembre que…» e eu guardo.')),
                      for (final f in d.fatos) _fato(f),
                    ]),
                    const SizedBox(height: 12),
                    _secao('📈', tr('O que aprendi da sua rotina'), const Color(0xFF2563EB), [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: !d.pausado,
                        onChanged: _ocupado ? null : (v) => unawaited(_fazer(() => _s.pausarRotina(!v))),
                        title: Text(tr('Aprender a minha rotina'), style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(tr('Desligado, o Raio não guarda mais o que você consulta.')),
                      ),
                      if (d.rotina.isEmpty) _vazio(tr('Ainda estou aprendendo a sua rotina — use o Raio e eu vou anotando.')),
                      for (final r in d.rotina)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(trv('• $r'), style: const TextStyle(fontSize: 13.5)),
                        ),
                    ]),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: _azul),
                          onPressed: _ocupado
                              ? null
                              : () async {
                                  if (await _confirmar('O Raio vai esquecer os assuntos e horários que aprendeu. Continuar?')) {
                                    await _fazer(_s.esquecerRotina);
                                  }
                                },
                          icon: const Icon(Icons.cleaning_services_rounded),
                          label: RotuloBotaoUmaLinha(tr('🧹 Esquecer minha rotina')),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: AcaoCardCores.excluir),
                          onPressed: _ocupado || d.fatos.isEmpty
                              ? null
                              : () async {
                                  if (await _confirmar('Apagar tudo o que o Raio lembra de você? Isso não pode ser desfeito.')) {
                                    await _fazer(_s.apagarTudo);
                                  }
                                },
                          icon: const Icon(Icons.delete_sweep_rounded),
                          label: RotuloBotaoUmaLinha(tr('Apagar tudo')),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _topo(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [_azulEscuro, _azul, Color(0xFF1E5BD6)]),
        border: Border(bottom: BorderSide(color: Color(0xB3D4AF37), width: 2)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 12, 8),
          child: Row(
            children: [
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_rounded),
                label: Text(tr('Retornar'), style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  tr('🧠 Memória do Raio'),
                  maxLines: 2,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _secao(String emoji, String titulo, Color cor, List<Widget> filhos) {
    // Material (não Container colorido): o SwitchListTile precisa dele para a tinta.
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(gradient: LinearGradient(colors: [cor, cor.withValues(alpha: 0.75)])),
            child: Text(
              trv('$emoji  $titulo'),
              maxLines: 2,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: filhos),
          ),
        ],
      ),
    );
  }

  Widget _fato(RaioFato f) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      decoration: const BoxDecoration(
        color: Color(0xFFF5F3FF),
        borderRadius: BorderRadius.all(Radius.circular(10)),
        border: Border(left: BorderSide(color: Color(0xFF7C3AED), width: 4)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(trv(f.texto), style: const TextStyle(fontSize: 13.5))),
          AcaoCard.excluir(
            tamanho: 36,
            dica: tr('Apagar'),
            onPressed: _ocupado
                ? null
                : () async {
                    if (await _confirmar('Apagar este item da memória do Raio?')) {
                      await _fazer(() => _s.apagar(f.id));
                    }
                  },
          ),
        ],
      ),
    );
  }

  Widget _vazio(String t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(trv(t), style: const TextStyle(color: Color(0xFF64748B))),
      );

  Widget _aviso(String t) => Card(
        elevation: 0,
        color: const Color(0xFFFFF7ED),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(trv(t)),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => unawaited(_carregar()),
                icon: const Icon(Icons.refresh_rounded),
                label: Text(tr('Tentar de novo')),
              ),
            ],
          ),
        ),
      );
}
