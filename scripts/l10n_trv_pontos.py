# -*- coding: utf-8 -*-
"""Envolve com trv(...) o texto que CHEGA PRONTO aos pontos de exibição.

O l10n_envolver_textos.py só pega Text('literal'). Este pega o resto:
  Text(rotulo)  Text(cond ? 'A' : 'B')  pw.Text(x)  title: item.nome  …
trv() procura o texto no dicionário (e nos modelos «Faltam {0} dias»);
sem tradução devolve o próprio texto — dado do usuário passa intacto.

WisdomApp: o app fica na RAIZ do repositório (sem flutter_app/).
Uso (raiz do repositório):
  python scripts/l10n_trv_pontos.py envolver [pastas...]
  python scripts/l10n_trv_pontos.py reverter <saida do dart analyze --format=machine>
    (tira o trv( das linhas com ERRO: tipo não-String, const, nulo)
Nunca mexe em lib/l10n, painel admin, serviços/modelos/dados (gravam no
Firestore, banco, agenda externa) — só os PDFs listados em INCLUIR.
"""
import io
import os
import re
import sys

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LIB = os.path.join(RAIZ, 'lib')
IMPORT = "import 'package:controle_total_premium/l10n/traducoes.dart';"

NOMES = ('label|tooltip|hintText|labelText|helperText|title|subtitle|message|'
         'errorText|semanticLabel|titulo|subtitulo|rotulo|dica|content|text|'
         'texto|descricao|legenda|prefixText|suffixText|counterText|hint|'
         'cabecalho|explicacao|detalhe|mensagem|aviso|nome|textoBotao')
# Text( / pw.Text( / SelectableText( / AutoSizeText( : 1.º argumento posicional.
RE_POS = re.compile(r"\b(?:pw\.)?(?:Selectable|AutoSize)?Text\(\s*")
RE_NOM = re.compile(r"(?<![\w.])(?:" + NOMES + r")\s*:\s*")

PULAR = ('l10n' + os.sep, 'admin', 'firebase_options', '.g.dart',
         '.freezed.dart', 'telegram', 'services' + os.sep, 'models' + os.sep,
         'data' + os.sep, 'gemini_service', 'open_finance', 'bank_notification',
         'gestao_equipe_adm')
# PDFs (o que a pessoa lê) dentro de pastas puladas: entram mesmo assim.
INCLUIR = {os.path.join(*p.split('/')) for p in (
    'services/course_certificate_service.dart',
    'services/cursos_acessos_relatorio.dart',
    'services/goal_52_weeks_pdf_service.dart',
    'services/relatorio_service.dart',
)}
MARCA = 'trv('


def arquivos(pastas):
    for pasta in pastas:
        for raiz, _, fs in os.walk(pasta):
            for f in fs:
                if not f.endswith('.dart'):
                    continue
                p = os.path.join(raiz, f)
                rel = os.path.relpath(p, LIB)
                if rel not in INCLUIR and any(x in rel for x in PULAR):
                    continue
                yield p


def fim_expr(s, i):
    """Devolve o índice logo após a expressão que começa em i (vírgula ou
    fecha-parêntese de profundidade 0 encerram)."""
    n = len(s)
    prof = 0
    while i < n:
        c = s[i]
        if c in "'\"":
            i = pular_str(s, i)
            continue
        if s.startswith('//', i):
            j = s.find('\n', i)
            i = n if j < 0 else j
            continue
        if s.startswith('/*', i):
            j = s.find('*/', i)
            i = n if j < 0 else j + 2
            continue
        if c in '([{':
            prof += 1
        elif c in ')]}':
            if prof == 0:
                return i
            prof -= 1
        elif c in ',;' and prof == 0:
            return i
        i += 1
    return -1


def pular_str(s, i):
    raw = i > 0 and s[i - 1] == 'r'
    q = s[i]
    tripla = s.startswith(q * 3, i)
    fecho = q * 3 if tripla else q
    i += len(fecho)
    n = len(s)
    while i < n:
        if not raw and s[i] == '\\':
            i += 2
            continue
        if not raw and s.startswith('${', i):
            prof = 1
            i += 2
            while i < n and prof:
                if s[i] in "'\"":
                    i = pular_str(s, i)
                    continue
                if s[i] == '{':
                    prof += 1
                elif s[i] == '}':
                    prof -= 1
                i += 1
            continue
        if s.startswith(fecho, i):
            return i + len(fecho)
        if not tripla and s[i] == '\n':
            return i
        i += 1
    return n


