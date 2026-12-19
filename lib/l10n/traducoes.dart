// Tradução leve do app — chave = o PRÓPRIO texto em português.
//
// COMO USAR
//   Text(tr('Configurações'))            // global, sem context
//   tr('Olá, {nome}!', {'nome': n})      // com variáveis {chave}
//
// Se o texto não estiver no dicionário do idioma, volta o português (nunca
// quebra a tela). Por isso dá para ir traduzindo aos poucos: embrulhar o
// texto com `tr(...)` e acrescentar a linha em `_en` e `_es` abaixo.
//
// COMO ADICIONAR UMA STRING NOVA
//   1. Na tela: `Text(tr('Meu texto'))` (tirar o `const` da frente se houver).
//   2. Aqui: `'Meu texto': 'My text',` em `_en` e `'Meu texto': 'Mi texto',`
//      em `_es`. Português não precisa de entrada.
//   3. Componentes centrais (RotuloBotaoUmaLinha, cabeçalhos, menu) já
//      chamam `tr` por dentro — basta pôr a frase no dicionário.
//
// LIGAR NO MaterialApp (feito em lib/main.dart):
//   locale: IdiomaService.instance.locale,
//   supportedLocales: kIdiomasSuportados,
//   localizationsDelegates: GlobalMaterialLocalizations.delegate, ...Widgets,
//   ...Cupertino; escutar `IdiomaService.instance` (setState) e chamar
//   `IdiomaService.instance.carregar()` no arranque.
//
// Arquivos autocontidos (copiar para Controle Total, MoovaUp, WisdomApp):
//   lib/l10n/idioma_service.dart · lib/l10n/traducoes.dart ·
//   lib/l10n/seletor_idioma_page.dart

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import 'idioma_service.dart';
import 'traducoes_en_gerado.dart';
import 'traducoes_es_gerado.dart';

/// Traduz [pt] para o idioma atual do app.
/// [vars]: `Map` troca `{chave}`; `List` troca `{0}`, `{1}`… (gerado pelo
/// script `scripts/l10n_envolver_textos.py` a partir de `'Olá $nome'`).
String tr(String pt, [Object? vars]) =>
    traduzirPara(IdiomaService.instance.codigo, pt, vars);

/// Mesma coisa, num idioma escolhido ('pt' | 'en' | 'es').
String traduzirPara(String codigo, String pt, [Object? vars]) {
  if (codigo != 'en' && codigo != 'es') {
    return vars == null ? pt : _trocarVars(pt, vars);
  }
  var s = switch (codigo) {
        'en' => _en[pt] ?? kTraducoesEnGeradas[pt],
        'es' => _es[pt] ?? kTraducoesEsGeradas[pt],
        _ => null,
      } ??
      (vars == null ? _porModelo(codigo, pt) : null) ??
      pt;
  return vars == null ? s : _trocarVars(s, vars);
}

/// Traduz um texto que JÁ VEM PRONTO (variável, condição, lista fixa, dado
/// do modelo): `Text(trv(rotulo))`. Sem tradução, devolve o próprio texto —
/// nome de cliente, valor e dado do usuário passam intactos.
String trv(String texto) => tr(texto);

/// Igual a [trv], para texto que pode ser nulo (`hintText`, `helperText`…).
String? trvN(String? texto) => texto == null ? null : trv(texto);

/// Data por extenso (mês/dia da semana) no idioma do app: troca o
/// `DateFormat('d \'de\' MMMM', 'pt_BR')` das telas. Em inglês some o «de».
DateFormat dataNoIdioma(String padrao) {
  final cod = IdiomaService.instance.codigo;
  final p = cod == 'en' ? padrao.replaceAll(" 'de' ", ' ') : padrao;
  return DateFormat(p, IdiomaService.instance.intlLocale);
}

/// Texto de várias linhas (notificação, mensagem montada): tenta o texto
/// inteiro (dicionário + modelo) e, se não casar, linha a linha.
/// (Várias linhas: só a chave EXATA vale para o texto inteiro — um modelo
/// «Olá, {0}» engoliria o resto da mensagem.)
String trvLinhas(String texto) {
  if (!texto.contains('\n')) return trv(texto);
  final exata = traducaoExata(IdiomaService.instance.codigo, texto);
  if (exata != null) return exata;
  return texto.split('\n').map((l) => l.trim().isEmpty ? l : trv(l)).join('\n');
}

/// Tradução da chave exata (sem modelo); null se não houver.
String? traducaoExata(String codigo, String pt) => switch (codigo) {
      'en' => _en[pt] ?? kTraducoesEnGeradas[pt],
      'es' => _es[pt] ?? kTraducoesEsGeradas[pt],
      _ => null,
    };

/// Idioma da voz (flutter_tts) conforme o idioma do app.
String vozDoIdioma() => switch (IdiomaService.instance.codigo) {
      'en' => 'en-US',
      'es' => 'es-ES',
      _ => 'pt-BR',
    };

String _trocarVars(String s, Object vars) {
  if (vars is List) {
    for (var i = 0; i < vars.length; i++) {
      s = s.replaceAll('{$i}', '${vars[i] ?? ''}');
    }
  } else if (vars is Map) {
    vars.forEach((k, v) => s = s.replaceAll('{$k}', '${v ?? ''}'));
  }
  return s;
}


