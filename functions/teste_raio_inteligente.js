// Raio inteligente (18/12/2026, porte do Gestão YAHWEH): rotina que aprende e
// sugere, memória própria, autocorreção (tentar de novo / trocar de IA),
// momentos do WisdomApp (salário/dízimo, contas, 52 semanas, metas, cursos)
// e mensagens amigáveis nos 3 idiomas.
//
//   node --test teste_raio_inteligente.js
//   (sem node_modules na pasta: NODE_PATH=<functions>/node_modules)
const test = require('node:test');
const assert = require('node:assert');
const rotina = require('./raio_rotina');
const memoria = require('./raio_memoria');
const resil = require('./raio_resiliencia');
const textos = require('./raio_textos');
const projeto = require('./raio_projeto');
const raio = require('./raio_inteligente');
const ia = require('./assessor_ia')._ia;

/** Segunda-feira 14/12/2026 9h em Brasília = 12h UTC. */
function segunda9h(semana = 0) {
  return Date.UTC(2026, 11, 14 + 7 * semana, 12, 0, 0);
}
/** Dia D do mês de dezembro/2026 às `h` em Brasília. */
function diaDez(d, h = 9) {
  return Date.UTC(2026, 11, d, h + 3, 0, 0);
}
const ts = (ms) => ({ toMillis: () => ms });

function bancoDeMentira() {
  const docs = new Map();
  return {
    docs,
    async ler(c) {
      const d = docs.get(c);
      return { exists: !!d, data: () => (d ? JSON.parse(JSON.stringify(d)) : undefined) };
    },
    async gravar(c, d) {
      docs.set(c, { ...(docs.get(c) || {}), ...JSON.parse(JSON.stringify(d)) });
    },
  };
}

const todosPodem = () => true;
const opts = (extra = {}) => ({
  idioma: 'pt', cargo: [], momentos: [], pode: todosPodem, rotuloDoAssunto: projeto.rotuloDoAssunto, ...extra,
});

// ── Rotina ────────────────────────────────────────────────────────────────

test('hora, dia da semana e dia do mês no fuso de Brasília', () => {
  assert.deepStrictEqual(rotina.quandoNoFuso(segunda9h()), { dow: 1, h: 9, dia: 14 });
});

test('aprende o assunto e NÃO conta duas vezes toques seguidos (dedup 10 min)', () => {
  const p = rotina.perfilVazio();
  const ag = segunda9h();
  assert.strictEqual(rotina.aplicarEvento(p, { tipo: 'assunto', chave: 'contas', rotulo: 'Contas' }, ag), true);
  assert.strictEqual(rotina.aplicarEvento(p, { tipo: 'assunto', chave: 'contas' }, ag + 60_000), false);
  assert.strictEqual(p.assuntos.contas.n, 1);
  assert.strictEqual(rotina.aplicarEvento(p, { tipo: 'assunto', chave: 'contas' }, ag + 11 * 60_000), true);
  assert.strictEqual(p.assuntos.contas.n, 2);
});

test('rotina pausada não aprende', () => {
  const p = { ...rotina.perfilVazio(), pausado: true };
  assert.strictEqual(rotina.aplicarEvento(p, { tipo: 'assunto', chave: 'resumo' }, segunda9h()), false);
});

test('rótulo nunca guarda número longo (CPF/telefone)', () => {
  const p = rotina.perfilVazio();
  rotina.aplicarEvento(p, { tipo: 'fornecedor', chave: 'posto', rotulo: 'Posto 123.456.789-01' }, segunda9h());
  assert.ok(!/\d{3}\.\d{3}/.test(p.fornecedores.posto.rotulo));
});

test('hábito: 3 segundas vendo contas → sugere na segunda 9h, com o motivo (pt e en)', () => {
  const p = rotina.perfilVazio();
  for (let s = 0; s < 3; s++) rotina.aplicarEvento(p, { tipo: 'assunto', chave: 'contas', rotulo: 'Contas a pagar', frase: 'contas a pagar' }, segunda9h(s));
  const itens = rotina.sugerir(p, segunda9h(3), opts());
  assert.strictEqual(itens[0].origem, 'habito');
  assert.strictEqual(itens[0].chave, 'contas');
  assert.match(itens[0].motivo, /segundas/);
  const en = rotina.sugerir(p, segunda9h(3), opts({ idioma: 'en' }));
  assert.match(en[0].motivo, /Mondays/);
  assert.strictEqual(en[0].rotulo, 'Bills to pay');
});

