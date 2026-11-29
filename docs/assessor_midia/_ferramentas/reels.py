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
LOGO = os.path.join(RAIZ, "..", "..", "flutter_app", "assets", "LOGO_GESTAO_YAHWEH.png")
F_BOLD = r"C:\Windows\Fonts\segoeuib.ttf"
F_REG = r"C:\Windows\Fonts\segoeui.ttf"
F_EMOJI = r"C:\Windows\Fonts\seguiemj.ttf"
W, H = 1080, 1920
SITE = "gestaoyahweh.com.br"

EMOJI_TOPICO = {
    "agenda": "📅", "escala": "🗓️", "avisos": "📣", "eventos": "🎉", "oracao": "🙏",
    "cartao_membro": "🪪", "cartas": "✉️", "certificados": "🎓", "financeiro": "💰",
    "fornecedores": "🚚", "patrimonio": "🏛️", "auditoria": "🛡️", "cadastro_igreja": "⛪",
    "configuracoes": "⚙️", "dizimos": "❤️", "cadastro_publico": "📝", "membros": "👥",
    "aprovacoes": "✅", "cargos": "🎖️", "departamentos": "🧩", "visitantes": "🤝",
    "informacoes": "ℹ️", "relatorios": "📊", "utilitarios": "🧰", "vendas": "🛍️",
    "balcao": "🛒", "assessor": "🤖", "site_publico": "🌐", "painel": "📈",
}
EMOJIS_DESTAQUE = ["✅", "⚡", "📲", "🎯", "📄", "🔔"]

