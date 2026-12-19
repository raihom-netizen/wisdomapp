"""🎬 Vídeo REAL do WisdomApp: grava a tela do celular enquanto toca e digita, com a voz do Raio SINCRONIZADA.

Porte do `gravar_real.py` do Controle Total (padrão dos 4 projetos, dono 16–19/12/2026):
- tela do app inteira (1080×1920, em pé), sem faixa por cima, círculo amarelo em cada toque;
- cada fala começa NA HORA da ação que ela descreve; passo a passo para quem nunca usou;
- capa de ~1,2 s no início (Raio, selo do módulo, título, site) — é a miniatura da grade;
- conta demo com dados FICTÍCIOS (Maria Fulano de Tal, «… MODELO»).

    python gravar_real_wisdom.py <roteiro.json> [url]      # grava
    python gravar_real_wisdom.py subir <pasta real_x>         # sobe vídeo + prints no tema do Raio
    python gravar_real_wisdom.py capa <roteiro.json> <video>  # só refaz a capa

roteiro.json: {"chave": "ini_painel", "modulo": "inicio", "titulo": "Conhecer o Início", "emoji": "🏠",
               "preparar": [[ação]...], "passos": [{"titulo": "...", "fala": "...", "acoes": [[ação]...]}]}
ações: ["tocar","texto"(,n)] · ["mostrar","texto"] · ["tocarjs","texto"] · ["tocarabaixo","item","botão"]
       · ["clicar",x,y] · ["digitar","texto"] · ["tecla","Enter"] · ["rolar",x,y,dy] · ["esperar",s]
       · ["ir","#/rota"] · ["recarregar"] · ["js","código"]          (coordenadas da tela 360×640)
Texto: «=texto» igual exato · «#texto» só campo de digitar.

Saída: ../real/<chave>/video.mp4 + capa.jpg + 01.png… + loja/{iphone,android}/NN.png + roteiro.json
+ resumo_instagram.txt; cópias em D:\\TEMPORARIOS\\WisdomApp_videos_reais e WisdomApp_prints_loja.
"""
import base64, json, os, re, shutil, subprocess, sys, time, urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import midia  # noqa: E402
from PIL import Image, ImageDraw, ImageFilter  # noqa: E402

AQUI = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.join(AQUI, '..', 'real')
PERFIL = os.environ.get('WISDOM_PERFIL') or os.path.join(os.environ.get('LOCALAPPDATA', AQUI), 'wisdom_prints_perfil')  # já logado na conta demo
CHROME = r'C:\Program Files\Google\Chrome\Application\chrome.exe'
DEST = r'D:\TEMPORARIOS\WisdomApp_videos_reais'
DEST_LOJA = r'D:\TEMPORARIOS\WisdomApp_prints_loja\videos'
URL = 'https://wisdomapp-b9e98.web.app/'
W, H = 1080, 1920

TOQUE = """
(() => {
  if (window.__toque) return; window.__toque = 1;
  const st = document.createElement('style');
  st.textContent = '@keyframes tq{0%{transform:translate(-50%,-50%) scale(.4);opacity:.95}100%{transform:translate(-50%,-50%) scale(1.6);opacity:0}}' +
    '.tq{position:fixed;width:46px;height:46px;border-radius:50%;background:rgba(255,200,0,.45);border:3px solid rgba(255,170,0,.95);' +
    'pointer-events:none;z-index:2147483647;animation:tq .7s ease-out forwards}';
  document.documentElement.appendChild(st);
})();
"""

ACHAR = """(t) => {
  const ph = document.querySelector('flt-semantics-placeholder'); if (ph) ph.click();
  const campo = t.startsWith('#'); if (campo) t = t.slice(1);
  const exato = t.startsWith('='); t = (exato ? t.slice(1) : t).toLowerCase(); const r = [];
  for (const e of document.querySelectorAll('flt-semantics, input, textarea')) {
    const l = ((e.getAttribute('aria-label') || '') + ' ' + (e.getAttribute('placeholder') || '') + ' ' + (e.tagName === 'FLT-SEMANTICS' && !e.children.length ? e.textContent : '')).trim().toLowerCase();
    const ln = l.replace(/\\s+/g, ' ');
    if (exato ? (l !== t && ln !== t && l.split('\\n')[0].trim() !== t) : !ln.includes(t)) continue;
    if (campo && !['INPUT', 'TEXTAREA'].includes(e.tagName)) continue;
    const b = e.getBoundingClientRect(); if (b.width < 4 || b.height < 4) continue;
    r.push([b.x + b.width / 2, b.y + b.height / 2, b.width * b.height, b.y]);
  }
  r.sort((a, b) => a[2] - b[2]); return r;
}"""

