"""📱 Prints de LOJA do WisdomApp no padrão do Controle Total (dono, 19/12/2026:
«gere os prints igual está gravando o vídeo para o Controle Total», «tela real do
celular», «para os três idiomas»).

Tela REAL do app (Chrome em tamanho de celular/iPad, conta demo com dados
fictícios) dentro do quadro padrão: degradê, Raio, selo do módulo e legenda.

    python prints_loja_wisdom.py login            # abre a janela: o DONO entra com a conta demo
    python prints_loja_wisdom.py capturar         # telas reais pt/en/es (celular e iPad)
    python prints_loja_wisdom.py montar           # quadros prontos para as lojas

Saída: docs/assessor_midia/loja_wisdom/<idioma>/{iphone,ipad,android}/NN.png
(iPhone 1206×2622 · iPad 13" 2064×2752 · Play 1080×1920) + cópia em
D:\\TEMPORARIOS\\WisdomApp_prints_loja.
"""
import json, os, shutil, sys, time

from PIL import Image, ImageDraw, ImageFilter, ImageFont

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
import midia  # noqa: E402

URL = 'https://wisdomapp-b9e98.web.app/'
PERFIL = os.path.join(os.environ.get('LOCALAPPDATA', AQUI), 'wisdom_prints_perfil')
CHROME = r'C:\Program Files\Google\Chrome\Application\chrome.exe'
SAIDA = os.path.join(AQUI, '..', 'loja_wisdom')
TELAS = os.path.join(SAIDA, '_telas')
DEST = r'D:\TEMPORARIOS\WisdomApp_prints_loja'
F_B = r'C:\Windows\Fonts\segoeuib.ttf'
F_R = r'C:\Windows\Fonts\segoeui.ttf'

APARELHOS = {
    'cel': {'viewport': {'width': 402, 'height': 874}, 'dpr': 3, 'mobile': True},
    'ipad': {'viewport': {'width': 1032, 'height': 1376}, 'dpr': 2, 'mobile': False},
}
LOJAS = {'iphone': ('cel', 1206, 2622), 'android': ('cel', 1080, 1920), 'ipad': ('ipad', 2064, 2752)}

# Passos: (chave, selo, cor, rótulo do módulo no rodapé (pt), {idioma: legenda})
MODULO = {
    'pt': {'Início': 'Início', 'Financeiro': 'Financeiro', 'Agenda': 'Agenda', 'Objetivo': 'Objetivo',
           'Cursos': 'Cursos', 'Configurações': 'Configurações'},
    'en': {'Início': 'Home', 'Financeiro': 'Finance', 'Agenda': 'Calendar', 'Objetivo': 'Goal',
           'Cursos': 'Courses', 'Configurações': 'Settings'},
    'es': {'Início': 'Inicio', 'Financeiro': 'Finanzas', 'Agenda': 'Agenda', 'Objetivo': 'Objetivo',
           'Cursos': 'Cursos', 'Configurações': 'Configuración'},
}
PASSOS = [
    ('inicio', 'Início', '#0E7490', {
        'pt': 'Sua vida financeira com sabedoria', 'en': 'Your finances with biblical wisdom',
        'es': 'Tus finanzas con sabiduría bíblica'}, {'pt': 'INÍCIO', 'en': 'HOME', 'es': 'INICIO'}),
    ('financeiro', 'Financeiro', '#047857', {
        'pt': 'Receitas e despesas em segundos', 'en': 'Income and expenses in seconds',
        'es': 'Ingresos y gastos en segundos'}, {'pt': 'FINANCEIRO', 'en': 'FINANCE', 'es': 'FINANZAS'}),
    ('agenda', 'Agenda', '#1D4ED8', {
        'pt': 'Agenda e compromissos com lembretes', 'en': 'Calendar and appointments with reminders',
        'es': 'Agenda y compromisos con recordatorios'}, {'pt': 'AGENDA', 'en': 'CALENDAR', 'es': 'AGENDA'}),
    ('objetivos', 'Objetivo', '#BE185D', {
        'pt': 'Metas e Projeto 52 semanas', 'en': 'Goals and the 52-week project',
        'es': 'Metas y proyecto de 52 semanas'}, {'pt': 'OBJETIVOS', 'en': 'GOALS', 'es': 'METAS'}),
    ('cursos', 'Cursos', '#7C3AED', {
        'pt': 'Cursos e dicas com base na Bíblia', 'en': 'Courses and tips based on the Bible',
        'es': 'Cursos y consejos basados en la Biblia'}, {'pt': 'CURSOS', 'en': 'COURSES', 'es': 'CURSOS'}),
    ('raio', None, '#D97706', {
        'pt': 'Raio, seu assessor digital', 'en': 'Raio, your digital assistant',
        'es': 'Raio, tu asesor digital'}, {'pt': 'RAIO ⚡', 'en': 'RAIO ⚡', 'es': 'RAIO ⚡'}),
]