test('sugestão de hábito/momento não se repete no mesmo dia (dedup)', () => {
  const p = rotina.perfilVazio();
  for (let s = 0; s < 3; s++) rotina.aplicarEvento(p, { tipo: 'assunto', chave: 'contas' }, segunda9h(s));
  const a = rotina.sugerir(p, segunda9h(3), opts());
  rotina.marcarSugeridas(p, a, segunda9h(3));
  const b = rotina.sugerir(p, segunda9h(3) + 3600_000, opts());
  assert.ok(!b.some((i) => i.origem === 'habito'));
});

// ── Momentos do WisdomApp ────────────────────────────────────────────────

test('começo do mês (dia 2) → como foi o mês passado; meio do mês não', () => {
  const m = projeto.MOMENTOS.membro;
  const dia2 = rotina.sugerir(null, diaDez(2), opts({ momentos: m }));
  assert.strictEqual(dia2[0].chave, 'mes_passado');
  assert.strictEqual(dia2[0].frase, 'meu resumo do mês passado');
  const dia15 = rotina.sugerir(null, diaDez(15), opts({ momentos: m }));
  assert.ok(!dia15.some((i) => i.origem === 'momento'));
  const dia28 = rotina.sugerir(null, diaDez(28), opts({ momentos: m }));
  assert.strictEqual(dia28[0].chave, 'resumo');
});

test('domingo: versículo de manhã e resumo da semana à tarde', () => {
  const m = projeto.MOMENTOS.membro;
  const manha = rotina.sugerir(null, diaDez(13, 8), opts({ momentos: m }));
  assert.strictEqual(manha[0].chave, 'versiculo');
  const tarde = rotina.sugerir(null, diaDez(13, 18), opts({ momentos: m }));
  assert.strictEqual(tarde[0].chave, 'semana');
});

test('dia do salário: confirmar a receita e, para quem costuma, separar o dízimo (10%)', () => {
  const ag = diaDez(5);
  const ctx = raio.contextoDosDados({
    rendas: [
      { active: true, dayOfMonth: 5, description: 'Salário', amount: 3000 },
      { active: true, dayOfMonth: 20, description: 'Aluguel recebido', amount: 900 },
      { active: false, dayOfMonth: 5, description: 'Antiga', amount: 50 },
    ],
    lancamentos: [{ type: 'expense', category: 'Dízimos', status: 'paid', date: ts(diaDez(5) - 30 * 86400000) }],
  }, ag);
  assert.deepStrictEqual(ctx.rendasHoje, [{ descricao: 'Salário', valor: 3000 }]);
  assert.strictEqual(ctx.fazDizimo, true);
  const ms = projeto.momentosDoUsuario(ctx);
  assert.strictEqual(ms[0].chave, 'salario');
  assert.strictEqual(ms[1].chave, 'dizimo');
  assert.strictEqual(ms[1].frase, 'gastei 300 de dízimo hoje');
  const itens = rotina.sugerir(null, ag, opts({ momentos: ms, idioma: 'es' }));
  assert.match(itens[1].rotulo, /diezmo/);
  // Quem não costuma dar o dízimo não recebe a sugestão.
  const sem = projeto.momentosDoUsuario({ ...ctx, fazDizimo: false });
  assert.ok(!sem.some((m) => m.chave === 'dizimo'));
});

test('receita marcada para dia 31 cai no último dia de um mês curto', () => {
  const ag = Date.UTC(2027, 1, 28, 12); // 28/02/2027
  const ctx = raio.contextoDosDados({ rendas: [{ active: true, dayOfMonth: 31, description: 'Salário', amount: 1000 }] }, ag);
  assert.strictEqual(ctx.rendasHoje.length, 1);
});