// ── Textos montados («Faltam 5 dias»): casa com a chave «Faltam {0} dias». ──
final Map<String, Map<String, List<_Modelo>>> _modelos = {};
final Map<String, Map<String, String?>> _cacheModelo = {'en': {}, 'es': {}};

class _Modelo {
  _Modelo(this.chave, this.re, this.ordem);
  final String chave;
  final RegExp re;
  final List<int> ordem;
}

Map<String, List<_Modelo>> _indiceModelos(String codigo) {
  return _modelos.putIfAbsent(codigo, () {
    final idx = <String, List<_Modelo>>{};
    final fontes = codigo == 'en'
        ? [_en.keys, kTraducoesEnGeradas.keys]
        : [_es.keys, kTraducoesEsGeradas.keys];
    final ph = RegExp(r'\{(\d+)\}');
    for (final ks in fontes) {
      for (final k in ks) {
        final ms = ph.allMatches(k).toList();
        if (ms.isEmpty || ms.first.start < 3) continue;
        final buf = StringBuffer('^');
        final ordem = <int>[];
        var pos = 0;
        for (final m in ms) {
          buf.write(RegExp.escape(k.substring(pos, m.start)));
          buf.write('(.+?)');
          ordem.add(int.parse(m.group(1)!));
          pos = m.end;
        }
        buf.write(RegExp.escape(k.substring(pos)));
        buf.write(r'$');
        idx
            .putIfAbsent(k.substring(0, 3), () => [])
            .add(_Modelo(k, RegExp(buf.toString(), dotAll: true), ordem));
      }
    }
    return idx;
  });
}

String? _porModelo(String codigo, String pt) {
  if (pt.length < 4) return null;
  final cache = _cacheModelo[codigo]!;
  if (cache.containsKey(pt)) return cache[pt];
  String? achou;
  final lista = _indiceModelos(codigo)[pt.substring(0, 3)];
  if (lista != null) {
    for (final m in lista) {
      final r = m.re.firstMatch(pt);
      if (r == null) continue;
      final destino = codigo == 'en'
          ? (_en[m.chave] ?? kTraducoesEnGeradas[m.chave])
          : (_es[m.chave] ?? kTraducoesEsGeradas[m.chave]);
      if (destino == null) continue;
      var out = destino;
      for (var g = 0; g < m.ordem.length; g++) {
        final valor = r.group(g + 1) ?? '';
        // valor que também é texto do app (ex.: nome do mês) é traduzido.
        out = out.replaceAll('{${m.ordem[g]}}', traduzirPara(codigo, valor));
      }
      achou = out;
      break;
    }
  }
  if (cache.length > 4000) cache.clear();
  cache[pt] = achou;
  return achou;
}

/// Há tradução de [pt] em todos os idiomas? (usado nos testes)
bool temTraducaoCompleta(String pt) =>
    (_en.containsKey(pt) || kTraducoesEnGeradas.containsKey(pt)) &&
    (_es.containsKey(pt) || kTraducoesEsGeradas.containsKey(pt));

/// Repinta TODA a árvore depois de trocar o idioma — telas abertas que usam
/// `tr()` sem depender do `Localizations` também mudam na hora.
void repintarAppInteiro() {
  void marcar(Element e) {
    e.markNeedsBuild();
    e.visitChildren(marcar);
  }

  final raiz = WidgetsBinding.instance.rootElement;
  if (raiz != null) marcar(raiz);
}

