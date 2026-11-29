"""
Capturas da Play Store (1080x1920) no padrão visual de todos os projetos (29/11/2026):
fundo marinho, título em 2 linhas (branco + dourado), dois prints REAIS dos tutoriais num cartão,
e no rodapé o Raio + a logo do app + o nome. Também gera o recurso gráfico 1024x500.
Uso: python _ferramentas/playstore.py            (Gestão YAHWEH)
     python _ferramentas/playstore.py <config.json>  (outro app: raiz, logo, raio, nome, site, telas)
"""
import json, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter

AQUI = os.path.dirname(os.path.abspath(__file__))
FB, FR = r"C:\Windows\Fonts\segoeuib.ttf", r"C:\Windows\Fonts\segoeui.ttf"
f = lambda p, s: ImageFont.truetype(p, s)
W, H = 1080, 1920
CFG = {
    "raiz": os.path.join(AQUI, ".."),
    "logo": os.path.join(AQUI, "..", "..", "..", "flutter_app", "assets", "icon", "app_icon_v2.png"),
    "raio": os.path.join(AQUI, "raio_assessor.png"),
    "nome": ["Gestão", "YAHWEH"], "site": "gestaoyahweh.com.br",
    "frase": "O sistema completo para a sua igreja",
    "corte": [226, 64, 1396, 805],
    "telas": [
        ["A igreja inteira", "numa tela só", "igreja/painel", ["01.png", "09.png"]],
        ["Membros com", "ficha completa", "membros/membros", ["01.png", "04.png"]],
        ["Financeiro da igreja", "sem planilha", "financeiro/financeiro", ["06.png", "08.png"]],
        ["Dízimos e ofertas", "por PIX", "igreja/dizimos", ["01.png", "03.png"]],
        ["Escalas dos", "ministérios", "agenda/escala", ["01.png", "04.png"]],
        ["Eventos e avisos", "no site da igreja", "comunicacao/eventos", ["01.png", "05.png"]],
        ["O site da igreja", "pronto na hora", "site/site_publico", ["01.png", "03.png"]],
        ["Relatórios e PDFs", "com a sua logo", "sistema/relatorios", ["01.png", "05.png"]],
    ],
}
if len(sys.argv) > 1:
    CFG.update(json.load(open(sys.argv[1], encoding="utf-8")))
OUT = os.path.join(CFG["raiz"], "_playstore")


def fundo(w, h):
    yy, xx = np.mgrid[0:h, 0:w]; t = ((yy / h) * 0.7 + (xx / w) * 0.3)[..., None]
    c0, c1 = np.array([8, 22, 60]), np.array([28, 70, 170])
    return Image.fromarray((c0 + (c1 - c0) * t).astype("uint8"), "RGB").convert("RGBA")


def centro(d, y, txt, fonte, cor):
    d.text(((W - d.textlength(txt, font=fonte)) / 2, y), txt, font=fonte, fill=cor)


def cartao(img, shot, y):
    s = Image.open(shot).convert("RGB")
    c = CFG["corte"]; s = s.crop((c[0], c[1], min(c[2], s.width), min(c[3], s.height)))
    s = s.resize((980, int(980 * s.height / s.width)), Image.LANCZOS)
    sh = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle((50, y + 14, 50 + 980, y + 14 + s.height), 28, fill=(0, 0, 0, 150))
    img.alpha_composite(sh.filter(ImageFilter.GaussianBlur(18)))
    m = Image.new("L", s.size, 0); ImageDraw.Draw(m).rounded_rectangle((0, 0, s.width - 1, s.height - 1), 28, fill=255)
    img.paste(s, (50, y), m)
    ImageDraw.Draw(img).rounded_rectangle((50, y, 50 + 980, y + s.height), 28, outline=(232, 178, 60), width=4)
    return y + s.height


def rodape(img):
    d = ImageDraw.Draw(img)
    r = Image.open(CFG["raio"]).convert("RGBA"); r.thumbnail((190, 190)); img.alpha_composite(r, (70, H - 230))
    lg = Image.open(CFG["logo"]).convert("RGBA").resize((150, 150), Image.LANCZOS)
    m = Image.new("L", lg.size, 0); ImageDraw.Draw(m).rounded_rectangle((0, 0, 149, 149), 32, fill=255)
    img.paste(lg, (W - 220, H - 215), m)
    n1, n2 = CFG["nome"]; f1, f2 = f(FB, 46), f(FB, 64)
    centro(d, H - 225, n1, f1, (255, 255, 255)); centro(d, H - 172, n2, f2, (245, 190, 60))
    s = CFG["site"]; fs = f(FB, 30); tw = d.textlength(s, font=fs)
    d.rounded_rectangle(((W - tw) / 2 - 24, H - 88, (W + tw) / 2 + 24, H - 40), 24, fill=(255, 255, 255))
    d.text(((W - tw) / 2, H - 85), s, font=fs, fill=(12, 30, 80))


def tela(i, l1, l2, pasta, prints):
    img = fundo(W, H); d = ImageDraw.Draw(img)
    centro(d, 70, l1, f(FB, 76), (255, 255, 255)); centro(d, 160, l2, f(FB, 84), (245, 190, 60))
    y = 320
    for p in prints:
        y = cartao(img, os.path.join(CFG["raiz"], pasta, p), y) + 40
    rodape(img)
    img.convert("RGB").save(os.path.join(OUT, f"tela_{i:02d}.png"))


def destaque():
    w, h = 1024, 500
    img = fundo(w, h); d = ImageDraw.Draw(img)
    r = Image.open(CFG["raio"]).convert("RGBA"); r.thumbnail((300, 300)); img.alpha_composite(r, (40, (h - r.height) // 2))
    lg = Image.open(CFG["logo"]).convert("RGBA").resize((240, 240), Image.LANCZOS)
    m = Image.new("L", lg.size, 0); ImageDraw.Draw(m).rounded_rectangle((0, 0, 239, 239), 48, fill=255)
    img.paste(lg, (w - 280, 130), m)
    n1, n2 = CFG["nome"]
    d.text((360, 120), n1, font=f(FB, 52), fill=(255, 255, 255))
    d.text((356, 172), n2, font=f(FB, 86), fill=(245, 190, 60))
    d.text((360, 290), CFG["frase"], font=f(FR, 26), fill=(230, 236, 255))
    s = CFG["site"]; fs = f(FB, 26); tw = d.textlength(s, font=fs)
    d.rounded_rectangle((360, 345, 360 + tw + 40, 392), 24, fill=(255, 255, 255)); d.text((380, 349), s, font=fs, fill=(12, 30, 80))
    img.convert("RGB").save(os.path.join(OUT, "recurso_grafico_1024x500.png"))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for i, (a, b, p, ps) in enumerate(CFG["telas"], 1):
        tela(i, a, b, p, ps)
    destaque()
    print("ok", OUT)
