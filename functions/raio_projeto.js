'use strict';

/**
 * Raio inteligente — o que é DESTE projeto (WisdomApp: finanças com sabedoria
 * bíblica, pessoa física — sem cargos).
 *
 * Porte do Gestão YAHWEH (`functions/src/raioProjeto.ts`, 18/12/2026). É o
 * ÚNICO arquivo do Raio inteligente que fala do WisdomApp; `raio_rotina.js`,
 * `raio_memoria.js`, `raio_resiliencia.js` e `raio_textos.js` são iguais nos
 * projetos. Passo a passo: GY `docs/RAIO_INTELIGENTE_PORTAR.md`.
 *
 * Momentos do WisdomApp:
 *   · início do mês (dias 1–5)  → como foi o mês passado / orçamento e metas
 *   · fim do mês (dias 25–31)   → como está o orçamento do mês
 *   · domingo                   → resumo da semana e versículo
 *   · dia da receita fixa        → confirmar o salário e (se costuma) o dízimo  ┐
 *   · manhã com conta vencendo   → contas a pagar                              │ pelos
 *   · Projeto 52 semanas         → depósito da semana                          │ DADOS do
 *   · objetivo com prazo vencido → rever o objetivo                            │ usuário
 *   · curso em andamento         → continuar o curso                           ┘
 */

/**
 * Onde mora o perfil (rotina + memória). FORA do curinga
 * `users/{userId}/{sub}/{rest=**}` das regras (o `sub` `raio_inteligente` está
 * na lista de exclusão): o app só LÊ; quem grava é o servidor, depois do
 * filtro de dado sensível.
 */
function caminhoPerfil(uid) {
  return `users/${uid}/raio_inteligente/perfil`;
}

const FUSO = 'America/Sao_Paulo';

/**
 * Assuntos que o Raio aprende — chave = ação do `wisdomAssessorDados` ou do
 * chat. `frase` = o que o atalho «diz» ao chat (em pt: é a língua do motor de
 * intenções). `exige` = 'todos' (o WisdomApp não tem cargos; a licença é
 * checada pelo chat na hora de GRAVAR).
 */
const ASSUNTOS = {
  resumo: { emoji: '📊', rotulo: { pt: 'Resumo do mês', en: 'Monthly summary', es: 'Resumen del mes' }, frase: 'meu resumo do mês', exige: 'todos' },
  contas: { emoji: '🧾', rotulo: { pt: 'Contas a pagar', en: 'Bills to pay', es: 'Cuentas por pagar' }, frase: 'contas a pagar', exige: 'todos' },
  receber: { emoji: '💵', rotulo: { pt: 'Valores a receber', en: 'Money to receive', es: 'Valores por cobrar' }, frase: 'valores a receber', exige: 'todos' },
  gasto: { emoji: '💸', rotulo: { pt: 'Gastos do mês', en: 'Expenses this month', es: 'Gastos del mes' }, frase: 'quanto gastei esse mês', exige: 'todos' },
  recebido: { emoji: '💰', rotulo: { pt: 'Quanto recebi', en: 'How much I received', es: 'Cuánto recibí' }, frase: 'quanto recebi esse mês', exige: 'todos' },
  agenda: { emoji: '📅', rotulo: { pt: 'Agenda da semana', en: "This week's schedule", es: 'Agenda de la semana' }, frase: 'o que tenho na agenda essa semana?', exige: 'todos' },
  objetivos: { emoji: '🎯', rotulo: { pt: 'Meus objetivos', en: 'My goals', es: 'Mis objetivos' }, frase: 'como estão meus objetivos?', exige: 'todos' },
  clima: { emoji: '🌤️', rotulo: { pt: 'Previsão do tempo', en: 'Weather forecast', es: 'Pronóstico del tiempo' }, frase: 'vai chover hoje?', exige: 'todos' },
  bancos: { emoji: '🏦', rotulo: { pt: 'Bancos e saldos', en: 'Banks and balances', es: 'Bancos y saldos' }, frase: 'meus bancos e saldos', exige: 'todos' },
  semana: { emoji: '🗓️', rotulo: { pt: 'Resumo da semana', en: 'Weekly summary', es: 'Resumen de la semana' }, frase: 'meu resumo da semana', exige: 'todos' },
  mes_passado: { emoji: '📊', rotulo: { pt: 'Como foi o mês passado', en: 'How last month went', es: 'Cómo fue el mes pasado' }, frase: 'meu resumo do mês passado', exige: 'todos' },
  versiculo: { emoji: '🙏', rotulo: { pt: 'Dica financeira com versículo', en: 'Money tip with a Bible verse', es: 'Consejo financiero con versículo' }, frase: 'me dê uma dica financeira com versículo', exige: 'todos' },
  lancar: { emoji: '✍️', rotulo: { pt: 'Lançar despesa ou receita', en: 'Record an expense or income', es: 'Registrar gasto o ingreso' }, frase: 'como lanço uma despesa?', exige: 'todos' },
  compromisso: { emoji: '📌', rotulo: { pt: 'Marcar compromisso', en: 'Schedule an appointment', es: 'Agendar compromiso' }, frase: 'o que tenho na agenda hoje?', exige: 'todos' },
  deposito_meta: { emoji: '🐷', rotulo: { pt: 'Guardar na meta', en: 'Save toward a goal', es: 'Ahorrar en la meta' }, frase: 'como estão meus objetivos?', exige: 'todos' },
};

