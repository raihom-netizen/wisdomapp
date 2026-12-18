import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';

import 'raio_modelo.dart';
import '../services/ios_payments_gate.dart';

/// «Vídeos — como usar» do Raio ⚡ (29/11/2026) — mesmo esquema do Gestão
/// YAHWEH (`assessor_ajuda` + `assessor_midia`):
///
/// Firestore `assessor_ajuda/{chave}` (leitura pública, escrita só master):
///   chave, titulo, modulo (chave do módulo: financeiro, objetivos, agenda…),
///   ordem (int), ativo (bool), passos [string], dica (string),
///   videos [{url, path, titulo, vertical}], imagens [{url, path, legenda}],
///   atualizadoEm.
/// Storage `assessor_midia/{chave}/{timestamp}_{arquivo}` (leitura pública,
/// escrita só master) — o vídeo padrão é o MESMO em pé dos Reels
/// (`..._video_vertical.mp4`, 1080×1920).
///
/// A base LOCAL abaixo (texto passo a passo) aparece mesmo sem documento; o
/// doc ganha campo a campo. Sem vídeo → texto + selo «vídeo em breve».

@immutable
class RaioVideoMidia {
  const RaioVideoMidia({this.url = '', this.path = '', this.titulo = '', this.vertical = true});

  factory RaioVideoMidia.fromMap(Map<String, dynamic> m) => RaioVideoMidia(
        url: _t(m['url']),
        path: _t(m['path']),
        titulo: _t(m['titulo']),
        vertical: m['vertical'] != false,
      );

  Map<String, dynamic> toMap() => {'url': url, 'path': path, 'titulo': titulo, 'vertical': vertical};

  final String url;
  final String path;
  final String titulo;

  /// Padrão: vídeo em pé (9:16) dos Reels.
  final bool vertical;

  bool get vazio => url.isEmpty && path.isEmpty;
}

@immutable
class RaioPrintMidia {
  const RaioPrintMidia({this.url = '', this.path = '', this.legenda = ''});

  factory RaioPrintMidia.fromMap(Map<String, dynamic> m) =>
      RaioPrintMidia(url: _t(m['url']), path: _t(m['path']), legenda: _t(m['legenda']));

  Map<String, dynamic> toMap() => {'url': url, 'path': path, 'legenda': legenda};

  final String url;
  final String path;
  final String legenda;

  bool get vazio => url.isEmpty && path.isEmpty;
}

/// Módulo da grade (Financeiro, Agenda…).
@immutable
class RaioVideoModulo {
  const RaioVideoModulo(this.chave, this.titulo, this.emoji, this.icone, this.cor);

  final String chave;
  final String titulo;
  final String emoji;
  final IconData icone;
  final Color cor;
}

/// Um tema (cartão com Vídeo · Prints · Texto).
@immutable
class RaioVideoTema {
  const RaioVideoTema({
    required this.chave,
    required this.modulo,
    required this.titulo,
    required this.emoji,
    required this.passos,
    this.dica = '',
    this.ordem = 0,
    this.videos = const [],
    this.imagens = const [],
  });

  final String chave;
  final String modulo;
  final String titulo;
  final String emoji;
  final List<String> passos;
  final String dica;
  final int ordem;
  final List<RaioVideoMidia> videos;
  final List<RaioPrintMidia> imagens;

  bool get temVideo => videos.any((v) => !v.vazio);
  bool get temPrints => imagens.any((i) => !i.vazio);

  RaioVideoModulo get moduloInfo => raioModuloPorChave(modulo);

  RaioVideoTema copyWith({
    String? modulo,
    String? titulo,
    String? emoji,
    List<String>? passos,
    String? dica,
    int? ordem,
    List<RaioVideoMidia>? videos,
    List<RaioPrintMidia>? imagens,
  }) =>
      RaioVideoTema(
        chave: chave,
        modulo: modulo ?? this.modulo,
        titulo: titulo ?? this.titulo,
        emoji: emoji ?? this.emoji,
        passos: passos ?? this.passos,
        dica: dica ?? this.dica,
        ordem: ordem ?? this.ordem,
        videos: videos ?? this.videos,
        imagens: imagens ?? this.imagens,
      );

  /// Texto para Copiar / WhatsApp / Compartilhar.
  String get textoCompartilhar {
    final b = StringBuffer('${moduloInfo.emoji} *$titulo* — WisdomApp\n');
    for (var i = 0; i < passos.length; i++) {
      b.writeln('${i + 1}. ${passos[i]}');
    }
    if (dica.isNotEmpty) b.writeln('\n💡 $dica');
    b.write('\n⚡ Raio · Assessor Digital do WisdomApp — wisdomapp.com.br');
    return b.toString().trim();
  }
}

String _t(Object? v) => (v ?? '').toString().trim();

