/**
 * 🌤️ Previsão do tempo do «Raio ⚡» (WISDOMAPP) — porte do
 * `telegram_clima.js` do Controle Total: agora + 7 dias, para a CIDADE DA
 * ESCOLA (perfil da escola: CEP → coordenadas; sem coordenada, cidade/UF).
 *
 * Fonte: MET Norway — Locationforecast 2.0 (`complete`, traz a chance de
 * chuva). Grátis e liberado para uso COMERCIAL (CC BY 4.0 / NLOD 2.0), com as
 * exigências dos termos: User-Agent com o app + contato, coordenadas com no
 * máximo 4 casas (usamos 2, ~1 km) e respeitar `Expires`/`If-Modified-Since`
 * — por isso o cache fica em `clima_cache/{lat}_{lon}` (só servidor) e vale
 * para todas as escolas da mesma área. Crédito «Fonte: MET Norway» no card.
 *
 * O CT NÃO usa o Open-Meteo: o plano grátis dele é só para uso não comercial
 * (o MOOVAUP ESCOLA é SaaS pago) — por isso aqui também é o MET.
 *
 * Coordenada do CEP: BrasilAPI CEP v2 (grátis). Sem coordenada: Nominatim
 * (OpenStreetMap; 1 pedido/s, User-Agent próprio, cache de 90 dias em
 * `clima_geo/{chave}`, crédito «© OpenStreetMap»).
 */
'use strict';

const TZ = 'America/Sao_Paulo';
const USER_AGENT = 'WisdomApp/1.0 (+https://wisdomapp.com.br)';
const MET_URL = 'https://api.met.no/weatherapi/locationforecast/2.0/complete';
const NOMINATIM_URL = 'https://nominatim.openstreetmap.org/search';
const BRASILAPI_CEP = 'https://brasilapi.com.br/api/cep/v2';

const MIN_CACHE_MS = 30 * 60 * 1000;
const SEM_EXPIRES_MS = 60 * 60 * 1000;
const STALE_MAX_MS = 12 * 60 * 60 * 1000;
const GEO_CACHE_MS = 90 * 24 * 60 * 60 * 1000;
const TIMEOUT_MS = 8000;
const CHUVA_DICA = { prob: 50, mm: 2 };

function num(v) {
  const n = Number(v);
  return v !== null && v !== '' && Number.isFinite(n) ? n : null;
}

function arred(v, casas = 2) {
  const f = 10 ** casas;
  return Math.round(Number(v) * f) / f;
}

function coordValida(lat, lon) {
  return Number.isFinite(Number(lat)) && Number.isFinite(Number(lon)) &&
    Math.abs(Number(lat)) <= 90 && Math.abs(Number(lon)) <= 180 &&
    !(Number(lat) === 0 && Number(lon) === 0);
}

