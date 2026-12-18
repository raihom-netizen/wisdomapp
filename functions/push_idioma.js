/**
 * 🔔 Push no idioma do app (dono, 17/12/2026: «além do push também em inglês,
 * espanhol e também o widget»).
 *
 * Os modelos das notificações continuam em português; aqui, na SAÍDA, só os
 * PEDAÇOS FIXOS dos modelos (rótulos, avisos, «Toque para…», antecedência,
 * saudação, plano) são trocados pelo idioma de `users/{uid}.idioma`.
 * O que é dado do usuário (título do compromisso, valor, cliente, local) passa
 * intacto — nada vai para IA. Sem tradução conhecida → fica em português.
 */
'use strict';

// [regex, inglês, espanhol] — do mais específico para o mais geral.
const R = (re, en, es) => [re, en, es];
const REGRAS = [
  // Antecedência / tempo
  R(/\b1 dia antes\b/g, '1 day before', '1 día antes'),
  R(/\b(\d+) dias antes\b/g, '$1 days before', '$1 días antes'),
  R(/\b1 hora antes\b/g, '1 hour before', '1 hora antes'),
  R(/\b(\d+) horas antes\b/g, '$1 hours before', '$1 horas antes'),
  R(/\b1 minuto antes\b/g, '1 minute before', '1 minuto antes'),
  R(/\b(\d+) minutos antes\b/g, '$1 minutes before', '$1 minutos antes'),
  R(/\bem 1 hora\b/g, 'in 1 hour', 'en 1 hora'),
  R(/\bem (\d+) horas\b/g, 'in $1 hours', 'en $1 horas'),
  R(/\bem 1 minuto\b/g, 'in 1 minute', 'en 1 minuto'),
  R(/\bem (\d+) minutos\b/g, 'in $1 minutes', 'en $1 minutos'),
  R(/^Lembrete\b/gm, 'Reminder', 'Recordatorio'),
  R(/⏰ Agora:/g, '⏰ Now:', '⏰ Ahora:'),
  R(/Está na hora \(/g, "It's time (", 'Es la hora ('),

  // Saudação
  R(/^Olá, /gm, 'Hello, ', 'Hola, '),
  R(/^Olá\b/gm, 'Hello', 'Hola'),

  // Linhas fixas do corpo
  R(/Toque para abrir os detalhes\./g, 'Tap to open the details.', 'Toca para abrir los detalles.'),
  R(/Toque para abrir a agenda\./g, 'Tap to open the calendar.', 'Toca para abrir la agenda.'),
  R(/Toque para ver a escala\./g, 'Tap to see the schedule.', 'Toca para ver el turno.'),
  R(/Toque para abrir o financeiro\./g, 'Tap to open finances.', 'Toca para abrir las finanzas.'),
  R(/Toque em Encerrar quando fizer, ou Adiar\./g, "Tap End when you're done, or Snooze.", 'Toca Finalizar cuando lo hagas, o Posponer.'),
  R(/👤 Cliente: /g, '👤 Client: ', '👤 Cliente: '),
  R(/📂 Nº SEI: /g, '📂 SEI No.: ', '📂 N.º SEI: '),
  R(/🏷️ Nº Ocorrência: /g, '🏷️ Incident No.: ', '🏷️ N.º de incidencia: '),
  R(/📍 PRESENCIAL\b/g, '📍 IN PERSON', '📍 PRESENCIAL'),
  R(/📍 ON LINE\b/g, '📍 ONLINE', '📍 EN LÍNEA'),
  R(/Endereço não informado/g, 'Address not provided', 'Dirección no indicada'),
  R(/\bVence hoje\b/g, 'Due today', 'Vence hoy'),
  R(/\bVence amanhã\b/g, 'Due tomorrow', 'Vence mañana'),
  R(/\bVence em\b/g, 'Due on', 'Vence el'),
  R(/\bConta a pagar\b/g, 'Bill to pay', 'Cuenta por pagar'),
  R(/\bConta a receber\b/g, 'Amount to receive', 'Cuenta por cobrar'),
  R(/\bSem categoria\b/g, 'No category', 'Sin categoría'),
  R(/Mensagem do Raio/g, 'Message from Raio', 'Mensaje de Raio'),

  // Tipo no título/subtítulo: «1 hora antes — Compromisso: …», «Escala · 1 hora antes»
  R(/— Audiência(?=:| ·|$)/gm, '— Hearing', '— Audiencia'),
  R(/— Compromisso(?=:| ·|$)/gm, '— Appointment', '— Compromiso'),
  R(/— Escala(?=:| ·|$)/gm, '— Shift', '— Turno'),
  R(/— Financeiro(?=:| ·|$)/gm, '— Finances', '— Finanzas'),
  R(/— Agenda(?=:| ·|$)/gm, '— Calendar', '— Agenda'),
  R(/^Audiência(?= ·)/gm, 'Hearing', 'Audiencia'),
  R(/^Compromisso(?= ·)/gm, 'Appointment', 'Compromiso'),
  R(/^Escala(?= ·)/gm, 'Shift', 'Turno'),
  R(/^Financeiro(?= ·)/gm, 'Finances', 'Finanzas'),
  R(/^Agenda(?= ·)/gm, 'Calendar', 'Agenda'),
  R(/^Hoje\b/gm, 'Today', 'Hoy'),
  R(/^Amanhã\b/gm, 'Tomorrow', 'Mañana'),

  // Plano PRO / alertas antigos
  R(/Parabéns! Você agora é Premium PRO/g, 'Congratulations! You are now Premium PRO', '¡Felicidades! Ahora eres Premium PRO'),
  R(/Suas finanças estão no piloto automático\. Aproveite Open Finance e automação/g,
    'Your finances are on autopilot. Enjoy Open Finance and automation',
    'Tus finanzas están en piloto automático. Aprovecha Open Finance y la automatización'),
  R(/^ALERTA: /gm, 'ALERT: ', 'ALERTA: '),
  R(/Você tem: (.+) hoje\. Não esqueça!/g, 'You have: $1 today. Don\'t forget!', 'Tienes: $1 hoy. ¡No lo olvides!'),
  R(/Item\(ns\) na agenda/g, 'Item(s) on the calendar', 'Elemento(s) en la agenda'),

  // Resumo diário
  R(/Sua agenda de amanhã/g, "Tomorrow's calendar", 'Tu agenda de mañana'),
  R(/Amanhã: (\d+) item\(ns\) na agenda/g, 'Tomorrow: $1 item(s) on the calendar', 'Mañana: $1 elemento(s) en la agenda'),
  R(/(\d+) audiência\(s\)/g, '$1 hearing(s)', '$1 audiencia(s)'),
  R(/(\d+) compromisso\(s\)/g, '$1 appointment(s)', '$1 compromiso(s)'),
  R(/(\d+) escala\(s\)/g, '$1 shift(s)', '$1 turno(s)'),
  R(/Audiências \(/g, 'Hearings (', 'Audiencias ('),
  R(/Compromissos \(/g, 'Appointments (', 'Compromisos ('),
  R(/Escalas \(/g, 'Shifts (', 'Turnos ('),

  // Plano / licença
  R(/🚨 Seu plano vence HOJE/g, '🚨 Your plan expires TODAY', '🚨 Tu plan vence HOY'),
  R(/⚠️ Seu plano vence amanhã/g, '⚠️ Your plan expires tomorrow', '⚠️ Tu plan vence mañana'),
  R(/Seu plano vence AMANHÃ/g, 'Your plan expires TOMORROW', 'Tu plan vence MAÑANA'),
  R(/Seu plano vence HOJE/g, 'Your plan expires TODAY', 'Tu plan vence HOY'),
  R(/Seu plano vence em 7 dias/g, 'Your plan expires in 7 days', 'Tu plan vence en 7 días'),
  R(/⏳ Plano vence em/g, '⏳ Plan expires in', '⏳ El plan vence en'),
  R(/Plano vence em 7 dias/g, 'Plan expires in 7 days', 'El plan vence en 7 días'),
  R(/Seu plano vence em/g, 'Your plan expires in', 'Tu plan vence en'),
  R(/❌ Seu plano venceu/g, '❌ Your plan has expired', '❌ Tu plan ha vencido'),
  R(/Seu plano venceu/g, 'Your plan has expired', 'Tu plan ha vencido'),
  R(/🔒 Acesso bloqueado/g, '🔒 Access blocked', '🔒 Acceso bloqueado'),
  R(/🔒 Sistema bloqueado/g, '🔒 System blocked', '🔒 Sistema bloqueado'),
  R(/Seu acesso foi bloqueado/g, 'Your access has been blocked', 'Tu acceso ha sido bloqueado'),
  R(/⚠️ Amanhã o WISDOMAPP será bloqueado/g, '⚠️ WISDOMAPP will be blocked tomorrow', '⚠️ Mañana WISDOMAPP será bloqueado'),
  R(/Último dia antes do bloqueio/g, 'Last day before the block', 'Último día antes del bloqueo'),
  R(/Hoje é o último dia da carência\. Renove agora —/g, 'Today is the last day of the grace period. Renew now —', 'Hoy es el último día del período de gracia. Renueva ahora —'),
  R(/A carência terminou\. Renove agora para liberar o WISDOMAPP —/g, 'The grace period is over. Renew now to unlock WISDOMAPP —', 'El período de gracia terminó. Renueva ahora para liberar WISDOMAPP —'),
  R(/Renove agora para não perder o acesso —/g, 'Renew now so you don\'t lose access —', 'Renueva ahora para no perder el acceso —'),
  R(/dias o WISDOMAPP será bloqueado\. Renove agora para não perder o acesso\./g, 'days WISDOMAPP will be blocked. Renew now so you don\'t lose access.', 'días WISDOMAPP será bloqueado. Renueva ahora para no perder el acceso.'),
  R(/Venceu — bloqueio amanhã/g, 'Expired — blocked tomorrow', 'Vencido — bloqueo mañana'),
  R(/Venceu — bloqueio em/g, 'Expired — blocked in', 'Vencido — bloqueo en'),
  R(/Vence HOJE/g, 'Expires TODAY', 'Vence HOY'),
  R(/Vence em 7 dias/g, 'Expires in 7 days', 'Vence en 7 días'),
  R(/\. Renove agora —/g, '. Renew now —', '. Renueva ahora —'),
  R(/\. Renove pelo app —/g, '. Renew in the app —', '. Renueva en la app —'),
  R(/Ver planos e pagar/g, 'See plans and pay', 'Ver planes y pagar'),
  R(/PIX ou cartão em até 6x/g, 'PIX or card in up to 6 installments', 'PIX o tarjeta en hasta 6 cuotas'),
  R(/Período de teste/g, 'Trial period', 'Período de prueba'),
  R(/\bSeu plano\b/g, 'Your plan', 'Tu plan'),
  R(/\bdias\b(?= *$)/gm, 'days', 'días'),
];

function normalizar(v) {
  const i = String(v || '').slice(0, 2).toLowerCase();
  return i === 'en' || i === 'es' ? i : 'pt';
}

/** Troca os pedaços fixos de UM texto de push. */
function traduzirTextoPush(texto, idioma) {
  const alvo = normalizar(idioma);
  if (alvo === 'pt' || typeof texto !== 'string' || !texto) return texto;
  const k = alvo === 'en' ? 1 : 2;
  let s = texto;
  for (const r of REGRAS) s = s.replace(r[0], r[k]);
  return s;
}

/**
 * Devolve { title, body, subtitle? } no idioma; aceita o objeto do push
 * (campos ausentes ficam ausentes).
 */
function pushNoIdioma(p, idioma) {
  if (!p || normalizar(idioma) === 'pt') return p;
  const out = { ...p };
  for (const c of ['title', 'body', 'subtitle']) {
    if (typeof out[c] === 'string') out[c] = traduzirTextoPush(out[c], idioma);
  }
  return out;
}

/** Idioma gravado pelo app no perfil (`users/{uid}.idioma`). */
function idiomaDoPerfil(userData) {
  return normalizar(userData && userData.idioma);
}

module.exports = { traduzirTextoPush, pushNoIdioma, idiomaDoPerfil, normalizar, _REGRAS: REGRAS };
