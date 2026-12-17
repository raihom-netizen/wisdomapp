// Seletor de idioma — PRIMEIRO cartão das Configurações (dono, 17/12/2026).
// Autocontido: copiar com `idioma_service.dart` e `traducoes.dart`.
//
// Visual padrão dos projetos: tela cheia, topo azul-marinho com filete
// dourado e «← Retornar», cartões com bandeira, embaixo Cancelar (vermelho)
// · Gravar (verde). Rótulos em uma linha que encolhe (nada corta a 360 px).

import 'package:flutter/material.dart';

import 'idioma_service.dart';
import 'traducoes.dart';

class _OpcaoIdioma {
  const _OpcaoIdioma(this.valor, this.bandeira, this.nome, this.nativo);
  final String valor;
  final String bandeira;
  final String nome; // texto-base em pt (traduzido com tr)
  final String nativo; // nome do idioma no próprio idioma
}

const _opcoes = [
  _OpcaoIdioma(
    IdiomaPreferencia.auto,
    '🌐',
    'Automático (idioma do aparelho)',
    '',
  ),
  _OpcaoIdioma(IdiomaPreferencia.ptBR, '🇧🇷', 'Português (Brasil)', 'Português'),
  _OpcaoIdioma(IdiomaPreferencia.en, '🇺🇸', 'English', 'English'),
  _OpcaoIdioma(IdiomaPreferencia.es, '🇪🇸', 'Español', 'Español'),
];

String nomeDoIdioma(Locale l) => switch (l.languageCode) {
      'en' => 'English',
      'es' => 'Español',
      _ => 'Português (Brasil)',
    };

String _bandeiraDoIdioma(Locale l) => switch (l.languageCode) {
      'en' => '🇺🇸',
      'es' => '🇪🇸',
      _ => '🇧🇷',
    };

/// Rótulo atual para mostrar no cartão («Automático · Português (Brasil)»).
String rotuloIdiomaAtual() {
  final s = IdiomaService.instance;
  final nome = nomeDoIdioma(s.locale);
  if (s.preferencia == IdiomaPreferencia.auto) {
    return '${tr('Automático')} · $nome';
  }
  return nome;
}

/// Abre o seletor em tela cheia. Devolve true se gravou uma escolha nova.
Future<bool> abrirSeletorIdioma(BuildContext context) async {
  final r = await Navigator.of(context).push<bool>(
    MaterialPageRoute(builder: (_) => const SeletorIdiomaPage()),
  );
  return r == true;
}

/// Cartão para pôr como PRIMEIRO item das Configurações.
class CartaoIdiomaConfiguracoes extends StatelessWidget {
  const CartaoIdiomaConfiguracoes({super.key});

  @override
  Widget build(BuildContext context) {
    final escuro = Theme.of(context).brightness == Brightness.dark;
    return ListenableBuilder(
      listenable: IdiomaService.instance,
      builder: (context, _) {
        final s = IdiomaService.instance;
        return Material(
          color: escuro ? const Color(0xFF111827) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            key: const ValueKey('cartao_idioma_configuracoes'),
            borderRadius: BorderRadius.circular(18),
            onTap: () async {
              final mudou = await abrirSeletorIdioma(context);
              if (mudou && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('Idioma alterado.'))),
                );
              }
            },
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: const Color(0xFFD4A82A).withValues(alpha: 0.55),
                  width: 1.3,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0A2540), Color(0xFF173A6E)],
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      _bandeiraDoIdioma(s.locale),
                      style: const TextStyle(fontSize: 24),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('🌐 Idioma'),
                          maxLines: 2,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: escuro
                                ? const Color(0xFFF1F5F9)
                                : const Color(0xFF0A2540),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          rotuloIdiomaAtual(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: escuro
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: escuro
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF0A2540),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class SeletorIdiomaPage extends StatefulWidget {
  const SeletorIdiomaPage({super.key});

  @override
  State<SeletorIdiomaPage> createState() => _SeletorIdiomaPageState();
}

class _SeletorIdiomaPageState extends State<SeletorIdiomaPage> {
  late String _marcado = IdiomaService.instance.preferencia;

  /// Prévia: os textos da tela já aparecem no idioma marcado.
  String _t(String pt) {
    final s = IdiomaService.instance;
    final codigo = switch (_marcado) {
      IdiomaPreferencia.ptBR => 'pt',
      IdiomaPreferencia.en => 'en',
      IdiomaPreferencia.es => 'es',
      _ => s.idiomaDoAparelho.languageCode,
    };
    return traduzirPara(codigo, pt);
  }