function semAcento(s) {
  return String(s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().trim();
}

// ── Datas no fuso de Brasília ───────────────────────────────────────────────

const _fmt = new Intl.DateTimeFormat('en-CA', {
  timeZone: TZ, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
});

function partesSP(ms) {
  const p = {};
  for (const x of _fmt.formatToParts(new Date(ms))) p[x.type] = x.value;
  return { dia: `${p.year}-${p.month}-${p.day}`, hora: Number(p.hour) % 24, min: Number(p.minute) };
}

function somarDias(chave, n) {
  const d = new Date(`${chave}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}

const SEMANA = ['Dom', 'Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb'];
const SEMANA_LONGA = ['domingo', 'segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado'];

function diaDaSemana(chave) {
  return new Date(`${chave}T12:00:00Z`).getUTCDay();
}

function rotuloDia(chave, hoje) {
  if (chave === hoje) return 'Hoje';
  if (chave === somarDias(hoje, 1)) return 'Amanhã';
  return `${SEMANA[diaDaSemana(chave)]} ${chave.slice(8, 10)}`;
}

function nomeDiaFala(chave, hoje) {
  if (chave === hoje) return 'hoje';
  if (chave === somarDias(hoje, 1)) return 'amanhã';
  return SEMANA_LONGA[diaDaSemana(chave)];
}

// ── Símbolos do MET ─────────────────────────────────────────────────────────

function baseSimbolo(code) {
  return String(code || '').replace(/_(day|night|polartwilight)$/, '');
}

function gravidade(code) {
  const b = baseSimbolo(code);
  if (!b) return -1;
  if (b.includes('thunder')) return 8;
  if (b.startsWith('heavyrain') && !b.includes('showers')) return 7;
  if (b === 'heavyrainshowers' || b === 'rain') return 6;
  if (b === 'rainshowers') return 5;
  if (b === 'lightrain' || b === 'lightrainshowers') return 4;
  if (b === 'fog' || b === 'cloudy') return 3;
  if (b === 'partlycloudy') return 2;
  if (b === 'fair') return 1;
  if (b === 'clearsky') return 0;
  return 2;
}

function emojiSimbolo(code) {
  const s = String(code || '');
  const b = baseSimbolo(s);
  const noite = /_night$/.test(s);
  if (!b) return '🌡️';
  if (b.includes('thunder')) return '⛈️';
  if (b.includes('snow')) return '❄️';
  if (b.includes('showers')) return '🌦️';
  if (b.includes('rain')) return '🌧️';
  if (b === 'fog') return '🌫️';
  if (b === 'cloudy') return '☁️';
  if (b === 'partlycloudy') return noite ? '☁️' : '⛅';
  if (b === 'fair') return noite ? '🌙' : '🌤️';
  if (b === 'clearsky') return noite ? '🌙' : '☀️';
  return '🌡️';
}

const DESCRICAO = {
  clearsky: 'Céu limpo',
  fair: 'Poucas nuvens',
  partlycloudy: 'Parcialmente nublado',
  cloudy: 'Nublado',
  fog: 'Neblina',
  lightrain: 'Chuva fraca',
  rain: 'Chuva',
  heavyrain: 'Chuva forte',
  lightrainshowers: 'Pancadas fracas de chuva',
  rainshowers: 'Pancadas de chuva',
  heavyrainshowers: 'Pancadas fortes de chuva',
};

function descricaoSimbolo(code) {
  const b = baseSimbolo(code);
  if (DESCRICAO[b]) return DESCRICAO[b];
  if (b.includes('thunder')) return 'Chuva com trovoadas';
  return '';
}

// ── Série do MET ────────────────────────────────────────────────────────────

/** Reduz o JSON do MET (100 KB+) ao que o card usa (~10 KB). */
function reduzirSerie(json) {
  const ts = (json && json.properties && json.properties.timeseries) || [];
  const out = [];
  for (const e of ts) {
    const t = Date.parse(e && e.time);
    if (!Number.isFinite(t)) continue;
    const d = e.data || {};
    const inst = (d.instant && d.instant.details) || {};
    const h1 = d.next_1_hours || null;
    const h6 = d.next_6_hours || null;
    const item = { t };
    const put = (k, v) => {
      if (v !== null && v !== undefined && v !== '') item[k] = v;
    };
    put('temp', num(inst.air_temperature));
    put('umid', num(inst.relative_humidity));
    put('vento', num(inst.wind_speed));
    if (h1) {
      put('s1', h1.summary && h1.summary.symbol_code);
      put('mm1', num(h1.details && h1.details.precipitation_amount));
      put('p1', num(h1.details && h1.details.probability_of_precipitation));
    }
    if (h6) {
      put('s6', h6.summary && h6.summary.symbol_code);
      put('mm6', num(h6.details && h6.details.precipitation_amount));
      put('p6', num(h6.details && h6.details.probability_of_precipitation));
      put('min6', num(h6.details && h6.details.air_temperature_min));
      put('max6', num(h6.details && h6.details.air_temperature_max));
    }
    out.push(item);
  }
  return out.sort((a, b) => a.t - b.t);
}

/** Dias a partir de hoje (Brasília): {dia, min, max, prob, mm, simbolo}. */
function resumirDias(serie, agoraMs, quantos = 7) {
  const hoje = partesSP(agoraMs).dia;
  const ultimo = somarDias(hoje, quantos - 1);
  const dias = new Map();
  const HORA = 3600 * 1000;
  let cobertoAte = -Infinity;
  for (const e of serie || []) {
    if (e.t + HORA <= agoraMs) continue;
    const { dia, hora } = partesSP(e.t);
    if (dia < hoje || dia > ultimo) continue;
    if (!dias.has(dia)) dias.set(dia, { dia, min: null, max: null, prob: null, mm: 0, _sim: [] });
    const d = dias.get(dia);
    if (e.temp != null) {
      d.min = d.min == null ? e.temp : Math.min(d.min, e.temp);
      d.max = d.max == null ? e.temp : Math.max(d.max, e.temp);
    }
    if (e.min6 != null && e.mm1 == null) d.min = d.min == null ? e.min6 : Math.min(d.min, e.min6);
    if (e.max6 != null && e.mm1 == null) d.max = d.max == null ? e.max6 : Math.max(d.max, e.max6);
    for (const p of [e.p1, e.p6]) if (p != null) d.prob = d.prob == null ? p : Math.max(d.prob, p);
    if (e.t >= cobertoAte) {
      if (e.mm1 != null) {
        d.mm += e.mm1;
        cobertoAte = e.t + HORA;
      } else if (e.mm6 != null) {
        d.mm += e.mm6;
        cobertoAte = e.t + 6 * HORA;
      }
    }
    if (hora >= 6 && hora <= 18) {
      const s = e.s1 || e.s6;
      if (s) d._sim.push(s);
    }
  }
  const lista = [...dias.values()].sort((a, b) => (a.dia < b.dia ? -1 : 1));
  for (const d of lista) {
    d.mm = Math.round(d.mm * 10) / 10;
    let cand = d._sim;
    if (d.mm < 1 && (d.prob == null || d.prob < 40)) {
      const secos = cand.filter((s) => !/^light(rain|rainshowers)/.test(baseSimbolo(s)));
      if (secos.length) cand = secos;
    }
    let pior = null;
    for (const s of cand) if (pior == null || gravidade(s) > gravidade(pior)) pior = s;
    d.simbolo = pior ? baseSimbolo(pior) : (d.mm >= 1 ? 'rain' : 'partlycloudy');
    delete d._sim;
  }
  return lista;
}

function diaChuvoso(d) {
  if (!d) return false;
  if (d.prob != null && d.prob >= CHUVA_DICA.prob) return true;
  return d.mm >= CHUVA_DICA.mm;
}

function textoChuva(d) {
  const mm = d.mm >= 0.5 ? `${d.mm >= 10 ? Math.round(d.mm) : String(d.mm).replace('.', ',')} mm` : '';
  if (d.prob != null) {
    if (d.prob < 20 && !mm) return 'sem chuva';
    return `💧 ${Math.round(d.prob)}%${mm ? ` · ${mm}` : ''}`;
  }
  return mm ? `💧 ${mm}` : 'sem chuva';
}

/** Dica da semana para a pessoa (sair, lavar roupa, gastos com calor/frio). */
function dicaEscola(dias, hoje) {
  const chuvosos = dias.filter(diaChuvoso);
  const quentes = dias.filter((d) => d.max != null && d.max >= 33);
  const frios = dias.filter((d) => d.min != null && d.min <= 12);
  const dicas = [];
  if (!chuvosos.length) dicas.push('☀️ Semana sem chuva à vista — bom para resolver as coisas na rua.');
  else if (chuvosos.length >= Math.max(5, dias.length - 1)) {
    dicas.push('☂️ Semana chuvosa — leve o guarda-chuva e planeje os deslocamentos.');
  } else {
    const nomes = chuvosos.map((d) => nomeDiaFala(d.dia, hoje));
    const lista = nomes.length === 1 ? nomes[0] : `${nomes.slice(0, -1).join(', ')} e ${nomes[nomes.length - 1]}`;
    dicas.push(`☂️ Chuva ${lista} — programe-se para não ser pego de surpresa.`);
  }
  if (quentes.length) dicas.push('🥵 Calor forte: hidrate-se e evite sol no meio do dia.');
  if (frios.length) dicas.push('🧥 Manhãs frias: saia agasalhado.');
  return dicas;
}

function pontoAgora(serie, agoraMs) {
  let atual = null;
  for (const e of serie || []) {
    if (e.t <= agoraMs) atual = e;
    else {
      if (!atual || agoraMs - atual.t > 90 * 60 * 1000) atual = e;
      break;
    }
  }
  return atual;
}

function sensacaoTermica(tempC, umid, ventoKmh) {
  if (tempC == null) return null;
  if (tempC >= 27 && umid != null && umid >= 40) {
    const T = tempC * 9 / 5 + 32;
    const R = umid;
    const HI = -42.379 + 2.04901523 * T + 10.14333127 * R - 0.22475541 * T * R -
      0.00683783 * T * T - 0.05481717 * R * R + 0.00122874 * T * T * R +
      0.00085282 * T * R * R - 0.00000199 * T * T * R * R;
    return (HI - 32) * 5 / 9;
  }
  if (tempC <= 10 && ventoKmh != null && ventoKmh >= 4.8) {
    const v = ventoKmh ** 0.16;
    return 13.12 + 0.6215 * tempC - 11.37 * v + 0.3965 * tempC * v;
  }
  return null;
}

const grau = (v) => `${Math.round(v)}°`;

/**
 * Card do Raio (o app desenha o card colorido + 📤 WhatsApp).
 * local = {cidade, uf}; serie = reduzirSerie(...).
 */
function montarCardClima(local, serie, agoraMs = Date.now()) {
  const hoje = partesSP(agoraMs).dia;
  const dias = resumirDias(serie, agoraMs, 7);
  const ag = pontoAgora(serie, agoraMs);
  const nome = local && local.cidade ? `${local.cidade}${local.uf ? `/${local.uf}` : ''}` : 'sua cidade';
  if (!ag || !dias.length) {
    return { tipo: 'clima', vazio: true, titulo: `Previsão do tempo — ${nome}`, emoji: '🌤️', cor: '#0284C7', linhas: [] };
  }
  const simbolo = ag.s1 || ag.s6 || '';
  const ventoKmh = ag.vento != null ? ag.vento * 3.6 : null;
  const sens = sensacaoTermica(ag.temp, ag.umid, ventoKmh);
  const detalhe = [
    sens != null && Math.abs(sens - ag.temp) >= 1 ? `Sensação ${grau(sens)}` : '',
    ag.umid != null ? `Umidade ${Math.round(ag.umid)}%` : '',
    ventoKmh != null ? `Vento ${Math.round(ventoKmh)} km/h` : '',
  ].filter(Boolean).join(' · ');
  const linhas = dias.map((d) => ({
    emoji: emojiSimbolo(d.simbolo),
    texto: rotuloDia(d.dia, hoje),
    detalhe: `${descricaoSimbolo(d.simbolo) || ''}${descricaoSimbolo(d.simbolo) ? ' · ' : ''}${textoChuva(d)}`,
    valor: d.min != null && d.max != null ? `${grau(d.min)} / ${grau(d.max)}` : '',
    destaque: diaChuvoso(d),
  }));
  const dicas = dicaEscola(dias, hoje);
  return {
    tipo: 'clima',
    titulo: `Previsão do tempo — ${nome}`,
    emoji: '🌤️',
    cor: '#0284C7',
    topo: {
      grande: ag.temp != null ? grau(ag.temp) : '',
      emoji: emojiSimbolo(simbolo),
      texto: `Agora: ${descricaoSimbolo(simbolo) || 'tempo estável'}`,
      detalhe,
    },
    linhas,
    dicas,
    rodape: 'Fonte: MET Norway (CC BY 4.0) · local © OpenStreetMap',
  };
}

// ── Rede (fetch injetável nos testes) ───────────────────────────────────────

async function buscar(url, headers = {}, opts = {}) {
  const fetchFn = opts.fetchFn || fetch;
  return fetchFn(url, {
    headers: { 'User-Agent': USER_AGENT, Accept: 'application/json', ...headers },
    signal: AbortSignal.timeout ? AbortSignal.timeout(TIMEOUT_MS) : undefined,
  });
}

function header(res, nome) {
  try {
    if (res.headers && typeof res.headers.get === 'function') return res.headers.get(nome) || '';
    if (res.headers) return res.headers[nome] || res.headers[nome.toLowerCase()] || '';
  } catch (_) { /* sem headers */ }
  return '';
}

function validadeDe(expires, agora) {
  const t = Date.parse(expires || '');
  if (!Number.isFinite(t)) return agora + SEM_EXPIRES_MS;
  return Math.max(t, agora + MIN_CACHE_MS);
}

const _memoria = new Map();

/** Série do MET com cache compartilhado (Firestore) e `If-Modified-Since`. */
async function obterPrevisao(db, lat, lon, opts = {}) {
  const agora = opts.agoraMs != null ? opts.agoraMs : Date.now();
  const la = arred(lat);
  const lo = arred(lon);
  const chave = `${la.toFixed(2)}_${lo.toFixed(2)}`;
  const ref = db ? db.doc(`clima_cache/${chave}`) : null;
  let doc = _memoria.get(chave) || null;
  if ((!doc || !(doc.expiresAt > agora)) && ref) {
    try {
      const s = await ref.get();
      if (s.exists) doc = s.data() || null;
    } catch (_) { /* sem cache */ }
  }
  if (doc && doc.expiresAt > agora && Array.isArray(doc.serie) && doc.serie.length) {
    _memoria.set(chave, doc);
    return { serie: doc.serie, cache: true };
  }
  try {
    const cond = doc && doc.lastModified && Array.isArray(doc.serie) && doc.serie.length
      ? { 'If-Modified-Since': doc.lastModified }
      : {};
    const res = await buscar(`${MET_URL}?lat=${la.toFixed(2)}&lon=${lo.toFixed(2)}`, cond, opts);
    let novo;
    if (res.status === 304 && doc) {
      novo = { ...doc, expiresAt: validadeDe(header(res, 'expires'), agora) };
    } else if (res.ok) {
      const serie = reduzirSerie(await res.json());
      if (!serie.length) throw new Error('clima_vazio');
      novo = {
        lat: la, lon: lo, serie,
        lastModified: header(res, 'last-modified'),
        expiresAt: validadeDe(header(res, 'expires'), agora),
        fetchedAt: agora,
      };
    } else {
      throw new Error(`clima_http_${res.status}`);
    }
    _memoria.set(chave, novo);
    if (ref) await ref.set(novo).catch(() => undefined);
    return { serie: novo.serie, cache: false };
  } catch (e) {
    if (doc && Array.isArray(doc.serie) && doc.serie.length && agora - (doc.fetchedAt || 0) <= STALE_MAX_MS) {
      return { serie: doc.serie, cache: true, velho: true };
    }
    const err = new Error('clima_indisponivel');
    err.causa = e;
    throw err;
  }
}

function _limparMemoria() {
  _memoria.clear();
}

/** Coordenada da escola: CEP (BrasilAPI v2) → cidade/UF (Nominatim). Cache 90 dias. */
async function geocodificar(db, { cep = '', cidade = '', uf = '' }, opts = {}) {
  const agora = opts.agoraMs != null ? opts.agoraMs : Date.now();
  const c = String(cep || '').replace(/\D/g, '');
  const chave = c.length === 8 ? `cep_${c}` : `cid_${semAcento(`${cidade}_${uf}`).replace(/[^a-z0-9_]+/g, '_')}`;
  if (chave === 'cid__') return null;
  const ref = db ? db.doc(`clima_geo/${chave}`) : null;
  if (ref) {
    try {
      const s = await ref.get();
      const d = s.exists ? s.data() : null;
      if (d && agora - Number(d.em || 0) < GEO_CACHE_MS && coordValida(d.lat, d.lon)) return d;
    } catch (_) { /* sem cache */ }
  }
  let achou = null;
  if (c.length === 8) {
    try {
      const res = await buscar(`${BRASILAPI_CEP}/${c}`, {}, opts);
      if (res.ok) {
        const j = await res.json();
        const co = j && j.location && j.location.coordinates;
        const lat = co && num(co.latitude);
        const lon = co && num(co.longitude);
        if (!cidade && j && j.city) cidade = j.city;
        if (!uf && j && j.state) uf = j.state;
        if (coordValida(lat, lon)) achou = { lat, lon, cidade: cidade || j.city || '', uf: uf || j.state || '' };
      }
    } catch (_) { /* tenta pela cidade */ }
  }
  if (!achou && cidade) {
    try {
      const q = new URLSearchParams({ city: cidade, state: uf || '', country: 'Brazil', format: 'jsonv2', limit: '1' });
      const res = await buscar(`${NOMINATIM_URL}?${q.toString()}`, { 'Accept-Language': 'pt-BR' }, opts);
      if (res.ok) {
        const l = await res.json();
        const p = Array.isArray(l) && l[0];
        if (p && coordValida(num(p.lat), num(p.lon))) achou = { lat: num(p.lat), lon: num(p.lon), cidade, uf };
      }
    } catch (_) { /* sem coordenada */ }
  }
  if (!achou) return null;
  const out = { ...achou, lat: arred(achou.lat, 4), lon: arred(achou.lon, 4), em: agora };
  if (ref) await ref.set(out).catch(() => undefined);
  return out;
}

/** Card do tempo para a escola (perfil: cep, city, state). */
async function climaDaEscola(db, escola, opts = {}) {
  const e = escola || {};
  const geo = await geocodificar(db, { cep: e.cep, cidade: e.city || e.cidade, uf: e.state || e.uf }, opts);
  if (!geo) {
    return {
      tipo: 'clima',
      vazio: true,
      titulo: 'Previsão do tempo',
      emoji: '🌤️',
      cor: '#0284C7',
      linhas: [],
      mensagem: 'Não achei a cidade da escola. Preencha o CEP (ou a cidade e a UF) em Configurações › Escola.',
    };
  }
  const prev = await obterPrevisao(db, geo.lat, geo.lon, opts);
  return montarCardClima({ cidade: geo.cidade || e.city, uf: geo.uf || e.state }, prev.serie, opts.agoraMs);
}

module.exports = {
  climaDaEscola,
  geocodificar,
  obterPrevisao,
  montarCardClima,
  reduzirSerie,
  resumirDias,
  dicaEscola,
  emojiSimbolo,
  descricaoSimbolo,
  partesSP,
  somarDias,
  USER_AGENT,
  _limparMemoria,
};