function sug(chave) {
  const a = ASSUNTOS[chave];
  return { chave, emoji: a.emoji, rotulo: a.rotulo, frase: a.frase, exige: a.exige };
}

/** Pessoa física: um grupo só. */
function grupoDoCargo() {
  return 'membro';
}

/** Atalhos fixos (ordem = prioridade). */
const CARGO = {
  membro: ['resumo', 'contas', 'objetivos', 'agenda'].map(sug),
};

const TODOS_OS_DIAS = [0, 1, 2, 3, 4, 5, 6];

function momento(chave, dias, deHora, ateHora, motivo, extra = {}) {
  const s = sug(chave);
  return { ...s, dias, deHora, ateHora, motivo, ...extra };
}

/** «Momento certo» pelo calendário (0 = domingo). */
const MOMENTOS = {
  membro: [
    momento('mes_passado', TODOS_OS_DIAS, 6, 22, {
      pt: 'Começo do mês: veja como foi o mês passado e planeje o orçamento e as metas deste',
      en: "Start of the month: see how last month went and plan this month's budget and goals",
      es: 'Inicio del mes: mira cómo fue el mes pasado y planifica el presupuesto y las metas de este',
    }, { diasDoMes: [1, 2, 3, 4, 5] }),
    momento('resumo', TODOS_OS_DIAS, 6, 22, {
      pt: 'Fim do mês: como está o orçamento?',
      en: 'End of the month: how is your budget?',
      es: 'Fin de mes: ¿cómo va tu presupuesto?',
    }, { diasDoMes: [25, 26, 27, 28, 29, 30, 31] }),
    momento('semana', [0], 15, 22, {
      pt: 'Domingo: o resumo da sua semana',
      en: 'Sunday: your weekly summary',
      es: 'Domingo: el resumen de tu semana',
    }),
    momento('versiculo', [0], 6, 14, {
      pt: 'Domingo: uma palavra para as suas finanças',
      en: 'Sunday: a word for your finances',
      es: 'Domingo: una palabra para tus finanzas',
    }),
  ],
};

// ── Momentos pelos DADOS do usuário (calculados no servidor) ─────────────────

function brl(v) {
  const n = Math.round((Number(v) || 0) * 100) / 100;
  const [i, c] = Math.abs(n).toFixed(2).split('.');
  return `R$ ${i.replace(/\B(?=(\d{3})+(?!\d))/g, '.')},${c}`;
}

/** Valor para a FRASE do chat («gastei 300,50 de dízimo hoje»). */
function valorFrase(v) {
  const n = Math.round((Number(v) || 0) * 100) / 100;
  return Number.isInteger(n) ? String(n) : n.toFixed(2).replace('.', ',');
}

/** Título curto do usuário (sem e-mail nem números longos). */
function limparTitulo(s, max = 40) {
  return String(s || '')
    .replace(/\S+@\S+/g, '')
    .replace(/\d[\d.\-/ ]{7,}\d/g, '')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, max);
}

function tri(pt, en, es) {
  return { pt, en, es };
}

function fmt(s, ...args) {
  return args.reduce((acc, a, i) => acc.split(`{${i}}`).join(String(a)), s);
}

/**
 * Contexto lido do banco (`raio_inteligente.lerContexto`):
 *   rendasHoje:   [{ descricao, valor }]      receitas fixas que caem HOJE
 *   fazDizimo:    bool                         lançou «Dízimo» nos últimos 120 dias
 *   contasHojeAmanha: n                        despesas pendentes p/ hoje ou amanhã
 *   semana52:     { titulo, semana, valor } | null   depósito da semana em aberto
 *   metasAtrasadas: [titulo]                   objetivo ativo com prazo vencido
 *   cursos:       [titulo]                     curso aberto nos últimos 30 dias e não terminado
 * Devolve momentos já do dia (todos os dias da semana; só a faixa de horas).
 */
