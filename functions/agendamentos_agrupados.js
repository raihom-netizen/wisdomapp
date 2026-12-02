"use strict";

/**
 * Despachantes: um job do Cloud Scheduler dispara várias tarefas agendadas
 * (redução de custos, 02/12/2026 — mesmo modelo do Controle Total).
 *
 * Cada job do Cloud Scheduler custa ~US$ 0,10/mês (só 3 grátis por conta). As
 * tarefas continuam sendo os mesmos `onSchedule` de sempre: quem roda aqui é o
 * `.run` de cada uma, sem mudar uma linha delas, e só no horário original.
 *
 * Fica FORA: o de cada minuto, o que mexe com dinheiro/Mercado Pago/Pluggy e o
 * que tem memória própria (512 MiB etc.).
 *
 * ⚠️ Deploy: tirar uma função do `exports` NÃO apaga a publicada. Sem
 * `firebase functions:delete <nome> --region us-central1` a antiga segue rodando
 * junto e a tarefa roda em dobro.
 */

const { onSchedule } = require("firebase-functions/v2/scheduler");

const FUSO = "America/Sao_Paulo";

/** { hora, minuto } em Brasília no instante em que o job foi agendado. */
function horarioEmBrasilia(scheduleTime) {
  const d = new Date(scheduleTime);
  const quando = Number.isNaN(d.getTime()) ? new Date() : d;
  const partes = new Intl.DateTimeFormat("en-GB", {
    timeZone: FUSO,
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).formatToParts(quando);
  const pega = (t) => parseInt((partes.find((p) => p.type === t) || {}).value, 10);
  return { hora: pega("hour"), minuto: pega("minute") };
}

/**
 * Tarefa entra nesta execução? `horas` (lista) e `minutos` (lista) são opcionais;
 * sem eles, roda em toda execução.
 */
function tarefaNoHorario(t, { hora, minuto }) {
  if (t.horas && !t.horas.includes(hora)) return false;
  if (t.minutos && !t.minutos.includes(minuto)) return false;
  return true;
}

/**
 * Roda em paralelo as tarefas deste horário, como quando cada uma tinha o seu job.
 * A falha de uma não impede as outras; no fim o job é marcado como falho, para
 * o erro continuar aparecendo nos logs do Scheduler.
 */
async function rodarTarefasDoHorario(tarefas, event, horario) {
  const daVez = tarefas.filter((t) => tarefaNoHorario(t, horario));
  const resultados = await Promise.allSettled(
    daVez.map(async (t) => {
      const inicio = Date.now();
      try {
        await t.funcao.run(event);
        console.log(`[despachante] ${t.nome} ok em ${Date.now() - inicio} ms`);
      } catch (e) {
        console.error(`[despachante] ${t.nome} falhou:`, (e && e.message) || e);
        throw e;
      }
    }),
  );
  const falhas = daVez.filter((_, i) => resultados[i].status === "rejected").map((t) => t.nome);
  if (falhas.length) throw new Error(`Tarefas com falha: ${falhas.join(", ")}`);
  return daVez.map((t) => t.nome);
}

/**
 * `tarefas`: `[{ nome, funcao, horas?, minutos? }]`.
 * 1 GiB e 540 s porque rodam juntas. Sem novas tentativas automáticas, para
 * quem deu certo não repetir o aviso.
 */
function criarDespachante({ schedule, tarefas }) {
  return onSchedule(
    {
      schedule,
      timeZone: FUSO,
      region: "us-central1",
      memory: "1GiB",
      timeoutSeconds: 540,
      retryCount: 0,
    },
    (event) => rodarTarefasDoHorario(tarefas, event, horarioEmBrasilia(event.scheduleTime)),
  );
}

module.exports = { criarDespachante, horarioEmBrasilia, tarefaNoHorario, rodarTarefasDoHorario };
