/**
 * Teste offline da caixa de entrada do Raio ⚡ (raio_mensagens.js) — Node puro,
 * sem rede: um Firestore FALSO em memória.
 *
 *   node teste_raio_mensagens.js
 *
 * Confere: mensagem gravada com os campos do contrato (lida:false, lidaEm:null,
 * corpo em linhas, emoji separado do título, cor por assunto), push criado em
 * `users/{uid}/notifications` com type "raio" + mensagemId + url /#/raio?msg=,
 * idempotência (mesmo id não duplica nem manda push de novo), `push:false`
 * e o contador (`raio_estado/contador`) recalculado por count().
 */
const assert = require("assert");
const raio = require("./raio_mensagens");

// ---------- Firestore falso ----------
const store = new Map(); // caminho -> dados
const SERVER_TS = { __ts: true };
let seq = 0;
let relogio = 1000;

function ts(v) {
  if (v && v.__ts) {
    relogio += 1;
    const ms = relogio;
    return { toMillis: () => ms };
  }
  return v;
}

function docRef(path) {
  return {
    id: path.split("/").pop(),
    path,
    async create(data) {
      if (store.has(path)) {
        const e = new Error("6 ALREADY_EXISTS: Document already exists");
        e.code = 6;
        throw e;
      }
      store.set(path, Object.fromEntries(Object.entries(data).map(([k, v]) => [k, ts(v)])));
    },
    async set(data) {
      store.set(path, Object.fromEntries(Object.entries(data).map(([k, v]) => [k, ts(v)])));
    },
    async update(data) {
      store.set(path, { ...(store.get(path) || {}), ...data });
    },
    async get() {
      return { exists: store.has(path), id: this.id, data: () => store.get(path) };
    },
  };
}

function query(colPath, filtros = [], ordem = null, lim = null) {
  const docs = () => {
    let arr = [...store.entries()]
      .filter(([p]) => p.startsWith(colPath + "/") && !p.slice(colPath.length + 1).includes("/"))
      .map(([p, d]) => ({ id: p.split("/").pop(), data: () => d }));
    for (const [campo, op, val] of filtros) {
      assert.strictEqual(op, "==");
      arr = arr.filter((d) => d.data()[campo] === val);
    }
    if (ordem) {
      const [campo, dir] = ordem;
      const ms = (x) => (x && x.toMillis ? x.toMillis() : 0);
      arr.sort((a, b) => (dir === "desc" ? -1 : 1) * (ms(a.data()[campo]) - ms(b.data()[campo])));
    }
    if (lim != null) arr = arr.slice(0, lim);
    return arr;
  };
  return {
    where: (c, op, v) => query(colPath, [...filtros, [c, op, v]], ordem, lim),
    orderBy: (c, dir) => query(colPath, filtros, [c, dir || "asc"], lim),
    limit: (n) => query(colPath, filtros, ordem, n),
    count: () => ({ get: async () => ({ data: () => ({ count: docs().length }) }) }),
    get: async () => ({ docs: docs(), size: docs().length }),
  };
}

const fakeDb = {
  __FV: { serverTimestamp: () => SERVER_TS },
  doc: (p) => docRef(p),
  collection: (p) => ({
    ...query(p),
    doc: (id) => docRef(`${p}/${id || `auto${++seq}`}`),
  }),
};
raio._setDbParaTeste(fakeDb);

