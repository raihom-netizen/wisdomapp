"""
Reels do Instagram a partir dos vídeos do Assessor Digital (26/11/2026).

Mesmo padrão do Controle Total App: cada `<area>/<topico>/video.mp4` (deitado,
gravação da tela) vira `_reels/<area>__<topico>.mp4` em pé (1080x1920) —
título colorido em cima, o vídeo no meio, destaques com emoji embaixo e a
chamada «30 dias grátis» no rodapé. Junto sai `<...>.txt` com a legenda pronta
(passos do vídeo, «Por que usar», Assessor, CTA e hashtags).

Uso: python -X utf8 _ferramentas/reels.py [filtro]   (filtro = parte do caminho)
"""
import json, os, re, subprocess, sys
from PIL import Image, ImageDraw, ImageFont
import imageio_ffmpeg

FF = imageio_ffmpeg.get_ffmpeg_exe()
RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SAIDA = os.path.join(RAIZ, "_reels")
# REELS_MODO=completo (29/11/2026, YouTube Shorts): vídeo INTEIRO na largura (sem zoom) e o site
# mais alto (o Shorts põe canal/título a partir de ~1500). Saída em _shorts/.
COMPLETO = os.environ.get("REELS_MODO") == "completo"
if COMPLETO:
    SAIDA = os.path.join(RAIZ, "_shorts")
LOGO = os.path.join(RAIZ, "..", "..", "assets", "images", "icon_no_bg.png")
F_BOLD = r"C:\Windows\Fonts\segoeuib.ttf"
F_REG = r"C:\Windows\Fonts\segoeui.ttf"
F_EMOJI = r"C:\Windows\Fonts\seguiemj.ttf"
W, H = 1080, 1920
SITE = "wisdomapp.com.br"

EMOJI_TOPICO = {
    "financeiro": "💰", "agenda": "📅", "objetivos": "🎯", "investimentos": "📈",
    "cursos": "🎓", "configuracoes": "⚙️", "planos": "⭐", "inicio": "🏠", "raio": "⚡",
}
EMOJIS_DESTAQUE = ["✅", "⚡", "📲", "🎯", "📄", "🔔"]

# «Por que usar» + hashtags específicas de cada módulo do WISDOMAPP.
SOBRE = {
    "financeiro": ("💰 Por que usar o Financeiro?", [
        "Receitas, despesas e contas fixas num só lugar",
        "Bancos, cartões e saldo sempre em dia",
        "Relatórios e gráficos do mês num toque",
        "Lembrete antes de cada conta vencer"], "#financaspessoais #controlefinanceiro #organizacaofinanceira #orcamento"),
    "agenda": ("📅 Por que usar a Agenda?", [
        "Compromissos, lembretes e séries no mesmo calendário colorido",
        "Feriados do mês no rodapé",
        "Sincroniza com o Google Agenda",
        "Lixeira para restaurar o que apagou"], "#agenda #organizacao #produtividade #rotina"),
    "objetivos": ("🎯 Por que usar os Objetivos?", [
        "Casa, viagem, carro ou faculdade com meta e prazo",
        "Projeto 52 semanas automático",
        "Depósitos e progresso em gráficos",
        "Veja quanto falta para conquistar"], "#metasfinanceiras #desafio52semanas #guardardinheiro #sonhos"),
    "investimentos": ("📈 Por que usar Investimentos?", [
        "CDB, Tesouro, poupança e caixinhas juntos",
        "Rendimento calculado com as taxas oficiais",
        "Quanto rendeu no dia, no mês e no ano",
        "Líquido se resgatar hoje"], "#investimentos #rendafixa #tesourodireto #cdb"),
    "cursos": ("🎓 Por que usar os Cursos?", [
        "Educação financeira bíblica em vídeo",
        "Aulas curtas com progresso salvo",
        "Dicas práticas para o dia a dia",
        "Com Johnathan Tarley"], "#educacaofinanceira #cursos #financasbiblicas #aprendizado"),
    "configuracoes": ("⚙️ Por que ajustar as Configurações?", [
        "Backup no aparelho ou no Google Drive",
        "Rodapé com os módulos na sua ordem",
        "Tema claro ou escuro e tela inicial",
        "Compartilhe a conta com quem você confia"], "#backup #personalizacao #seguranca"),
    "planos": ("⭐ Por que assinar o Premium?", [
        "Todos os módulos liberados",
        "PIX ou cartão em até 6x",
        "Pagamento dentro do próprio app",
        "Teste grátis antes de assinar"], "#assinatura #premium #app"),
    "inicio": ("🏠 Por que usar o Início?", [
        "Seu mês numa tela só",
        "Contas a pagar e a receber em destaque",
        "Dica financeira com versículo",
        "Atalhos para tudo o que importa"], "#painel #resumo #financas"),
    "raio": ("⚡ Por que usar o Raio?", [
        "Pergunte «quanto gastei essa semana?»",
        "Peça «marca dentista sexta 15h» e ele marca",
        "Previsão do tempo e dicas com versículo",
        "Responde na hora, com prévia antes de gravar"], "#assistentevirtual #inteligenciaartificial #produtividade #raio"),
}

