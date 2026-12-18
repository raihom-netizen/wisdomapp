# -*- coding: utf-8 -*-
"""Envolve com tr(...) os textos fixos em português das telas (lib/).

Uso (na pasta flutter_app):
  python scripts/l10n_envolver_textos.py extrair  [pastas...]  -> scripts/l10n/chaves.json
  python scripts/l10n_envolver_textos.py envolver [pastas...]  -> reescreve os .dart
  python scripts/l10n_envolver_textos.py reverter <arq:linha> ...  (desfaz tr na linha)
  python scripts/l10n_envolver_textos.py gerar                 -> lib/l10n/traducoes_*_gerado.dart

Onde envolve: Text('…') e os argumentos nomeados label/tooltip/hintText/
labelText/helperText/title/subtitle/message/errorText/semanticLabel/
titulo/subtitulo/rotulo/dica/content — só quando o valor é UM literal
de aspas simples (sem r'', sem concatenação de literais adjacentes).
'Olá $nome ${x.y}' vira tr('Olá {0} {1}', [nome, x.y]).

Cuidados automáticos:
- remove o `const` de fora (const Text(…), const SnackBar(…), const [ … ])
  quando o texto passa a ser tr(…);
- NÃO mexe em texto dentro de declaração const (static const lista = […]),
  enum, valor padrão de parâmetro nem em arquivos de PDF (package:pdf);
- arquivos `part of` recebem o import no arquivo principal.
Em português nada muda: tr() devolve o próprio texto.
"""
import io
import json
import os
import re
import sys

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LIB = os.path.join(RAIZ, 'lib')
SAIDA = os.path.join(RAIZ, 'scripts', 'l10n')
IMPORT = "import 'package:controle_total_premium/l10n/traducoes.dart';"

NOMES = ('label|tooltip|hintText|labelText|helperText|title|subtitle|message|'
         'errorText|semanticLabel|titulo|subtitulo|rotulo|dica|content')
RE_ALVO = re.compile(r"(?:\bText\(\s*|\b(?:" + NOMES + r")\s*:\s*)(?=')")

EXCLUIR_DIRS = {os.path.join(LIB, 'l10n')}
EXCLUIR_ARQ = ('firebase_options', '.g.dart', '.freezed.dart')


# Mantém o fim de linha do arquivo (CRLF ou LF) — o WisdomApp tem os dois.
_CRLF = {}


def ler_dart(p):
    b = io.open(p, encoding='utf-8', newline='').read()
    _CRLF[os.path.normcase(os.path.abspath(p))] = '\r\n' in b
    return b.replace('\r\n', '\n')


def gravar_dart(p, s):
    if _CRLF.get(os.path.normcase(os.path.abspath(p))):
        s = s.replace('\r\n', '\n').replace('\n', '\r\n')
    io.open(p, 'w', encoding='utf-8', newline='').write(s)


# ───────────────────────── lexer mínimo de Dart ─────────────────────────
class Lex:
    """Marca o que é código (para contar parênteses) e acha os literais."""

    def __init__(self, s):
        self.s = s
        self.n = len(s)
        self.codigo = bytearray(self.n)  # 1 = código de verdade
        self.pares = {}  # abre -> fecha
        self.pilha_em = {}  # offset de literal candidato -> pilha de aberturas
        self.literais = {}  # inicio -> fim (exclusivo) dos literais '...'
        self.candidatos = set()

    def run(self, candidatos):
        self.candidatos = set(candidatos)
        self._codigo(0, None, [])
        return self

    def _codigo(self, i, ate_chave, pilha):
        s, n = self.s, self.n
        prof = 0
        while i < n:
            c = s[i]
            if c == '/' and s.startswith('//', i):
                j = s.find('\n', i)
                i = n if j < 0 else j
                continue
            if c == '/' and s.startswith('/*', i):
                j = s.find('*/', i + 2)
                i = n if j < 0 else j + 2
                continue
            if c in '\'"':
                raw = i > 0 and s[i - 1] in 'rR' and (i < 2 or not (s[i - 2].isalnum() or s[i - 2] == '_'))
                if i in self.candidatos:
                    self.pilha_em[i] = list(pilha)
                i = self._string(i, raw, pilha)
                continue
            self.codigo[i] = 1
            if c in '([{':
                pilha.append(i)
                if c == '{':
                    prof += 1
            elif c in ')]}':
                if c == '}' and ate_chave is not None and prof == 0:
                    return i + 1
                if c == '}':
                    prof -= 1
                if pilha:
                    a = pilha.pop()
                    self.pares[a] = i
            i += 1
        return i

    def _string(self, i, raw, pilha):
        s, n = self.s, self.n
        q = s[i]
        tri = s.startswith(q * 3, i)
        fim_q = q * 3 if tri else q
        ini = i
        i += 3 if tri else 1
        while i < n:
            if not raw and s[i] == '\\':
                i += 2
                continue
            if s.startswith(fim_q, i):
                i += len(fim_q)
                if not tri and q == "'":
                    self.literais[ini] = i
                return i
            if not tri and s[i] == '\n':
                return i
            if not raw and s[i] == '$' and i + 1 < n and s[i + 1] == '{':
                i = self._codigo(i + 2, True, list(pilha) + [i + 1])
                continue
            i += 1
        return i