def literal_puro(e):
    """'texto' sozinho, sem $ — já é coberto pelo tr() do outro script."""
    return re.fullmatch(r"'(?:[^'\\$\n]|\\.)*'", e) is not None


def candidata(e, posicional=False):
    e2 = e.strip()
    if not e2 or e2.startswith(('tr(', 'trv(', 'trvN(', 'trvLinhas(', 'trc(', 'tr (', 'const ', 'null')):
        return False
    if literal_puro(e2):
        return False
    # Widget(…), Text(…). No 1.º argumento de Text( só cabe String: aí uma
    # chamada (`_rotulo(i)`, `Config.label(r)`) também é texto — só pula
    # moeda/número formatado.
    if posicional:
        if re.match(r'(?:CurrencyFormats|NumberFormat|DateFormat|DateTimeFormats)\b', e2):
            return False
    elif re.match(r'[A-Z_][\w.]*\s*[(<]', e2):
        return False
    if re.match(r'(?:\(|async|\[|\{)', e2) and '=>' in e2:  # função
        return False
    if re.fullmatch(r'-?\d[\d.]*', e2) or e2 in ('true', 'false'):
        return False
    if re.match(r'\w+\s*\(\s*\)\s*(?:=>|\{)', e2):
        return False
    return True


def proteger(s):
    """Faixas de comentário/strings para não casar alvo dentro delas."""
    mascara = bytearray(len(s))
    i, n = 0, len(s)
    while i < n:
        c = s[i]
        if s.startswith('//', i):
            j = s.find('\n', i)
            j = n if j < 0 else j
            mascara[i:j] = b'\x01' * (j - i)
            i = j
            continue
        if s.startswith('/*', i):
            j = s.find('*/', i)
            j = n if j < 0 else j + 2
            mascara[i:j] = b'\x01' * (j - i)
            i = j
            continue
        if c in "'\"":
            j = pular_str(s, i)
            mascara[i:j] = b'\x01' * (j - i)
            i = j
            continue
        i += 1
    return mascara


RE_UI_MAIUSC = re.compile(
    r'(?:Text|ListTile|AlertDialog|SnackBar|Tooltip|InputDecoration|ButtonSegment|'
    r'Tab|NavigationDestination|BottomNavigationBarItem|Chip|ActionChip|FilterChip|'
    r'ChoiceChip|InputChip|CheckboxListTile|SwitchListTile|RadioListTile|'
    r'ExpansionTile|DropdownMenuItem|DropdownMenuEntry|PopupMenuItem|Semantics|'
    r'TextSpan|Banner|MaterialBanner)$|'
    r'(?:Card|Tile|Botao|Button|Chip|Dialog|Dialogo|Header|Cabecalho|Banner|Aviso|'
    r'Secao|Section|Kpi|KPI|Atalho|Badge|Pill|Pilula|Selo|Rotulo|Label|Decoration|'
    r'Segment|Tooltip|Bar|Barra|Bloco|Field|Campo|Previa|Vazio|Empty|Info|Dica|'
    r'Resumo|Destaque|Alerta|Mensagem|Cartao|Painel|Topo|Titulo|Linha|Faixa|'
    r'Legenda|Indicador|Estatistica|Metrica|Acao|Acoes|Menu|Opcao|Grade|Lista)$')
RE_UI_MINUSC = re.compile(
    r'(card|tile|botao|button|chip|kpi|secao|section|linha|bloco|info|dica|aviso|'
    r'cabecalho|header|rotulo|label|titulo|pill|selo|badge|atalho|cartao|campo|'
    r'previa|resumo|destaque|alerta|legenda|indicador|metrica|acao|menu|opcao|'
    r'faixa|painel|topo|snack|dialog|mostrar|exibir|confirmar)', re.I)


