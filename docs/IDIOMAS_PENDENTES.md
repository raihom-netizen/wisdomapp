# Idiomas do WisdomApp (pt-BR · English · Español) — como funciona e o que falta

Branch `wis/idiomas` (17/12/2026). Copiado do Gestão YAHWEH (branch `gy/idiomas`, mesmo código em `lib/l10n/`).
Pedido do dono: o app aparece no idioma da pessoa e pode ser escolhido em Configurações; ao trocar, as telas
mudam na hora, sem reiniciar.

## Regra (decisão do dono, 17/12/2026 — igual em todos os projetos)

- **Padrão: Português (Brasil).**
- Automático: idioma do aparelho/navegador `es*` → Español · `en*` → English · `pt*`, **qualquer outro ou
  nenhum** → Português (Brasil). Vale a 1.ª língua da lista do aparelho que o app conhece.
- **Opção marcada sem escolha gravada:** no Brasil (aparelho `pt*` ou região `BR`) vem marcado
  «Português (Brasil)»; fora do Brasil vem marcado «Automático».
- Configurações › **1.º cartão «🌐 Idioma»** (todos os perfis, acima do cartão do usuário) → tela cheia com
  Automático (mostra o idioma detectado) · Português (Brasil) · English · Español; embaixo Cancelar (vermelho)
  · Gravar (verde). Topo azul-marinho, filete dourado, «← Retornar».
- Preferência em SharedPreferences `app_idioma` = `auto` | `pt_BR` | `en` | `es` (fica no aparelho).
- Moeda continua R$; PDFs, push e e-mails saem no idioma do usuário (fases 2–4).

Testes: `test/idioma_seletor_360_test.dart` (regra automática, padrão marcado no Brasil/fora, `tr`, módulos e
boas-vindas do Raio em en/es, seletor e cartão a 360 px em en/es/pt sem estouro, troca ao vivo e gravação) —
11 testes, todos passando.

## Arquivos

| Arquivo | O quê |
|---|---|
| `lib/l10n/idioma_service.dart` | preferência, regra automática, `locale` do MaterialApp, padrão Brasil |
| `lib/l10n/traducoes.dart` | `tr('texto em pt', vars)`, dicionário manual (en/es), `repintarAppInteiro()` |
| `lib/l10n/traducoes_{en,es}_gerado.dart` | ~5.250 traduções (mapa `const`, busca O(1), sem rede) |
| `lib/l10n/seletor_idioma_page.dart` | cartão das Configurações + tela do seletor |
| `scripts/l10n_envolver_textos.py` | envolve os textos com `tr(...)`, lista as chaves e gera os mapas |
| `scripts/l10n_corrigir_const.py` | tira `const` que sobrou (lê `dart analyze --format=machine`) |
| `scripts/l10n/{en,es}/lote_*.json` | traduções reaproveitadas do Gestão YAHWEH |
| `scripts/l10n/{en,es}/wis_*.json` | traduções novas do WisdomApp (`wis_manual.json` = rótulos de menu/rodapé/Raio) |

Ligação: `lib/main.dart` (`locale: IdiomaService.instance.locale`, `supportedLocales: kIdiomasSuportados`,
listener do serviço + `didChangeLocales`), `lib/screens/settings_screen.dart` (cartão). Traduzem por dentro:
`ModernModuleUI` (appBar, sectionTitle, infoBanner, títulos), `RotuloBotaoUmaLinha`, `AcaoCard` (dica, menu,
`confirmarExclusaoPadrao`), menu lateral, rodapé de módulos, título do módulo no topo e o Raio (saudação,
boas-vindas, «quem é você», botões de sugestão — o texto enviado ao Raio continua em pt, que é o que o
entendimento dele lê).

Diferenças do script em relação ao GY: preserva CRLF/LF de cada arquivo; junta literais adjacentes
(`tr('a' 'b')`) numa chave só ao listar (no GY só o 1.º pedaço era listado — ~180 textos longos ficavam sem
tradução; vale corrigir lá também); o `gerar` só põe no mapa as chaves que existem no app.

## Como adicionar / traduzir textos novos