test('manhã com conta vencendo hoje/amanhã → contas a pagar (de tarde não)', () => {
  const ag = diaDez(14, 8);
  const ctx = raio.contextoDosDados({
    lancamentos: [
      { type: 'expense', status: 'pending', date: ts(diaDez(14, 10)) },
      { type: 'expense', status: 'pending', date: ts(diaDez(15, 10)) },
      { type: 'expense', status: 'paid', date: ts(diaDez(14, 10)) },
      { type: 'income', status: 'pending', date: ts(diaDez(14, 10)) },
      { type: 'expense', status: 'pending', date: ts(diaDez(20, 10)) },
    ],
  }, ag);
  assert.strictEqual(ctx.contasHojeAmanha, 2);
  const ms = projeto.momentosDoUsuario(ctx);
  assert.strictEqual(rotina.sugerir(null, ag, opts({ momentos: ms }))[0].chave, 'contas');
  assert.match(rotina.sugerir(null, ag, opts({ momentos: ms }))[0].motivo, /2 conta/);
  assert.ok(!rotina.sugerir(null, diaDez(14, 15), opts({ momentos: ms })).some((i) => i.origem === 'momento'));
});

test('Projeto 52 semanas: depósito da semana em aberto (e some quando pago)', () => {
  const inicio = diaDez(7); // segunda 07/12 → em 14/12 é a semana 2
  const meta = { status: 'active', planType: '52weeks', title: 'Viagem', targetAmount: 1378, planStartDate: ts(inicio), weeksPaid: [1] };
  const ctx = raio.contextoDosDados({ metas: [meta] }, diaDez(14));
  assert.deepStrictEqual(ctx.semana52, { titulo: 'Viagem', semana: 2, valor: 2 });
  const m = projeto.momentosDoUsuario(ctx).find((x) => x.chave === 'semana52');
  assert.strictEqual(m.frase, 'depositar 2 na meta Viagem');
  const pago = raio.contextoDosDados({ metas: [{ ...meta, weeksPaid: [1, 2] }] }, diaDez(14));
  assert.strictEqual(pago.semana52, null);
  // Semana 52 fecha a meta exata (mesma conta do app).
  const { valorSemana52 } = raio._raio;
  let soma = 0;
  for (let w = 1; w <= 52; w++) soma += valorSemana52(5000, w);
  assert.strictEqual(Math.round(soma * 100) / 100, 5000);
});

test('objetivo com prazo vencido e curso em andamento viram sugestão', () => {
  const ag = diaDez(14);
  const ctx = raio.contextoDosDados({
    metas: [
      { status: 'active', planType: 'classic', title: 'Reserva', dueDate: ts(diaDez(1)) },
      { status: 'active', planType: 'classic', title: 'Carro', dueDate: ts(diaDez(30)) },
    ],
    cursos: [
      { titulo: 'Finanças bíblicas', lastOpenedMs: ag - 86400000, lessons: { a: { done: true }, b: { done: false } } },
      { titulo: 'Terminado', lastOpenedMs: ag - 86400000, lessons: { a: { done: true } } },
      { titulo: 'Antigo', lastOpenedMs: ag - 60 * 86400000, lessons: { a: { done: false } } },
    ],
  }, ag);
  assert.deepStrictEqual(ctx.metasAtrasadas, ['Reserva']);
  assert.deepStrictEqual(ctx.cursos, ['Finanças bíblicas']);
  const itens = rotina.sugerir(null, ag, opts({ momentos: projeto.momentosDoUsuario(ctx) }));
  assert.ok(itens.some((i) => i.chave === 'meta_atrasada' && /Reserva/.test(i.motivo)));
  const curso = itens.find((i) => i.chave === 'curso');
  assert.strictEqual(curso.modulo, 'cursos');
});

test('título do usuário na sugestão nunca leva número longo nem e-mail', () => {
  const ms = projeto.momentosDoUsuario({ metasAtrasadas: ['Meta 123.456.789-01 ana@x.com'] });
  assert.ok(!/\d{3}\.\d{3}|@/.test(ms[0].motivo.pt));
});

test('registrar pelo servidor: só assuntos conhecidos e a frase vem do mapa (não do app)', async () => {
  const db = bancoDeMentira();
  const n = await raio.registrarEventos(db, 'u1', [
    { tipo: 'assunto', chave: 'resumo', frase: 'frase injetada' },
    { tipo: 'assunto', chave: 'qualquer_coisa' },
  ], segunda9h());
  assert.strictEqual(n, 1);
  const d = db.docs.get('users/u1/raio_inteligente/perfil');
  assert.strictEqual(d.rotina.assuntos.resumo.frase, 'meu resumo do mês');
  assert.strictEqual(d.rotina.assuntos.qualquer_coisa, undefined);
});

