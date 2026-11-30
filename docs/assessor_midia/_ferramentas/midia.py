"""Mídia do Assessor Digital: vídeo narrado + prints tela por tela, com títulos coloridos.

Uso (por ação):
    python midia.py montar <pasta_da_acao>
A pasta precisa ter:
    gravacao.gif   — gravação real (Claude in Chrome, conta demo)
    roteiro.json   — {"modulo": "Agenda/Escala", "cor1": "#1A73E8", "cor2": "#34A0FF",
                      "titulo": "Cadastrar plantão recorrente",
                      "narracao": "texto falado",
                      "passos": [[indiceQuadro, "Título do passo"], ...]}
Gera: video.mp4 (abertura colorida + faixa de título + narração com a voz do chat)
      01.png, 02.png… (print de cada passo com faixa colorida e número)

    python midia.py subir <pasta_da_acao> <id_do_topico>
Sobe video.mp4 e os prints para o Storage (assessor_midia/<topico>/...) e grava os links no
tema `assessor_ajuda/<chave>` (campos `videos` [{url,path,titulo}] e `imagens` [{url,path,legenda}])
— WISDOMAPP (porte do Controle Total/Gestão YAHWEH, 29/11/2026).
"""
import json, os, re, sys, subprocess, base64, urllib.request, urllib.parse, uuid
from PIL import Image, ImageDraw, ImageFont, ImageSequence, ImageFilter
import imageio_ffmpeg

FF = imageio_ffmpeg.get_ffmpeg_exe()
AQUI = os.path.dirname(os.path.abspath(__file__))
ICONE = os.path.join(AQUI, 'raio_assessor.png')  # Raio ⚡ (padrão dos 4 projetos, 27/11/2026)
F_BOLD = r'C:\Windows\Fonts\segoeuib.ttf'
F_REG = r'C:\Windows\Fonts\segoeui.ttf'
BUCKET = 'wisdomapp-b9e98.firebasestorage.app'
PROJETO = 'wisdomapp-b9e98'
# Voz (Text-to-Speech) cobrada no projeto onde a API já está ligada.
PROJETO_TTS = os.environ.get('PROJETO_TTS', 'controletotal-4c867')
VOZ = 'pt-BR-Chirp3-HD-Enceladus'  # a MESMA voz masculina do chat/Telegram


# ── acesso (token do Firebase CLI desta máquina) ────────────────────────────
def token():
    cfg = json.load(open(os.path.expanduser(r'~/.config/configstore/firebase-tools.json'), encoding='utf-8'))
    data = urllib.parse.urlencode({
        'client_id': '563584335869-fgrhgmd47bqnekij5i8b5pr03ho849e6.apps.googleusercontent.com',
        'client_secret': 'j9iVZfS8kkCEFUPaAeJV0sAi', 'grant_type': 'refresh_token',
        'refresh_token': cfg['tokens']['refresh_token']}).encode()
    return json.load(urllib.request.urlopen('https://oauth2.googleapis.com/token', data))['access_token']


def falar(texto, saida, tok):
    body = json.dumps({'input': {'text': texto}, 'voice': {'languageCode': 'pt-BR', 'name': VOZ},
                       'audioConfig': {'audioEncoding': 'MP3', 'speakingRate': 1.1}}).encode()
    req = urllib.request.Request('https://texttospeech.googleapis.com/v1/text:synthesize', body,
                                 {'Authorization': 'Bearer ' + tok, 'Content-Type': 'application/json',
                                  'x-goog-user-project': PROJETO_TTS})
    open(saida, 'wb').write(base64.b64decode(json.load(urllib.request.urlopen(req))['audioContent']))


# ── desenho ─────────────────────────────────────────────────────────────────
def hex2rgb(h):
    h = h.lstrip('#'); return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def degrade(w, h, c1, c2):
    a, b = hex2rgb(c1), hex2rgb(c2)
    im = Image.new('RGB', (w, h))
    px = im.load()
    for x in range(w):
        t = x / max(1, w - 1)
        cor = tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))
        for y in range(h):
            px[x, y] = cor
    return im