# ───────────────────────── literal → chave ─────────────────────────
ESC = {'n': '\n', 't': '\t', 'r': '\r', "'": "'", '"': '"', '\\': '\\', '$': '$', 'b': '\b', 'f': '\f', 'v': '\v'}


def analisar_literal(corpo):
    """corpo = texto entre as aspas. Devolve (chave_runtime, [exprs]) ou None."""
    chave = []
    exprs = []
    i, n = 0, len(corpo)
    while i < n:
        c = corpo[i]
        if c == '\\':
            if i + 1 >= n:
                return None
            d = corpo[i + 1]
            if d == 'u':
                m = re.match(r'u\{([0-9a-fA-F]+)\}|u([0-9a-fA-F]{4})', corpo[i + 1:])
                if not m:
                    return None
                chave.append(chr(int(m.group(1) or m.group(2), 16)))
                i += 1 + len(m.group(0))
                continue
            if d == 'x':
                chave.append(chr(int(corpo[i + 2:i + 4], 16)))
                i += 4
                continue
            chave.append(ESC.get(d, d))
            i += 2
            continue
        if c == '$':
            if i + 1 < n and corpo[i + 1] == '{':
                prof, j = 1, i + 2
                while j < n and prof:
                    if corpo[j] in '\'"':
                        return None  # string dentro de ${} — deixa quieto
                    if corpo[j] == '{':
                        prof += 1
                    elif corpo[j] == '}':
                        prof -= 1
                    j += 1
                if prof:
                    return None
                exprs.append(corpo[i + 2:j - 1].strip())
                chave.append('{%d}' % (len(exprs) - 1))
                i = j
                continue
            m = re.match(r'\$([A-Za-z_][A-Za-z0-9_]*)', corpo[i:])
            if not m:
                return None
            exprs.append(m.group(1))
            chave.append('{%d}' % (len(exprs) - 1))
            i += len(m.group(0))
            continue
        if c in '{}':
            return None
        chave.append(c)
        i += 1
    return ''.join(chave), exprs


def parece_texto(chave):
    t = re.sub(r'\{\d+\}', '', chave)
    if not re.search(r'[A-Za-zÀ-ÿ]{2}', t):
        return False
    if re.fullmatch(r'[a-z0-9_]+(\.[a-z0-9_]+)*', t.strip()):
        return False  # id/chave técnica
    if re.fullmatch(r'(https?://|www\.|/)\S*', t.strip()):
        return False
    if re.fullmatch(r'[\w.+-]+@[\w.-]+', t.strip()):
        return False
    if t.strip() in ('PDF', 'PIX', 'Pix', 'WhatsApp', 'Google', 'Apple', 'OK', 'CPF', 'CNPJ', 'CEP', 'E-mail'):
        return t.strip() == 'E-mail'
    return True


def dart_lit(s):
    return "'" + s.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$').replace('\n', '\\n').replace('\r', '\\r').replace('\t', '\\t') + "'"


# ───────────────────────── contexto const ─────────────────────────
RE_ID_ANTES = re.compile(r'([A-Za-z_][\w$]*(?:\s*<[^()]*?>)?(?:\s*\.\s*[A-Za-z_]\w*)?)\s*$')


def tok_antes(s, i):
    """Texto (sem espaço) imediatamente antes de i."""
    j = i
    while j > 0 and s[j - 1] in ' \t\r\n':
        j -= 1
    return j