test('sugestões do servidor: cartão com título no idioma e até 4 itens, com frase', async () => {
  const db = bancoDeMentira();
  const card = await raio.montarSugestoes(db, 'u1', 'es', { contasHojeAmanha: 1 }, diaDez(14, 8));
  assert.strictEqual(card.titulo, 'Sugerencias para ti');
  assert.ok(card.itens.length > 0 && card.itens.length <= 4);
  assert.ok(card.itens.every((i) => i.frase));
  assert.strictEqual(card.itens[0].chave, 'contas');
});

// ── Memória própria ──────────────────────────────────────────────────────

test('comandos de memória em pt, en e es', () => {
  assert.deepStrictEqual(memoria.detectarComando('Lembre que meu salário cai todo dia 5'), { tipo: 'lembrar', fato: 'meu salário cai todo dia 5' });
  assert.strictEqual(memoria.detectarComando('remember that I save for a trip').tipo, 'lembrar');
  assert.strictEqual(memoria.detectarComando('recuerda que prefiero informes en PDF').tipo, 'lembrar');
  assert.strictEqual(memoria.detectarComando('o que você lembra de mim?').tipo, 'listar');
  assert.strictEqual(memoria.detectarComando('what do you remember about me?').tipo, 'listar');
  assert.strictEqual(memoria.detectarComando('esqueça tudo').tipo, 'esquecer_tudo');
  assert.deepStrictEqual(memoria.detectarComando('esqueça o salário'), { tipo: 'esquecer', termo: 'o salário' });
  assert.strictEqual(memoria.detectarComando('esquecer minha rotina').tipo, 'rotina_esquecer');
  // Lembrete de agenda NÃO é memória.
  assert.strictEqual(memoria.detectarComando('me lembra de pagar a luz amanhã'), null);
  assert.strictEqual(memoria.detectarComando('lembre de ligar para o João'), null);
  assert.strictEqual(memoria.detectarComando('quanto gastei com combustível?'), null);
  // Verbo solto NÃO mexe na memória (nem apaga nada por engano).
  assert.strictEqual(memoria.detectarComando('anote o dízimo de 100'), null);
  assert.strictEqual(memoria.detectarComando('apagar compromisso dentista'), null);
  assert.strictEqual(memoria.detectarComando('apague tudo'), null);
  assert.strictEqual(memoria.detectarComando('guarde na memória que prefiro relatório em PDF').tipo, 'lembrar');
  assert.strictEqual(memoria.detectarComando('apague da memória o salário').tipo, 'esquecer');
  assert.strictEqual(memoria.detectarComando('apague a memória').tipo, 'esquecer_tudo');
});

test('nunca guarda dado sensível', () => {
  const m = memoria.memoriaVazia();
  assert.strictEqual(memoria.lembrar(m, 'meu CPF é 123.456.789-01', 1), null);
  assert.strictEqual(memoria.lembrar(m, 'a senha do banco é abc123', 1), null);
  assert.strictEqual(memoria.lembrar(m, 'cartão 4111 1111 1111 1111', 1), null);
  assert.strictEqual(memoria.lembrar(m, 'minha chave pix é meu email', 1), null);
  assert.strictEqual(memoria.lembrar(m, 'conta corrente 12345-6 agência 0001', 1), null);
  assert.strictEqual(memoria.lembrar(m, 'telefone da Maria 62999999999', 1), null);
  assert.ok(memoria.lembrar(m, 'estou guardando para a viagem de julho', 1));
});

test('lembrar não duplica; esquecer por termo e por id', () => {
  let m = memoria.memoriaVazia();
  m = memoria.lembrar(m, 'o salário cai dia 5', 1).memoria;
  const r = memoria.lembrar(m, 'O salário cai dia 5', 2);
  assert.strictEqual(r.novo, false);
  assert.strictEqual(r.memoria.itens.length, 1);
  m = memoria.lembrar(r.memoria, 'prefiro relatório em PDF', 3).memoria;
  const e = memoria.esquecer(m, 'salário');
  assert.strictEqual(e.removidos.length, 1);
  assert.strictEqual(e.memoria.itens.length, 1);
  const porId = memoria.esquecer(e.memoria, e.memoria.itens[0].id);
  assert.strictEqual(porId.memoria.itens.length, 0);
});