def fonte(p, tam):
    return ImageFont.truetype(p, tam)


# Emoji («⚡», «💰»…): a Segoe UI não tem os glifos e saía um QUADRADINHO na faixa
# (achado na gravação de 30/11/2026). Os trechos de emoji vão com a Segoe UI Emoji colorida.
F_EMOJI = r'C:\Windows\Fonts\seguiemj.ttf'
_RE_EMOJI = re.compile('([\u2300-\u23FF\u2600-\u27BF\u2B00-\u2BFF'
                       '\U0001F000-\U0001FAFF\uFE0F\u200D]+)')


def _trechos(texto):
    """[(trecho, é_emoji)] — separa os emojis do texto comum."""
    return [(t, bool(_RE_EMOJI.fullmatch(t))) for t in _RE_EMOJI.split(texto) if t]


def _fonte_emoji(ft):
    try:
        return ImageFont.truetype(F_EMOJI, int(ft.size))
    except Exception:
        return None


def largura(d, texto, font):
    """`textlength` que conta o emoji com a fonte de emoji."""
    fe = _fonte_emoji(font)
    total = 0.0
    for t, emo in _trechos(texto):
        if emo and fe is None: continue
        total += d.textlength(t, font=fe if emo else font)
    return total


def escrever(d, xy, texto, font, fill):
    """`d.text` com os emojis desenhados na Segoe UI Emoji (`embedded_color=True`)."""
    x, y = xy
    fe = _fonte_emoji(font)
    base = y + font.getmetrics()[0]  # linha de base do texto: emoji e letras alinhados nela
    for t, emo in _trechos(texto):
        if emo:
            if fe is None: continue  # sem a fonte de emoji: some, em vez de virar quadradinho
            d.text((x, base), t, font=fe, embedded_color=True, anchor='ls')
            x += d.textlength(t, font=fe)
        else:
            d.text((x, base), t, font=font, fill=fill, anchor='ls')
            x += d.textlength(t, font=font)


def icone(tam):
    try:
        return Image.open(ICONE).convert('RGBA').resize((tam, tam), Image.LANCZOS)
    except Exception:
        return None


def abertura(w, h, r):
    """Cartão de abertura: degradê do módulo, escudo, módulo e título."""
    im = degrade(w, h, '#0B1F4B', r['cor1']).convert('RGBA')
    # brilho suave numa camada separada (desenhar direto com alfa virava um círculo BRANCO
    # por cima do título — pedido do dono, 24/11/2026)
    brilho = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(brilho).ellipse([w * 0.72, -h * 0.5, w * 1.35, h * 0.55], fill=(255, 255, 255, 26))
    im.alpha_composite(brilho)
    d = ImageDraw.Draw(im)
    ic = icone(int(h * 0.42))
    if ic: im.alpha_composite(ic, (int(w * 0.07), int(h * 0.29)))
    x = int(w * 0.07 + h * 0.48)
    larg = w - x - int(w * 0.05)
    mod = r['modulo'].upper()
    fm = fonte(F_BOLD, 26)
    d.rounded_rectangle([x, int(h * 0.22), x + largura(d, mod, fm) + 36, int(h * 0.22) + 46], 23,
                        fill=r['cor2'])
    escrever(d, (x + 18, int(h * 0.22) + 6), mod, fm, 'white')
    # título: quebra em até 2 linhas e diminui a letra até caber na largura
    for tam in (58, 52, 46, 40, 36):
        ft = fonte(F_BOLD, tam)
        linhas, atual = [], ''
        for pal in r['titulo'].split():
            t = (atual + ' ' + pal).strip()
            if largura(d, t, ft) <= larg: atual = t
            else: linhas.append(atual); atual = pal
        linhas.append(atual)
        if len(linhas) <= 2 and all(largura(d, l, ft) <= larg for l in linhas): break
    y = int(h * 0.36)
    for l in linhas[:2]:
        escrever(d, (x, y), l, ft, 'white'); y += int(tam * 1.18)
    escrever(d, (x, y + 10), 'Raio ⚡ Assessor Digital · WISDOMAPP', fonte(F_REG, 28), (220, 235, 255))
    return im.convert('RGB')