const List<RaioVideoModulo> kRaioVideoModulos = [
  RaioVideoModulo('inicio', 'Início', '🏠', Icons.home_rounded, Color(0xFF0284C7)),
  RaioVideoModulo('financeiro', 'Financeiro', '💰', Icons.account_balance_wallet_rounded, Color(0xFF16A34A)),
  RaioVideoModulo('objetivos', 'Objetivos', '🎯', Icons.flag_rounded, Color(0xFFD97706)),
  RaioVideoModulo('agenda', 'Agenda', '📅', Icons.event_note_rounded, Color(0xFF2563EB)),
  RaioVideoModulo('investimentos', 'Investimentos', '📈', Icons.trending_up_rounded, Color(0xFF0D9488)),
  RaioVideoModulo('cursos', 'Cursos e Dicas', '🎓', Icons.ondemand_video_rounded, Color(0xFFDB2777)),
  RaioVideoModulo('configuracoes', 'Configurações', '⚙️', Icons.settings_rounded, Color(0xFF475569)),
  RaioVideoModulo('planos', 'Planos', '👑', Icons.workspace_premium_rounded, Color(0xFF7C3AED)),
  RaioVideoModulo('raio', 'Raio ⚡', '⚡', Icons.bolt_rounded, Color(0xFF0C2D6B)),
];

RaioVideoModulo raioModuloPorChave(String chave) {
  for (final m in kRaioVideoModulos) {
    if (m.chave == chave) return m;
  }
  return const RaioVideoModulo('outros', 'Outros', '💡', Icons.lightbulb_rounded, Color(0xFF7C3AED));
}

