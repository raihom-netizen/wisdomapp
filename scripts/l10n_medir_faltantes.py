import sys,os,io,re,json
sys.path.insert(0,'scripts')
import l10n_envolver_textos as L
en=io.open('lib/l10n/traducoes_en_gerado.dart',encoding='utf-8').read()
tabkeys=set()
# reuse generator inputs
for f in os.listdir('scripts/l10n/en'):
    if f.endswith('.json'): tabkeys.update(json.load(io.open('scripts/l10n/en/'+f,encoding='utf-8')))
man=io.open('lib/l10n/traducoes.dart',encoding='utf-8').read()
RE=re.compile(r"'((?:[^'\\\n]|\\.)*)'")
novas={}
for p in L.arquivos([L.LIB]):
    rel=os.path.relpath(p,L.LIB).replace('\\','/')
    if rel.startswith('l10n/') or 'admin' in rel or 'firebase_options' in rel: continue
    s=io.open(p,encoding='utf-8').read()
    for m in RE.finditer(s):
        corpo=m.group(1)
        if 'import ' in s[max(0,m.start()-8):m.start()]: continue
        try: r=L.analisar_literal(corpo)
        except Exception: continue
        if not r: continue
        chave=r[0] if isinstance(r,tuple) else r
        if not isinstance(chave,str) or not L.parece_texto(chave): continue
        if chave in tabkeys: continue
        novas.setdefault(chave,rel)
print(len(novas))
json.dump(novas,io.open(sys.argv[1],'w',encoding='utf-8'),ensure_ascii=False,indent=0)