# «Por que usar» + hashtags específicas de cada tópico.
SOBRE = {
    "agenda": ("📅 Por que usar a Agenda?", [
        "Cultos, eventos, avisos, reuniões e escalas no mesmo calendário colorido",
        "Prévia do dia com ver, editar e excluir",
        "Lembrete automático para os membros na hora certa",
        "Resumo do mês e feriados num toque"], "#agenda #calendário #agendadaigreja #reunião"),
    "escala": ("🗓️ Por que usar a Escala?", [
        "Monte a escala de cada ministério em minutos, com rodízio automático",
        "Cada voluntário recebe o aviso no celular",
        "Troca e confirmação pelo próprio app",
        "PDF pronto para o mural e o WhatsApp"], "#escala #escaladevoluntários #ministério #louvor #voluntários"),
    "avisos": ("📣 Por que usar os Avisos?", [
        "Publique uma vez e o aviso aparece no app, no site e na agenda",
        "Foto, vídeo e data de validade",
        "Push com a logo da igreja para todos os membros",
        "Compartilhe no WhatsApp com um toque"], "#avisos #comunicaçãoigreja #mural #igrejaconectada"),
    "eventos": ("🎉 Por que usar os Eventos?", [
        "Convite colorido automático, mesmo sem foto",
        "Publicação no site da igreja e lembrete para os membros",
        "Galeria de fotos e vídeos do evento",
        "Confirmação de presença (RSVP)"], "#eventos #eventoscristãos #culto #conferência #juventude"),
    "oracao": ("🙏 Por que usar os Pedidos de Oração?", [
        "O membro pede pelo app, com privacidade",
        "A igreja intercede e marca «Estou orando»",
        "Testemunho quando a oração é respondida",
        "Painel com os pedidos por categoria"], "#oração #pedidodeoração #intercessão #fé #oremos"),
    "cartao_membro": ("🪪 Por que usar o Cartão de Membro?", [
        "Carteirinha digital com foto, cargo e QR de validação",
        "Assinatura do pastor em segundos",
        "Salve, imprima ou compartilhe",
        "Sem gráfica e sem custo"], "#carteirinha #cartãodemembro #membresia #igrejaorganizada"),
    "cartas": ("✉️ Por que usar as Cartas?", [
        "Carta de apresentação e de transferência prontas",
        "Dados da igreja e do membro preenchidos sozinhos",
        "Assinatura digital com QR de validação",
        "PDF para enviar na hora"], "#cartadetransferência #cartadeapresentação #secretariaigreja"),
    "certificados": ("🎓 Por que usar os Certificados?", [
        "Batismo, membro, apresentação e muito mais",
        "Modelos elegantes com o logotipo da igreja",
        "QR Code de validação em cada certificado",
        "Emita para a turma inteira de uma vez"], "#certificado #batismo #certificadodebatismo #escolabíblica"),
    "financeiro": ("💰 Por que usar o Financeiro?", [
        "Dízimos e ofertas lançados em segundos, ligados ao membro",
        "Saldo de cada conta sempre certo",
        "Prestação de contas e relatórios prontos",
        "Gráficos para ver para onde vai cada real"], "#tesouraria #financeirodaigreja #dízimo #prestaçãodecontas #tesoureiro"),
    "fornecedores": ("🚚 Por que usar os Fornecedores?", [
        "Dados do CNPJ preenchidos sozinhos",
        "PIX e endereço no cadastro",
        "Tudo o que foi pago a cada fornecedor",
        "Relatório por fornecedor em PDF"], "#fornecedores #compras #gestão #administraçãoeclesiástica"),
    "patrimonio": ("🏛️ Por que usar o Patrimônio?", [
        "Todos os bens da igreja com foto e valor",
        "Depreciação e manutenção controladas",
        "Etiqueta e inventário",
        "Relatório pronto para a assembleia"], "#patrimônio #inventário #bens #gestãodepatrimônio"),
    "auditoria": ("🛡️ Por que usar a Auditoria?", [
        "Saiba quem fez o quê e quando",
        "Mudanças sensíveis destacadas, com antes e depois",
        "Histórico completo por pessoa",
        "Exporte em PDF ou CSV"], "#auditoria #transparência #segurança #governança"),
    "cadastro_igreja": ("⛪ Por que cadastrar a igreja?", [
        "Logo, endereço, redes sociais e horários num lugar só",
        "Site da igreja pronto na hora",
        "Link de cadastro para novos membros",
        "Tudo usado nos PDFs e certificados"], "#igreja #sitedaigreja #igrejadigital #pastor"),
    "configuracoes": ("⚙️ Por que ajustar as Configurações?", [
        "Modo claro ou escuro",
        "Rodapé e tela inicial do seu jeito",
        "Escolha quais alertas receber",
        "Licença e versão à vista"], "#configurações #personalização #app"),
    "dizimos": ("❤️ Por que usar Dízimos e Ofertas?", [
        "O membro contribui por PIX direto na conta da igreja",
        "QR Code e copia e cola gerados na hora",
        "Baixa automática pelo extrato do banco",
        "Painel com o total por tipo e contribuinte"], "#dízimo #oferta #pix #generosidade #contribuição"),
    "cadastro_publico": ("📝 Por que usar o Cadastro Público?", [
        "Link para o novo membro se cadastrar sozinho",
        "Foto, dados e departamento em 3 passos",
        "O pedido cai em Aprovações rápidas",
        "Secretaria sem papel e sem digitação"], "#cadastrodemembros #membresia #novosmembros #secretaria"),
    "membros": ("👥 Por que usar os Membros?", [
        "Ficha completa com foto, família e departamentos",
        "Filtros por idade, gênero e departamento",
        "Financeiro de cada membro num toque",
        "Aniversariantes e números da igreja"], "#membros #membresia #secretariadaigreja #cadastro"),
    "aprovacoes": ("✅ Por que usar as Aprovações?", [
        "Aprove novos cadastros com um toque",
        "Aprovar todos de uma vez",
        "Acesso provisório para quem ainda não tem senha",
        "Histórico de quem aprovou"], "#aprovação #novosmembros #gestão"),
    "cargos": ("🎖️ Por que usar os Cargos?", [
        "Cada cargo com o seu nível de acesso",
        "Tesoureiro vê o financeiro, líder vê o seu departamento",
        "Vincule membros ao cargo",
        "Segurança sem complicação"], "#cargos #liderança #permissões #pastor #diácono"),
    "departamentos": ("🧩 Por que usar os Departamentos?", [
        "Membros e líder de cada ministério",
        "Vincular membros em lote",
        "Escalas e avisos por departamento",
        "Números de cada área da igreja"], "#departamentos #ministérios #liderança #jovens #louvor"),
    "visitantes": ("🤝 Por que usar os Visitantes?", [
        "Cadastro rápido de quem visitou",
        "Registro de cada contato feito",
        "Converter em membro com um toque",
        "Ninguém fica sem acompanhamento"], "#visitantes #consolidação #integração #evangelismo"),
    "informacoes": ("ℹ️ Por que ver as Informações?", [
        "Todos os módulos com o que cada um faz",
        "Busca e filtro por área",
        "Novidades de cada versão",
        "Dicas rápidas de uso"], "#novidades #dicas #app"),
    "relatorios": ("📊 Por que usar os Relatórios?", [
        "Sete relatórios prontos: membros, financeiro, eventos e mais",
        "Filtros por período, departamento e categoria",
        "Gráficos coloridos",
        "PDF com o logotipo da igreja"], "#relatórios #prestaçãodecontas #gestão #dados"),
    "utilitarios": ("🧰 Por que usar os Utilitários?", [
        "Scanner de documentos e foto para PDF",
        "PDF para Word, Excel e imagem",
        "Juntar, dividir e comprimir arquivos",
        "Tudo no próprio aparelho"], "#pdf #scanner #ferramentas #produtividade"),
    "vendas": ("🛍️ Por que usar as Vendas?", [
        "Cantina, livraria e campanhas num lugar só",
        "Categorias coloridas e produtos em grade ou lista",
        "Loja online com link e QR Code",
        "Cada venda entra sozinha no Financeiro"], "#cantina #livrariacristã #vendas #lojavirtual #campanha"),
    "balcao": ("🛒 Por que usar o Balcão?", [
        "Venda no balcão em segundos",
        "Dinheiro, PIX ou cartão",
        "Recibo pronto",
        "Estoque e financeiro atualizados sozinhos"], "#pdv #cantina #vendas #caixa"),
    "assessor": ("🤖 Por que usar o Assessor Digital?", [
        "Pergunte como fazer qualquer coisa no sistema",
        "Vídeo e passo a passo de cada módulo",
        "Leva você direto para a tela certa",
        "Disponível 24 horas"], "#assistentevirtual #inteligênciaartificial #ia #suporte"),
    "site_publico": ("🌐 Por que ter o Site da Igreja?", [
        "Site pronto, sem programador e sem custo extra",
        "Avisos, eventos e cultos atualizados sozinhos",
        "Loja online, PIX e cadastro de membros",
        "Como chegar com um toque"], "#sitedaigreja #igrejadigital #presençadigital #evangelismodigital"),
    "painel": ("📈 Por que usar o Painel?", [
        "A igreja inteira numa tela só",
        "Links do site e do cadastro para compartilhar",
        "Gráficos de membros, finanças e eventos",
        "Atalhos para tudo o que importa"], "#painel #dashboard #gestão #indicadores"),
}

HASHTAGS_GERAIS = ("#GestaoYahweh #GestãoYAHWEH #gestãodeigrejas #igreja #igrejaevangélica "
                   "#sistemaparaigrejas #appparaigreja #pastor #liderança #secretariadaigreja "
                   "#tecnologia #fé #Jesus")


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
    Gestão YAHWEH em cima, o site embaixo — o resto da tela é o vídeo."""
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
    d.text((186, 76), "Gestão YAHWEH", font=fonte(F_BOLD, 46), fill="white")
    d.text((186, 132), "O sistema completo para a sua igreja", font=fonte(F_REG, 30), fill=(255, 255, 255, 220))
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
        f"{e} {rot.get('titulo', '').upper()} | Gestão YAHWEH",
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
        "🤖 E tem o Assessor Digital: pergunte «como lanço um dízimo?» ou «como monto a escala?» "
        "e ele mostra o vídeo e o passo a passo na hora.",
        "",
        "⛪ Num sistema só: Membros, Financeiro, Dízimos por PIX, Agenda, Escalas, Eventos, Avisos, "
        "Certificados, Cartas, Vendas, Patrimônio e o site da igreja. Android, iPhone e Web.",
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
    topico = rel.split("/")[-1]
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