/// Base local: TODOS os temas, tela por tela (rótulos reais do app).
/// As chaves são as do Firestore/Storage — não renomear.
const List<RaioVideoTema> kRaioVideoTemas = [
  // ───────────────────────────── Início
  RaioVideoTema(chave: 'ini_painel', modulo: 'inicio', titulo: 'Conhecer o Início (painel)', emoji: '🏠', ordem: 10, passos: [
    'Toque em «Início» no rodapé.',
    'No topo aparece a «Dica financeira do dia» — toque em «Veja mais» para ler as outras.',
    'Em «Seu Financeiro» escolha o período: «Mês anterior», «Mensal», «Anual» ou «Por período».',
    'Veja «Suas contas», o que está «Em aberto», os gráficos e o «Saldo acumulado».',
    'Mais abaixo ficam os pendentes, os «Objetivos Financeiros» e o card «Investimentos».',
    'Toque no olho («Ocultar valores» / «Mostrar valores») para esconder os saldos.',
  ], dica: 'Em Configurações › «Tela inicial padrão» você escolhe qual módulo abre primeiro.'),

  // ───────────────────────────── Financeiro
  RaioVideoTema(chave: 'fin_lancar_despesa', modulo: 'financeiro', titulo: 'Lançar uma despesa', emoji: '💸', ordem: 10, passos: [
    'Abra «Financeiro» e, no card «Lançar», toque em «Despesa».',
    'Na tela «Novo Lançamento», digite o valor no campo «0,00».',
    'Preencha «Descrição» e escolha a «Categoria». Se for parcelado, troque «À vista» por «Parcelado».',
    'Em «Conta, data e hora», escolha a conta e a data.',
    'Em «Status do lançamento», escolha «Pago» ou «Pendente» (conta a pagar).',
    'Se quiser, anexe o «Comprovante (JPEG, PNG ou PDF)» e ligue «Mostrar no calendário».',
    'Toque em «Confirmar lançamento».',
  ], dica: 'Despesa «Pendente» aparece em «Contas a pagar» e você dá baixa quando pagar.'),
  RaioVideoTema(chave: 'fin_lancar_receita', modulo: 'financeiro', titulo: 'Lançar uma receita', emoji: '💵', ordem: 20, passos: [
    'Abra «Financeiro» e, no card «Lançar», toque em «Receita».',
    'Digite o valor, a «Descrição» e escolha a «Categoria».',
    'Em «Conta, data e hora», escolha em qual conta o dinheiro entrou e a data.',
    'Em «Status do lançamento», escolha «Recebido» ou «Pendente» (a receber).',
    'Toque em «Confirmar lançamento».',
  ], dica: 'Receita pendente não entra no saldo até você confirmar o recebimento.'),
  RaioVideoTema(chave: 'fin_ler_boleto', modulo: 'financeiro', titulo: 'Ler boleto ou nota fiscal', emoji: '📷', ordem: 30, passos: [
    'No «Novo Lançamento», toque no card «Ler boleto ou nota fiscal».',
    'Escolha câmera, foto da galeria ou PDF.',
    'O app preenche valor, vencimento e código — confira os campos.',
    'Ajuste categoria e conta e toque em «Confirmar lançamento».',
  ]),
  RaioVideoTema(chave: 'fin_despesa_fixa', modulo: 'financeiro', titulo: 'Cadastrar despesa fixa', emoji: '🔁', ordem: 40, passos: [
    'Em «Financeiro», no card «Fixas», toque em «Despesas fixas».',
    'Toque em «Nova despesa fixa».',
    'Preencha «Descrição», a categoria, «Valor (R\$)» e o «Dia do mês do lançamento».',
    'Escolha «Por período» (com «Data fim (opcional)») ou «Por parcelas» («Total de parcelas» e «Começar da parcela nº»).',
    'Toque em «Criar despesa fixa». Ela aparece em «Suas despesas fixas».',
    'Para mudar depois, use o menu do item › «Editar» ou «Excluir».',
  ], dica: 'Ex.: aluguel, internet, escola — o app lança todo mês sozinho como pendente.'),
  RaioVideoTema(chave: 'fin_receita_fixa', modulo: 'financeiro', titulo: 'Cadastrar receita fixa', emoji: '🔁', ordem: 50, passos: [
    'Em «Financeiro», no card «Fixas», toque em «Receitas fixas».',
    'Toque em «Nova receita fixa».',
    'Preencha «Descrição», a categoria, «Valor (R\$)» e o «Dia do mês do lançamento».',
    'Escolha «Por período» ou «Por parcelas».',
    'Toque em «Criar receita fixa».',
  ], dica: 'Ex.: salário, aluguel recebido, pensão.'),
  RaioVideoTema(chave: 'fin_alterar_lancamento', modulo: 'financeiro', titulo: 'Alterar um lançamento', emoji: '✏️', ordem: 60, passos: [
    'Na lista do «Financeiro», toque no lançamento: abre «Editar Despesa» (ou «Editar Receita»).',
    'Mude valor, descrição, categoria, conta, data ou status.',
    'Toque em «Salvar».',
    'Também dá pelo menu «Ações do lançamento» › «Editar».',
    'Toque longo no lançamento abre o «Detalhe do lançamento» (ficha, histórico e «Salvar observação»).',
  ]),
  RaioVideoTema(chave: 'fin_excluir_lancamento', modulo: 'financeiro', titulo: 'Excluir lançamentos', emoji: '🗑️', ordem: 70, passos: [
    'Abra o lançamento e toque na lixeira («Excluir lançamento») ou no botão «Excluir» da linha.',
    'Confirme em «Excluir lançamento?» › «Excluir».',
    'Se o lançamento é de uma fixa, escolha «Só este mês» ou «Parar a fixa».',
    'Para vários: toque em «Selecionar», marque os itens e confirme «Excluir selecionados?».',
  ], dica: 'Atenção: lançamento excluído do Financeiro não vai para lixeira — «Esta ação não pode ser desfeita.»'),
  RaioVideoTema(chave: 'fin_dar_baixa', modulo: 'financeiro', titulo: 'Dar baixa (pagar / receber)', emoji: '✅', ordem: 80, passos: [
    'Na linha de um lançamento «Pendente», toque em «Pagar».',
    'Ou abra o card «Pendentes» › «Despesas pendentes» / «Receitas pendentes» › «Confirmar pagamento» / «Confirmar recebimento».',
    'Escolha a «Data do pagamento», o «Horário» e o «Banco / conta de pagamento».',
    'Se quiser, toque em «Anexar comprovante» (PDF, PNG ou JPG até 5 MB).',
    'Toque em «Confirmar».',
    'Vários de uma vez: «Selecionar» › «Sel. pendentes» › «Confirmar (N)».',
  ], dica: 'Nas receitas pendentes há também «Receber via Pix».'),
  RaioVideoTema(chave: 'fin_bancos_contas', modulo: 'financeiro', titulo: 'Cadastrar bancos e contas', emoji: '🏦', ordem: 90, passos: [
    'Em «Financeiro», toque em «Cadastrar bancos» — abre «Bancos e cartões».',
    'Toque no botão «Adicionar».',
    'Em «Tipo de produto», escolha «Banco», «Cartão» ou «Conta + cartão» (no banco: «Conta corrente» ou «Poupança»).',
    'Toque em «Selecionar instituição» e escolha o banco.',
    'Se quiser, preencha «Apelido», «Agência», «Conta (com dígito)», Pix e «Cor do card».',
    'Toque em «Gravar». Para editar use o lápis do card; para excluir, a lixeira.',
  ], dica: 'O «Cofre pessoal» já vem pronto e não pode ser excluído.'),
  RaioVideoTema(chave: 'fin_categorias', modulo: 'financeiro', titulo: 'Categorias', emoji: '🏷️', ordem: 100, passos: [
    'Em «Financeiro», toque em «Cadastrar categorias».',
    'Escolha a aba «Receitas» ou «Despesas».',
    'Toque em «Nova receita» / «Nova despesa», digite o nome e toque em «Criar».',
    'Para renomear: «Editar nome» › «Guardar».',
    'Categoria sua: «Excluir». Categoria padrão: «Ocultar» (e «Repor» para voltar).',
    'Use «Buscar categoria» para achar rápido.',
  ]),
  RaioVideoTema(chave: 'fin_cartao_fatura', modulo: 'financeiro', titulo: 'Cartão de crédito e fatura', emoji: '💳', ordem: 110, passos: [
    'Cadastre o cartão em «Cadastrar bancos» › «Cartão», com «Definir dia de fechamento» e «Vencimento da fatura».',
    'Lance as compras escolhendo o cartão como conta.',
    'No Financeiro, toque na faixa «Fatura em aberto» › «Escolha o cartão» › «Abrir» (ou no card do cartão: «Fatura atual · toque para ver»).',
    'Filtre por «Abertos», «Mensal», «Anual» ou «Período».',
    'Toque em «Gerar fechamento / Pagar fatura» (ou marque itens e toque em «Pagar (N)»).',
    'Use «Exportar PDF» para guardar ou enviar a fatura.',
  ]),
  RaioVideoTema(chave: 'fin_importar_extrato', modulo: 'financeiro', titulo: 'Importar extrato ou fatura', emoji: '📥', ordem: 120, passos: [
    'No Financeiro, toque em «Filtros» para abrir o topo.',
    'No card «Importar extrato ou fatura», toque em «Câmera», «Galeria» ou «OFX · CSV · PDF».',
    'Responda «Para qual conta vai o extrato?».',
    'Na prévia, confira os itens (dá para trocar «É fatura» / «É extrato»).',
    'Use «Marcar todos» / «Desmarcar todos»; para ajustar um item, «Editar» › «Aplicar».',
    'Toque em «Gravar N lançamentos».',
  ]),
  RaioVideoTema(chave: 'fin_lancamento_texto', modulo: 'financeiro', titulo: 'Lançar por mensagem (texto/SMS)', emoji: '💬', ordem: 130, passos: [
    'No Financeiro, no card «Movimentar», toque em «Por mensagem».',
    'Na tela «Lançamento inteligente», escolha «Texto» ou «CSV / TXT».',
    'Toque em «Colar texto» (ex.: o SMS do banco) e depois em «Gerar lançamentos».',
    'Confira «Receita»/«Despesa», «Categoria», «Conta» e «Data».',
    'Toque em «Confirmar». Errou? Use «Desfazer» logo depois.',
  ]),
  RaioVideoTema(chave: 'fin_relatorios', modulo: 'financeiro', titulo: 'Relatórios e gráficos', emoji: '📊', ordem: 140, passos: [
    'No Financeiro, veja os gráficos «Onde foi o dinheiro (despesas)» e «Resumo do período» (com «Exportar PDF»).',
    'Para o relatório completo, abra «Relatórios» no menu lateral (computador/tablet).',
    'Em «Período», escolha «Mês atual», «Mês anterior», «7 dias», «Ano» ou datas próprias.',
    'Em «Tipo de relatório», escolha «Despesas e Receitas» ou «Compromissos» e filtre «Todos», «Pagas» ou «Pendentes».',
    'Toque em «Imprimir», «PDF — Super Premium» ou «Compartilhar (WhatsApp)».',
  ]),

  // ───────────────────────────── Objetivos
  RaioVideoTema(chave: 'obj_criar', modulo: 'objetivos', titulo: 'Criar um objetivo', emoji: '🎯', ordem: 10, passos: [
    'Toque em «Objetivo» no rodapé (ou «Objetivos Financeiros» no menu ☰).',
    'Toque em «Novo objetivo» (ou «Criar meu primeiro objetivo»).',
    'Toque num modelo («Viagem», «Compra Casa», «Comprar um carro»…) ou «Personalizado»; confira «Nome da meta» e digite o «VALOR ALVO».',
    'Com «Projeto 52 semanas» ligado, o app monta os depósitos semanais; escolha «Onde guardar o dinheiro».',
    'Opcional: «Meta com rendimento (juros compostos)» e «Lembrar de aportar todo mês».',
    'Toque em «Criar meta».',
  ], dica: 'Projeto 52 semanas: viagem, carro, casa, reforma, quitar dívidas.'),
  RaioVideoTema(chave: 'obj_depositar', modulo: 'objetivos', titulo: 'Guardar dinheiro (depositar)', emoji: '🐷', ordem: 20, passos: [
    'No card da meta, toque em «Depositar»: abre «Semanas para depositar».',
    'Marque as semanas (ou «Informar valor direto» / «Todas pendentes») e toque em «Depositar».',
    'Em «Registrar depósito», confira o valor e «Onde guardar o dinheiro» e toque em «Depositar».',
    'Precisou tirar? No card da meta, toque em «Resgatar».',
  ]),
  RaioVideoTema(chave: 'obj_acompanhar', modulo: 'objetivos', titulo: 'Acompanhar os objetivos', emoji: '📈', ordem: 30, passos: [
    'Em cada meta veja «Depositado» e «Faltam».',
    'Toque em «Lançamentos» para ver todos os depósitos e resgates.',
    'Toque em «Ver 52 semanas» para seguir o desafio semana a semana.',
    'Use «Exportar PDF», «Editar», «Compartilhar», «Resgatar» ou «Excluir» no fim do card.',
    'Ordene por «Prazo», «Título A-Z» ou «Valor alvo».',
  ]),
  RaioVideoTema(chave: 'obj_aportes', modulo: 'objetivos', titulo: 'Aportes da meta: depositar, ver e excluir', emoji: '💰', ordem: 40, passos: [
    'No card da meta, toque em «Depositar» — abre «Registrar depósito».',
    'Digite o valor, escolha «Onde guardar o dinheiro» (conta, «Cofrinho» ou «Novo banco») e, se quiser, «Alterar» a data.',
    'Toque em «Depositar»: a meta sobe e o valor sai do saldo da conta (não conta como despesa).',
    'Toque em «Lançamentos» para ver o histórico de aportes (busca, período e conta); aba «Gráficos» mostra a evolução.',
    'Para corrigir use o lápis do aporte; para apagar, a lixeira › «Excluir» (sai da meta e do Financeiro).',
    'Para tirar dinheiro da meta, toque em «Resgatar» no card.',
  ]),
  RaioVideoTema(chave: 'obj_painel', modulo: 'objetivos', titulo: 'Painel das metas', emoji: '📊', ordem: 50, passos: [
    'No topo de Objetivos veja «Progresso geral» e os cards «Metas ativas», «Guardado», «Faltam» e «Concluídas».',
    'Toque num card para abrir a lista em tela cheia, com busca e filtros (em andamento, concluídas, com depósito, 52 semanas, tipo).',
    'Toque em «Ver lista» para ver todas as metas; em cada uma: «Abrir», «Detalhes» e «Compartilhar».',
    'No card da meta: «Depositar», «Lançamentos», «Editar», «Compartilhar» e «Excluir».',
  ]),

  // ───────────────────────────── Agenda
  RaioVideoTema(chave: 'ag_novo_compromisso', modulo: 'agenda', titulo: 'Novo compromisso', emoji: '📅', ordem: 10, passos: [
    'Abra «Agenda» e toque no dia (ou em «Adicionar compromisso» no «Resumo do dia»).',
    'Abre «Novo compromisso»: toque num modelo («Reunião», «Médico», «Dentista»…) ou digite o título.',
    'Confira «DATA», «INÍCIO» e «FIM».',
    'Opcional: «Observações», «Cor no calendário», «Link de localização» e «Contato WhatsApp».',
    'Toque em «Salvar cadastro».',
  ], dica: 'Filtre o calendário por «Todos», «Financeiros» ou «Particulares».'),
  RaioVideoTema(chave: 'ag_lembrete', modulo: 'agenda', titulo: 'Lembrete e despertador', emoji: '⏰', ordem: 20, passos: [
    'No compromisso, ligue o card «Despertar» («Desligado · toque para ligar») para tocar como despertador na hora.',
    'Os avisos gerais ficam em Configurações › «Notificações».',
    'Escolha «1 dia antes» e/ou «1 hora antes» e ligue «Compromissos» («Lembretes de compromisso»).',
    'Escolha o canal: «Ambos», «Celular» ou «E-mail».',
  ], dica: 'O «Despertar» não aparece em compromisso «Todo ano».'),
  RaioVideoTema(chave: 'ag_serie_adicionar', modulo: 'agenda', titulo: 'Compromissos em série (repetir)', emoji: '🔁', ordem: 30, passos: [
    'Em «Adicionar compromisso» › «Compromisso particular», preencha título e horário.',
    'No card «Repetição», escolha «Vários dias» para marcar várias datas no calendário («Selecione a(s) data(s)») — toque em cada dia e confirme.',
    'Ou escolha «Todo ano»: repete todo ano o mesmo título, horário e cor (aniversários, datas fixas).',
    '«Não repete» = acontece uma vez só.',
    'Toque em «Salvar cadastro»: cada dia marcado vira um compromisso da série.',
  ], dica: '«Vários dias» só aparece ao criar um compromisso novo (não na edição).'),
  RaioVideoTema(chave: 'ag_selecionar', modulo: 'agenda', titulo: 'Selecionar compromissos', emoji: '☑️', ordem: 40, passos: [
    'Toque em «Selecionar» na barra da Agenda — ou pressione e segure o dedo num dia.',
    'Toque nos outros dias para marcar vários.',
    'Use «Adicionar», «Trocar cor», «Limpar dias», «Ver», «Compartilhar» ou «Desmarcar».',
    'Toque em «Concluir» para sair da seleção.',
  ]),
  RaioVideoTema(chave: 'ag_serie_alterar', modulo: 'agenda', titulo: 'Alterar compromisso em série', emoji: '✏️', ordem: 50, passos: [
    'Toque no compromisso para abrir, mude o que precisar e toque em «Salvar cadastro».',
    'Se ele repete todo ano, o app pergunta «Alterar compromisso anual»: onde aplicar a alteração?',
    '«Só este ano»: esse vira um compromisso avulso com as mudanças; os outros anos ficam como estão.',
    '«Todos os anos»: atualiza a série inteira (os anos futuros são recriados).',
    'Nos compromissos de «Vários dias», cada dia é um compromisso: altere o dia que quiser.',
  ], dica: 'A série continua a mesma: nada é perdido.'),
  RaioVideoTema(chave: 'ag_serie_excluir', modulo: 'agenda', titulo: 'Excluir compromisso em série', emoji: '🗑️', ordem: 60, passos: [
    'Abra o compromisso e toque em excluir.',
    'Se ele faz parte de uma série, abre «Remover da série» com a prévia: «O que você quer remover?».',
    '«Somente este dia» (só a data tocada), «A partir desta data» (as anteriores ficam no histórico) ou «Todos» (inclusive os passados).',
    'Confira a quantidade e o período e toque em «Confirmar remoção (N)».',
    'Compromisso anual: escolha «Só este ano» ou «Todos os anos» (cancela a repetição).',
  ], dica: 'Sai também do Google Agenda, das Escalas e dos avisos. Compromissos comuns vão para a Lixeira (30 dias).'),
  RaioVideoTema(chave: 'ag_lixeira', modulo: 'agenda', titulo: 'Lixeira da agenda: restaurar', emoji: '♻️', ordem: 70, passos: [
    'Toque no ícone da lixeira na barra da Agenda («Lixeira (compromissos excluídos)») — ou em «Lixeira» no aviso logo após excluir.',
    'Na «Lixeira da Agenda», os excluídos ficam por 30 dias. Filtre por «Todos», «Compromissos» ou «Audiências».',
    'Em cada item: «Restaurar» (volta para a Agenda) ou «Excluir de vez».',
    'Vários: «Selecionar todos», «Restaurar tudo» ou «Esvaziar».',
  ], dica: 'O compromisso volta com os mesmos dados; se já existir um igual, o app avisa e não sobrescreve.'),

  // ───────────────────────────── Investimentos
  RaioVideoTema(chave: 'inv_nova_aplicacao', modulo: 'investimentos', titulo: 'Cadastrar investimento', emoji: '📈', ordem: 10, passos: [
    'No Início ou no Financeiro, no card «Investimentos», toque em «Abrir».',
    'Toque em «Nova aplicação».',
    'Escolha: «Lançamento rápido por texto» (botão «Entender»), «Modelos prontos», «Importar de print/PDF» ou «Formulário completo».',
    'Confira os dados e toque em «Confirmar».',
  ], dica: 'No topo você vê «Aplicado», «Rendeu no mês» e «Acumulado».'),
  RaioVideoTema(chave: 'inv_movimentar', modulo: 'investimentos', titulo: 'Aplicar mais, resgatar e atualizar', emoji: '🔄', ordem: 20, passos: [
    'Abra a aplicação na carteira.',
    'Toque em «Aplicar mais», «Resgatar» ou «Atualizar valor».',
    'Para tirar da lista: «Tirar da carteira» ou «Excluir».',
    'Em «Configurar» ajuste, por exemplo, «Rendimento vira receita ao resgatar».',
  ]),
  RaioVideoTema(chave: 'inv_patrimonio', modulo: 'investimentos', titulo: 'Detalhe da aplicação e configurar', emoji: '💼', ordem: 30, passos: [
    'No card «Patrimônio investido» veja bruto, «Líquido se resgatar hoje», «Aplicado», «Último dia útil», «Rendeu no mês» e «Acumulado»; troque o período em «Dia», «Semana», «Mês» ou «Ano».',
    'Toque numa aplicação para abrir o detalhe: «Aplicar mais», «Resgatar» e «Repetir aporte mensal».',
    'Em «Posição de hoje»: rendimento bruto, IOF e IR se resgatar hoje e o líquido; em «Próximos marcos de imposto», quando o IOF zera e o IR cai.',
    '«Lotes» mostra cada aporte; «Lançamentos» cada aplicação/resgate (editar e excluir). Lápis e lixeira no topo editam/excluem a aplicação.',
    'O ícone no canto do card do patrimônio abre «Configurar» («Rendimento vira receita ao resgatar»).',
  ]),

  // ───────────────────────────── Cursos e Dicas
  RaioVideoTema(chave: 'cur_cursos', modulo: 'cursos', titulo: 'Cursos em vídeo', emoji: '🎓', ordem: 10, passos: [
    'Toque em «Cursos» no rodapé (ou «Cursos em Vídeo» no menu ☰).',
    'Na aba «Cursos», use «Buscar curso…» se quiser.',
    'Abra o curso e toque em «Começar curso» (ou «Continuar de onde parei»).',
    'Ao terminar cada aula, toque em «Marcar como concluída».',
    'No fim, toque em «Baixar certificado de conclusão».',
  ]),
  RaioVideoTema(chave: 'cur_dicas', modulo: 'cursos', titulo: 'Dicas financeiras', emoji: '💡', ordem: 20, passos: [
    'Abra «Dicas Financeiras» no menu ☰ (ou a aba «Dicas» em Cursos).',
    'No Início, o card «Dica financeira do dia» tem o botão «Veja mais».',
    'Sabedoria financeira com base na Bíblia — leia e compartilhe.',
    'Para ligar ou desligar o aviso diário: Configurações › «Dicas financeiras diárias».',
  ]),

  // ───────────────────────────── Configurações
  RaioVideoTema(chave: 'cfg_backup', modulo: 'configuracoes', titulo: 'Fazer backup', emoji: '💾', ordem: 10, passos: [
    'Abra «Configurações» › «BACKUP E DADOS» › «Backup (Exportar dados)».',
    'Toque em «Fazer backup agora».',
    'Em «Onde salvar», escolha «Pasta do aparelho» (na web, «Baixar no computador»), «Google Drive» ou «Compartilhar».',
    'Para não esquecer: «Backup automático» › «Ativar backup automático» (diário ou semanal).',
  ]),
  RaioVideoTema(chave: 'cfg_restaurar', modulo: 'configuracoes', titulo: 'Restaurar um backup', emoji: '♻️', ordem: 20, passos: [
    'Em «Configurações», toque em «Restaurar dados» › «Buscar arquivo de backup».',
    'Confira a «Prévia do backup».',
    'Escolha «Juntar sem mexer no que já existe» (recomendado) ou «Atualizar com o backup».',
    'Toque em «Restaurar N itens».',
  ]),
  RaioVideoTema(chave: 'cfg_tema', modulo: 'configuracoes', titulo: 'Modo claro e escuro', emoji: '🌗', ordem: 30, passos: [
    'Abra «Configurações» › «APARÊNCIA E NAVEGAÇÃO».',
    'No card «Aparência do app», toque em «Modo claro» ou «Modo escuro».',
    'Em «Tela inicial padrão», escolha o módulo que abre primeiro.',
  ]),
  RaioVideoTema(chave: 'cfg_rodape', modulo: 'configuracoes', titulo: 'Módulos do rodapé', emoji: '🧩', ordem: 40, passos: [
    'Abra «Configurações» › card «Atalhos do rodapé».',
    'Arraste a alça ⋮⋮ para mudar a ordem.',
    'Use a chave de cada atalho para mostrar ou esconder («Início» é fixo).',
    'Para voltar ao original: «Restaurar padrão WISDOMAPP».',
  ]),

  // ───────────────────────────── Planos
  RaioVideoTema(chave: 'pla_assinar', modulo: 'planos', titulo: 'Assinar ou renovar o Premium', emoji: '👑', ordem: 10, passos: [
    'Abra o menu ☰ › «Adquirir plano Premium» (ou toque em «Ver planos» / «Renovar licença» num aviso).',
    'Em «Planos WISDOMAPP», veja «SEU PLANO ATUAL» e até quando vale.',
    'Escolha «Mensal» ou «Anual» e toque em «Escolher Mensal» / «Escolher Anual».',
    'Em «Como você quer pagar?», escolha «PIX» ou «Cartão de crédito».',
    'Marque a confirmação do termo e toque no botão de pagar.',
    'Pronto: a licença é liberada assim que o pagamento é confirmado.',
  ], dica: 'A renovação usa o mesmo caminho («Renovar licença»).'),

  // ───────────────────────────── Raio
  RaioVideoTema(chave: 'raio_perguntar', modulo: 'raio', titulo: 'Como perguntar ao Raio', emoji: '⚡', ordem: 10, passos: [
    'Toque no Raio ⚡ flutuante, acima do rodapé.',
    'Toque numa sugestão («Meu resumo do mês», «Contas a pagar», «Como estão meus objetivos?»…).',
    'Ou digite no campo «Pergunte ao Raio ⚡…» e toque em enviar.',
    'Ele responde em cartão colorido — use «Copiar», «WhatsApp» ou «Compartilhar».',
    'No fim: «Finalizar conversa», «Limpar conversa» ou «Nova conversa».',
  ], dica: 'Pergunte do jeito que você fala: «quanto gastei com mercado esse mês?», «vai chover amanhã?».'),
  RaioVideoTema(chave: 'raio_recebimentos', modulo: 'raio', titulo: 'Ver quanto recebi (por categoria ou banco)', emoji: '💰', ordem: 20, passos: [
    'Toque no Raio ⚡ e pergunte o que recebeu e quando: «quanto recebi de licença esse ano?».',
    'Por categoria: «quanto recebemos de licença mensal em novembro?» («licença» sozinha soma mensal e anual).',
    'Por banco/conta: «quanto entrou no Mercado Pago esse mês?».',
    'Por intervalo: «recebimentos de licença anual de 01/10 a 30/11»; ou «quanto recebi de salário no ano passado?».',
    'O cartão mostra o total recebido, quantos lançamentos, a comparação com o período anterior e os últimos/maiores recebimentos.',
    'Toque em «Ver no Financeiro» para abrir os lançamentos.',
  ], dica: 'Conta só o que já foi RECEBIDO (pago) — pendentes e transferências entre contas ficam de fora, igual ao Financeiro.'),
];