1. Na tela: `Text(tr('Meu texto'))` (tirar o `const`). Com variável: `tr('Olá, {0}!', [nome])`.
2. Tradução rápida à mão: `_en`/`_es` de `lib/l10n/traducoes.dart` (vence o gerado) ou `scripts/l10n/*/wis_manual.json`.
3. Em lote (na raiz do projeto):
   ```
   python scripts/l10n_envolver_textos.py envolver lib/screens/minha_tela.dart
   python scripts/l10n_envolver_textos.py envolver2 lib/screens/minha_tela.dart
   dart analyze lib --format=machine > an.txt ; python scripts/l10n_corrigir_const.py an.txt
   python scripts/l10n_envolver_textos.py chaves lib     # lista o que tem tr()
   # traduzir as chaves novas em scripts/l10n/en/wis_NN.json e scripts/l10n/es/wis_NN.json
   python scripts/l10n_envolver_textos.py gerar          # remonta os mapas
   ```
   Texto sem tradução aparece em português (nunca quebra a tela). Atenção: arquivo com BOM e só um import
   recebe o import ANTES do BOM — mover para depois (aconteceu em 2 arquivos de `lib/modules`).

### ⭐ Regra do dono — `lib/l10n/` é a CENTRAL DE TRADUÇÃO (17/12/2026, todos os projetos)

Todo campo, botão, título, aviso, diálogo ou SnackBar **NOVO** (fora do painel admin/master) nasce com
`tr('…')` **e com as traduções en e es no MESMO commit** (em `scripts/l10n/{en,es}/wis_*.json` + `gerar`, ou
em `_en`/`_es` de `traducoes.dart`). Nunca deixar «para depois».

Conferência antes de cada commit (na raiz do projeto):
```
python scripts/l10n_envolver_textos.py conferir lib     # chave tr() sem en/es -> scripts/l10n/faltando.json (sai 1 se faltar)
python scripts/l10n_envolver_textos.py extrair lib/screens/minha_tela.dart   # textos em pt AINDA sem tr() -> scripts/l10n/chaves_novas.json
```
(`extrair` lista os `Text('…')`/`label:`/`title:`… com literal em português que ainda não passam por `tr()`.)

## Fase 2 — idioma TOTAL (dono, 17/12/2026: «ao trocar o idioma, o app inteiro muda»)

Modelo do Controle Total (trv nos pontos de exibição + dicionário de todos os literais + casamento por modelo +
tradução no servidor), adaptado ao WisdomApp (app na raiz, pacote `controle_total_premium`):

- **`trv(texto)`** (`lib/l10n/traducoes.dart`): traduz o texto que chega PRONTO à tela (variável, condição,
  lista const, `pw.Text` de PDF). Sem tradução devolve o próprio texto — nome, valor e dado do usuário passam
  intactos. **Casamento por modelo** (`_porModelo`): «Faltam 5 dias» casa com a chave «Faltam {0} dias».
- **`scripts/l10n_trv_pontos.py`**: `envolver lib` pôs **~2.640 `trv(...)`** em 289 arquivos (Text, pw.Text,
  label/title/subtitle/hint… de widgets de tela); `reverter` tirou 61 que davam erro de tipo/const. Pula
  `l10n`, admin, `services/`, `models/`, `data/` (gravam no Firestore/banco/agenda externa), Open Finance e
  parser de banco — só os PDFs listados em `INCLUIR` entram.
- **Dicionário**: todos os literais em português de `lib/` (fora admin/l10n/palavras-chave de busca/regex de
  intenção/padrões de banco) que faltavam: **4.496 textos novos** traduzidos (`scripts/l10n/{en,es}/wis_lote_10..17.json`;
  o 15 = textos longos escritos em pedaços `'a ' 'b'`, que viram UMA chave; o 17 = frases com «;» que o filtro
  tinha descartado), placeholders conferidos (0 divergências). Mapas gerados: **9.394 textos en e 9.394 es**
  (antes 5.260). O `gerar` agora aceita também os textos em pedaços (`'a' 'b'` e `'a' + 'b'`).
- Scripts de medida (copiados do CT): `scripts/l10n_medir_faltantes.py <saida>`,
  `l10n_filtrar_faltantes.py <entrada> <saida>`, `l10n_textos_juntos.py <saida>`. O que sobra fora do dicionário
  são palavras-chave de busca de emoji (`commitment_symbols.dart`), regex de intenção do Raio e padrões de banco.
- **PDFs** (relatório, super extrato, certificado de curso, 52 semanas, acessos aos cursos) agora saem no
  idioma do app (os `pw.Text` passam por `trv`).
- **Datas por extenso**: `dataNoIdioma('d \'de\' MMMM')` no lugar de `DateFormat(…, 'pt_BR')` com mês/dia da
  semana (68 trocas em 25 arquivos de tela/PDF; em inglês some o «de»). Datas numéricas e moeda R$ continuam.