def faixa(img, r, texto, numero=None):
    """Faixa colorida no topo com o título (e o número do passo)."""
    w, h = img.size
    alt = max(64, int(h * 0.11))
    novo = Image.new('RGB', (w, h + alt), 'white')
    novo.paste(degrade(w, alt, r['cor1'], r['cor2']), (0, 0))
    novo.paste(img.convert('RGB'), (0, alt))
    d = ImageDraw.Draw(novo)
    x = 18
    ic = icone(alt - 16)
    if ic:
        base = novo.convert('RGBA'); base.alpha_composite(ic, (x, 8)); novo = base.convert('RGB'); d = ImageDraw.Draw(novo)
        x += alt
    if numero is not None:
        d.ellipse([x, alt / 2 - 20, x + 40, alt / 2 + 20], fill='white')
        n = str(numero); fw = d.textlength(n, font=fonte(F_BOLD, 24))
        d.text((x + 20 - fw / 2, alt / 2 - 16), n, font=fonte(F_BOLD, 24), fill=r['cor1'])
        x += 54
    escrever(d, (x, alt / 2 - 19), texto, fonte(F_BOLD, 30), 'white')
    escrever(d, (w - 330, alt / 2 - 14), r['modulo'], fonte(F_REG, 22), (235, 245, 255))
    return novo


def quadros(gif):
    im = Image.open(gif)
    out = []
    for fr in ImageSequence.Iterator(im):
        out.append((fr.convert('RGB'), fr.info.get('duration', 100) / 1000.0))
    return out


def dur(p):
    s = subprocess.run([FF, '-i', p], capture_output=True, text=True).stderr
    hh, mm, ss = re.search(r'Duration: (\d+):(\d+):([\d.]+)', s).groups()
    return int(hh) * 3600 + int(mm) * 60 + float(ss)