// ───────────────────────────── English ─────────────────────────────
const Map<String, String> _en = {
  // Idioma / seletor
  'Idioma': 'Language',
  '🌐 Idioma': '🌐 Language',
  'Idioma do app': 'App language',
  'Automático (idioma do aparelho)': 'Automatic (device language)',
  'Automático': 'Automatic',
  'Português (Brasil)': 'Português (Brasil)',
  'Detectado: {idioma}': 'Detected: {idioma}',
  'Escolha o idioma de todo o app.': 'Choose the language for the whole app.',
  'O app segue o idioma do aparelho ou do navegador.':
      'The app follows the device or browser language.',
  'Idioma alterado.': 'Language changed.',
  'Algumas telas ainda aparecem em português.':
      'Some screens are still shown in Portuguese.',
  'Gravar': 'Save',

  // Botões / diálogos comuns
  'Cancelar': 'Cancel',
  'Salvar': 'Save',
  'Salvar alterações': 'Save changes',
  'Excluir': 'Delete',
  'Excluir?': 'Delete?',
  'Excluído.': 'Deleted.',
  'Desfazer': 'Undo',
  'Confirmar': 'Confirm',
  'OK': 'OK',
  'Fechar': 'Close',
  'Retornar': 'Back',
  '← Retornar': '← Back',
  'Voltar': 'Back',
  'Voltar ao início': 'Back to start',
  'Sim': 'Yes',
  'Não': 'No',
  'Editar': 'Edit',
  'Remover': 'Remove',
  'Apagar': 'Erase',
  'Limpar': 'Clear',
  'Limpar filtros': 'Clear filters',
  'Limpar data': 'Clear date',
  'Atualizar': 'Refresh',
  'Recarregar': 'Reload',
  'Tentar novamente': 'Try again',
  'Tentar de novo': 'Try again',
  'Compartilhar': 'Share',
  'Copiar': 'Copy',
  'Copiar link': 'Copy link',
  'Copiar código': 'Copy code',
  'Duplicar': 'Duplicate',
  'Enviar pelo WhatsApp': 'Send via WhatsApp',
  'Gerar PDF': 'Generate PDF',
  'Restaurar': 'Restore',
  'Vincular pessoa': 'Link person',
  'Baixar': 'Download',
  'Anexar': 'Attach',
  'Mais ações': 'More actions',
  'Ver detalhes': 'View details',
  'Ver': 'View',
  'Ver anexo': 'View attachment',
  'Ver em tela cheia': 'View full screen',
  'Tela cheia': 'Full screen',
  'Assistir vídeo': 'Watch video',
  'Selecionar': 'Select',
  'Trocar': 'Change',
  'Trocar cor': 'Change color',
  'Escolher cor no calendário': 'Choose calendar color',
  'Todos': 'All',
  'Nenhum': 'None',
  'Marcar todos': 'Select all',
  'Lista': 'List',
  'Texto': 'Text',
  'Galeria': 'Gallery',
  'Câmera': 'Camera',
  'Tirar foto': 'Take photo',
  'Remover foto': 'Remove photo',
  'Recusar': 'Decline',
  'Transferir': 'Transfer',
  'Receita': 'Income',
  'Receitas': 'Income',
  'Despesa': 'Expense',
  'Por período': 'By period',
  'Por parcelas': 'By installments',
  'Novo produto': 'New product',
  'Entrar': 'Sign in',
  'Entrando…': 'Signing in…',
  'Trocar de conta': 'Switch account',
  'Configurar': 'Set up',
  'Carregando…': 'Loading…',
  'Algo deu errado. Tente novamente.': 'Something went wrong. Please try again.',
  'Sem conexão. Tente novamente.': 'No connection. Please try again.',

  // Login
  'Bem-vindo de volta': 'Welcome back',
  'Entrar com conta existente': 'Sign in with an existing account',
  'Gestão da igreja — rápido, offline e seguro.':
      'Church management — fast, offline and secure.',
  'Entrar com e-mail e senha (opcional)': 'Sign in with email and password (optional)',
  'ou e-mail e senha': 'or email and password',
  'ou': 'or',
  'E-mail': 'Email',
  'Senha': 'Password',
  'Ex.: seu@email.com': 'E.g.: you@email.com',
  'seu@email.com': 'you@email.com',
  'Preenchido ao entrar com Google/Apple': 'Filled in when you sign in with Google/Apple',
  'Opcional se usar Google ou Apple.': 'Optional if you use Google or Apple.',
  'Use o mesmo e-mail do cadastro na igreja.':
      'Use the same email registered at your church.',
  'Lembrar neste aparelho (offline)': 'Remember on this device (offline)',
  'Lembrar usuário e senha': 'Remember username and password',
  'Esqueci a senha': 'Forgot password',
  'Continuar com Google': 'Continue with Google',
  'Conectando ao Google…': 'Connecting to Google…',
  'Continuar com Apple': 'Continue with Apple',
  'Entrar com e-mail': 'Sign in with email',
  'Digite um e-mail válido.': 'Enter a valid email.',
  'Informe e-mail e senha.': 'Enter email and password.',
  'Não há credenciais salvas neste dispositivo.':
      'There are no saved credentials on this device.',
  'Área de transferência vazia.': 'Clipboard is empty.',
  'Digite ou cole uma senha primeiro.': 'Type or paste a password first.',

  // Menu / módulos (nomes e subtítulos)
  'Painel': 'Dashboard',
  'Início': 'Home',
  'Cadastro da Igreja': 'Church profile',
  'Configurações': 'Settings',
  'Membros': 'Members',
  'Departamentos': 'Departments',
  'Visitantes': 'Visitors',
  'Cargos': 'Roles',
  'Avisos': 'Notices',
  'Eventos': 'Events',
  'Pedidos de Oração': 'Prayer Requests',
  'Agenda': 'Calendar',
  'Escala': 'Schedule',
  'Escalas': 'Schedules',
  'Cartão membro': 'Member card',
  'Cartão': 'Card',
  'Certificados': 'Certificates',
  'Cartas e transferências': 'Letters and transfers',
  'Relatórios': 'Reports',
  'Informações': 'Information',
  'Aprovações rápidas': 'Quick approvals',
  'Financeiro': 'Finance',
  'Patrimônio': 'Assets',
  'Fornecedores': 'Suppliers',
  'Yahweh Chat': 'Yahweh Chat',
  'Chat': 'Chat',
  'Utilitários': 'Utilities',
  'Auditoria': 'Audit',
  'Vendas': 'Sales',
  'Dízimos/Ofertas': 'Tithes/Offerings',
  'Dízimos/Ofertas — PIX': 'Tithes/Offerings — PIX',
  'Visão geral e atalhos da igreja': 'Church overview and shortcuts',
  'Logo, endereço e dados oficiais': 'Logo, address and official data',
  'Conta, notificações e preferências': 'Account, notifications and preferences',
  'Cadastro, fotos e carteirinha': 'Records, photos and ID card',
  'Ministérios e equipes de serviço': 'Ministries and service teams',
  'Primeira visita e acompanhamento': 'First visit and follow-up',
  'Funções e liderança ministerial': 'Positions and ministry leadership',
  'Mural e comunicados oficiais': 'Bulletin board and official notices',
  'Cultos, programação e feed': 'Services, schedule and feed',
  'Pedidos e acompanhamento pastoral': 'Requests and pastoral care',
  'Calendário e cultos fixos': 'Calendar and regular services',
  'Escalas da igreja e seus compromissos': 'Church schedules and your duties',
  'Carteirinha digital do membro': 'Digital member ID card',
  'Emissão e histórico de certificados': 'Certificate issuing and history',
  'Cartas oficiais e mudança de igreja': 'Official letters and church transfer',
  'Indicadores e exportações': 'Indicators and exports',
  'Ajuda, versão e atualizações do app': 'Help, version and app updates',
  'Membros pendentes de aprovação': 'Members pending approval',
  'Entradas, saídas e saldo': 'Income, expenses and balance',
  'Bens e inventário da igreja': 'Church property and inventory',
  'Cadastro e compromissos': 'Records and commitments',
  'Mensagens e grupos por departamento': 'Messages and groups by department',
  'PDF, fotos e compressão — 100% local': 'PDF, photos and compression — 100% local',
  'Acessos, uso e histórico de alterações': 'Access, usage and change history',
  'Produtos, clientes, balcão e pedidos': 'Products, customers, counter and orders',
  'PIX na conta da igreja': 'PIX to the church account',
  'Menu': 'Menu',
  'Sair': 'Sign out',

  // Configurações
  'Conta, notificações, acesso e preferências':
      'Account, notifications, access and preferences',
  'Notificações': 'Notifications',
  'Acesso ao app': 'App access',
  'Conta': 'Account',
  'Conta Google / e-mail': 'Google account / email',
  'Estado e licença da igreja': 'Church status and license',
  'Aparência': 'Appearance',
  'Rodapé e tela principal': 'Footer and home screen',
  'Desempenho do app': 'App performance',
  'Notificações e acesso': 'Notifications and access',
  'Legal e versão': 'Legal and version',
  'Backup': 'Backup',
  'Dicas, sugestões e críticas': 'Tips, suggestions and feedback',
  'Atualizar na Google Play': 'Update on Google Play',
  'Atualizar no iPhone (TestFlight)': 'Update on iPhone (TestFlight)',
  'Quem está ligado neste aparelho': 'Who is signed in on this device',
  'Não foi possível carregar os dados da igreja':
      'Could not load the church data',
  'Modo escuro ativado em todo o app.': 'Dark mode enabled for the whole app.',
  'Aparência do app': 'App appearance',
  'Escolha entre modo claro e modo escuro. Vale para todos os módulos, gráficos e prévias neste aparelho.':
      'Choose light or dark mode. Applies to all modules, charts and previews on this device.',
  'Modo claro': 'Light mode',
  'Modo escuro': 'Dark mode',
  'Modo claro ativado em todo o app.': 'Light mode enabled for the whole app.',

  // Painel
  'Aniversariantes': 'Birthdays',
  'Líderes de departamento': 'Department leaders',
  'Corpo administrativo': 'Administrative board',
  'Homens': 'Men',
  'Mulheres': 'Women',
  'Crianças': 'Children',
  'Jovens': 'Youth',
  'Por gênero': 'By gender',
  'Por faixa etária': 'By age group',
  'Crescimento de Membros': 'Member Growth',
  'Total acumulado nos últimos 12 meses': 'Cumulative total over the last 12 months',
  'Fluxo Financeiro': 'Cash Flow',
  'Tarefas Pendentes': 'Pending Tasks',
  'Visitantes aguardando contato': 'Visitors awaiting contact',
  'Pedidos de oração ativos': 'Active prayer requests',
  'Eventos em destaque': 'Featured events',
  'Próximos dias (agenda + cultos)': 'Next days (calendar + services)',
  'Não foi possível carregar estatísticas.': 'Could not load statistics.',
  'Parabenizar no WhatsApp': 'Congratulate on WhatsApp',

  // Raio ⚡
  'Bom dia': 'Good morning',
  'Boa tarde': 'Good afternoon',
  'Boa noite': 'Good evening',
  '👋 {saudacao} Eu sou o Raio ⚡, seu Assessor Digital.\n'
          'Como posso ajudar? Escreva ou mande um print ou foto 📷 — '
          'ou toque num assunto 👇':
      '👋 {saudacao} I am Raio ⚡, your Digital Assistant.\n'
          'How can I help? Type or send a screenshot or photo 📷 — '
          'or tap a topic 👇',
  'Você está em «{modulo}». Veja como usar:':
      'You are in «{modulo}». Here is how to use it:',
  'Com Raio, seu Assessor Digital': 'With Raio, your Digital Assistant',
  // Erros técnicos → mensagem amigável (erro_amigavel.dart)
  'Algo deu errado. Tente de novo.': 'Something went wrong. Please try again.',
  'Arquivo grande demais.': 'File is too large.',
  'Dados inválidos. Confira e tente de novo.': 'Invalid data. Check it and try again.',
  'Demorou demais para responder. Tente de novo.': 'It took too long to respond. Please try again.',
  'E-mail ou senha incorretos.': 'Incorrect e-mail or password.',
  'Já existe um registro igual.': 'An identical record already exists.',
  'Muitas tentativas. Aguarde um pouco e tente de novo.': 'Too many attempts. Wait a moment and try again.',
  'Não encontrado.': 'Not found.',
  'Sem conexão com a internet. Confira a rede e tente de novo.': 'No internet connection. Check your network and try again.',
  'Sem permissão para esta ação.': 'You don\'t have permission for this action.',
  'Senha fraca: use pelo menos 6 caracteres.': 'Weak password: use at least 6 characters.',
  'Sua sessão expirou. Entre de novo.': 'Your session has expired. Please sign in again.',
  'E-mail inválido.': 'Invalid e-mail.',
  'Operação cancelada.': 'Operation canceled.',
  // Renovação do plano (18/12/2026)
  'Renovar agora': 'Renew now',
  '💎 Consulte nossos preços': '💎 See our prices',
  'Site oficial: {0}': 'Official website: {0}',
  'Enviamos as informações de renovação para o seu e-mail.': 'We sent the renewal information to your email.',
  'Período de carência (3 dias). Enviamos as informações de renovação para o seu e-mail.': 'Grace period (3 days). We sent the renewal information to your email.',
  'Modo somente visualização. Enviamos as informações de renovação para o seu e-mail.': 'View-only mode. We sent the renewal information to your email.',
  'Seu plano está perto do vencimento. Enviamos as informações de renovação para o seu e-mail.': 'Your plan is about to expire. We sent the renewal information to your email.',
  'Seu acesso está bloqueado porque o plano venceu e a carência de 3 dias terminou.': 'Your access is blocked because the plan expired and the 3-day grace period has ended.',
  'Este link de renovação expirou ou já foi usado. Entre com o seu login para continuar.': 'This renewal link has expired or was already used. Sign in to continue.',
  'Abrindo a renovação do seu plano…': 'Opening your plan renewal…',
  'A renovação é feita pelo titular da conta.': 'Renewal is done by the account holder.',
  'Cadastre um e-mail na sua conta para receber as informações de renovação.': 'Add an email to your account to receive the renewal information.',
  'Não foi possível enviar agora. Tentaremos de novo na próxima vez que você abrir esta tela.': 'Could not send it now. We will try again the next time you open this screen.',
  'Este recurso faz parte do plano Premium. Enviamos as informações de renovação para o seu e-mail.': 'This feature is part of the Premium plan. We sent the renewal information to your email.',
  'Sua licença está vencida. Você pode visualizar os módulos, mas não pode lançar, editar ou remover dados.\n\nEnviamos as informações de renovação para o seu e-mail.': 'Your license has expired. You can view the modules, but you cannot add, edit or remove data.\n\nWe sent the renewal information to your email.',
  'Renovação do plano': 'Plan renewal',
};