  Future<void> _gravar() async {
    final mudou = _marcado != IdiomaService.instance.preferencia;
    await IdiomaService.instance.definir(_marcado);
    if (mudou) {
      WidgetsBinding.instance.addPostFrameCallback((_) => repintarAppInteiro());
    }
    if (mounted) Navigator.of(context).pop(mudou);
  }

  @override
  Widget build(BuildContext context) {
    final escuro = Theme.of(context).brightness == Brightness.dark;
    final detectado = IdiomaService.instance.idiomaDoAparelho;
    return Scaffold(
      backgroundColor: escuro ? const Color(0xFF0B1220) : const Color(0xFFF4F6FB),
      body: Column(
        children: [
          _topo(context),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                Text(
                  _t('Escolha o idioma de todo o app.'),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: escuro
                        ? const Color(0xFFCBD5E1)
                        : const Color(0xFF334155),
                  ),
                ),
                const SizedBox(height: 12),
                for (final o in _opcoes) ...[
                  _cartaoOpcao(
                    o,
                    escuro: escuro,
                    detalhe: o.valor == IdiomaPreferencia.auto
                        ? '${_t('O app segue o idioma do aparelho ou do navegador.')}\n'
                            '${_bandeiraDoIdioma(detectado)} '
                            '${_t('Detectado: {idioma}').replaceAll('{idioma}', nomeDoIdioma(detectado))}'
                        : null,
                  ),
                  const SizedBox(height: 10),
                ],
                if (_marcadoCodigo != 'pt') ...[
                  const SizedBox(height: 6),
                  Text(
                    _t('Algumas telas ainda aparecem em português.'),
                    style: TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: escuro
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ],
            ),
          ),
          _rodape(),
        ],
      ),
    );
  }

  String get _marcadoCodigo => switch (_marcado) {
        IdiomaPreferencia.ptBR => 'pt',
        IdiomaPreferencia.en => 'en',
        IdiomaPreferencia.es => 'es',
        _ => IdiomaService.instance.idiomaDoAparelho.languageCode,
      };

  Widget _topo(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF071A33), Color(0xFF0A2540), Color(0xFF173A6E)],
        ),
        border: Border(bottom: BorderSide(color: Color(0xFFD4A82A), width: 3)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 16, 14),
          child: Row(
            children: [
              TextButton.icon(
                key: const ValueKey('idioma_retornar'),
                onPressed: () => Navigator.of(context).pop(false),
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                icon: const Icon(Icons.arrow_back_rounded),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _t('Retornar'),
                    maxLines: 1,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  _t('Idioma do app'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cartaoOpcao(
    _OpcaoIdioma o, {
    required bool escuro,
    String? detalhe,
  }) {
    final sel = _marcado == o.valor;
    final titulo = o.valor == IdiomaPreferencia.auto ? _t(o.nome) : o.nome;
    return Material(
      color: escuro ? const Color(0xFF111827) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: ValueKey('idioma_opcao_${o.valor}'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _marcado = o.valor),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: sel
                  ? const Color(0xFF16A34A)
                  : (escuro ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
              width: sel ? 2 : 1,
            ),
            boxShadow: sel
                ? [
                    BoxShadow(
                      color: const Color(0xFF16A34A).withValues(alpha: 0.18),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Row(
            children: [
              Text(o.bandeira, style: const TextStyle(fontSize: 28)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      maxLines: 2,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: escuro
                            ? const Color(0xFFF1F5F9)
                            : const Color(0xFF0A2540),
                      ),
                    ),
                    if (detalhe != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        detalhe,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.3,
                          color: escuro
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF475569),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                sel
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: sel ? const Color(0xFF16A34A) : const Color(0xFF94A3B8),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rodape() {
    Widget botao(String rotulo, Color cor, VoidCallback onTap, String chave) {
      return Expanded(
        child: FilledButton(
          key: ValueKey(chave),
          onPressed: onTap,
          style: FilledButton.styleFrom(
            backgroundColor: cor,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              rotulo,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          children: [
            botao(
              _t('Cancelar'),
              const Color(0xFFDC2626),
              () => Navigator.of(context).pop(false),
              'idioma_cancelar',
            ),
            const SizedBox(width: 12),
            botao(
              _t('Gravar'),
              const Color(0xFF16A34A),
              _gravar,
              'idioma_gravar',
            ),
          ],
        ),
      ),
    );
  }
}