def montar(pasta):
    r = json.load(open(os.path.join(pasta, 'roteiro.json'), encoding='utf-8'))
    tok = token()
    mp3 = os.path.join(pasta, 'narracao.mp3')
    if not r.get('falas'): falar(r['narracao'], mp3, tok)
    fr = quadros(os.path.join(pasta, 'gravacao.gif'))
    # «borrar»: [[quadro_ini, quadro_fim, x0, y0, x1, y1], …] em pixels do GIF —
    # esconde e-mail/dados da conta nos prints e no vídeo (vídeo é público).
    for b in r.get('borrar') or []:
        q0, q1, x0, y0, x1, y1 = b
        for i in range(max(0, q0), min(len(fr) - 1, q1) + 1):
            im, d = fr[i]
            im = im.copy()
            area = im.crop((x0, y0, x1, y1)).filter(ImageFilter.GaussianBlur(14))
            im.paste(area, (x0, y0))
            fr[i] = (im, d)
    # «quadros»: só estes índices do GIF entram (corta tropeços da gravação).
    # Os índices de «passos» continuam sendo os do GIF original.
    manter = r.get('quadros')
    if manter:
        orig = fr
        fr = [orig[i] for i in manter if 0 <= i < len(orig)]
        mapa = {o: n for n, o in enumerate(manter)}
        r['passos'] = [[mapa.get(i, min(mapa.values(), key=lambda v: abs(v - i))), t]
                       for i, t in (r.get('passos') or [])]
    passos = r.get('passos') or []
    falas = r.get('falas') or []
    if falas:
        if len(falas) != len(passos):
            raise SystemExit(f'«falas» tem {len(falas)} itens e «passos» {len(passos)} — precisam ser iguais')
        return _montar_sincronizado(pasta, r, fr, passos, falas, tok)
    # prints tela por tela
    for f in os.listdir(pasta):
        if re.match(r'^\d\d\.png$', f): os.remove(os.path.join(pasta, f))
    for n, (idx, titulo) in enumerate(passos, 1):
        idx = max(0, min(idx, len(fr) - 1))
        faixa(fr[idx][0], r, titulo, n).save(os.path.join(pasta, f'{n:02d}.png'), optimize=True)
    # vídeo: abertura 2,5 s + quadros com a faixa do passo em vigor
    tmp = os.path.join(pasta, '_q'); os.makedirs(tmp, exist_ok=True)
    for f in os.listdir(tmp): os.remove(os.path.join(tmp, f))
    w, h = fr[0][0].size
    alt = max(64, int(h * 0.11))
    tot_gif = sum(d for _, d in fr)
    fala = dur(mp3)
    fator = (fala + 1.0) / tot_gif
    lista = []
    ab = abertura(w, h + alt, r); ab.save(os.path.join(tmp, 'q000.png'))
    lista.append(('q000.png', 2.5))
    titulo_atual = r['titulo']
    marcos = {idx: t for idx, t in passos}
    for i, (img, d) in enumerate(fr):
        if i in marcos: titulo_atual = marcos[i]
        nome = f'q{i + 1:03d}.png'
        faixa(img, r, titulo_atual).save(os.path.join(tmp, nome))
        lista.append((nome, max(0.05, d * fator)))
    with open(os.path.join(tmp, 'lista.txt'), 'w', encoding='utf-8') as fh:
        for nome, d in lista:
            fh.write(f"file '{nome}'\nduration {d:.3f}\n")
        fh.write(f"file '{lista[-1][0]}'\n")
    saida = os.path.join(pasta, 'video.mp4')
    cmd = [FF, '-y', '-f', 'concat', '-safe', '0', '-i', os.path.join(tmp, 'lista.txt'), '-i', mp3,
           '-filter_complex', '[0:v]fps=15,scale=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p[v];'
                              '[1:a]adelay=2500|2500,apad=pad_dur=1[a]',
           '-map', '[v]', '-map', '[a]', '-c:v', 'libx264', '-crf', '24', '-preset', 'medium',
           '-c:a', 'aac', '-b:a', '128k', '-movflags', '+faststart', '-shortest', saida]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        print(res.stderr[-1500:]); raise SystemExit(1)
    for f in os.listdir(tmp): os.remove(os.path.join(tmp, f))
    os.rmdir(tmp)
    print(f'ok {pasta}: {len(passos)} prints, vídeo {fala + 3.5:.0f}s')


# ── subir para o Storage e ligar ao tópico ─────────────────────────────────
PAUSA = 0.45  # respiro depois de cada fala