# Toque NO nó de acessibilidade que está no ponto (o clique do mouse caía em nós errados — lição do CT 17/12).
TOCAR_XY = """([x, y]) => {
  const d = document.createElement('div'); d.className = 'tq'; d.style.left = x + 'px'; d.style.top = y + 'px';
  document.documentElement.appendChild(d); setTimeout(() => d.remove(), 800);
  const els = document.elementsFromPoint(x, y);
  const inp = els.find(e => ['INPUT', 'TEXTAREA'].includes(e.tagName));
  if (inp) { let p = inp.parentElement; while (p && p.tagName !== 'FLT-SEMANTICS') p = p.parentElement;
    if (p) p.click(); inp.focus(); return 'campo'; }
  const ok = e => e.tagName === 'FLT-SEMANTICS' && (['button', 'link', 'checkbox', 'radio', 'tab', 'menuitem', 'switch', 'option'].includes(e.getAttribute('role')) || e.hasAttribute('flt-tappable'));
  let alvo = els.find(ok);
  if (!alvo) { const f = els.find(e => e.tagName === 'FLT-SEMANTICS'); let p = f; while (p && !ok(p)) p = p.parentElement; alvo = p || f; }
  if (!alvo) return 'nada';
  alvo.click(); return alvo.getAttribute('aria-label') || alvo.textContent.slice(0, 30);
}"""

ROLAR_JS = """async ([x, y, dy]) => {
  const sc = e => e && e.tagName === 'FLT-SEMANTICS' && /scroll|auto/.test(getComputedStyle(e).overflowY) && e.scrollHeight > e.clientHeight + 2;
  let e = document.elementsFromPoint(x, y).find(sc);
  if (!e) e = [...document.querySelectorAll('flt-semantics')].filter(sc).filter(e => { const b = e.getBoundingClientRect(); return b.height > 120 && b.top < y && b.bottom > y - 200; })
    .sort((a, b) => b.getBoundingClientRect().height - a.getBoundingClientRect().height)[0];
  if (!e) return false;
  const passos = Math.max(4, Math.round(Math.abs(dy) / 25)), p = dy / passos;
  const ini = e.scrollTop;
  for (let i = 1; i <= passos; i++) { e.scrollTop = ini + p * i; await new Promise(r => setTimeout(r, 30)); }
  return true;
}"""

SCROLLTOP = "[...document.querySelectorAll('flt-semantics')].filter(e => /scroll|auto/.test(getComputedStyle(e).overflowY)).map(e => Math.round(e.scrollTop)).join(',')"

ROLAR_X = 180
ROLAR_Y = 380  # onde a rolagem automática acontece; ['rolary', y] muda (ex.: janela que sobe de baixo)
CIMA = 60
BAIXO = 632


def tocar_xy(pg, x, y):
    pg.wait_for_timeout(150)
    return pg.evaluate(TOCAR_XY, [x, y])


def rolar(pg, x, y, dy):
    if not pg.evaluate(ROLAR_JS, [x, y, dy]):
        passo = 60 if dy > 0 else -60
        for _ in range(int(abs(dy) / 60)): pg.mouse.wheel(0, passo); pg.wait_for_timeout(18)


def achar(pg, texto, n=0):
    """Rola com suavidade até o texto aparecer; devolve (x, y) do centro."""
    virou = None; ajustou = False
    for _ in range(40):
        r = pg.evaluate(ACHAR, texto)
        fora = [e for e in r if CIMA < e[1] < BAIXO and not (8 < e[0] < 352)]
        r = [e for e in r if 8 < e[0] < 352]
        if fora and not [e for e in r if CIMA < e[1] < BAIXO]:
            f = fora[0]
            pg.evaluate("""([x, y, dx]) => { const e = [...document.querySelectorAll('flt-semantics')].find(e => { const b = e.getBoundingClientRect();
              return /scroll|auto/.test(getComputedStyle(e).overflowX) && e.scrollWidth > e.clientWidth + 2 && b.top <= y && b.bottom >= y; });
              if (e) e.scrollLeft += dx; }""", [180, f[1], 120 if f[0] > 180 else -120])
            pg.wait_for_timeout(300); continue
        vis = sorted([e for e in r if CIMA < e[1] < BAIXO], key=lambda e: e[3])
        if len(vis) > n and vis[n][1] > BAIXO - 50 and not ajustou:
            ajustou = True
            rolar(pg, ROLAR_X, ROLAR_Y, 150); pg.wait_for_timeout(250); continue
        if len(vis) > n:
            v = sorted(vis[:], key=lambda e: e[2])[0] if n == 0 else vis[n]
            return v[0], v[1]
        dy = 240
        if r and all(e[1] <= CIMA for e in r) and not virou: dy = -240
        if virou == 'cima': dy = -240
        antes = pg.evaluate(SCROLLTOP)
        if os.environ.get('DEP'): print('achar', texto, [tuple(int(v) for v in e[:2]) for e in r][:4], dy, antes, flush=True)
        rolar(pg, ROLAR_X, ROLAR_Y, dy); pg.wait_for_timeout(250)
        if pg.evaluate(SCROLLTOP) == antes:
            virou = 'baixo' if dy < 0 else 'cima'
    try: pg.screenshot(path=os.path.join(os.environ.get('TEMP', '.'), 'gravar_erro.png'))
    except Exception: pass
    raise RuntimeError(f'não achei na tela: {texto}')


