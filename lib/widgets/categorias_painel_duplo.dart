import 'package:flutter/material.dart';

import 'categorias_painel.dart';
import 'categorias_rosca_moderna.dart' show CategoriaFatia;

/// **Receitas E despesas**, um painel de categorias para cada.
/// ============================================================================
/// O `CategoriasPainel` sempre soube fazer os dois (`receitas: true`), mas os
/// dois lugares que o usavam — o Financeiro e o painel inicial — passavam só o
/// padrão. Resultado: o gráfico de receitas existia no código e **nunca
/// aparecia na tela**. Era isso que faltava, não um gráfico novo.
///
/// Receitas em cima, como no Controle Total: o que entrou vem antes do que
/// saiu, e cada bloco tem as suas próprias abas (Ícones · Pizza · Barras ·
/// Comparativo) e o seu próprio período.
class CategoriasPainelDuplo extends StatelessWidget {
  const CategoriasPainelDuplo({
    super.key,
    required this.uid,
    this.contaId,
    this.onAbrir,
    this.onAbrirIntervalo,
    this.espaco = 14,
    this.mostrarReceitas = true,
    this.mostrarDespesas = true,
  });

  final String uid;
  final String? contaId;

  /// [receitas] diz de qual dos dois painéis veio o toque — quem abre a lista
  /// precisa disso para filtrar o tipo certo.
  final void Function(CategoriaFatia fatia, DateTime de, DateTime ate,
      bool receitas)? onAbrir;
  final void Function(DateTime de, DateTime ate, bool receitas)?
      onAbrirIntervalo;

  final double espaco;

  /// Filtro «Todos / Receitas / Despesas» de quem chama: com os dois ligados
  /// (o padrão) é o painel duplo de sempre.
  final bool mostrarReceitas;
  final bool mostrarDespesas;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Chaves: sem elas, ao esconder as receitas o Flutter reaproveitava o
        // estado (já carregado) do painel de receitas no lugar do de despesas.
        if (mostrarReceitas)
          CategoriasPainel(
          key: const ValueKey('categorias_receitas'),
          uid: uid,
          contaId: contaId,
          receitas: true,
          onAbrir: onAbrir == null
              ? null
              : (f, de, ate) => onAbrir!(f, de, ate, true),
          onAbrirIntervalo: onAbrirIntervalo == null
              ? null
              : (de, ate, _) => onAbrirIntervalo!(de, ate, true),
          ),
        if (mostrarReceitas && mostrarDespesas) SizedBox(height: espaco),
        if (mostrarDespesas)
          CategoriasPainel(
          key: const ValueKey('categorias_despesas'),
          uid: uid,
          contaId: contaId,
          onAbrir: onAbrir == null
              ? null
              : (f, de, ate) => onAbrir!(f, de, ate, false),
          onAbrirIntervalo: onAbrirIntervalo == null
              ? null
              : (de, ate, _) => onAbrirIntervalo!(de, ate, false),
          ),
      ],
    );
  }
}