/// Carrega a base local + `assessor_ajuda` (Firestore). Nunca lança.
class RaioVideosService {
  RaioVideosService._();
  static final RaioVideosService instance = RaioVideosService._();

  static const String colecao = 'assessor_ajuda';
  static const String pastaStorage = 'assessor_midia';

  List<RaioVideoTema>? _cache;
  DateTime? _em;
  Future<List<RaioVideoTema>>? _andamento;

  List<RaioVideoTema> get temasAtuais {
    final l = _cache ?? _ordenar([...kRaioVideoTemas]);
    // Apple 3.1.1 (18/12/2026): no iPhone, nenhum vídeo de planos/checkout.
    return IosPaymentsGate.shouldHidePayments ? l.where((t) => t.modulo != 'planos').toList() : l;
  }

  /// Notifica a grade quando chegam vídeos do servidor.
  final ValueNotifier<int> versao = ValueNotifier<int>(0);

  void limparCache() {
    _cache = null;
    _em = null;
  }

  Future<List<RaioVideoTema>> carregar({bool forcar = false}) {
    final c = _cache;
    final em = _em;
    if (!forcar && c != null && em != null && DateTime.now().difference(em) < const Duration(minutes: 5)) {
      return Future.value(c);
    }
    return _andamento ??= _buscar().whenComplete(() => _andamento = null);
  }