def analisar_const(s, lx, pos):
    """Devolve (ok, [offsets de 'const' a remover])."""
    remover = []
    for ab in reversed(lx.pilha_em.get(pos, [])):
        c = s[ab]
        j = tok_antes(s, ab)
        if c == '{':
            antes = s[max(0, j - 200):j]
            if re.search(r'\benum\s+\w+[^{;]*$', antes):
                return False, []
            if j > 0 and s[j - 1] == ')' or re.search(r'\b(else|try|finally|do|async|sync\*?|async\*)$', antes) \
                    or re.search(r'\b(class|mixin|extension)\b[^{;]*$', antes):
                break  # corpo de bloco/função/classe: const de fora não chega aqui
            if antes.endswith('=>'):
                break
        if c == '(':
            m = RE_ID_ANTES.search(s[max(0, j - 160):j])
            if not m:
                # parêntese de agrupamento/lista de parâmetros/if
                antes = s[max(0, j - 40):j]
                if re.search(r'\b(if|for|while|switch|catch)\s*$', antes):
                    break
                continue
            nome_ini = j - len(m.group(0))
            k = tok_antes(s, nome_ini)
            palavra = re.search(r'([A-Za-z_]\w*)$', s[max(0, k - 20):k])
            if palavra and palavra.group(1) == 'const':
                remover.append(k - 5)
                continue
            if palavra and palavra.group(1) in ('if', 'for', 'while', 'switch', 'catch', 'return'):
                if palavra.group(1) != 'return':
                    break
            # declaração: const x = Foo(  /  default de parâmetro
            if k > 0 and s[k - 1] == '=' and (k < 2 or s[k - 2] not in '=!<>'):
                if decl_const(s, k - 1):
                    return False, []
            continue
        if c in '[{':
            k = j
            # pula <Tipo>
            if k > 0 and s[k - 1] == '>':
                prof, t = 0, k - 1
                while t >= 0:
                    if s[t] == '>':
                        prof += 1
                    elif s[t] == '<':
                        prof -= 1
                        if prof == 0:
                            break
                    t -= 1
                k = tok_antes(s, t)
            palavra = re.search(r'([A-Za-z_]\w*)$', s[max(0, k - 20):k])
            if palavra and palavra.group(1) == 'const':
                remover.append(k - 5)
                continue
            if k > 0 and s[k - 1] == '=' and (k < 2 or s[k - 2] not in '=!<>'):
                if decl_const(s, k - 1):
                    return False, []
    return True, remover


def decl_const(s, i_igual):
    """O '=' em i_igual é de declaração const ou de valor padrão de parâmetro?"""
    k = i_igual
    prof = 0
    while k > 0:
        k -= 1
        ch = s[k]
        if ch in ')]}':
            prof += 1
            continue
        if ch in '([{':
            if prof:
                prof -= 1
                continue
            break
        if prof == 0 and ch in ';,':
            break
    trecho = s[k + 1:i_igual]
    if re.search(r'\bconst\b', trecho):
        return True
    # parâmetro opcional: ({this.x = …}) ou ([int a = …]) ou , String b = …
    # dentro de chaves/colchetes de parâmetros (antes vem '(' ou ',').
    if s[k] in '{[,' and not re.search(r'\b(final|var|late)\b', trecho):
        if s[k] == ',':
            return False  # vírgula dentro de lista de argumentos/elementos
        j = tok_antes(s, k)
        if j > 0 and s[j - 1] in '(,':
            return True
    return False


# ───────────────────────── varredura ─────────────────────────
def arquivos(pastas):
    for p in pastas:
        p = os.path.join(RAIZ, p) if not os.path.isabs(p) else p
        if os.path.isfile(p):
            yield p
            continue
        for d, _, fs in os.walk(p):
            if any(d.startswith(x) for x in EXCLUIR_DIRS):
                continue
            for f in fs:
                if f.endswith('.dart') and not any(x in f for x in EXCLUIR_ARQ):
                    yield os.path.join(d, f)


