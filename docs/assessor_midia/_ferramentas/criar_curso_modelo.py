"""Cria (ou atualiza) o curso modelo «Versículos para suas finanças» em course_videos,
sem capa (aparece a capa automática do Tarley), com o vídeo da aula gravado em
real/curso_modelo_versiculos. Uso: python criar_curso_modelo.py"""
import json, os, time, urllib.request
import midia

AQUI = os.path.dirname(os.path.abspath(__file__))
PASTA = os.path.join(AQUI, '..', 'real', 'curso_modelo_versiculos')
DOC_ID = 'curso_modelo_versiculos'
TITULO = 'Versículos para suas finanças'
DESC = '\n'.join([
    f'📖 *{TITULO}*',
    '',
    'Nesta aula você conhece a Dica financeira do dia do WisdomApp: um versículo da Bíblia com uma orientação prática para cuidar melhor do seu dinheiro.',
    '',
    '✅ O que você vai ver:',
    '• Onde fica a Dica financeira do dia, logo no Início',
    '• Como abrir «Veja mais» e ler as dicas de hoje, de ontem e de anteontem',
    '• Como usar cada versículo para planejar, poupar e fugir das dívidas',
    '',
    '💡 Dica: leia a dica todo dia de manhã e anote uma atitude para colocar em prática.',
    '',
    '🙏 «Consagre ao Senhor tudo o que você faz, e os seus planos serão bem-sucedidos.» — Provérbios 16:3',
    '',
    '━━━━━━━━━━',
    'Wisdom App - Sabedoria Financeira',
    'Johnathan Tarley',
])


def main():
    tok = midia.token(); ts = time.strftime('%Y%m%d%H%M')
    base = f'wisdomapp/course_videos/{DOC_ID}'
    vurl = midia.subir_arquivo(os.path.join(PASTA, 'video.mp4'), f'{base}/{ts}_aula.mp4', 'video/mp4', tok)
    purl = midia.subir_arquivo(os.path.join(PASTA, '01.png'), f'{base}/{ts}_quadro.png', 'image/png', tok)
    agora = time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())
    campos = {
        'title': TITULO, 'description': DESC, 'type': 'curso', 'published': True, 'bodyText': '',
        'validityMode': 'permanent', 'source': 'upload',
        'mp4Urls': [{'url': vurl, 'storagePath': f'{base}/{ts}_aula.mp4', 'label': 'Vídeo 1',
                     'posterUrl': purl, 'posterStoragePath': f'{base}/{ts}_quadro.png'}],
        'mp4Url': vurl, 'mp4StoragePath': f'{base}/{ts}_aula.mp4', 'videoPosterUrl': purl,
        'authorUid': '', 'authorEmail': '', 'cursoModelo': True,
    }
    f = {k: midia.fs_val(v) for k, v in campos.items()}
    f['createdAt'] = {'timestampValue': agora}; f['updatedAt'] = {'timestampValue': agora}
    mask = '&'.join('updateMask.fieldPaths=' + k for k in f)
    url = f'https://firestore.googleapis.com/v1/projects/{midia.PROJETO}/databases/(default)/documents/course_videos/{DOC_ID}?{mask}'
    urllib.request.urlopen(urllib.request.Request(url, json.dumps({'fields': f}).encode(),
                           {'Authorization': 'Bearer ' + tok, 'Content-Type': 'application/json'}, method='PATCH')).read()
    print('ok curso modelo', DOC_ID, vurl[:80])


if __name__ == '__main__':
    main()