  Future<List<RaioVideoTema>> _buscar() async {
    List<Map<String, dynamic>> docs = const [];
    var ok = false;
    try {
      final q = await FirebaseFirestore.instance.collection(colecao).get().timeout(const Duration(seconds: 6));
      docs = [
        for (final d in q.docs) {...d.data(), if (_t(d.data()['chave']).isEmpty) 'chave': d.id},
      ];
      ok = true;
    } catch (_) {}
    final r = mesclar(kRaioVideoTemas, docs);
    _cache = r;
    _em = ok ? DateTime.now() : null;
    versao.value++;
    return r;
  }

  /// Base local + docs (o doc ganha campo a campo; `ativo:false` esconde).
  static List<RaioVideoTema> mesclar(List<RaioVideoTema> base, List<Map<String, dynamic>> docs) {
    final porChave = {for (final t in base) t.chave: t};
    final ocultos = <String>{};
    for (final d in docs) {
      final chave = _t(d['chave']);
      if (chave.isEmpty) continue;
      if (d['ativo'] == false) {
        ocultos.add(chave);
        continue;
      }
      final local = porChave[chave];
      List<String>? textos(Object? v) => v is List ? [for (final x in v) if (_t(x).isNotEmpty) _t(x)] : null;
      final passos = textos(d['passos']);
      final videos = d['videos'] is List
          ? [for (final x in d['videos'] as List) if (x is Map) RaioVideoMidia.fromMap(Map<String, dynamic>.from(x))]
              .where((v) => !v.vazio)
              .toList()
          : null;
      final imagens = d['imagens'] is List
          ? [for (final x in d['imagens'] as List) if (x is Map) RaioPrintMidia.fromMap(Map<String, dynamic>.from(x))]
              .where((v) => !v.vazio)
              .toList()
          : null;
      final ordem = d['ordem'] is num ? (d['ordem'] as num).toInt() : null;
      if (local == null) {
        final titulo = _t(d['titulo']);
        if (titulo.isEmpty) continue;
        porChave[chave] = RaioVideoTema(
          chave: chave,
          modulo: _t(d['modulo']).isEmpty ? 'outros' : _t(d['modulo']),
          titulo: titulo,
          emoji: _t(d['emoji']).isEmpty ? '💡' : _t(d['emoji']),
          passos: passos ?? const [],
          dica: _t(d['dica']),
          ordem: ordem ?? 900,
          videos: videos ?? const [],
          imagens: imagens ?? const [],
        );
      } else {
        porChave[chave] = local.copyWith(
          titulo: _t(d['titulo']).isEmpty ? null : _t(d['titulo']),
          modulo: _t(d['modulo']).isEmpty ? null : _t(d['modulo']),
          emoji: _t(d['emoji']).isEmpty ? null : _t(d['emoji']),
          passos: (passos == null || passos.isEmpty) ? null : passos,
          dica: d.containsKey('dica') && d['dica'] != null ? _t(d['dica']) : null,
          ordem: ordem,
          videos: videos,
          imagens: imagens,
        );
      }
    }
    return _ordenar(porChave.values.where((t) => !ocultos.contains(t.chave)).toList());
  }