def achar(s):
    """Lista de (ini_literal, fim_literal, chave, exprs, removerConst)."""
    if 'package:pdf/' in s and not os.environ.get('L10N_PDF'):
        return []
    cand = [m.end() for m in RE_ALVO.finditer(s)]
    if not cand:
        return []
    lx = Lex(s).run(cand)
    out = []
    for c in cand:
        if c not in lx.literais:
            continue
        fim = lx.literais[c]
        # depois do literal: só , ) ] } ou + ;  (nada de literal adjacente)
        k = fim
        while k < len(s) and s[k] in ' \t\r\n':
            k += 1
        if k >= len(s) or s[k] not in ',)]};+':
            continue
        if s[k] == '+':
            continue
        corpo = s[c + 1:fim - 1]
        r = analisar_literal(corpo)
        if not r:
            continue
        chave, exprs = r
        if not parece_texto(chave):
            continue
        ok, rem = analisar_const(s, lx, c)
        if not ok:
            continue
        out.append((c, fim, chave, exprs, rem))
    return out


RE_TERNARIO = re.compile(r"\?\s*(?=')")
RE_CTX_UI = re.compile(r"(?:\bText\(|\b(?:" + NOMES + r")\s*:)\s*[^;{}]*$", re.S)


def _corrida_literais(s, lx, c):
    """Literais adjacentes 'a' 'b' 'c' a partir de c. Devolve (fim, [corpos]) ou None."""
    corpos = []
    k = c
    while k < len(s) and k in lx.literais:
        fim = lx.literais[k]
        corpos.append((k, fim))
        j = fim
        while j < len(s) and s[j] in ' \t\r\n':
            j += 1
        if j < len(s) and s[j] == "'" and j in lx.literais:
            k = j
            continue
        return fim, j, corpos
    return None


def _juntar(s, corpos):
    """Converte vários literais adjacentes numa chave com {0},{1}… globais."""
    chave, exprs, partes = '', [], []
    for ini, fim in corpos:
        r = analisar_literal(s[ini + 1:fim - 1])
        if not r:
            return None
        k, ex = r
        base = len(exprs)
        if ex:
            k = re.sub(r'\{(\d+)\}', lambda m: '{%d}' % (int(m.group(1)) + base), k)
        exprs += ex
        partes.append(k)
        chave += k
    return chave, exprs, partes


def achar_extra(s):
    """2.ª passada: (a) literais adjacentes nas posições de UI;
    (b) ternários 'a' : 'b' dentro de Text(…)/label:/title:… .
    Devolve (ini, fim, novo_texto, chaves, removerConst)."""
    if 'package:pdf/' in s and not os.environ.get('L10N_PDF'):
        return []
    cand = [m.end() for m in RE_ALVO.finditer(s)]
    tern = [m.end() for m in RE_TERNARIO.finditer(s)]
    if not cand and not tern:
        return []
    lx = Lex(s).run(cand + tern)
    out = []
    # (a) adjacentes
    for c in cand:
        if c not in lx.literais:
            continue
        r = _corrida_literais(s, lx, c)
        if not r:
            continue
        fim, depois, corpos = r
        if len(corpos) < 2:
            continue
        if depois >= len(s) or s[depois] not in ',)]};':
            continue
        j = _juntar(s, corpos)
        if not j:
            continue
        chave, exprs, partes = j
        if not parece_texto(chave):
            continue
        ok, rem = analisar_const(s, lx, c)
        if not ok:
            continue
        # mantém a quebra de linha original entre as partes
        sep = []
        for (a, b), (a2, _) in zip(corpos, corpos[1:]):
            sep.append(s[b:a2])
        lit = dart_lit(partes[0])
        for sp, pt in zip(sep, partes[1:]):
            lit += sp + dart_lit(pt)
        novo = 'tr(%s%s)' % (lit, (', [' + ', '.join(exprs) + ']') if exprs else '')
        out.append((c, fim, novo, [chave], rem))
    # (b) ternários
    for c in tern:
        if c not in lx.literais:
            continue
        fim1 = lx.literais[c]
        j = fim1
        while j < len(s) and s[j] in ' \t\r\n':
            j += 1
        if j >= len(s) or s[j] != ':':
            continue
        j += 1
        while j < len(s) and s[j] in ' \t\r\n':
            j += 1
        if j not in lx.literais:
            continue
        fim2 = lx.literais[j]
        k = fim2
        while k < len(s) and s[k] in ' \t\r\n':
            k += 1
        if k >= len(s) or s[k] not in ',)]};':
            continue
        # contexto de UI: do abridor/vírgula anterior até o '?'
        q = s.rfind('?', 0, c)
        pilha = lx.pilha_em.get(c, [])
        ab = pilha[-1] if pilha else 0
        ini_seg = max(ab, s.rfind(',', ab, q)) + 1
        seg = s[ini_seg:q]
        nome = re.search(r'(\w+)\s*$', s[max(0, ab - 40):ab]) if ab else None
        ui = bool(re.match(r'\s*(?:' + NOMES + r')\s*:', seg)) or (
            s[ab] == '(' and nome is not None and nome.group(1) == 'Text' and ':' not in seg.split('?')[0])
        if not ui or ';' in seg or '{' in seg:
            continue
        lits = []
        for a, b in ((c, fim1), (j, fim2)):
            r = analisar_literal(s[a + 1:b - 1])
            if not r or not parece_texto(r[0]):
                lits = None
                break
            lits.append((a, b, r))
        if not lits:
            continue
        ok, rem = analisar_const(s, lx, c)
        if not ok:
            continue
        for a, b, (chave, exprs) in lits:
            if s[max(0, a - 3):a] == 'tr(':
                continue
            novo = 'tr(%s%s)' % (dart_lit(chave), (', [' + ', '.join(exprs) + ']') if exprs else '')
            out.append((a, b, novo, [chave], rem))
    return out