ACHAR = """(t) => {
  const ph = document.querySelector('flt-semantics-placeholder'); if (ph) ph.click();
  t = t.toLowerCase(); const r = [];
  for (const e of document.querySelectorAll('flt-semantics')) {
    const l = ((e.getAttribute('aria-label') || '') + ' ' + (!e.children.length ? e.textContent : '')).trim().toLowerCase();
    if (!(l === t || l.startsWith(t + '\\n') || l.split('\\n')[0].trim() === t)) continue;
    const b = e.getBoundingClientRect(); if (b.width < 4 || b.height < 4) continue;
    r.push([b.x + b.width / 2, b.y + b.height / 2, b.y]);
  }
  r.sort((a, b) => b[2] - a[2]); return r;  // o do rodapé (mais embaixo) primeiro
}"""


def _ctx(pw, ap):
    # 'login': só para entrar — janela baixa, cabe na tela.
    a = {'viewport': {'width': 402, 'height': 700}, 'dpr': 1, 'mobile': True} if ap == 'login' else APARELHOS[ap]
    return pw.chromium.launch_persistent_context(
        PERFIL, executable_path=CHROME, headless=False, viewport=a['viewport'],
        device_scale_factor=a['dpr'], is_mobile=a['mobile'], has_touch=False, locale='pt-BR',
        args=[f"--window-size={a['viewport']['width'] + 40},{a['viewport']['height'] + 140}"])


def login():
    from playwright.sync_api import sync_playwright
    with sync_playwright() as pw:
        ctx = _ctx(pw, 'login')
        pg = ctx.pages[0] if ctx.pages else ctx.new_page()
        pg.goto(URL)
        print('Janela aberta: entre com a conta demo. Fecho sozinho quando o app abrir (até 10 min).')
        for _ in range(120):
            pg.wait_for_timeout(5000)
            try:
                if pg.evaluate(ACHAR, 'Agenda') or pg.evaluate(ACHAR, 'Financeiro'):
                    print('ok: entrou'); pg.wait_for_timeout(4000); break
            except Exception:
                pass
        ctx.close()


def capturar(idiomas=('pt', 'en', 'es'), aparelhos=('cel', 'ipad')):
    from playwright.sync_api import sync_playwright
    with sync_playwright() as pw:
        for ap in aparelhos:
            ctx = _ctx(pw, ap)
            pg = ctx.pages[0] if ctx.pages else ctx.new_page()
            for idi in idiomas:
                pasta = os.path.join(TELAS, idi, ap); os.makedirs(pasta, exist_ok=True)
                pg.goto(URL); pg.wait_for_timeout(3000)
                pg.evaluate("v => localStorage.setItem('flutter.app_idioma', JSON.stringify(v))", 'pt_BR' if idi == 'pt' else idi)
                pg.goto(URL); pg.wait_for_timeout(14000)
                for n, (chave, mod, _c, _l, _s) in enumerate(PASSOS, 1):
                    if os.environ.get('SOMENTE') and chave not in os.environ['SOMENTE'].split(','): continue
                    if mod:
                        alvo = MODULO[idi][mod]
                        r = pg.evaluate(ACHAR, alvo)
                        if not r:  # 1.ª busca só liga a acessibilidade do Flutter
                            pg.wait_for_timeout(2500); r = pg.evaluate(ACHAR, alvo)
                        if not r:
                            print(f'  [{idi}/{ap}] não achei «{alvo}»'); continue
                        pg.mouse.click(r[0][0], r[0][1]); pg.wait_for_timeout(6000)
                    else:
                        pg.goto(URL + '#/raio'); pg.wait_for_timeout(9000)
                    pg.screenshot(path=os.path.join(pasta, f'{n:02d}_{chave}.png'))
                    print(f'  [{idi}/{ap}] {n:02d} {chave}')
                    if not mod:
                        pg.goto(URL); pg.wait_for_timeout(9000)
            pg.evaluate("() => localStorage.setItem('flutter.app_idioma', JSON.stringify('pt_BR'))")
            ctx.close()