- **Idioma no perfil**: `lib/l10n/idioma_perfil_sync.dart` (chamado no `main.dart` junto do `carregar()`) grava
  `users/{uid}.idioma` = `pt|en|es`. As regras do Firestore já deixam o dono gravar (não é campo protegido).
- **Raio ⚡ no servidor** (`functions/idioma_bot.js`): o app manda `idioma` nas callables; `wisdomAssessorIa`
  responde no idioma (linha no sistema da IA); `wisdomAssessorDados` passa a frase en/es para português antes de
  detectar a ação e devolve o cartão traduzido (título, linhas, seções, dicas, botões) com a IA gratuita do
  rodízio + cache. Falhou a IA → vai em português. O WisdomApp **não tem bot do Telegram**.
- **Voz**: o app não tem fala sintetizada (sem `flutter_tts`); o **ditado** (`ctSpeechToTextForSmartInput`)
  passa a reconhecer em `en-US`/`es-ES` conforme o idioma (`vozDoIdioma()`).
- **Site** (`web/termos.html`, `privacidade.html`, `suporte.html`): `web/assets/idioma_paginas.js` escolhe o idioma
  por `?lang=`, pela escolha feita no app (localStorage `flutter.app_idioma`) ou pelo navegador e troca os textos.
  A landing de divulgação é Flutter (`landing_defaults.dart`) e entra pelo `trv`.
- Testes: `test/idioma_tela_en_test.dart` (Termos e Privacidade em en/es sem português visível + `trv`/voz) e
  `test/flutter_test_config.dart` (fixa pt-BR nos testes — o ambiente de teste é en_US).

## Fase 3 — o que faltava (dono, 17/12/2026: «faça agora» + «push em inglês, espanhol e também o widget»)

- **Raio entende frases em inglês/espanhol:** antes do entendimento local (`raio_intencao.dart`, por palavras em
  pt), o app passa a frase para português pela function (`wisdomAssessorDados` com `acao: 'traduzir'`, IA gratuita
  + cache). A IA continua recebendo a frase original e responde no idioma escolhido.
- **Conteúdo do admin/Firestore** (dicas, cursos, avisos/novidades, página de divulgação, planos, canais, avisos do
  Raio): `trc(texto)` (`lib/l10n/traducao_conteudo.dart`) = dicionário do app → cache do aparelho → function
  `wisdomTraduzirConteudo` (`functions/traduzir_conteudo.js`, IA gratuita + cache permanente em
  `traducoes_conteudo/` — sem regra, só o servidor lê/grava); a tela repinta quando chega. ~270 pontos trocados de
  `trv` para `trc` + textos da divulgação que estavam sem tradução. **Nunca usar `trc` em dado do usuário.**
  Corrigidos os casos que não casavam (texto em MAIÚSCULAS antes de traduzir, descrição dividida em pedaços,
  título com «—» na frente).
- **Datas fixas**: a única `static final` com data por extenso virou getter (muda na hora).
- **Push no idioma** (`functions/push_idioma.js`): lembretes da agenda/financeiro, resumo diário, notificações do
  usuário (`users/{uid}/notifications`) — troca só os PEDAÇOS FIXOS dos modelos pelo idioma de `users/{uid}.idioma`
  (dado do usuário intacto, nada vai para IA). Aviso do admin para todos e push de dica financeira: texto traduzido
  uma vez por idioma (IA + cache) e enviado em lotes por idioma.
- **Widget da tela inicial**: o Flutter monta os textos (dias, meses, «Sem compromissos…», «Toque para abrir…») no
  idioma e manda `lang`/`txt` no payload; a virada do dia no nativo (Android `WidgetPayloadRollover.kt`, iOS
  `WisdomappWidget.swift`) usa esses textos. Rótulos fixos dos layouts Android em `strings.xml` com `values-en` e
  `values-es` (seguem o idioma do aparelho). **Kotlin e Swift não foram compilados aqui** — conferir no build do AAB/iOS.
- **Painel admin**: continua em português (decisão do dono).

## Fase 5 — «tudo 100%» (dono, 18/12/2026)