// ───────────────────────────── Español ─────────────────────────────
const Map<String, String> _es = {
  // Idioma / seletor
  'Idioma': 'Idioma',
  '🌐 Idioma': '🌐 Idioma',
  'Idioma do app': 'Idioma de la app',
  'Automático (idioma do aparelho)': 'Automático (idioma del dispositivo)',
  'Automático': 'Automático',
  'Português (Brasil)': 'Português (Brasil)',
  'Detectado: {idioma}': 'Detectado: {idioma}',
  'Escolha o idioma de todo o app.': 'Elige el idioma de toda la app.',
  'O app segue o idioma do aparelho ou do navegador.':
      'La app sigue el idioma del dispositivo o del navegador.',
  'Idioma alterado.': 'Idioma cambiado.',
  'Algumas telas ainda aparecem em português.':
      'Algunas pantallas aún aparecen en portugués.',
  'Gravar': 'Guardar',

  // Botões / diálogos comuns
  'Cancelar': 'Cancelar',
  'Salvar': 'Guardar',
  'Salvar alterações': 'Guardar cambios',
  'Excluir': 'Eliminar',
  'Excluir?': '¿Eliminar?',
  'Excluído.': 'Eliminado.',
  'Desfazer': 'Deshacer',
  'Confirmar': 'Confirmar',
  'OK': 'OK',
  'Fechar': 'Cerrar',
  'Retornar': 'Volver',
  '← Retornar': '← Volver',
  'Voltar': 'Volver',
  'Voltar ao início': 'Volver al inicio',
  'Sim': 'Sí',
  'Não': 'No',
  'Editar': 'Editar',
  'Remover': 'Quitar',
  'Apagar': 'Borrar',
  'Limpar': 'Limpiar',
  'Limpar filtros': 'Limpiar filtros',
  'Limpar data': 'Limpiar fecha',
  'Atualizar': 'Actualizar',
  'Recarregar': 'Recargar',
  'Tentar novamente': 'Intentar de nuevo',
  'Tentar de novo': 'Intentar de nuevo',
  'Compartilhar': 'Compartir',
  'Copiar': 'Copiar',
  'Copiar link': 'Copiar enlace',
  'Copiar código': 'Copiar código',
  'Duplicar': 'Duplicar',
  'Enviar pelo WhatsApp': 'Enviar por WhatsApp',
  'Gerar PDF': 'Generar PDF',
  'Restaurar': 'Restaurar',
  'Vincular pessoa': 'Vincular persona',
  'Baixar': 'Descargar',
  'Anexar': 'Adjuntar',
  'Mais ações': 'Más acciones',
  'Ver detalhes': 'Ver detalles',
  'Ver': 'Ver',
  'Ver anexo': 'Ver adjunto',
  'Ver em tela cheia': 'Ver en pantalla completa',
  'Tela cheia': 'Pantalla completa',
  'Assistir vídeo': 'Ver video',
  'Selecionar': 'Seleccionar',
  'Trocar': 'Cambiar',
  'Trocar cor': 'Cambiar color',
  'Escolher cor no calendário': 'Elegir color en el calendario',
  'Todos': 'Todos',
  'Nenhum': 'Ninguno',
  'Marcar todos': 'Marcar todos',
  'Lista': 'Lista',
  'Texto': 'Texto',
  'Galeria': 'Galería',
  'Câmera': 'Cámara',
  'Tirar foto': 'Tomar foto',
  'Remover foto': 'Quitar foto',
  'Recusar': 'Rechazar',
  'Transferir': 'Transferir',
  'Receita': 'Ingreso',
  'Receitas': 'Ingresos',
  'Despesa': 'Gasto',
  'Por período': 'Por período',
  'Por parcelas': 'En cuotas',
  'Novo produto': 'Nuevo producto',
  'Entrar': 'Entrar',
  'Entrando…': 'Entrando…',
  'Trocar de conta': 'Cambiar de cuenta',
  'Configurar': 'Configurar',
  'Carregando…': 'Cargando…',
  'Algo deu errado. Tente novamente.': 'Algo salió mal. Inténtalo de nuevo.',
  'Sem conexão. Tente novamente.': 'Sin conexión. Inténtalo de nuevo.',

  // Login
  'Bem-vindo de volta': 'Bienvenido de nuevo',
  'Entrar com conta existente': 'Entrar con una cuenta existente',
  'Gestão da igreja — rápido, offline e seguro.':
      'Gestión de la iglesia — rápida, sin conexión y segura.',
  'Entrar com e-mail e senha (opcional)':
      'Entrar con correo y contraseña (opcional)',
  'ou e-mail e senha': 'o correo y contraseña',
  'ou': 'o',
  'E-mail': 'Correo',
  'Senha': 'Contraseña',
  'Ex.: seu@email.com': 'Ej.: tu@email.com',
  'seu@email.com': 'tu@email.com',
  'Preenchido ao entrar com Google/Apple':
      'Se completa al entrar con Google/Apple',
  'Opcional se usar Google ou Apple.': 'Opcional si usas Google o Apple.',
  'Use o mesmo e-mail do cadastro na igreja.':
      'Usa el mismo correo registrado en tu iglesia.',
  'Lembrar neste aparelho (offline)': 'Recordar en este dispositivo (sin conexión)',
  'Lembrar usuário e senha': 'Recordar usuario y contraseña',
  'Esqueci a senha': 'Olvidé la contraseña',
  'Continuar com Google': 'Continuar con Google',
  'Conectando ao Google…': 'Conectando con Google…',
  'Continuar com Apple': 'Continuar con Apple',
  'Entrar com e-mail': 'Entrar con correo',
  'Digite um e-mail válido.': 'Escribe un correo válido.',
  'Informe e-mail e senha.': 'Indica correo y contraseña.',
  'Não há credenciais salvas neste dispositivo.':
      'No hay credenciales guardadas en este dispositivo.',
  'Área de transferência vazia.': 'El portapapeles está vacío.',
  'Digite ou cole uma senha primeiro.': 'Escribe o pega una contraseña primero.',

  // Menu / módulos
  'Painel': 'Panel',
  'Início': 'Inicio',
  'Cadastro da Igreja': 'Datos de la Iglesia',
  'Configurações': 'Configuración',
  'Membros': 'Miembros',
  'Departamentos': 'Departamentos',
  'Visitantes': 'Visitantes',
  'Cargos': 'Cargos',
  'Avisos': 'Avisos',
  'Eventos': 'Eventos',
  'Pedidos de Oração': 'Peticiones de Oración',
  'Agenda': 'Agenda',
  'Escala': 'Turnos',
  'Escalas': 'Turnos',
  'Cartão membro': 'Carné de miembro',
  'Cartão': 'Carné',
  'Certificados': 'Certificados',
  'Cartas e transferências': 'Cartas y traslados',
  'Relatórios': 'Informes',
  'Informações': 'Información',
  'Aprovações rápidas': 'Aprobaciones rápidas',
  'Financeiro': 'Finanzas',
  'Patrimônio': 'Patrimonio',
  'Fornecedores': 'Proveedores',
  'Yahweh Chat': 'Yahweh Chat',
  'Chat': 'Chat',
  'Utilitários': 'Utilidades',
  'Auditoria': 'Auditoría',
  'Vendas': 'Ventas',
  'Dízimos/Ofertas': 'Diezmos/Ofrendas',
  'Dízimos/Ofertas — PIX': 'Diezmos/Ofrendas — PIX',
  'Visão geral e atalhos da igreja': 'Resumen y accesos de la iglesia',
  'Logo, endereço e dados oficiais': 'Logo, dirección y datos oficiales',
  'Conta, notificações e preferências': 'Cuenta, notificaciones y preferencias',
  'Cadastro, fotos e carteirinha': 'Registro, fotos y carné',
  'Ministérios e equipes de serviço': 'Ministerios y equipos de servicio',
  'Primeira visita e acompanhamento': 'Primera visita y seguimiento',
  'Funções e liderança ministerial': 'Funciones y liderazgo ministerial',
  'Mural e comunicados oficiais': 'Mural y comunicados oficiales',
  'Cultos, programação e feed': 'Cultos, programación y feed',
  'Pedidos e acompanhamento pastoral': 'Peticiones y acompañamiento pastoral',
  'Calendário e cultos fixos': 'Calendario y cultos fijos',
  'Escalas da igreja e seus compromissos': 'Turnos de la iglesia y tus compromisos',
  'Carteirinha digital do membro': 'Carné digital del miembro',
  'Emissão e histórico de certificados': 'Emisión e historial de certificados',
  'Cartas oficiais e mudança de igreja': 'Cartas oficiales y cambio de iglesia',
  'Indicadores e exportações': 'Indicadores y exportaciones',
  'Ajuda, versão e atualizações do app': 'Ayuda, versión y actualizaciones de la app',
  'Membros pendentes de aprovação': 'Miembros pendientes de aprobación',
  'Entradas, saídas e saldo': 'Ingresos, gastos y saldo',
  'Bens e inventário da igreja': 'Bienes e inventario de la iglesia',
  'Cadastro e compromissos': 'Registro y compromisos',
  'Mensagens e grupos por departamento': 'Mensajes y grupos por departamento',
  'PDF, fotos e compressão — 100% local': 'PDF, fotos y compresión — 100% local',
  'Acessos, uso e histórico de alterações': 'Accesos, uso e historial de cambios',
  'Produtos, clientes, balcão e pedidos': 'Productos, clientes, mostrador y pedidos',
  'PIX na conta da igreja': 'PIX en la cuenta de la iglesia',
  'Menu': 'Menú',
  'Sair': 'Salir',

  // Configurações
  'Conta, notificações, acesso e preferências':
      'Cuenta, notificaciones, acceso y preferencias',
  'Notificações': 'Notificaciones',
  'Acesso ao app': 'Acceso a la app',
  'Conta': 'Cuenta',
  'Conta Google / e-mail': 'Cuenta Google / correo',
  'Estado e licença da igreja': 'Estado y licencia de la iglesia',
  'Aparência': 'Apariencia',
  'Rodapé e tela principal': 'Barra inferior y pantalla principal',
  'Desempenho do app': 'Rendimiento de la app',
  'Notificações e acesso': 'Notificaciones y acceso',
  'Legal e versão': 'Legal y versión',
  'Backup': 'Copia de seguridad',
  'Dicas, sugestões e críticas': 'Consejos, sugerencias y críticas',
  'Atualizar na Google Play': 'Actualizar en Google Play',
  'Atualizar no iPhone (TestFlight)': 'Actualizar en iPhone (TestFlight)',
  'Quem está ligado neste aparelho': 'Quién está conectado en este dispositivo',
  'Não foi possível carregar os dados da igreja':
      'No se pudieron cargar los datos de la iglesia',
  'Modo escuro ativado em todo o app.': 'Modo oscuro activado en toda la app.',
  'Aparência do app': 'Apariencia de la app',
  'Escolha entre modo claro e modo escuro. Vale para todos os módulos, gráficos e prévias neste aparelho.':
      'Elige modo claro u oscuro. Vale para todos los módulos, gráficos y vistas previas en este dispositivo.',
  'Modo claro': 'Modo claro',
  'Modo escuro': 'Modo oscuro',
  'Modo claro ativado em todo o app.': 'Modo claro activado en toda la app.',

  // Painel
  'Aniversariantes': 'Cumpleaños',
  'Líderes de departamento': 'Líderes de departamento',
  'Corpo administrativo': 'Cuerpo administrativo',
  'Homens': 'Hombres',
  'Mulheres': 'Mujeres',
  'Crianças': 'Niños',
  'Jovens': 'Jóvenes',
  'Por gênero': 'Por género',
  'Por faixa etária': 'Por grupo de edad',
  'Crescimento de Membros': 'Crecimiento de Miembros',
  'Total acumulado nos últimos 12 meses': 'Total acumulado en los últimos 12 meses',
  'Fluxo Financeiro': 'Flujo Financiero',
  'Tarefas Pendentes': 'Tareas Pendientes',
  'Visitantes aguardando contato': 'Visitantes esperando contacto',
  'Pedidos de oração ativos': 'Peticiones de oración activas',
  'Eventos em destaque': 'Eventos destacados',
  'Próximos dias (agenda + cultos)': 'Próximos días (agenda + cultos)',
  'Não foi possível carregar estatísticas.': 'No se pudieron cargar las estadísticas.',
  'Parabenizar no WhatsApp': 'Felicitar por WhatsApp',

  // Raio ⚡
  'Bom dia': 'Buenos días',
  'Boa tarde': 'Buenas tardes',
  'Boa noite': 'Buenas noches',
  '👋 {saudacao} Eu sou o Raio ⚡, seu Assessor Digital.\n'
          'Como posso ajudar? Escreva ou mande um print ou foto 📷 — '
          'ou toque num assunto 👇':
      '👋 {saudacao} Soy Raio ⚡, tu Asistente Digital.\n'
          '¿Cómo puedo ayudarte? Escribe o envía una captura o foto 📷 — '
          'o toca un tema 👇',
  'Você está em «{modulo}». Veja como usar:':
      'Estás en «{modulo}». Mira cómo usarlo:',
  'Com Raio, seu Assessor Digital': 'Con Raio, tu Asistente Digital',
  // Erros técnicos → mensagem amigável (erro_amigavel.dart)
  'Algo deu errado. Tente de novo.': 'Algo salió mal. Inténtalo de nuevo.',
  'Arquivo grande demais.': 'El archivo es demasiado grande.',
  'Dados inválidos. Confira e tente de novo.': 'Datos no válidos. Revísalos e inténtalo de nuevo.',
  'Demorou demais para responder. Tente de novo.': 'Tardó demasiado en responder. Inténtalo de nuevo.',
  'E-mail ou senha incorretos.': 'Correo o contraseña incorrectos.',
  'Já existe um registro igual.': 'Ya existe un registro igual.',
  'Muitas tentativas. Aguarde um pouco e tente de novo.': 'Demasiados intentos. Espera un poco e inténtalo de nuevo.',
  'Não encontrado.': 'No encontrado.',
  'Sem conexão com a internet. Confira a rede e tente de novo.': 'Sin conexión a internet. Revisa la red e inténtalo de nuevo.',
  'Sem permissão para esta ação.': 'No tienes permiso para esta acción.',
  'Senha fraca: use pelo menos 6 caracteres.': 'Contraseña débil: usa al menos 6 caracteres.',
  'Sua sessão expirou. Entre de novo.': 'Tu sesión expiró. Inicia sesión de nuevo.',
  'E-mail inválido.': 'Correo no válido.',
  'Operação cancelada.': 'Operación cancelada.',
  // Renovação do plano (18/12/2026)
  'Renovar agora': 'Renovar ahora',
  '💎 Consulte nossos preços': '💎 Consulta nuestros precios',
  'Site oficial: {0}': 'Sitio oficial: {0}',
  'Enviamos as informações de renovação para o seu e-mail.': 'Enviamos la información de renovación a tu correo electrónico.',
  'Período de carência (3 dias). Enviamos as informações de renovação para o seu e-mail.': 'Período de gracia (3 días). Enviamos la información de renovación a tu correo electrónico.',
  'Modo somente visualização. Enviamos as informações de renovação para o seu e-mail.': 'Modo solo lectura. Enviamos la información de renovación a tu correo electrónico.',
  'Seu plano está perto do vencimento. Enviamos as informações de renovação para o seu e-mail.': 'Tu plan está por vencer. Enviamos la información de renovación a tu correo electrónico.',
  'Seu acesso está bloqueado porque o plano venceu e a carência de 3 dias terminou.': 'Tu acceso está bloqueado porque el plan venció y terminó el período de gracia de 3 días.',
  'Este link de renovação expirou ou já foi usado. Entre com o seu login para continuar.': 'Este enlace de renovación expiró o ya fue usado. Inicia sesión para continuar.',
  'Abrindo a renovação do seu plano…': 'Abriendo la renovación de tu plan…',
  'A renovação é feita pelo titular da conta.': 'La renovación la hace el titular de la cuenta.',
  'Cadastre um e-mail na sua conta para receber as informações de renovação.': 'Registra un correo electrónico en tu cuenta para recibir la información de renovación.',
  'Não foi possível enviar agora. Tentaremos de novo na próxima vez que você abrir esta tela.': 'No fue posible enviarlo ahora. Lo intentaremos de nuevo la próxima vez que abras esta pantalla.',
  'Este recurso faz parte do plano Premium. Enviamos as informações de renovação para o seu e-mail.': 'Este recurso es parte del plan Premium. Enviamos la información de renovación a tu correo electrónico.',
  'Sua licença está vencida. Você pode visualizar os módulos, mas não pode lançar, editar ou remover dados.\n\nEnviamos as informações de renovação para o seu e-mail.': 'Tu licencia está vencida. Puedes ver los módulos, pero no puedes registrar, editar ni eliminar datos.\n\nEnviamos la información de renovación a tu correo electrónico.',
  'Renovação do plano': 'Renovación del plan',
};