def envolver_extra(p, chaves):
    s = ler_dart(p)
    achados = achar_extra(s)
    if not achados:
        return 0
    edits, consts, vistos = [], set(), set()
    for ini, fim, novo, chs, rem in achados:
        if ini in vistos or s[max(0, ini - 3):ini] == 'tr(':
            continue
        vistos.add(ini)
        edits.append((ini, fim, novo))
        consts.update(rem)
        for ch in chs:
            chaves[ch] = chaves.get(ch, 0) + 1
    for k in consts:
        if s[k:k + 5] == 'const':
            fim = k + 5
            while fim < len(s) and s[fim] in ' \t':
                fim += 1
            edits.append((k, fim, ''))
    for ini, fim, novo in sorted(edits, key=lambda e: e[0], reverse=True):
        s = s[:ini] + novo + s[fim:]
    s = garantir_import(p, s)
    gravar_dart(p, s)
    return len(edits)


def envolver_arquivo(p, chaves):
    s = ler_dart(p)
    achados = achar(s)
    if not achados:
        return 0
    edits = []  # (ini, fim, novo)
    consts = set()
    for ini, fim, chave, exprs, rem in achados:
        if s[max(0, ini - 3):ini] == 'tr(':
            continue
        lit = dart_lit(chave)
        novo = 'tr(%s%s)' % (lit, (', [' + ', '.join(exprs) + ']') if exprs else '')
        edits.append((ini, fim, novo))
        consts.update(rem)
        chaves[chave] = chaves.get(chave, 0) + 1
    for k in consts:
        if s[k:k + 5] == 'const':
            fim = k + 5
            while fim < len(s) and s[fim] in ' \t':
                fim += 1
            edits.append((k, fim, ''))
    for ini, fim, novo in sorted(edits, key=lambda e: e[0], reverse=True):
        s = s[:ini] + novo + s[fim:]
    s = garantir_import(p, s)
    gravar_dart(p, s)
    return len(achados)


def garantir_import(p, s):
    m = re.search(r"^part of\s+['\"]?([^'\";]+)['\"]?;", s, re.M)
    if m:
        alvo = os.path.normpath(os.path.join(os.path.dirname(p), m.group(1)))
        if os.path.isfile(alvo):
            t = ler_dart(alvo)
            if IMPORT not in t:
                t = inserir_import(t)
                gravar_dart(alvo, t)
        return s
    if IMPORT in s:
        return s
    return inserir_import(s)


def inserir_import(s):
    ms = list(re.finditer(r"^import\s+[^;]+;[ \t]*\r?\n", s, re.M))
    nl = '\r\n' if '\r\n' in s else '\n'
    if ms:
        k = ms[-1].end()
        return s[:k] + IMPORT + nl + s[k:]
    m = re.search(r"^library[^;]*;\s*\n", s, re.M)
    k = m.end() if m else 0
    return s[:k] + IMPORT + nl + s[k:]