(async () => {
  // 1) Emoji separado do título; cor por assunto.
  assert.deepStrictEqual(raio.separarEmoji("💰 Nova venda — Premium"), { emoji: "💰", texto: "Nova venda — Premium" });
  assert.deepStrictEqual(raio.separarEmoji("↩️ Estorno"), { emoji: "↩️", texto: "Estorno" });
  assert.deepStrictEqual(raio.separarEmoji("Sem emoji"), { emoji: "", texto: "Sem emoji" });
  assert.strictEqual(raio.corPadrao("mp_sale"), raio.CORES.verde);
  assert.strictEqual(raio.corPadrao("mp_refund"), raio.CORES.vermelho);
  assert.strictEqual(raio.corPadrao("license_renewal"), raio.CORES.ambar);

  // 2) Venda: mensagem + push.
  const r1 = await raio.raioEnviarMensagem(
    "u1",
    {
      id: "mp_sale_123",
      titulo: "💰 Nova venda — Premium",
      corpo: "R$ 10,00 líquido\nCliente: Ana\n\n",
      tipo: "mp_sale",
      acao: { rota: "financeiro", rotulo: "Abrir Financeiro", args: { financeAccountId: "mp", x: { nao: 1 } } },
    },
    { notificacao: { id: "mp_sale_123", title: "💰 Nova venda — Premium", body: "R$ 10,00 líquido\nCliente: Ana", data: { type: "mp_sale", paymentId: "123", obj: { a: 1 } } } },
  );
  assert.deepStrictEqual(r1, { criada: true, id: "mp_sale_123", push: true });
  const m = store.get("users/u1/raio_mensagens/mp_sale_123");
  assert.strictEqual(m.titulo, "Nova venda — Premium");
  assert.strictEqual(m.emoji, "💰");
  assert.deepStrictEqual(m.corpo, ["R$ 10,00 líquido", "Cliente: Ana"]);
  assert.strictEqual(m.cor, raio.CORES.verde);
  assert.strictEqual(m.tipo, "mp_sale");
  assert.strictEqual(m.lida, false);
  assert.strictEqual(m.lidaEm, null);
  assert.ok(m.criadaEm && m.criadaEm.toMillis);
  assert.deepStrictEqual(m.acao, { rota: "financeiro", rotulo: "Abrir Financeiro", args: { financeAccountId: "mp" } });

  const n = store.get("users/u1/notifications/mp_sale_123");
  assert.ok(n, "push criado no caminho central");
  assert.strictEqual(n.data.type, "raio");
  assert.strictEqual(n.data.mensagemId, "mp_sale_123");
  assert.strictEqual(n.data.tipoOrigem, "mp_sale");
  assert.strictEqual(n.data.paymentId, "123");
  assert.strictEqual(n.data.obj, undefined, "objeto não entra no payload FCM");
  assert.strictEqual(n.url, "/#/raio?msg=mp_sale_123");
  assert.strictEqual(n.read, false);

  // 3) Repetir o mesmo evento: nada duplica, nenhum push novo.
  store.delete("users/u1/notifications/mp_sale_123");
  const r2 = await raio.raioEnviarMensagem("u1", { id: "mp_sale_123", titulo: "x", tipo: "mp_sale" });
  assert.deepStrictEqual(r2, { criada: false, id: "mp_sale_123", push: false });
  assert.ok(!store.has("users/u1/notifications/mp_sale_123"), "evento repetido não manda push");

  // 4) Aviso já existente (evento antigo) não derruba a mensagem nova.
  store.set("users/u1/notifications/mp_refund_9", { title: "antigo" });
  const r3 = await raio.raioEnviarMensagem("u1", { id: "mp_refund_9", titulo: "↩️ Estorno", corpo: ["R$ 5,00"], tipo: "mp_refund" }, { notificacao: { id: "mp_refund_9" } });
  assert.deepStrictEqual(r3, { criada: true, id: "mp_refund_9", push: false });
  assert.strictEqual(store.get("users/u1/raio_mensagens/mp_refund_9").cor, raio.CORES.vermelho);

  // 5) push:false (cobrança: o próprio módulo manda o push).
  const r4 = await raio.raioEnviarMensagem("u1", { id: "license_x_d3", titulo: "⏰ Seu plano vence", corpo: "Linha", tipo: "license_renewal" }, { push: false });
  assert.deepStrictEqual(r4, { criada: true, id: "license_x_d3", push: false });
  assert.ok(!store.has("users/u1/notifications/raio_license_x_d3"));

  // 6) Sem id: id automático + push padrão `raio_<id>`.
  const r5 = await raio.raioEnviarMensagem("u1", { titulo: "Olá", corpo: "Teste", cor: "#abcdef" });
  assert.ok(r5.criada && r5.id);
  assert.strictEqual(store.get(`users/u1/raio_mensagens/${r5.id}`).cor, "#ABCDEF");
  assert.strictEqual(store.get(`users/u1/raio_mensagens/${r5.id}`).emoji, "⚡");
  assert.ok(store.has(`users/u1/notifications/raio_${r5.id}`));

  // 7) uid vazio: nada.
  assert.deepStrictEqual(await raio.raioEnviarMensagem("", { titulo: "x" }), { criada: false, id: "", push: false });

  // 8) Contador: 4 não lidas; a última é a mais nova.
  let c = await raio.raioRecontar("u1");
  assert.strictEqual(c.naoLidas, 4);
  assert.strictEqual(c.ultima.id, r5.id);
  assert.strictEqual(store.get("users/u1/raio_estado/contador").naoLidas, 4);

  // Marca todas como lidas (o que o app faz) → 0 e sem prévia.
  for (const [p, d] of [...store.entries()]) {
    if (p.startsWith("users/u1/raio_mensagens/")) store.set(p, { ...d, lida: true });
  }
  c = await raio.raioRecontar("u1");
  assert.strictEqual(c.naoLidas, 0);
  assert.strictEqual(c.ultima, null);

  // 9) Gatilho: só recalcula quando `lida` muda (ou criou/apagou).
  let chamadas = 0;
  const handler = raio.criarGatilhoContador((_path, fn) => fn);
  const orig = fakeDb.collection;
  fakeDb.collection = (p) => {
    chamadas++;
    return orig(p);
  };
  const ev = (antes, depois) => ({
    params: { uid: "u1" },
    data: {
      before: { exists: !!antes, data: () => antes },
      after: { exists: !!depois, data: () => depois },
    },
  });
  await handler(ev({ lida: false, titulo: "a" }, { lida: false, titulo: "b" }));
  assert.strictEqual(chamadas, 0, "mudou outro campo: não recalcula");
  await handler(ev({ lida: false }, { lida: true }));
  assert.strictEqual(chamadas, 1, "leu: recalcula");
  await handler(ev(null, { lida: false }));
  assert.strictEqual(chamadas, 2, "criou: recalcula");
  fakeDb.collection = orig;

  console.log("teste_raio_mensagens: OK (todas as verificações passaram)");
})().catch((e) => {
  console.error("teste_raio_mensagens: FALHOU", e);
  process.exit(1);
});