def fazer(pg, a):
    global ROLAR_Y
    k = a[0]
    if k == 'tocarjs':
        x, y = achar(pg, a[1]); pg.wait_for_timeout(350); x, y = achar(pg, a[1])
        pg.wait_for_timeout(150)
        pg.evaluate("""([x, y, t]) => { const d = document.createElement('div'); d.className = 'tq';
          d.style.left = x + 'px'; d.style.top = y + 'px'; document.documentElement.appendChild(d); setTimeout(() => d.remove(), 800);
          const e = [...document.querySelectorAll('flt-semantics')].filter(e => (e.getAttribute('aria-label') || e.textContent).trim().toLowerCase().includes(t.toLowerCase()))
            .find(e => { const b = e.getBoundingClientRect(); return Math.abs(b.x + b.width / 2 - x) < 30 && Math.abs(b.y + b.height / 2 - y) < 30; });
          let p = e; while (p && p.getAttribute('role') !== 'button' && p.getAttribute('flt-tappable') === null) p = p.parentElement;
          (p || e).click(); }""", [x, y, a[1].lstrip('=#')])
        pg.evaluate(TOQUE); return
    if k == 'tocarabaixo':
        x, y = achar(pg, a[1])
        for _ in range(12):
            if y < (230 if ROLAR_Y == 380 else ROLAR_Y - 70): break
            rolar(pg, ROLAR_X, ROLAR_Y, 120); pg.wait_for_timeout(200); x, y = achar(pg, a[1])
        pg.wait_for_timeout(350); x, y = achar(pg, a[1])
        bs = sorted([e for e in pg.evaluate(ACHAR, a[2]) if e[1] > y and 8 < e[0] < 352 and e[1] < BAIXO], key=lambda e: e[1])
        if not bs: raise RuntimeError(f'não achei {a[2]} abaixo de {a[1]}')
        tocar_xy(pg, bs[0][0], bs[0][1]); pg.evaluate(TOQUE); return
    if k == 'tocarrel':
        # ['tocarrel', texto, dx, dy]: toca num ponto relativo ao canto do cartão que contém o texto (botões fundidos no rótulo)
        achar(pg, a[1]); pg.wait_for_timeout(300)
        r = pg.evaluate("""([t, c, b]) => { const v = [...document.querySelectorAll('flt-semantics')].filter(e => (e.getAttribute('aria-label') || '').includes(t))
          .map(e => e.getBoundingClientRect()).filter(r => r.top > c && r.top < b - 40).sort((p, q) => p.width * p.height - q.width * q.height);
          return v.length ? [v[0].left, v[0].top] : null; }""", [a[1], CIMA, BAIXO])
        if not r: raise RuntimeError(f'não achei o cartão: {a[1]}')
        tocar_xy(pg, r[0] + a[2], r[1] + a[3]); pg.evaluate(TOQUE); return
    if k in ('tocar', 'mostrar'):
        n = a[2] if len(a) > 2 else 0
        x, y = achar(pg, a[1], n=n)
        pg.wait_for_timeout(350); x, y = achar(pg, a[1], n=n)
        if k == 'tocar':
            tocar_xy(pg, x, y); pg.wait_for_timeout(450)
            if a[1].startswith('#'):
                for _ in range(2):
                    if pg.evaluate("['INPUT','TEXTAREA'].includes((document.activeElement||{}).tagName)"): break
                    x, y = achar(pg, a[1]); tocar_xy(pg, x, y); pg.wait_for_timeout(450)
        pg.evaluate(TOQUE); return
    if k == 'clicar': tocar_xy(pg, a[1], a[2])
    elif k == 'digitar': pg.keyboard.type(a[1], delay=75)
    elif k == 'tecla': pg.keyboard.press(a[1])
    elif k == 'rolar': rolar(pg, a[1], a[2], a[3])
    elif k == 'rolary':
        ROLAR_Y = a[1]
    elif k == 'roda':
        pg.mouse.move(a[1], a[2]); passo = 40 if a[3] > 0 else -40
        for _ in range(int(abs(a[3]) / 40)): pg.mouse.wheel(0, passo); pg.wait_for_timeout(25)
    elif k == 'esperar': pg.wait_for_timeout(int(a[1] * 1000))
    elif k == 'ir':
        pg.evaluate("h => { location.hash = h }", a[1]); pg.wait_for_timeout(int((a[2] if len(a) > 2 else 3) * 1000))
    elif k == 'recarregar':
        pg.reload(); pg.wait_for_timeout(int((a[1] if len(a) > 1 else 12) * 1000))
    elif k == 'js': pg.evaluate(a[1])
    pg.evaluate(TOQUE)