  static List<RaioVideoTema> _ordenar(List<RaioVideoTema> l) {
    int posModulo(String m) {
      final i = kRaioVideoModulos.indexWhere((x) => x.chave == m);
      return i < 0 ? 999 : i;
    }

    l.sort((a, b) {
      final m = posModulo(a.modulo).compareTo(posModulo(b.modulo));
      if (m != 0) return m;
      final o = a.ordem.compareTo(b.ordem);
      return o != 0 ? o : a.titulo.compareTo(b.titulo);
    });
    return List.unmodifiable(l);
  }

  /// URL da mídia: `url` pronta ou `path` do Storage (leitura pública →
  /// URL direta, sem `getDownloadURL`, que falha calado na web).
  static String? urlDe({String url = '', String path = ''}) {
    if (url.trim().isNotEmpty) return url.trim();
    final p = path.trim();
    if (p.isEmpty) return null;
    var bucket = 'wisdomapp-b9e98.firebasestorage.app';
    try {
      final b = FirebaseStorage.instance.bucket;
      if (b.isNotEmpty) bucket = b;
    } catch (_) {}
    return 'https://firebasestorage.googleapis.com/v0/b/$bucket/o/${Uri.encodeComponent(p)}?alt=media';
  }
}

/// App nativo do iPhone: a Apple não deixa mostrar forma de pagamento fora da
/// compra dela — no tema «Planos» saem os passos de pagamento.
RaioVideoTema raioTemaParaPlataforma(RaioVideoTema t) {
  final ios = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  if (!ios || t.modulo != 'planos') return t;
  bool fala(String s) {
    final n = raioSemAcento(s);
    return n.contains('pix') || n.contains('cartao') || n.contains('pagar') || n.contains('pagamento') || n.contains('r\$');
  }

  return t.copyWith(passos: t.passos.where((p) => !fala(p)).toList(), dica: fala(t.dica) ? '' : t.dica);
}