| Área (fora do painel admin/master) | Antes | Depois |
|---|---|---|
| Telas — pontos de exibição sem `trv` (medido com `l10n_trv_pontos.py` em cópia) | 135 | 11* |
| Avisos e diálogos (sheets/dialogs) | 14 | 1* |
| Raio (lib/assessor) | 6 | 0 |
| PDFs e relatórios | 7 | 0 |
| Serviços | 1 | 0 |
| Erro técnico cru na tela («[cloud_firestore/…]», «Exception: …») | 158 pontos | 0 (`erroAmigavel(e)`) |
| Textos montados com `${…}` que NUNCA entravam no mapa gerado (falha do `gerar`) | ~415 | 0 (mapas 9.853 en/es) |
| Textos visíveis fora do dicionário (rodapés de PDF, «(sem título)», dias/meses abreviados, mensagens de erro) | ~60 | 0 |
| `conferir` | 0 | 0 |

\* os que sobram são `subtitle: cond ? Text(trv(x)) : null` — já traduzidos por dentro (o script vê o ponto de fora).

- `trvN(x)` para texto que pode ser nulo (`hintText`, `helperText`, `errorText`…).
- `lib/l10n/erro_amigavel.dart`: permissão, sessão, rede, tempo esgotado, não encontrado, já existe, cota, senha/e-mail,
  dados inválidos → mensagem curta nos 3 idiomas; mensagem nossa em pt passa pelo dicionário; código técnico → «Algo deu errado».
  NÃO usar em variável que a lógica compara (`msg.contains('permission')`) — 7 desses foram deixados como estavam.
- `lib/assessor/raio_glossario.dart`: sem rede/IA, o Raio troca as palavras-chave en/es (datas, dias, meses, verbos de
  gastar/pagar/receber, categorias, agenda, «3pm», «$50») pelas de português — as palavras em pt continuam valendo.
- `l10n_trv_pontos.py`: no 1.º argumento de `Text(` uma chamada (`_rotulo(i)`, `Config.label(r)`) também é texto;
  telas de conexão bancária deixaram de ser puladas (só o parser de notificação do banco fica de fora).
- `l10n_envolver_textos.py gerar`: passa a incluir as chaves com interpolação `${expr}`.
- Servidor (`push_idioma.js`): regras para «Parabéns! Você agora é Premium PRO», «ALERTA:», «Você tem: X hoje. Não esqueça!».
- Push por tópico: o WisdomApp não usa (envio por token) — nada a separar por idioma.
- Fica de fora (não é texto de tela): palavras-chave de busca de emoji (706), regex de intenção do Raio/investimentos/
  categorias (≈180), padrões de extrato de banco, caminhos de som e chaves de cache.

## Fase 4 — revisão «PDF, push, e-mail, tudo» (dono, 18/12/2026)

Medido antes/depois (fora do painel admin/master):

| Área | Antes | Depois |
|---|---|---|
| PDFs/relatórios — literais fixos sem `tr` (`pw.Text('…')`, `label:`, título do documento) | 75 + 2 listas de colunas | 0 |
| PDFs montados em **isolate** (relatório mensal e super extrato no Android/iOS) | saíam SEMPRE em pt (o isolate não via o idioma) | idioma vai junto (`IdiomaService.fixarNoIsolate`) + meses abreviados en/es |
| Telas — pontos de exibição sem `trv` (`l10n_trv_pontos.py envolver`) | 78 candidatos: 59 davam erro de tipo, 19 já eram datas no idioma/URLs | saturado (nada útil a envolver) |
| SnackBars montadas em `services/` (`Text(msg)`) | 10 | 0 |
| Notificações LOCAIS (lembretes de agenda/escala/financeiro no aparelho) | pt | partes fixas no idioma (`lib/l10n/notificacao_idioma.dart`, mesmas regras do `push_idioma.js`) |
| Compartilhar / WhatsApp (prévia central, link do WhatsApp, curso, Pix, plantão, Mercado Pago) | pt | partes fixas no idioma (`trvLinhas`) |
| **E-mails** (lembrete da agenda, resumo diário, aviso de renovação do plano, boas-vindas/confirmação) | só pt | no idioma de `users/{uid}.idioma` (`functions/email_idioma.js`; o app manda `idioma` na confirmação de e-mail) |
| Datas com nome do dia fixas em `pt_BR` | 2 | 0 (`dataNoIdioma`) |
| Chaves `tr()` sem en/es (`conferir`) | 1 | 0 · mapas 9.408 en / 9.408 es |