def abrir(pw):
    ctx = pw.chromium.launch_persistent_context(
        PERFIL, executable_path=CHROME, headless=False,
        viewport={'width': 360, 'height': 640}, device_scale_factor=3, is_mobile=True, has_touch=False,
        locale='pt-BR', args=['--window-size=400,780', '--force-device-scale-factor=3'])
    pg = ctx.pages[0] if ctx.pages else ctx.new_page()
    pg.goto(URL); pg.wait_for_timeout(1500)
    pg.evaluate("() => localStorage.setItem('flutter.app_idioma', JSON.stringify('pt_BR'))")
    pg.reload(); pg.wait_for_timeout(14000); pg.evaluate(TOQUE)
    # Liga a acessibilidade do Flutter (sem ela não há rótulos para achar os botões).
    for _ in range(10):
        pg.evaluate("() => { const ph = document.querySelector('flt-semantics-placeholder'); if (ph) ph.click(); }")
        pg.wait_for_timeout(1000)
        if pg.evaluate("() => document.querySelectorAll('flt-semantics').length") > 5: break
    return ctx, pg


DEMO_UID = 'G6E0cs9LfSP6i9blArt0CnJBBdN2'
FS = 'https://firestore.googleapis.com/v1/projects/wisdomapp-b9e98/databases/(default)/documents'


def limpar_demo(colecoes, desde):
    """Apaga da conta demo o que o vídeo criou (docs criados depois de `desde`, UTC ISO)."""
    if not colecoes: return
    import urllib.request
    tok = midia.token(); H = {'Authorization': 'Bearer ' + tok}
    n = 0
    for c in colecoes:
        pt = ''
        while True:
            u = f'{FS}/users/{DEMO_UID}/{c}?pageSize=300' + (f'&pageToken={pt}' if pt else '')
            d = json.load(urllib.request.urlopen(urllib.request.Request(u, headers=H)))
            for doc in d.get('documents', []):
                if doc.get('createTime', '') >= desde:
                    urllib.request.urlopen(urllib.request.Request('https://firestore.googleapis.com/v1/' + doc['name'], headers=H, method='DELETE')); n += 1
            pt = d.get('nextPageToken', '')
            if not pt: break
    print('limpeza da demo:', n, 'documento(s) apagado(s)', flush=True)