def reverter(alvos):
    """alvos: 'arquivo:linha' — desfaz os tr(...) gerados naquela linha."""
    por = {}
    for a in alvos:
        f, l = a.rsplit(':', 1)
        por.setdefault(f, set()).add(int(l))
    padrao = re.compile(r"tr\(('(?:[^'\\\n]|\\.)*')(?:, \[([^\]\n]*)\])?\)")
    total = 0
    for f, linhas in por.items():
        s = ler_dart(f)
        ls = s.split('\n')
        for l in linhas:
            if 1 <= l <= len(ls):
                def volta(m):
                    lit = m.group(1)
                    if m.group(2):
                        exprs = [e.strip() for e in dividir_args(m.group(2))]
                        for i, e in enumerate(exprs):
                            lit = lit.replace('{%d}' % i, '${%s}' % e)
                    return lit
                novo = padrao.sub(volta, ls[l - 1])
                if novo != ls[l - 1]:
                    total += 1
                ls[l - 1] = novo
        gravar_dart(f, '\n'.join(ls))
    print('linhas revertidas:', total)


def dividir_args(t):
    out, prof, cur = [], 0, ''
    for ch in t:
        if ch in '([{':
            prof += 1
        elif ch in ')]}':
            prof -= 1
        if ch == ',' and prof == 0:
            out.append(cur)
            cur = ''
        else:
            cur += ch
    if cur.strip():
        out.append(cur)
    return out


def coletar_chaves_tr(pastas):
    """Lê todos os tr('…') do código (o que já está envolvido)."""
    # Literais adjacentes ('a' 'b' em várias linhas) formam UMA chave só.
    padrao = re.compile(r"\btr\(\s*('(?:[^'\\\n]|\\.)*'(?:\s*'(?:[^'\\\n]|\\.)*')*)")
    pedaco = re.compile(r"'((?:[^'\\\n]|\\.)*)'")
    chaves = {}
    for p in arquivos(pastas):
        s = ler_dart(p)
        for m in padrao.finditer(s):
            corpo = ''.join(pedaco.findall(m.group(1)))
            r = analisar_literal(corpo.replace('{', '\x00').replace('}', '\x01'))
            if not r:
                continue
            ch = r[0].replace('\x00', '{').replace('\x01', '}')
            chaves[ch] = chaves.get(ch, 0) + 1
    return chaves


def chaves_usadas_no_app():
    """Só entram no mapa os textos que existem no app: os tr('…') e qualquer
    literal '…' igual a uma chave (rótulos passados a tr(variavel) nos
    componentes centrais). As traduções reaproveitadas do Gestão YAHWEH que o
    WisdomApp não usa ficam só nos JSON (não pesam no app)."""
    usadas = set(coletar_chaves_tr(['lib']))
    lit = re.compile(r"'((?:[^'\\\n]|\\.)*)'")
    # Texto longo escrito em pedaços ('a ' 'b') = UMA chave (trv no ponto de
    # exibição recebe o texto já juntado).
    corrida = re.compile(r"(?<![\w'])('(?:[^'\\\n]|\\.)*'(?:\s*\+?\s*(?://[^\n]*\n\s*)*'(?:[^'\\\n]|\\.)*')+)")
    for p in arquivos(['lib']):
        s = ler_dart(p)
        corpos = [m.group(1) for m in lit.finditer(s)]
        corpos += [''.join(lit.findall(m.group(1))) for m in corrida.finditer(s)]
        for corpo in corpos:
            r = analisar_literal(corpo.replace('{', '\x00').replace('}', '\x01'))
            if r:
                usadas.add(r[0].replace('\x00', '{').replace('\x01', '}'))
            # Com interpolação `${expr}` (ex.: trv('Erro: ${erroAmigavel(e)}')):
            # a troca de chaves acima quebra a análise — vale a chave direta.
            if '${' in corpo:
                try:
                    r2 = analisar_literal(corpo)
                except Exception:
                    r2 = None
                if r2:
                    usadas.add(r2[0])
    return usadas


