"""🔎 Explora telas do app (conta demo) para escrever roteiros: faz as ações e lista os textos visíveis.

    python explorar_wisdom.py telas.json <pasta_saida>
telas.json: [["nome", [[ação]...]], ...]   (as telas seguem uma depois da outra, na mesma janela)
Para cada tela: <pasta>/<nome>.png e <pasta>/<nome>.txt (y, papel, texto).
"""
import json, os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gravar_real_wisdom as g  # noqa: E402
from playwright.sync_api import sync_playwright  # noqa: E402

LISTAR = """() => { const ph = document.querySelector('flt-semantics-placeholder'); if (ph) ph.click();
  const r = []; for (const e of document.querySelectorAll('flt-semantics, input, textarea')) {
  const l = ((e.getAttribute('aria-label') || '') + (e.tagName === 'FLT-SEMANTICS' && !e.children.length ? ' ' + e.textContent : '')).trim().replace(/\\s+/g, ' ');
  if (!l) continue; const b = e.getBoundingClientRect(); if (b.width < 4 || b.height < 4 || b.bottom < 0 || b.top > 640) continue;
  r.push(Math.round(b.y) + ' ' + (e.getAttribute('role') || e.tagName.toLowerCase()).slice(0, 6) + ' ' + l.slice(0, 80)); }
  return [...new Set(r)]; }"""

if __name__ == '__main__':
    telas = json.load(open(sys.argv[1], encoding='utf-8'))
    pasta = sys.argv[2]; os.makedirs(pasta, exist_ok=True)
    with sync_playwright() as pw:
        ctx, pg = g.abrir(pw)
        pg.evaluate(LISTAR); pg.wait_for_timeout(1500)
        for nome, acoes in telas:
            erro = ''
            for a in acoes:
                try: g.fazer(pg, a); pg.wait_for_timeout(900)
                except Exception as e: erro = f'FALHOU {a}: {e}'; break
            pg.wait_for_timeout(1500)
            pg.screenshot(path=os.path.join(pasta, nome + '.png'))
            ls = pg.evaluate(LISTAR)
            open(os.path.join(pasta, nome + '.txt'), 'w', encoding='utf-8').write((erro + '\n' if erro else '') + '\n'.join(ls))
            print(nome, len(ls), erro, flush=True)
        ctx.close()
