import sys,os,io,re,json,glob
sys.path.insert(0,'scripts')
import l10n_envolver_textos as L
tab=set()
for f in glob.glob('scripts/l10n/en/*.json'): tab.update(json.load(io.open(f,encoding='utf-8')))
LIT=r"'(?:[^'\\\n]|\\.)*'"
RUN=re.compile(LIT+r"(?:\s*\+?\s*(?://[^\n]*\n\s*)*"+LIT+r")+")
novas={}
for p in L.arquivos([L.LIB]):
    rel=os.path.relpath(p,L.LIB).replace('\\','/')
    if rel.startswith('l10n/') or 'admin' in rel or 'smart_category_hints' in rel: continue
    s=io.open(p,encoding='utf-8').read()
    for m in RUN.finditer(s):
        partes=re.findall(LIT,m.group(0))
        corpo=''.join(x[1:-1] for x in partes)
        try: r=L.analisar_literal(corpo)
        except Exception: continue
        if not r: continue
        k=r[0] if isinstance(r,tuple) else r
        if isinstance(k,str) and L.parece_texto(k) and k not in tab and len(k)>12: novas.setdefault(k,rel)
print(len(novas))
json.dump(list(novas),io.open(sys.argv[1] if len(sys.argv)>1 else 'juntos.json','w',encoding='utf-8'),ensure_ascii=False,indent=0)
