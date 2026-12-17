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
- Moeda continua R$; PDFs continuam em português.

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
4. **Conteúdo do Raio ⚡** (`lib/assessor/*` — 14%): respostas locais (`RaioCard.texto('…')` posicional),
   cartões, dicas e textos do servidor (functions) continuam em pt. O entendimento das frases (intenções) é
   em português — mandar o idioma para a function e aceitar frases en/es é trabalho à parte.
5. **Dicas financeiras, cursos e versículos vindos do Firestore/constantes**: conteúdo continua em pt.
6. **PDFs** (9 arquivos com `package:pdf`): ficam em português por decisão.
7. **Mensagens de WhatsApp/compartilhar**: ficam em pt.
8. **Datas por extenso**: `DateFormat(..., 'pt_BR')` explícito em ~45 arquivos. Usar
   `IdiomaService.instance.intlLocale` nas telas (não nos PDFs).
9. **Textos em aspas duplas, `r'…'`, concatenação com `+`** e literais com `{`/`}`: o script pula.
10. **Comparação por texto** — risco a vigiar em en/es: código que compara rótulo exibido com literal. Em
    português nada muda (o `tr` devolve o mesmo texto).
11. **Notificações locais** (lembretes da agenda/financeiro) são montadas com `tr()` no idioma do aparelho no
    momento do agendamento — se a pessoa trocar o idioma, os lembretes já agendados ficam no idioma antigo.
12. **Painel admin/master**: NÃO precisa de tradução (dono, 17/12 — só o dono usa). Já ficou envolvido pelo script (não quebra; em pt nada muda); não gastar mais tempo nele.
13. **Conferir no aparelho** em en/es as telas principais a 360 px (Início, Financeiro, Objetivos, Agenda,
    Raio) — precisam de Firebase e não têm teste de widget; e o tamanho do bundle web (+~0,7 MB de mapas).
14. Textos com dado real vindos do código (telefone de suporte, e-mail, nome) ficaram iguais nas traduções.