def _montar_sincronizado(pasta, r, fr, passos, falas, tok):
    """Uma fala por passo: as imagens de cada passo duram exatamente o tempo da fala dele."""
    for f in os.listdir(pasta):
        if re.match(r'^(\d\d\.png|fala_\d\d\.mp3)$', f): os.remove(os.path.join(pasta, f))
    for n, (idx, titulo) in enumerate(passos, 1):
        idx = max(0, min(idx, len(fr) - 1))
        faixa(fr[idx][0], r, titulo, n).save(os.path.join(pasta, f'{n:02d}.png'), optimize=True)
    mp3s, durs = [], []
    for n, texto in enumerate(falas, 1):
        m = os.path.join(pasta, f'fala_{n:02d}.mp3')
        falar(texto, m, tok)
        mp3s.append(m); durs.append(dur(m) + PAUSA)
    tmp = os.path.join(pasta, '_q'); os.makedirs(tmp, exist_ok=True)
    for f in os.listdir(tmp): os.remove(os.path.join(tmp, f))
    w, h = fr[0][0].size
    lista = []
    abertura(w, h + max(64, int(h * 0.11)), r).save(os.path.join(tmp, 'q000.png'))
    lista.append(('q000.png', 2.5))
    inicios = [max(0, min(i, len(fr) - 1)) for i, _ in passos]
    inicios[0] = 0
    for k, ini in enumerate(inicios):
        fim = inicios[k + 1] if k + 1 < len(inicios) else len(fr)
        if fim <= ini: fim = ini + 1
        seg = fr[ini:fim]
        # Fala primeiro, ação no fim (pedido do dono, 25/11/2026: «bater áudio
        # e ações»): a tela do passo fica parada enquanto a fala explica, e o
        # clique/transição (o resto dos quadros) passa nos últimos instantes —
        # a ação nunca aparece antes de a narração dizê-la.
        D = durs[k]
        if len(seg) == 1:
            tempos = [D]
        else:
            resto = seg[1:]
            trans = min(0.9, max(0.25, 0.07 * len(resto)), D * 0.35)
            tot = sum(d for _, d in resto) or 1
            tempos = [D - trans] + [trans * d / tot for _, d in resto]
        for j, ((img, _), t) in enumerate(zip(seg, tempos)):
            nome = f'q{k + 1:02d}_{j:03d}.png'
            faixa(img, r, passos[k][1]).save(os.path.join(tmp, nome))
            lista.append((nome, max(0.02, t)))
    with open(os.path.join(tmp, 'lista.txt'), 'w', encoding='utf-8') as fh:
        for nome, d in lista:
            fh.write(f"file '{nome}'\nduration {d:.3f}\n")
        fh.write(f"file '{lista[-1][0]}'\n")
    saida = os.path.join(pasta, 'video.mp4')
    cmd = [FF, '-y', '-f', 'concat', '-safe', '0', '-i', os.path.join(tmp, 'lista.txt')]
    for m in mp3s: cmd += ['-i', m]
    filt = ['[0:v]fps=15,scale=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p[v]']
    for i in range(len(mp3s)):
        filt.append(f'[{i + 1}:a]aresample=24000,apad=pad_dur={PAUSA}[a{i}]')
    filt.append(''.join(f'[a{i}]' for i in range(len(mp3s))) +
                f'concat=n={len(mp3s)}:v=0:a=1,adelay=2500|2500,apad=pad_dur=0.5[a]')
    cmd += ['-filter_complex', ';'.join(filt), '-map', '[v]', '-map', '[a]', '-c:v', 'libx264',
            '-crf', '24', '-preset', 'medium', '-c:a', 'aac', '-b:a', '128k', '-movflags', '+faststart',
            '-shortest', saida]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        print(res.stderr[-1500:]); raise SystemExit(1)
    for f in os.listdir(tmp): os.remove(os.path.join(tmp, f))
    os.rmdir(tmp)
    for m in mp3s: os.remove(m)
    print(f'ok {pasta}: {len(passos)} prints, vídeo {sum(durs) + 3:.0f}s (sincronizado por passo)')


def subir_arquivo(caminho_local, caminho_storage, mime, tok):
    """Sobe pela API do Cloud Storage e grava o token de download do Firebase (link estável)."""
    dl = str(uuid.uuid4())
    nome = urllib.parse.quote(caminho_storage, safe='')
    data = open(caminho_local, 'rb').read()
    req = urllib.request.Request(
        f'https://storage.googleapis.com/upload/storage/v1/b/{BUCKET}/o?uploadType=media&name={nome}',
        data, {'Authorization': 'Bearer ' + tok, 'Content-Type': mime})
    json.load(urllib.request.urlopen(req))
    meta = json.dumps({'metadata': {'firebaseStorageDownloadTokens': dl},
                       'cacheControl': 'public, max-age=86400'}).encode()
    req = urllib.request.Request(f'https://storage.googleapis.com/storage/v1/b/{BUCKET}/o/{nome}', meta,
                                 {'Authorization': 'Bearer ' + tok, 'Content-Type': 'application/json'},
                                 method='PATCH')
    json.load(urllib.request.urlopen(req))
    return f'https://firebasestorage.googleapis.com/v0/b/{BUCKET}/o/{nome}?alt=media&token={dl}'


def fs_val(v):
    if isinstance(v, str): return {'stringValue': v}
    if isinstance(v, bool): return {'booleanValue': v}
    if isinstance(v, int): return {'integerValue': str(v)}
    if v is None: return {'nullValue': None}
    if isinstance(v, list): return {'arrayValue': {'values': [fs_val(x) for x in v]}}
    if isinstance(v, dict): return {'mapValue': {'fields': {k: fs_val(x) for k, x in v.items()}}}
    raise TypeError(v)