test('memória tem teto (sai o mais antigo)', () => {
  let m = memoria.memoriaVazia();
  for (let i = 0; i < memoria.MAX_FATOS + 5; i++) m = memoria.lembrar(m, `fato número ${i} das finanças`, i).memoria;
  assert.strictEqual(m.itens.length, memoria.MAX_FATOS);
  assert.ok(!m.itens.some((f) => f.texto === 'fato número 0 das finanças'));
});

test('conversa: lembrar → listar → esquecer, e ISOLAMENTO entre usuários', async () => {
  const db = bancoDeMentira();
  const a = await raio.tratarMensagem(db, 'ana', 'lembre que estou guardando para a viagem de julho', 'pt', 1000);
  assert.strictEqual(a.tratado, true);
  assert.match(a.card.titulo, /Guardado/);
  const listaAna = await raio.tratarMensagem(db, 'ana', 'o que você lembra de mim?', 'pt', 2000);
  assert.ok(listaAna.card.linhas.some((l) => /viagem/.test(l.texto)));
  const listaBeto = await raio.tratarMensagem(db, 'beto', 'o que você lembra de mim?', 'pt', 2000);
  assert.strictEqual(listaBeto.card.linhas, undefined);
  assert.match(listaBeto.card.mensagem, /Ainda não guardei/);
  assert.ok(db.docs.has('users/ana/raio_inteligente/perfil'));
  assert.ok(!db.docs.get('users/beto/raio_inteligente/perfil')?.memoria?.itens?.length);
  const esq = await raio.tratarMensagem(db, 'ana', 'esqueça viagem', 'pt', 3000);
  assert.match(esq.card.titulo, /Esqueci/);
  const fim = await raio.lerEstado(db, 'ana');
  assert.strictEqual(fim.memoria.itens.length, 0);
});