HASHTAGS_GERAIS = ("#wisdomapp #sabedoriafinanceira #financasbiblicas #educacaofinanceira "
                   "#controlefinanceiro #organizacaofinanceira #planejamentofinanceiro #dinheiro #fe #Jesus")


def fonte(p, t):
    return ImageFont.truetype(p, t)


def hexrgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def degrade(c1, c2):
    a, b = hexrgb(c1), hexrgb(c2)
    grad = Image.new("RGB", (W, H))
    px = grad.load()
    for y in range(H):
        for x in range(0, W, 4):
            t = (x / W) * 0.35 + (y / H) * 0.65
            cor = tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))
            for k in range(4):
                if x + k < W:
                    px[x + k, y] = cor
    return grad


def quebrar(d, texto, f, largura):
    linhas, atual = [], ""
    for p in texto.split():
        teste = (atual + " " + p).strip()
        if d.textlength(teste, font=f) <= largura:
            atual = teste
        else:
            if atual:
                linhas.append(atual)
            atual = p
    if atual:
        linhas.append(atual)
    return linhas


def emoji(img, ch, x, y, tam):
    f = fonte(F_EMOJI, 109)
    tmp = Image.new("RGBA", (160, 160), (0, 0, 0, 0))
    ImageDraw.Draw(tmp).text((10, 10), ch, font=f, embedded_color=True)
    caixa = tmp.getbbox() or (0, 0, 160, 160)
    tmp = tmp.crop(caixa).resize((tam, int(tam * (caixa[3] - caixa[1]) / max(1, caixa[2] - caixa[0]))), Image.LANCZOS)
    img.paste(tmp, (int(x), int(y)), tmp)


def frases(falas, n=4, maximo=110):
    """Primeira frase de cada fala, curta, para os destaques."""
    out = []
    for fala in falas:
        p = re.split(r"(?<=[.!?:])\s+", fala.strip())[0].rstrip(".:")
        p = re.sub(r"^(E |Depois, |Embaixo, |Pronto: |Ou )", "", p)
        if len(p) > maximo:
            corte = p[:maximo]
            p = (corte.rsplit(",", 1)[0] if "," in corte[20:] else corte.rsplit(" ", 1)[0]).rstrip(" ,") + "…"
        if len(p) >= 18:
            out.append(p[0].upper() + p[1:])
        if len(out) == n:
            break
    return out


def dimensoes(video):
    r = subprocess.run([FF, "-i", video], capture_output=True, text=True, encoding="utf-8", errors="ignore")
    m = re.search(r"Video:.*?(\d{3,5})x(\d{3,5})", r.stderr)
    return int(m.group(1)), int(m.group(2))


RAIO = os.path.join(os.path.dirname(os.path.abspath(__file__)), "raio_assessor.png")