def _fonte(p, t):
    return ImageFont.truetype(p, t)


def _quebra(d, txt, ft, larg, maxl):
    pal = txt.split(); ls = []; cur = ''
    for p in pal:
        t = (cur + ' ' + p).strip()
        if d.textlength(t, font=ft) <= larg: cur = t
        else:
            ls.append(cur); cur = p
    ls.append(cur)
    return ls if len(ls) <= maxl else None


def quadro(tela, legenda, selo, cor, w, h):
    im = midia.degrade(w, h, '#0B1F4B', cor).convert('RGBA')
    d = ImageDraw.Draw(im)
    k = w / 1080
    ic = midia.icone(int(170 * k))
    if ic: im.alpha_composite(ic, (int(40 * k), int(50 * k)))
    fm = _fonte(F_B, int(34 * k)); x0 = int(230 * k)
    tw = d.textlength(selo, font=fm)
    d.rounded_rectangle([x0, int(70 * k), x0 + tw + 44 * k, int(130 * k)], int(30 * k), fill='#D4A017')
    d.text((x0 + 22 * k, int(100 * k)), selo, font=fm, fill='white', anchor='lm')
    ls, tam = None, 64
    for tam in (64, 58, 52, 46):
        ls = _quebra(d, legenda, _fonte(F_B, int(tam * k)), w - int(300 * k), 2)
        if ls: break
    y = int(150 * k)
    for l in ls or [legenda]:
        d.text((x0, y), l, font=_fonte(F_B, int(tam * k)), fill='white'); y += int(tam * k * 1.15)
    topo = max(int(300 * k), y + int(30 * k))
    sc = Image.open(tela).convert('RGB')
    alt = h - topo - int(60 * k); larg = int(sc.width * alt / sc.height)
    if larg > w - int(80 * k):
        sobra = alt; larg = w - int(80 * k); alt = int(sc.height * larg / sc.width)
        topo += (sobra - alt) // 3
    sc = sc.resize((larg, alt), Image.LANCZOS)
    xs = (w - larg) // 2
    sombra = Image.new('RGBA', im.size, (0, 0, 0, 0))
    ImageDraw.Draw(sombra).rounded_rectangle([xs - 6, topo + 10, xs + larg + 6, topo + alt + 16], int(44 * k), fill=(0, 0, 0, 110))
    im.alpha_composite(sombra.filter(ImageFilter.GaussianBlur(14)))
    masc = Image.new('L', (larg, alt), 0); ImageDraw.Draw(masc).rounded_rectangle([0, 0, larg, alt], int(40 * k), fill=255)
    im.paste(sc, (xs, topo), masc)
    return im.convert('RGB')


def montar():
    for idi in ('pt', 'en', 'es'):
        for loja, (ap, w, h) in LOJAS.items():
            pasta = os.path.join(SAIDA, idi, loja); os.makedirs(pasta, exist_ok=True)
            dest = os.path.join(DEST, idi, loja); os.makedirs(dest, exist_ok=True)
            for n, (chave, _m, cor, leg, selo) in enumerate(PASSOS, 1):
                tela = os.path.join(TELAS, idi, ap, f'{n:02d}_{chave}.png')
                if not os.path.exists(tela): continue
                arq = os.path.join(pasta, f'{n:02d}_{chave}.png')
                quadro(tela, leg[idi], selo[idi].replace(' ⚡', ''), cor, w, h).save(arq, optimize=True)
                shutil.copy(arq, os.path.join(dest, f'{n:02d}_{chave}.png'))
            print(idi, loja, len(os.listdir(pasta)))


if __name__ == '__main__':
    cmd = sys.argv[1] if len(sys.argv) > 1 else ''
    if cmd == 'login': login()
    elif cmd == 'capturar': capturar()
    elif cmd == 'montar': montar()
    else: print(__doc__)