test('pedido sensível na conversa responde com o aviso, sem gravar', async () => {
  const db = bancoDeMentira();
  const r = await raio.tratarMensagem(db, 'ana', 'lembre que meu cpf é 12345678901', 'en', 1);
  assert.match(r.card.titulo, /don't store/);
  assert.strictEqual(db.docs.size, 0);
});

test('contexto para a IA leva os fatos e a rotina', () => {
  const m = memoria.lembrar(memoria.memoriaVazia(), 'prefiro relatório em PDF', 1).memoria;
  const c = memoria.contextoParaIa(m, ['«Resumo do mês» — 4 vezes']);
  assert.match(c, /prefiro relatório em PDF/);
  assert.match(c, /Resumo do mês/);
});

// ── Resolver sozinho ─────────────────────────────────────────────────────

test('classifica erros em códigos simples', () => {
  assert.strictEqual(resil.classificarErro({ code: 14 }), 'rede');
  assert.strictEqual(resil.classificarErro({ code: 'deadline-exceeded' }), 'tempo');
  assert.strictEqual(resil.classificarErro({ code: 'permission-denied' }), 'permissao');
  assert.strictEqual(resil.classificarErro({ code: 5 }), 'nao_encontrado');
  assert.strictEqual(resil.classificarErro({ status: 429 }), 'limite');
  assert.strictEqual(resil.classificarErro({ status: 503, message: 'ia_indisponivel' }), 'ia_fora');
  assert.strictEqual(resil.classificarErro(new Error('fetch failed')), 'rede');
  assert.strictEqual(resil.classificarErro(new Error('???')), 'desconhecido');
});

test('tenta de novo o que é passageiro e conta como autocorrigido', async () => {
  let n = 0;
  const esperas = [];
  const r = await resil.comRetentativa(async () => {
    n += 1;
    if (n < 3) throw Object.assign(new Error('unavailable'), { code: 14 });
    return 'ok';
  }, { dormir: async (ms) => esperas.push(ms), esperaMs: 100 });
  assert.strictEqual(r.valor, 'ok');
  assert.strictEqual(r.tentativas, 3);
  assert.strictEqual(r.autocorrigido, true);
  assert.deepStrictEqual(esperas, [100, 200]);
});

test('NÃO insiste em permissão negada', async () => {
  let n = 0;
  await assert.rejects(
    resil.comRetentativa(async () => {
      n += 1;
      throw { code: 'permission-denied' };
    }, { dormir: async () => {} }),
  );
  assert.strictEqual(n, 1);
});

test('rodízio: IA fora do ar → troca para a próxima sozinho', async () => {
  ia.limparCache();
  const cfg = ia.montarConfig({
    groqKey: 'teste-groq',
    rodizio: 'prioridade',
    extras: { mistral: { key: 'teste-mistral-123', prioridade: 5 } },
  });
  const fetchFn = async (url) => {
    if (url.includes('mistral')) return { ok: false, status: 503, json: async () => ({}), text: async () => '' };
    return { ok: true, status: 200, json: async () => ({ choices: [{ message: { content: 'Oi do Groq' } }] }) };
  };
  const r = await resil.comRetentativa(() => ia.perguntarIa(cfg, [{ role: 'user', content: 'oi' }], { fetchFn, contar: false }), {
    tentativas: 2, dormir: async () => {},
  });
  assert.strictEqual(r.valor.provedor, 'groq');
  ia.limparCache();
});

test('todas as IAs fora: tenta mais uma volta e depois explica em linguagem simples', async () => {
  ia.limparCache();
  const cfg = ia.montarConfig({ groqKey: 'teste-groq', rodizio: 'prioridade' });
  let chamadas = 0;
  const fetchFn = async () => {
    chamadas += 1;
    return { ok: false, status: 500, json: async () => ({}), text: async () => '' };
  };
  let erro;
  try {
    await resil.comRetentativa(() => ia.perguntarIa(cfg, [{ role: 'user', content: 'oi' }], { fetchFn, contar: false }), {
      tentativas: 2, dormir: async () => {},
    });
  } catch (e) {
    erro = e;
  }
  assert.ok(erro);
  assert.ok(chamadas >= 2, 'deu a segunda volta');
  const msg = resil.mensagemAmigavel(resil.classificarErro(erro), 'pt');
  assert.ok(!/\b(500|http|error|exception|stack)\b/i.test(msg), msg);
  ia.limparCache();
});

test('mensagens amigáveis existem nos 3 idiomas com os mesmos marcadores', () => {
  const marcas = (s) => (s.match(/\{\d\}/g) || []).sort().join(',');
  for (const [chave, tri] of Object.entries(textos.TEXTOS)) {
    assert.ok(tri.pt && tri.en && tri.es, chave);
    assert.strictEqual(marcas(tri.en), marcas(tri.pt), chave);
    assert.strictEqual(marcas(tri.es), marcas(tri.pt), chave);
  }
  for (const c of resil.CODIGOS_FALHA) {
    assert.notStrictEqual(resil.mensagemAmigavel(c, 'es'), resil.mensagemAmigavel(c, 'pt'));
  }
  assert.strictEqual(textos.idiomaDe('es-419'), 'es');
  assert.strictEqual(textos.idiomaDe(''), 'pt');
});

test('rótulos e motivos do projeto existem nos 3 idiomas (inclusive os dos dados)', () => {
  for (const a of Object.values(projeto.ASSUNTOS)) assert.ok(a.rotulo.pt && a.rotulo.en && a.rotulo.es);
  for (const lista of Object.values(projeto.MOMENTOS)) for (const m of lista) assert.ok(m.motivo.pt && m.motivo.en && m.motivo.es);
  const ms = projeto.momentosDoUsuario({
    rendasHoje: [{ descricao: 'Salário', valor: 100 }], fazDizimo: true, contasHojeAmanha: 1,
    semana52: { titulo: 'X', semana: 3, valor: 3 }, metasAtrasadas: ['Y'], cursos: ['Z'],
  });
  assert.strictEqual(ms.length, 6);
  for (const m of ms) {
    for (const campo of [m.motivo, m.rotulo]) assert.ok(campo.pt && campo.en && campo.es, m.chave);
  }
});
