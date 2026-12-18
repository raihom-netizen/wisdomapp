import json,io,re,sys
d=json.load(io.open(sys.argv[1],encoding='utf-8'))
EXC=('firebase','raio_glossario','services/telegram','open_finance','bank_notification_parser','lexico','gemini_service','smart_category_hints')
def ok(k,arq):
    if any(e in arq for e in EXC): return False
    t=re.sub(r'\{\d+\}','',k).strip()
    if len(t)<2: return False
    if re.search(r'[;=<>\[\]\\]|=>|\(\)|function|document\.|querySelector|\bvar\b|\bconst\b|\breturn\b',t): return False
    if re.search(r'[a-z][A-Z]',t) and ' ' not in t: return False   # camelCase
    if '_' in t and ' ' not in t: return False
    if re.fullmatch(r'[A-Z0-9 .:/-]+',t) and len(t)<=4: return False
    if re.fullmatch(r'[\d\s.,:/%R$+-]+',t): return False
    if re.match(r'^(dd|MM|yyyy|HH|#|\^|\.|/|https?:)',t): return False
    return bool(re.search(r'[A-Za-zÀ-ÿ]{3}',t))
r={k:v for k,v in d.items() if ok(k,v)}
print(len(r))
json.dump(r,io.open(sys.argv[2],'w',encoding='utf-8'),ensure_ascii=False,indent=0)
import random;random.seed(1)
for k in random.sample(list(r),25): print(repr(k)[:90])