def gerar():
    """Monta lib/l10n/traducoes_{en,es}_gerado.dart a partir de scripts/l10n/trad_*.json."""
    for lang in ('en', 'es'):
        tab = {}
        d = os.path.join(SAIDA, lang)
        if os.path.isdir(d):
            for f in sorted(os.listdir(d)):
                if f.endswith('.json'):
                    tab.update(json.load(io.open(os.path.join(d, f), encoding='utf-8')))
        usadas = chaves_usadas_no_app()
        tab = {k: v for k, v in tab.items() if k in usadas}
        # Marcador NOMEADO ({dias}, {version}…) é trocado antes de chegar à tela:
        # a cópia com {0}, {1}… deixa o casamento por modelo achar «Começar 30 dias».
        for k, v in list(tab.items()):
            nomes = []
            for n in re.findall(r'\{([A-Za-z_]\w*)\}', k):
                if n not in nomes:
                    nomes.append(n)
            if not nomes or not isinstance(v, str):
                continue
            k2, v2 = k, v
            for i, n in enumerate(nomes):
                k2 = k2.replace('{%s}' % n, '{%d}' % i)
                v2 = v2.replace('{%s}' % n, '{%d}' % i)
            if k2 not in tab and set(re.findall(r'\{\d+\}', k2)) == set(re.findall(r'\{\d+\}', v2)):
                tab[k2] = v2
        linhas = ['// GERADO por scripts/l10n_envolver_textos.py gerar — as traduções ficam em',
                  '// scripts/l10n/%s/*.json (editar lá e gerar de novo, ou à mão aqui).' % lang,
                  '// Chave = texto em português ({0}, {1}… = variáveis).',
                  '// ignore_for_file: lines_longer_than_80_chars',
                  '',
                  'const Map<String, String> kTraducoes%sGeradas = {' % lang.capitalize()]
        for k in sorted(tab):
            v = tab[k]
            if not isinstance(v, str) or not v.strip():
                continue
            linhas.append('  %s: %s,' % (dart_lit(k), dart_lit(v)))
        linhas.append('};')
        io.open(os.path.join(LIB, 'l10n', 'traducoes_%s_gerado.dart' % lang), 'w', encoding='utf-8', newline='\n').write('\n'.join(linhas) + '\n')
        print(lang, len(tab))


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else 'extrair'
    pastas = sys.argv[2:] or ['lib']
    os.makedirs(SAIDA, exist_ok=True)
    if cmd == 'extrair':
        chaves = {}
        for p in arquivos(pastas):
            s = ler_dart(p)
            for _, _, ch, _, _ in achar(s):
                chaves[ch] = chaves.get(ch, 0) + 1
        json.dump(chaves, io.open(os.path.join(SAIDA, 'chaves_novas.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=0)
        print('chaves:', len(chaves), 'ocorrencias:', sum(chaves.values()))
    elif cmd == 'envolver':
        chaves, n, nf = {}, 0, 0
        for p in arquivos(pastas):
            k = envolver_arquivo(p, chaves)
            if k:
                n += k
                nf += 1
        print('envolvidos:', n, 'arquivos:', nf, 'chaves:', len(chaves))
    elif cmd == 'envolver2':
        chaves, n, nf = {}, 0, 0
        for p in arquivos(pastas):
            k = envolver_extra(p, chaves)
            if k:
                n += k
                nf += 1
        print('envolvidos (2.a passada):', n, 'arquivos:', nf, 'chaves:', len(chaves))
    elif cmd == 'reverter':
        reverter(sys.argv[2:])
    elif cmd == 'chaves':
        ch = coletar_chaves_tr(pastas)
        json.dump(ch, io.open(os.path.join(SAIDA, 'chaves.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=0)
        print('chaves tr():', len(ch))
    elif cmd == 'gerar':
        gerar()
    elif cmd == 'conferir':
        # Central de tradução: toda chave tr() precisa de en e es.
        ch = coletar_chaves_tr(pastas)
        falta = {}
        for lang in ('en', 'es'):
            tab = {}
            d = os.path.join(SAIDA, lang)
            for f in sorted(os.listdir(d)):
                if f.endswith('.json'):
                    tab.update(json.load(io.open(os.path.join(d, f), encoding='utf-8')))
            man = io.open(os.path.join(LIB, 'l10n', 'traducoes.dart'), encoding='utf-8').read()
            for k in ch:
                if k not in tab and dart_lit(k) + ':' not in man:
                    falta.setdefault(k, []).append(lang)
        json.dump(falta, io.open(os.path.join(SAIDA, 'faltando.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=0)
        print('chaves tr():', len(ch), '| sem tradução en/es:', len(falta), '-> scripts/l10n/faltando.json')
        sys.exit(1 if falta else 0)


if __name__ == '__main__':
    main()