def subir(pasta, topico):
    r = json.load(open(os.path.join(pasta, 'roteiro.json'), encoding='utf-8'))
    tok = token()
    base = f'assessor_midia/{topico}'
    videos = [{'url': subir_arquivo(os.path.join(pasta, 'video.mp4'), f'{base}/video.mp4', 'video/mp4', tok),
               'titulo': r['titulo'], 'path': f'{base}/video.mp4',
               # vídeo do «montar» é DEITADO (gravação da tela); sem isto o app abre em 9:16
               'vertical': False}]
    imagens = []
    for n, (_, titulo) in enumerate(r.get('passos') or [], 1):
        p = os.path.join(pasta, f'{n:02d}.png')
        if not os.path.exists(p): continue
        imagens.append({'url': subir_arquivo(p, f'{base}/{n:02d}.png', 'image/png', tok),
                        'legenda': f'Passo {n} — {titulo}', 'path': f'{base}/{n:02d}.png'})
    campos = {'imagens': imagens, 'videos': videos}
    # Tópico «tela por tela» do app (cria ou atualiza o texto junto com a mídia).
    # SO_MIDIA=1: refazer só vídeo/prints sem mexer no texto (que pode ter sido editado no admin).
    t = None if os.environ.get('SO_MIDIA') else r.get('topico')
    if t:
        campos.update({k: v for k, v in t.items() if k != 'id'})
        campos.update({'chave': topico, 'ativo': True})
    mask = '&'.join('updateMask.fieldPaths=' + k for k in campos)
    doc = (f'https://firestore.googleapis.com/v1/projects/{PROJETO}/databases/(default)/documents/'
           f'assessor_ajuda/{topico}?{mask}')
    body = json.dumps({'fields': {k: fs_val(v) for k, v in campos.items()}}).encode()
    req = urllib.request.Request(doc, body, {'Authorization': 'Bearer ' + tok, 'Content-Type': 'application/json'},
                                 method='PATCH')
    json.load(urllib.request.urlopen(req))
    print(f'ok subiu {topico}: 1 vídeo, {len(imagens)} prints')


def subir_video_reel(pasta, topico):
    """Troca SÓ o vídeo do tema pelo Reel em pé (`_reels/<area>__<topico>.mp4`), padrão de
    29/11/2026: o vídeo do Raio dentro do app é o mesmo dos Reels. Prints e texto ficam."""
    r = json.load(open(os.path.join(pasta, 'roteiro.json'), encoding='utf-8'))
    raiz = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    nome = os.path.relpath(os.path.abspath(pasta), raiz).replace(os.sep, '/').replace('/', '__')
    mp4 = os.path.join(raiz, '_reels', nome + '.mp4')
    tok = token()
    base = f'assessor_midia/{topico}'
    videos = [{'url': subir_arquivo(mp4, f'{base}/video_vertical.mp4', 'video/mp4', tok),
               'titulo': r['titulo'], 'path': f'{base}/video_vertical.mp4'}]
    doc = (f'https://firestore.googleapis.com/v1/projects/{PROJETO}/databases/(default)/documents/'
           f'assessor_ajuda/{topico}?updateMask.fieldPaths=videos')
    body = json.dumps({'fields': {'videos': fs_val(videos)}}).encode()
    req = urllib.request.Request(doc, body, {'Authorization': 'Bearer ' + tok, 'Content-Type': 'application/json'},
                                 method='PATCH')
    json.load(urllib.request.urlopen(req))
    print(f'ok video em pe {topico} <- {nome}.mp4')


if __name__ == '__main__':
    if sys.argv[1] == 'montar': montar(sys.argv[2])
    elif sys.argv[1] == 'subir': subir(sys.argv[2], sys.argv[3])
    elif sys.argv[1] == 'reel': subir_video_reel(sys.argv[2], sys.argv[3])