def chamada_ui(s, masc, pos):
    """Nome da chamada que contém o argumento em [pos] é de tela?"""
    prof = 0
    i = pos - 1
    while i >= 0:
        if masc[i]:
            i -= 1
            continue
        c = s[i]
        if c in ')]}':
            prof += 1
        elif c in '([{':
            if prof == 0:
                if c != '(':
                    return False
                m = re.search(r'([A-Za-z_][\w]*)(?:\.[A-Za-z_]\w*)?\s*(?:<[^()]*>)?\s*$',
                              s[max(0, i - 120):i])
                if not m:
                    return False
                nome = m.group(0).strip()
                base = re.split(r'[<\s]', nome)[0]
                ult = base.split('.')[-1]
                if ult[:1].isupper():
                    return bool(RE_UI_MAIUSC.search(ult))
                return bool(RE_UI_MINUSC.search(ult))
            prof -= 1
        i -= 1
    return False


def envolver_texto(s):
    masc = proteger(s)
    alvos = []
    for rx in (RE_POS, RE_NOM):
        for m in rx.finditer(s):
            if masc[m.start()]:
                continue
            ini = m.end()
            fim = fim_expr(s, ini)
            if fim < 0:
                continue
            if rx is RE_NOM and not chamada_ui(s, masc, m.start()):
                continue
            e = s[ini:fim]
            # tira espaço/linha no fim
            e_strip = e.rstrip()
            if not candidata(e_strip, posicional=rx is RE_POS):
                continue
            alvos.append((ini, ini + len(e_strip)))
    if not alvos:
        return s, 0
    alvos = sorted(set(alvos))
    # descarta alvos aninhados dentro de outro alvo (o de fora já traduz o
    # resultado; o de dentro pode ser um Widget/expressão interna).
    final = []
    for a in alvos:
        if final and a[0] < final[-1][1]:
            continue
        final.append(a)
    out = []
    pos = 0
    for ini, fim in final:
        out.append(s[pos:ini])
        out.append(MARCA + s[ini:fim] + ')')
        pos = fim
    out.append(s[pos:])
    return ''.join(out), len(final)


def garantir_import(s):
    if IMPORT in s or 'l10n/traducoes.dart' in s:
        return s
    if re.search(r"^part of ", s, re.M):
        return None
    m = list(re.finditer(r"^(?:import [^\n]+;|library;)\n", s, re.M))
    if m:
        k = m[-1].end()
        return s[:k] + IMPORT + '\n' + s[k:]
    return IMPORT + '\n' + s


def envolver(pastas):
    total = 0
    sem_import = []
    for p in arquivos(pastas):
        s = io.open(p, encoding='utf-8').read()
        novo, n = envolver_texto(s)
        if not n:
            continue
        com = garantir_import(novo)
        if com is None:
            sem_import.append(p)
            com = novo
        io.open(p, 'w', encoding='utf-8', newline='').write(com)
        total += n
    print('trv inseridos:', total)
    for p in sem_import:
        print('part of (import no principal):', os.path.relpath(p, LIB))
    return sem_import


def reverter(saida):
    linhas = {}
    for l in io.open(saida, encoding='utf-8', errors='replace'):
        if not l.startswith('ERROR|'):
            continue
        partes = l.split('|')
        arq = partes[3].replace('\\\\', '\\')
        linhas.setdefault(arq, set()).add(int(partes[4]))
    n = 0
    for arq, ls in linhas.items():
        if not os.path.exists(arq):
            continue
        txt = io.open(arq, encoding='utf-8').read().split('\n')
        for ln in ls:
            i = ln - 1
            # o trv( pode ter começado em linhas acima (expressão longa)
            for k in range(i, max(-1, i - 8), -1):
                if MARCA in txt[k]:
                    if tirar_trv(txt, k):
                        n += 1
                    break
        io.open(arq, 'w', encoding='utf-8', newline='').write('\n'.join(txt))
    print('trv revertidos:', n)


def tirar_trv(txt, k):
    s = '\n'.join(txt[k:])
    j = s.rfind(MARCA) if False else s.find(MARCA)
    ini = j + len(MARCA)
    fim = fim_expr(s, ini)
    if fim < 0 or s[fim] != ')':
        return False
    s = s[:j] + s[ini:fim] + s[fim + 1:]
    txt[k:] = s.split('\n')
    return True


if __name__ == '__main__':
    cmd = sys.argv[1]
    if cmd == 'envolver':
        envolver([os.path.join(RAIZ, a) for a in sys.argv[2:]] or [LIB])
    elif cmd == 'reverter':
        reverter(sys.argv[2])