def sobreposicao():
    """Camada transparente (29/11/2026, pedido do dono): só a logo do Raio e a do
    WISDOMAPP em cima, o site embaixo — o resto da tela é o vídeo."""
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # Zonas seguras do Instagram (medido no celular 29/11/2026): o topo (~0-270) tem
    # «← Reels» e «+»; embaixo (~1640+) ficam o perfil, a legenda e «Veja mais».
    # Logos logo acima do vídeo e o site logo abaixo dele, fora dessas faixas.
    if os.path.exists(RAIO):
        r = Image.open(RAIO).convert("RGBA")
        r.thumbnail((250, 250), Image.LANCZOS)
        img.paste(r, (60, 300), r)
    if os.path.exists(LOGO):
        lg = Image.open(LOGO).convert("RGBA")
        lg.thumbnail((180, 180), Image.LANCZOS)
        d.rounded_rectangle((W - 60 - 210, 320, W - 60, 530), radius=40, fill=(255, 255, 255, 250))
        img.paste(lg, (W - 60 - 195, 335), lg)
    fs = fonte(F_BOLD, 52)
    tw = d.textlength(SITE, font=fs)
    y0 = 1320 if COMPLETO else 1430
    d.rounded_rectangle(((W - tw) / 2 - 50, y0, (W + tw) / 2 + 50, y0 + 100), radius=50, fill=(255, 255, 255, 250))
    d.text(((W - tw) / 2, y0 + 12), SITE, font=fs, fill=(10, 37, 64))
    return img


def fundo(rot, topico, vw, vh):
    c1, c2 = rot.get("cor1", "#1D4ED8"), rot.get("cor2", "#0A2540")
    img = degrade(c1, c2).convert("RGBA")
    d = ImageDraw.Draw(img)
    if os.path.exists(LOGO):
        lg = Image.open(LOGO).convert("RGBA").resize((100, 100), Image.LANCZOS)
        d.rounded_rectangle((56, 66, 164, 174), radius=24, fill=(255, 255, 255, 255))
        img.paste(lg, (60, 70), lg)
    d.text((186, 76), "WISDOMAPP", font=fonte(F_BOLD, 46), fill="white")
    d.text((186, 132), "Sabedoria financeira bíblica", font=fonte(F_REG, 30), fill=(255, 255, 255, 220))
    mod = rot.get("modulo", "")
    fm = fonte(F_BOLD, 34)
    cw = int(d.textlength(mod, font=fm)) + 110
    d.rounded_rectangle((60, 214, 60 + cw, 284), radius=35, fill=(255, 255, 255, 240))
    emoji(img, EMOJI_TOPICO.get(topico, "✨"), 78, 226, 46)
    d.text((136, 222), mod, font=fm, fill=hexrgb(c1))
    ft = fonte(F_BOLD, 64)
    y = 314
    for linha in quebrar(d, rot.get("titulo", ""), ft, W - 120)[:3]:
        d.text((60, y), linha, font=ft, fill="white", stroke_width=2, stroke_fill=(0, 0, 0, 90))
        y += 78
    alt = int(round((W - 40) * vh / vw / 2) * 2)
    yv = y + 30
    d.rounded_rectangle((14, yv - 6, W - 14, yv + alt + 6), radius=26, fill="white")
    yd = yv + alt + 44
    fd = fonte(F_BOLD, 34)
    for i, fr in enumerate(frases(rot.get("falas", []), 4, 76)):
        linhas = quebrar(d, fr, fd, W - 200)[:2]
        bloco = 26 + 44 * len(linhas)
        if yd + bloco > H - 230:
            break
        d.rounded_rectangle((50, yd, W - 50, yd + bloco), radius=22, fill=(255, 255, 255, 255))
        emoji(img, EMOJIS_DESTAQUE[i % len(EMOJIS_DESTAQUE)], 70, yd + 12, 48)
        for j, l in enumerate(linhas):
            d.text((140, yd + 10 + 44 * j), l, font=fd, fill=hexrgb(c1))
        yd += bloco + 16
    d.rounded_rectangle((50, H - 200, W - 50, H - 70), radius=40, fill=(255, 255, 255, 245))
    fc = fonte(F_BOLD, 40)
    cta = "Teste grátis por 30 dias"
    d.text(((W - d.textlength(cta, font=fc)) / 2 + 20, H - 188), cta, font=fc, fill=hexrgb(c1))
    emoji(img, "🎁", (W - d.textlength(cta, font=fc)) / 2 - 50, H - 186, 52)
    fs = fonte(F_REG, 32)
    d.text(((W - d.textlength(SITE, font=fs)) / 2, H - 132), SITE, font=fs, fill=(40, 40, 40))
    return img.convert("RGB"), yv, alt


