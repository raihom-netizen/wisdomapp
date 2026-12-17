# -*- coding: utf-8 -*-
"""Lê a saída `dart analyze --format=machine` e tira o `const` que envolve
cada erro CONST_* causado por tr(...). Se não houver `const` a tirar,
desfaz o tr(...) daquela linha. Uso: python scripts/l10n_corrigir_const.py saida.txt"""
import io, re, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from l10n_envolver_textos import Lex, reverter, ler_dart, gravar_dart

erros = {}
for l in io.open(sys.argv[1], encoding='utf-8', errors='replace'):
    p = l.rstrip('\n').split('|')
    if len(p) < 7 or p[0] != 'ERROR':
        continue
    f = p[3].replace('\\\\', '\\')
    erros.setdefault(f, []).append((int(p[4]), int(p[5]), p[2]))

sem = []
for f, lst in erros.items():
    s = ler_dart(f)
    linhas = s.split('\n')
    offs = [sum(len(x) + 1 for x in linhas[:ln - 1]) + col - 1 for ln, col, _ in lst]
    lx = Lex(s).run(offs)
    # pilha de aberturas em cada offset: refaz varrendo com candidatos = offs
    remover = set()
    for (ln, col, cod), o in zip(lst, offs):
        achou = None
        # procura para trás o 'const' mais próximo cujo parêntese/colchete fecha depois de o
        for m in re.finditer(r'\bconst\b', s[:o]):
            k = m.start()
            j = m.end()
            while j < len(s) and s[j] in ' \t\r\n':
                j += 1
            # pula nome/tipo até o abridor
            mm = re.match(r'[\w.$]*\s*(<[^()\[\]{};]*>)?\s*[\w.$]*\s*', s[j:])
            a = j + (mm.end() if mm else 0)
            if a < len(s) and s[a] in '([{' and a in lx.pares and lx.pares[a] > o and a < o:
                achou = k
        if achou is not None:
            remover.add(achou)
        else:
            sem.append('%s:%d' % (f, ln))
    for k in sorted(remover, reverse=True):
        fim = k + 5
        while s[fim] in ' \t':
            fim += 1
        s = s[:k] + s[fim:]
    gravar_dart(f, s)
    print(f, 'const removidos:', len(remover))
if sem:
    reverter(sem)
    print('revertidos:', sem)