def gravar(rot, url=URL):
    global ROLAR_X, ROLAR_Y, CIMA
    from playwright.sync_api import sync_playwright
    ROLAR_X = rot.get('rolar_x', 180); ROLAR_Y = 380; CIMA = 60
    k = rot['chave']
    out = os.path.join(BASE, k); tmp = os.path.join(out, '_tmp')
    shutil.rmtree(out, ignore_errors=True); os.makedirs(tmp)
    tok = midia.token(); durs = []
    for i, p in enumerate(rot['passos']):
        m = os.path.join(tmp, f'f{i:02d}.mp3')
        if not p.get('fala'):  # passo sem narração (ex.: aula só com música): silêncio de `segundos`
            subprocess.run([midia.FF, '-y', '-f', 'lavfi', '-i', 'anullsrc=r=24000:cl=mono', '-t', str(p.get('segundos', 4)), m], check=True, capture_output=True)
            durs.append(float(p.get('segundos', 4))); continue
        for t in range(3):
            try: midia.falar(p['fala'], m, tok); break
            except Exception:
                if t == 2: raise
                time.sleep(3); tok = midia.token()
        durs.append(midia.dur(m))
    inicio_gravacao = time.strftime('%Y-%m-%dT%H:%M:%S', time.gmtime(time.time() - 5))
    with sync_playwright() as pw:
        ctx, pg = abrir(pw)
        for a in rot.get('preparar', []): fazer(pg, a)
        CIMA = rot.get('cima', 60)
        quadros = []
        cdp = ctx.new_cdp_session(pg)

        def quadro(ev):
            q = os.path.join(tmp, f'fr{len(quadros):05d}.jpg')
            open(q, 'wb').write(base64.b64decode(ev['data']))
            quadros.append((ev['metadata']['timestamp'], q))
            try: cdp.send('Page.screencastFrameAck', {'sessionId': ev['sessionId']})
            except Exception: pass
        cdp.on('Page.screencastFrame', quadro)
        cdp.send('Page.startScreencast', {'format': 'jpeg', 'quality': 92, 'maxWidth': 1080, 'maxHeight': 1920})
        pg.wait_for_timeout(1200)
        t0 = time.time(); marcas = []
        for i, p in enumerate(rot['passos']):
            ini = time.time(); marcas.append(ini - t0)
            for a in p['acoes']: fazer(pg, a)
            falta = durs[i] + 0.45 - (time.time() - ini)
            if falta > 0: pg.wait_for_timeout(int(falta * 1000))
            pg.screenshot(path=os.path.join(out, f'{i + 1:02d}.png'))
            if rot.get('borrar'):
                im = Image.open(os.path.join(out, f'{i + 1:02d}.png'))
                for bx, by, bw, bh in rot['borrar']:
                    caixa = (bx, by, bx + bw, by + bh); im.paste(im.crop(caixa).filter(ImageFilter.GaussianBlur(14)), caixa)
                im.save(os.path.join(out, f'{i + 1:02d}.png'))
        pg.wait_for_timeout(1200)
        t1 = time.time()
        cdp.send('Page.stopScreencast')
        for a in rot.get('depois', []):  # desfaz o que o vídeo mudou (fora do vídeo)
            try: fazer(pg, a)
            except Exception as e: print('depois falhou:', e)
        ctx.close()
    limpar_demo(rot.get('limpar', []), inicio_gravacao)
    antes = [q for q in quadros if q[0] <= t0]
    usar = ([(t0, antes[-1][1])] if antes else []) + [q for q in quadros if t0 < q[0] < t1]
    lst = []
    for j, (ts, q) in enumerate(usar):
        nx = usar[j + 1][0] if j + 1 < len(usar) else t1
        lst.append(f"file '{q}'\nduration {max(0.001, nx - ts):.4f}\n")
    lst.append(f"file '{usar[-1][1]}'\n")
    open(os.path.join(tmp, 'lista.txt'), 'w', encoding='utf-8').write(''.join(lst).replace('\\', '/'))
    fim = t1 - t0
    cmd = [midia.FF, '-y', '-f', 'concat', '-safe', '0', '-i', os.path.join(tmp, 'lista.txt')]
    for i in range(len(durs)): cmd += ['-i', os.path.join(tmp, f'f{i:02d}.mp3')]
    fa = ''.join(f'[{i + 1}:a]adelay={int(m * 1000)}|{int(m * 1000)}[a{i}];' for i, m in enumerate(marcas))
    fa += ''.join(f'[a{i}]' for i in range(len(durs))) + f'amix=inputs={len(durs)}:normalize=0,apad[a]'
    borra = ''.join(f',delogo=x={b[0]}:y={b[1]}:w={b[2]}:h={b[3]}' for b in rot.get('borrar', []))  # dado real (ex.: e-mail no topo)
    cmd += ['-filter_complex', f'[0:v]fps=30,scale=1080:1920:force_original_aspect_ratio=decrease,pad=1080:1920:(ow-iw)/2:(oh-ih)/2{borra},format=yuv420p[v];{fa}',
            '-map', '[v]', '-map', '[a]', '-c:v', 'libx264', '-preset', 'medium', '-crf', '20', '-c:a', 'aac', '-b:a', '160k',
            '-t', f'{fim:.2f}', '-movflags', '+faststart', os.path.join(out, 'video.mp4')]
    subprocess.run(cmd, check=True, capture_output=True)
    com_capa(os.path.join(out, 'video.mp4'), rot, tmp)
    if rot.get('musica'):  # trilha de louvor ORIGINAL (trilha_louvor.py) ao fundo
        import trilha_louvor
        v = os.path.join(out, 'video.mp4'); w = os.path.join(tmp, 'trilha.wav'); sai = os.path.join(tmp, 'com_musica.mp4')
        trilha_louvor.gerar(w, midia.dur(v) + 0.5)
        vol = 0.55 if not any(p.get('fala') for p in rot['passos']) else 0.12
        subprocess.run([midia.FF, '-y', '-i', v, '-i', w, '-filter_complex',
                        f'[1:a]volume={vol}[m];[0:a][m]amix=inputs=2:duration=first:normalize=0[a]',
                        '-map', '0:v', '-map', '[a]', '-c:v', 'copy', '-c:a', 'aac', '-b:a', '160k', '-movflags', '+faststart', sai],
                       check=True, capture_output=True)
        shutil.move(sai, v)
    try: prints_loja(out, rot)
    except Exception as e: print('prints da loja falharam:', e)
    json.dump({**{x: rot[x] for x in ('chave', 'modulo', 'titulo', 'emoji')},
               'passos': [[i, p['titulo']] for i, p in enumerate(rot['passos'])], 'falas': [p.get('fala', '') for p in rot['passos']]},
              open(os.path.join(out, 'roteiro.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    open(os.path.join(out, 'resumo_instagram.txt'), 'w', encoding='utf-8').write(legenda(rot))
    shutil.rmtree(tmp, ignore_errors=True)
    os.makedirs(DEST, exist_ok=True)
    shutil.copy(os.path.join(out, 'video.mp4'), os.path.join(DEST, f"{MODULOS.get(rot['modulo'], MODULOS['inicio'])[0]} - {limpo(rot['titulo'])}.mp4"))
    print(f'ok {out}: {len(durs)} passos, {fim:.0f}s, {len(usar)} quadros', flush=True)


# ── capa, prints de loja e legenda ─────────────────────────────────────────
MODULOS = {  # nome, cor do degradê, cor do selo (as cores dos módulos do app)
    'inicio': ('Início', '#0369A1', '#0284C7'), 'financeiro': ('Financeiro', '#047857', '#16A34A'),
    'objetivos': ('Objetivos', '#B45309', '#D97706'), 'agenda': ('Agenda', '#1D4ED8', '#2563EB'),
    'investimentos': ('Investimentos', '#0F766E', '#0D9488'), 'cursos': ('Cursos e Dicas', '#9D174D', '#DB2777'),
    'configuracoes': ('Configurações', '#334155', '#475569'), 'planos': ('Planos', '#6D28D9', '#7C3AED'),
    'raio': ('Raio', '#0C2D6B', '#D97706')}


def limpo(t):
    return re.sub(r'[\U0001F000-\U0001FFFF\u2600-\u27BF\uFE0F\u200D:/\\?*"<>|]', '', t).strip()


def f(tam, negrito=True):
    return midia.fonte(midia.F_BOLD if negrito else midia.F_REG, tam)


def quebra(d, texto, ft, larg, maxl):
    ls, at = [], ''
    for p in texto.split():
        t = (at + ' ' + p).strip()
        if d.textlength(t, font=ft) <= larg: at = t
        else:
            if not at: return None
            ls.append(at); at = p
    if at: ls.append(at)
    return ls if len(ls) <= maxl else None


AZUL = '#0369A1'  # fundo das capas e prints: o azul do Início, igual em todos os módulos
LOGO = os.path.join(AQUI, '..', '..', '..', 'assets', 'images', 'icon_no_bg.png')


def logo_app(tam):
    """Logo do WISDOMAPP (escudo) recortada — o PNG tem uma linha tracejada solta na borda."""
    try:
        lg = Image.open(LOGO).convert('RGBA').crop((180, 95, 845, 905))
        lg = lg.crop(lg.split()[-1].point(lambda a: 255 if a > 40 else 0).getbbox())
        k = tam / max(lg.size)
        return lg.resize((int(lg.width * k), int(lg.height * k)), Image.LANCZOS)
    except Exception:
        return None


def capa(rot, saida):
    nome, _, c2 = MODULOS.get(rot['modulo'], MODULOS['inicio'])
    im = midia.degrade(W, H, '#0B1F4B', AZUL).convert('RGBA')  # dono: «quero o azul mesmo» em todas
    d = ImageDraw.Draw(im)
    # Dono (19/12/2026): «capa igual Controle Total, porém também com a logo WISDOMAPP» —
    # «a logo WISDOMAPP primeiro», «sem fundo, sobre o azul»: logo à esquerda direto no degradê
    # (só uma sombra suave para destacar), Raio à direita.
    lg = logo_app(430)
    if lg:
        lx, ly = 60 + (440 - lg.width) // 2, 345 + (470 - lg.height) // 2
        sombra = Image.new('RGBA', im.size, (0, 0, 0, 0))
        sombra.paste((0, 0, 0, 120), (lx + 8, ly + 14), lg.split()[-1])
        im.alpha_composite(sombra.filter(ImageFilter.GaussianBlur(18)))
        im.alpha_composite(lg, (lx, ly))
    ic = midia.icone(470)
    if ic: im.alpha_composite(ic, (550, 340))
    d = ImageDraw.Draw(im)
    d.text((W // 2, 850), 'Wisdom App - Sabedoria Financeira', font=f(50), fill='#FDE68A', anchor='ma')
    selo = rot.get('selo') or nome.upper()
    fm = f(40); tw = d.textlength(selo, font=fm)
    d.rounded_rectangle([(W - tw) / 2 - 30, 960, (W + tw) / 2 + 30, 1030], 35, fill=c2)
    d.text((W // 2, 995), selo, font=fm, fill='white', anchor='mm')
    t = limpo(rot['titulo']); ls = None
    for tam in (76, 68, 60, 54, 48):
        ls = quebra(d, t, f(tam), 740, 3)
        if ls: break
    y = 1090
    for l in ls or [t]:
        d.text((W // 2, y), l, font=f(tam), fill='white', anchor='ma'); y += int(tam * 1.18)
    d.text((W // 2, y + 40), 'Raio · seu Assessor Digital', font=f(40, False), fill=(220, 235, 255), anchor='ma')
    d.text((W // 2, H - 140), 'wisdomapp.com.br', font=f(42), fill='#FDE68A', anchor='ma')
    d.text((W // 2, H - 80), 'Gravado na tela do celular · dados fictícios', font=f(28, False), fill=(200, 215, 240), anchor='ma')
    im.convert('RGB').save(saida, quality=94)
    return saida


def com_capa(video, rot, tmp, seg=1.2):
    os.makedirs(tmp, exist_ok=True)
    cp = capa(rot, os.path.join(os.path.dirname(video), 'capa.jpg'))
    sai = os.path.join(tmp, 'com_capa.mp4')
    cmd = [midia.FF, '-y', '-loop', '1', '-t', f'{seg}', '-i', cp, '-f', 'lavfi', '-t', f'{seg}',
           '-i', 'anullsrc=r=44100:cl=stereo', '-i', video, '-filter_complex',
           '[0:v]scale=1080:1920,fps=30,format=yuv420p,setsar=1[c];[2:v]fps=30,format=yuv420p,setsar=1[v];'
           '[2:a]aresample=44100,aformat=channel_layouts=stereo[b];[c][1:a][v][b]concat=n=2:v=1:a=1[vv][aa]',
           '-map', '[vv]', '-map', '[aa]', '-c:v', 'libx264', '-preset', 'medium', '-crf', '20', '-c:a', 'aac',
           '-b:a', '160k', '-movflags', '+faststart', sai]
    subprocess.run(cmd, check=True, capture_output=True)
    shutil.move(sai, video)


LOJAS = {'iphone': (1206, 2622), 'android': (1080, 1920)}


def print_loja(tela, leg, rot, w, h):
    nome, _, c2 = MODULOS.get(rot['modulo'], MODULOS['inicio'])
    im = midia.degrade(w, h, '#0B1F4B', AZUL).convert('RGBA')
    d = ImageDraw.Draw(im); k = w / 1080
    ic = midia.icone(int(170 * k))
    if ic: im.alpha_composite(ic, (int(40 * k), int(50 * k)))
    selo = nome.upper(); fm = f(int(34 * k)); x0 = int(230 * k)
    tw = d.textlength(selo, font=fm)
    d.rounded_rectangle([x0, int(70 * k), x0 + tw + 44 * k, int(130 * k)], int(30 * k), fill=c2)
    d.text((x0 + 22 * k, int(100 * k)), selo, font=fm, fill='white', anchor='lm')
    ls = None
    for tam in (64, 58, 52, 46):
        ls = quebra(d, leg, f(int(tam * k)), w - int(300 * k), 2)
        if ls: break
    y = int(150 * k)
    for l in ls or [leg]:
        d.text((x0, y), l, font=f(int(tam * k)), fill='white'); y += int(tam * k * 1.15)
    topo = max(int(300 * k), y + int(30 * k))
    sc = Image.open(tela).convert('RGB')
    alt = h - topo - int(60 * k); larg = int(sc.width * alt / sc.height)
    if larg > w - int(80 * k):
        sobra = alt; larg = w - int(80 * k); alt = int(sc.height * larg / sc.width); topo += (sobra - alt) // 3
    sc = sc.resize((larg, alt), Image.LANCZOS); xs = (w - larg) // 2
    sombra = Image.new('RGBA', im.size, (0, 0, 0, 0))
    ImageDraw.Draw(sombra).rounded_rectangle([xs - 6, topo + 10, xs + larg + 6, topo + alt + 16], int(44 * k), fill=(0, 0, 0, 110))
    im.alpha_composite(sombra.filter(ImageFilter.GaussianBlur(14)))
    masc = Image.new('L', (larg, alt), 0); ImageDraw.Draw(masc).rounded_rectangle([0, 0, larg, alt], int(40 * k), fill=255)
    im.paste(sc, (xs, topo), masc)
    return im.convert('RGB')


def prints_loja(out, rot):
    for qual, (w, h) in LOJAS.items():
        pasta = os.path.join(out, 'loja', qual); os.makedirs(pasta, exist_ok=True)
        dest = os.path.join(DEST_LOJA, qual, rot['chave']); os.makedirs(dest, exist_ok=True)
        for n, p in enumerate(rot['passos'], 1):
            tela = os.path.join(out, f'{n:02d}.png')
            if not os.path.exists(tela): continue
            arq = os.path.join(pasta, f'{n:02d}.png')
            print_loja(tela, p['titulo'], rot, w, h).save(arq, optimize=True)
            shutil.copy(arq, os.path.join(dest, f'{n:02d}.png'))


SOBRE = {
    'inicio': ['🏠 Seu mês numa tela só', '⏰ Contas a pagar e a receber em destaque', '📖 Dica financeira do dia com versículo',
               '👁️ Esconda os valores com um toque'],
    'financeiro': ['💰 Receitas, despesas e contas fixas num só lugar', '🏦 Bancos, cartões e saldo sempre em dia',
                   '✅ Baixa de pagamento em dois toques', '📊 Relatórios e gráficos do mês'],
    'objetivos': ['🎯 Casa, viagem, carro ou reserva com meta e prazo', '🐷 Projeto 52 semanas automático',
                  '📈 Depósitos e progresso em gráficos', '💡 Veja quanto falta para conquistar'],
    'agenda': ['📅 Compromissos coloridos no calendário', '🔁 Séries e compromissos que se repetem',
               '⏰ Lembrete e despertador na hora certa', '♻️ Lixeira para restaurar o que apagou'],
    'investimentos': ['📈 CDB, Tesouro, ações e fundos juntos', '🧮 Rendimento com as taxas oficiais',
                      '💼 Quanto rendeu no dia, no mês e no ano', '💵 Líquido se resgatar hoje'],
    'cursos': ['🎓 Educação financeira bíblica em vídeo', '✅ Aulas curtas com progresso salvo',
               '📜 Certificado ao concluir', '💡 Dica financeira todo dia'],
    'configuracoes': ['💾 Backup no aparelho ou no Google Drive', '🧩 Rodapé com os módulos na sua ordem',
                      '🌗 Modo claro ou escuro', '🌐 Português, inglês e espanhol'],
    'planos': ['👑 Todos os módulos liberados', '🔄 Renovação simples', '🔒 Pagamento seguro', '🎁 Teste grátis antes de assinar'],
    'raio': ['⚡ Pergunte do jeito que você fala', '💬 Respostas em cartão colorido', '🧠 Aprende a sua rotina',
             '📲 Copie, mande no WhatsApp ou compartilhe'],
}
HASH = {
    'inicio': '#painel #resumo #financas', 'financeiro': '#financaspessoais #controlefinanceiro #orcamento',
    'objetivos': '#metasfinanceiras #desafio52semanas #guardardinheiro', 'agenda': '#agenda #organizacao #rotina',
    'investimentos': '#investimentos #rendafixa #tesourodireto', 'cursos': '#educacaofinanceira #cursos #aprendizado',
    'configuracoes': '#backup #personalizacao', 'planos': '#premium #assinatura', 'raio': '#assistentevirtual #inteligenciaartificial #raio'}


def legenda(rot):
    nome = MODULOS.get(rot['modulo'], MODULOS['inicio'])[0]
    nums = ['1️⃣', '2️⃣', '3️⃣', '4️⃣', '5️⃣', '6️⃣', '7️⃣', '8️⃣', '9️⃣', '🔟']
    l = [f"{rot['emoji']} {rot['titulo'].upper()} — {nome} no WISDOMAPP", '',
         rot.get('intro', '📱 Gravado de verdade na tela do celular: veja, passo a passo, como fazer no WISDOMAPP.'),
         '', '━━━━━━━━━━━━━━━', '📋 PASSO A PASSO', '']
    for n, p in enumerate(rot['passos']):
        l += [f"{nums[n] if n < 10 else n + 1} {p['titulo']}", f"   ↳ {p.get('fala') or p['titulo']}", '']
    l += ['━━━━━━━━━━━━━━━', f'✨ POR QUE USAR', ''] + SOBRE.get(rot['modulo'], []) + [
        '', '━━━━━━━━━━━━━━━', '📲 BAIXE AGORA (🔗 link na bio)', '', '🌐 Site oficial: https://wisdomapp.com.br',
        '🤖 Android (Google Play): https://play.google.com/store/apps/details?id=com.wisdomapp.app',
        '🍎 iPhone: App Store — procure «WISDOMAPP»', '', '🔒 Dados do vídeo são fictícios.', '',
        '#wisdomapp #sabedoriafinanceira #financasbiblicas #educacaofinanceira #controlefinanceiro ' + HASH.get(rot['modulo'], '')]
    return '\n'.join(l)


def subir(pasta):
    """Vídeo em pé + prints no tema `assessor_ajuda/<chave>` (texto do tema fica o do app)."""
    r = json.load(open(os.path.join(pasta, 'roteiro.json'), encoding='utf-8'))
    tok = midia.token(); chave = r['chave']; ts = time.strftime('%Y%m%d%H%M')
    base = f'assessor_midia/{chave}'
    videos = [{'url': midia.subir_arquivo(os.path.join(pasta, 'video.mp4'), f'{base}/{ts}_video_vertical.mp4', 'video/mp4', tok),
               'path': f'{base}/{ts}_video_vertical.mp4', 'titulo': r['titulo'], 'vertical': True}]
    imagens = []
    for n, (_, titulo) in enumerate(r['passos'], 1):
        p = os.path.join(pasta, f'{n:02d}.png')
        if not os.path.exists(p): continue
        imagens.append({'url': midia.subir_arquivo(p, f'{base}/{ts}_{n:02d}.png', 'image/png', tok),
                        'path': f'{base}/{ts}_{n:02d}.png', 'legenda': f'Passo {n} — {titulo}'})
    campos = {'chave': chave, 'videos': videos, 'imagens': imagens, 'ativo': True}
    mask = '&'.join('updateMask.fieldPaths=' + x for x in campos)
    doc = f'https://firestore.googleapis.com/v1/projects/{midia.PROJETO}/databases/(default)/documents/assessor_ajuda/{chave}?{mask}'
    body = json.dumps({'fields': {x: midia.fs_val(v) for x, v in campos.items()}}).encode()
    json.load(urllib.request.urlopen(urllib.request.Request(doc, body, {'Authorization': 'Bearer ' + tok, 'Content-Type': 'application/json'}, method='PATCH')))
    print(f'ok subiu {chave}: vídeo + {len(imagens)} prints', flush=True)


if __name__ == '__main__':
    if sys.argv[1] == 'subir':
        for p in sys.argv[2:]: subir(p)
    elif sys.argv[1] == 'capa':
        com_capa(sys.argv[3], json.load(open(sys.argv[2], encoding='utf-8')), os.path.join(os.path.dirname(sys.argv[3]), '_tmp_capa'))
        shutil.rmtree(os.path.join(os.path.dirname(sys.argv[3]), '_tmp_capa'), ignore_errors=True)
    else:
        gravar(json.load(open(sys.argv[1], encoding='utf-8')), sys.argv[2] if len(sys.argv) > 2 else URL)