- `trvLinhas(texto)` (`traducoes.dart`): texto de várias linhas — tenta o inteiro, senão linha a linha.
- `scripts/l10n_trv_pontos.py` agora trata `trc(` como já traduzido (antes punha `trv(trc(...))` em 265 pontos).
- `L10N_PDF=1 python scripts/l10n_envolver_textos.py envolver <arquivo>` envolve também arquivos de PDF.
- Continua em pt (de propósito): painel admin/master; e-mail de teste e promoção do admin (sobra do CT) e o aviso de
  cadastro de convênio que vai só para o dono; dados do usuário; textos que vão ao Firestore/bancos.
- Datas NUMÉRICAS seguem `dd/MM/yyyy` e moeda R$ em todos os idiomas (decisão anterior).
- Notificação local agendada com o app num idioma fica nesse idioma (ao reagendar, muda).

## Cobertura (medida em 17/12/2026)

- **~7.000 pontos de texto envolvidos com `tr()`; 4.927 textos distintos — 100% traduzidos para en e es**
  (1.045 reaproveitados do GY, 3.883 + 179 novos).
- Literais em português nas pastas de tela (`screens`, `widgets`, `features`, `assessor`, `modules`): **~50%**
  passam por `tr()` (3.450 de 6.815, medida grossa). Por pasta: screens 55%, widgets 50%, features 51%,
  assessor 14%. No app todo ~40% (o resto inclui `constants`, `services`, `data` — muito texto que não é de
  tela: categorias gravadas no Firestore, logs, mensagens de WhatsApp).

## O que falta (numerado)

1. **Textos montados em variável antes de ir para a tela** (`final msg = '…'`, `String _rotulo()` que devolve
   literal, `switch` que devolve texto, `SnackBar(content: Text(msg))`). O script só pega o literal escrito
   direto no widget.
2. **Listas `const` com rótulos** (`lib/constants/*` — 749 literais, 0% —, `FooterModuleMeta`, `_moduleTitles`,
   `RaioItemMenu`, opções de selects). Traduzir no ponto em que o rótulo é desenhado (`Text(tr(item.label))`),
   como já feito no menu/rodapé/título/sugestões do Raio.
3. **Categorias padrão** (`default_categories.dart`): o nome é GRAVADO no Firestore e usado em filtros/
   relatórios — não traduzir o valor; se quiser, traduzir só na exibição.
4. **Raio ⚡**: cartões do app e do servidor traduzidos (fase 2). O entendimento LOCAL das frases
   (`raio_intencao.dart`) é por palavras em português: frase em inglês/espanhol que ele não reconhece vai para
   a IA (que responde no idioma) ou para `wisdomAssessorDados` (que traduz a frase antes de detectar).
5. **Dicas financeiras, cursos e versículos vindos do Firestore/constantes**: conteúdo continua em pt.
6. **PDFs**: FEITO na fase 2 (passam por `trv`); textos montados com `+` ou dados do Firestore seguem em pt.
7. **Mensagens de WhatsApp/compartilhar**: FEITO na fase 4 (partes fixas no idioma; dado do usuário intacto).
8. **Datas por extenso**: FEITO (fase 2, `dataNoIdioma`). `static final` com data por extenso só muda ao reabrir o app.
9. **Textos em aspas duplas, `r'…'`, concatenação com `+`** e literais com `{`/`}`: o script pula.
10. **Comparação por texto** — risco a vigiar em en/es: código que compara rótulo exibido com literal. Em
    português nada muda (o `tr` devolve o mesmo texto).
11. **Notificações locais** (lembretes da agenda/financeiro) são montadas com `tr()` no idioma do aparelho no
    momento do agendamento — se a pessoa trocar o idioma, os lembretes já agendados ficam no idioma antigo.
12. **Painel admin/master**: NÃO precisa de tradução (dono, 17/12 — só o dono usa). Já ficou envolvido pelo script (não quebra; em pt nada muda); não gastar mais tempo nele.
13. **Conferir no aparelho** em en/es as telas principais a 360 px (Início, Financeiro, Objetivos, Agenda,
    Raio) — precisam de Firebase e não têm teste de widget; e o tamanho do bundle web (+~0,7 MB de mapas).
14. Textos com dado real vindos do código (telefone de suporte, e-mail, nome) ficaram iguais nas traduções.
15. **Conteúdo vindo do Firestore**: FEITO na fase 3 (`trc`). Na 1.ª abertura em en/es aparece em pt por um
    instante até a tradução chegar (depois fica no cache do aparelho e do servidor).
16. **Falta conferir no aparelho** em en/es e publicar (functions + regras + web + app) — sem deploy por ordem do dono.