function momentosDoUsuario(ctx) {
  const c = ctx || {};
  const out = [];
  const renda = (c.rendasHoje || [])[0];
  if (renda && renda.valor > 0) {
    const nome = limparTitulo(renda.descricao, 30) || 'Receita';
    out.push({
      chave: 'salario', emoji: '💰', exige: 'todos', dias: TODOS_OS_DIAS, deHora: 6, ateHora: 22,
      rotulo: tri(fmt('Receber «{0}» ({1})', nome, brl(renda.valor)), fmt('Receive «{0}» ({1})', nome, brl(renda.valor)), fmt('Recibir «{0}» ({1})', nome, brl(renda.valor))),
      frase: 'valores a receber',
      motivo: tri('Hoje é o dia dessa receita — já caiu? Confirme o recebimento', "Today is this income's day — did it arrive? Confirm it", 'Hoy es el día de este ingreso — ¿ya entró? Confírmalo'),
    });
    if (c.fazDizimo) {
      const dizimo = Math.round(renda.valor * 10) / 100;
      out.push({
        chave: 'dizimo', emoji: '🙏', exige: 'todos', dias: TODOS_OS_DIAS, deHora: 6, ateHora: 22,
        rotulo: tri(fmt('Separar o dízimo ({0})', brl(dizimo)), fmt('Set aside the tithe ({0})', brl(dizimo)), fmt('Separar el diezmo ({0})', brl(dizimo))),
        frase: `gastei ${valorFrase(dizimo)} de dízimo hoje`,
        motivo: tri(
          fmt('10% de «{0}» — «Honra ao Senhor com os teus bens» (Pv 3:9)', nome),
          fmt('10% of «{0}» — «Honor the Lord with your wealth» (Prov 3:9)', nome),
          fmt('10% de «{0}» — «Honra al Señor con tus bienes» (Pr 3:9)', nome),
        ),
      });
    }
  }
  const n = Number(c.contasHojeAmanha) || 0;
  if (n > 0) {
    out.push({
      ...sug('contas'), dias: TODOS_OS_DIAS, deHora: 6, ateHora: 11,
      motivo: tri(
        fmt('Bom dia! {0} conta(s) vencem hoje ou amanhã', n),
        fmt('Good morning! {0} bill(s) due today or tomorrow', n),
        fmt('¡Buenos días! {0} cuenta(s) vencen hoy o mañana', n),
      ),
    });
  }
  const s52 = c.semana52;
  if (s52 && s52.valor > 0) {
    const titulo = limparTitulo(s52.titulo, 30) || '52 semanas';
    out.push({
      chave: 'semana52', emoji: '🐷', exige: 'todos', dias: TODOS_OS_DIAS, deHora: 7, ateHora: 21,
      rotulo: tri(fmt('Semana {0}: guardar {1}', s52.semana, brl(s52.valor)), fmt('Week {0}: save {1}', s52.semana, brl(s52.valor)), fmt('Semana {0}: ahorrar {1}', s52.semana, brl(s52.valor))),
      frase: `depositar ${valorFrase(s52.valor)} na meta ${titulo}`,
      motivo: tri(
        fmt('Projeto 52 semanas «{0}» — o depósito desta semana ainda está em aberto', titulo),
        fmt('52-week project «{0}» — this week\'s deposit is still open', titulo),
        fmt('Proyecto 52 semanas «{0}» — el depósito de esta semana sigue pendiente', titulo),
      ),
    });
  }
  const atrasada = (c.metasAtrasadas || [])[0];
  if (atrasada) {
    const titulo = limparTitulo(atrasada, 30);
    out.push({
      ...sug('objetivos'), chave: 'meta_atrasada', dias: TODOS_OS_DIAS, deHora: 7, ateHora: 21,
      motivo: tri(
        fmt('O objetivo «{0}» passou do prazo — vamos rever?', titulo),
        fmt('The goal «{0}» is past its deadline — shall we review it?', titulo),
        fmt('El objetivo «{0}» pasó del plazo — ¿lo revisamos?', titulo),
      ),
    });
  }
  const curso = (c.cursos || [])[0];
  if (curso) {
    const titulo = limparTitulo(curso, 40);
    out.push({
      chave: 'curso', emoji: '🎓', exige: 'todos', dias: TODOS_OS_DIAS, deHora: 6, ateHora: 23, modulo: 'cursos',
      rotulo: tri(fmt('Continuar «{0}»', titulo), fmt('Continue «{0}»', titulo), fmt('Continuar «{0}»', titulo)),
      frase: 'cursos',
      motivo: tri('Curso em andamento — continue de onde parou', 'Course in progress — pick up where you left off', 'Curso en curso — sigue donde lo dejaste'),
    });
  }
  return out;
}

function rotuloDoAssunto(chave) {
  const a = ASSUNTOS[chave];
  return a ? { emoji: a.emoji, rotulo: a.rotulo } : null;
}

/** Assunto conhecido? (o servidor só aprende chaves desta lista + categoria/fornecedor). */
function assuntoConhecido(chave) {
  return Object.prototype.hasOwnProperty.call(ASSUNTOS, chave);
}

module.exports = {
  caminhoPerfil,
  FUSO,
  ASSUNTOS,
  CARGO,
  MOMENTOS,
  grupoDoCargo,
  momentosDoUsuario,
  rotuloDoAssunto,
  assuntoConhecido,
  _projeto: { brl, valorFrase, limparTitulo },
};