def legenda(rot, topico):
    e = EMOJI_TOPICO.get(topico, "✨")
    sobre = SOBRE.get(topico)
    linhas = [
        f"{e} {rot.get('titulo', '').upper()} | WISDOMAPP",
        "",
        f"Veja como é simples: {rot.get('modulo', '')} na palma da mão, sem planilha e sem papel. 👇",
        "",
        "▶️ O que você vê no vídeo:",
    ]
    for i, fr in enumerate(frases(rot.get("falas", []), 8, 160)):
        linhas.append(f"{i + 1}️⃣ {fr}.")
    if sobre:
        linhas += ["", sobre[0]] + [f"✅ {x}" for x in sobre[1]]
    linhas += [
        "",
        "⚡ E tem o Raio, seu Assessor Digital: pergunte «quanto gastei essa semana?» ou peça "
        "«marca dentista sexta 15h» — ele responde e faz na hora.",
        "",
        "📲 Num app só: Financeiro, Agenda, Objetivos, Investimentos e Cursos de educação financeira. "
        "Android, iPhone e Web.",
        "",
        "🎁 TESTE GRÁTIS POR 30 DIAS",
        f"🌐 {SITE}",
        "👉 Link na bio!",
        "",
        "💬 Ficou com dúvida? Comenta aqui que a gente responde.",
        "🔁 Salve este Reel e mande para o seu pastor ou líder!",
        "",
        f"{sobre[2] if sobre else ''} {HASHTAGS_GERAIS}".strip(),
    ]
    return "\n".join(linhas)


def gerar(pasta):
    rot_p = os.path.join(pasta, "roteiro.json")
    vid = os.path.join(pasta, "video.mp4")
    if not (os.path.exists(rot_p) and os.path.exists(vid)):
        return None
    rot = json.load(open(rot_p, encoding="utf-8"))
    rel = os.path.relpath(pasta, RAIZ).replace("\\", "/")
    topico = rel.split("/")[0]  # WISDOMAPP: pasta = <modulo>/<chave>; o «Por que usar» é do módulo
    nome = rel.replace("/", "__")
    os.makedirs(SAIDA, exist_ok=True)
    png = os.path.join(SAIDA, nome + "_camada.png")
    sobreposicao().save(png)
    saida = os.path.join(SAIDA, nome + ".mp4")
    # fundo = o próprio vídeo ampliado e desfocado; frente = vídeo na largura toda
    fc = ("[1:v]split[a][b];"
          f"[a]scale=-2:{H},crop={W}:{H},boxblur=28:4,eq=brightness=-0.18[bg];"
          + (f"[b]scale={W}:-2[fg];" if COMPLETO else
             f"[b]scale={int(W * 1.3) // 2 * 2}:-2,crop={W}:ih:(iw-{W})*0.62:0[fg];")  # zoom 30%, corta mais o menu lateral
          + ("[bg][fg]overlay=0:(H-h)/2+20[v1];" if COMPLETO else "[bg][fg]overlay=0:(H-h)/2+40[v1];")
          + 
          "[v1][0:v]overlay=0:0,format=yuv420p")
    cmd = [FF, "-y", "-loop", "1", "-i", png, "-i", vid, "-filter_complex", fc,
           "-map", "1:a?", "-shortest", "-c:v", "libx264", "-preset", "veryfast", "-crf", "21", "-r", "30",
           "-c:a", "aac", "-b:a", "128k", "-movflags", "+faststart", saida]
    r = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="ignore")
    if r.returncode != 0:
        print("ERRO", rel, r.stderr[-400:])
        return None
    open(os.path.join(SAIDA, nome + ".txt"), "w", encoding="utf-8").write(legenda(rot, topico))
    os.remove(png)
    print("ok", rel)
    return saida


if __name__ == "__main__":
    filtro = sys.argv[1] if len(sys.argv) > 1 else ""
    for raiz, _, arqs in sorted(os.walk(RAIZ)):
        if "video.mp4" in arqs and "_reels" not in raiz and filtro in raiz.replace("\\", "/"):
            gerar(raiz)
