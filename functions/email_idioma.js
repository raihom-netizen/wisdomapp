/**
 * ✉️ E-mail no idioma do destinatário (dono, 18/12/2026: «push, e-mail, tudo
 * nos três idiomas»).
 *
 * Os modelos de e-mail (lembretes da agenda, aviso de renovação do plano,
 * confirmação de e-mail) continuam escritos em português; aqui, na SAÍDA, só
 * os PEDAÇOS FIXOS são trocados pelo idioma de `users/{uid}.idioma` (gravado
 * pelo app em `idioma_perfil_sync.dart`). Dado do usuário (título do
 * compromisso, nome, valor, local) passa intacto — nada vai para IA.
 * Sem idioma ou sem tradução conhecida → fica em português (pt-BR).
 */
'use strict';

const pushIdioma = require('./push_idioma');

// [regex, inglês, espanhol] — do mais específico para o mais geral. Aplicado
// ANTES das regras do push (que valem também para o e-mail).
const R = (re, en, es) => [re, en, es];
const REGRAS_EMAIL = [
  // Base de todos os e-mails
  R(/<html lang="pt-BR">/g, '<html lang="en">', '<html lang="es">'),
  R(/Sabedoria financeira baseada nos princípios bíblicos/g,
    'Financial wisdom based on biblical principles',
    'Sabiduría financiera basada en principios bíblicos'),
  R(/Equipe Wisdom APP/g, 'Wisdom APP Team', 'Equipo Wisdom APP'),
  R(/Equipe WISDOMAPP/g, 'WISDOMAPP Team', 'Equipo WISDOMAPP'),
  R(/Raihom Barbosa — Desenvolvedor/g, 'Raihom Barbosa — Developer', 'Raihom Barbosa — Desarrollador'),
  R(/Este é um e-mail automático do WISDOMAPP\./g,
    'This is an automatic e-mail from WISDOMAPP.',
    'Este es un correo automático de WISDOMAPP.'),
  R(/Por favor, não responda a esta mensagem\./g,
    'Please do not reply to this message.',
    'Por favor, no respondas a este mensaje.'),
  R(/© WISDOMAPP — Gestão financeira, escalas e metas\./g,
    '© WISDOMAPP — Financial management, schedules and goals.',
    '© WISDOMAPP — Gestión financiera, turnos y metas.'),

  // Confirmação de e-mail (boas-vindas)
  R(/Bem-vindo\(a\) ao WISDOMAPP — Confirme seu e-mail/g,
    'Welcome to WISDOMAPP — Confirm your e-mail',
    'Bienvenido(a) a WISDOMAPP — Confirma tu correo'),
  R(/Bem-vindo ao WISDOMAPP/g, 'Welcome to WISDOMAPP', 'Bienvenido a WISDOMAPP'),
  R(/BEM-VINDO\(A\)!/g, 'WELCOME!', '¡BIENVENIDO(A)!'),
  R(/Seja muito bem-vindo\(a\) ao /g, 'A warm welcome to ', 'Te damos la bienvenida a '),
  R(/ — o sistema que vai transformar a forma como você organiza suas finanças, objetivos, agenda e estudos!/g,
    ' — the system that will transform the way you organize your finances, goals, calendar and studies!',
    ' — el sistema que va a transformar la forma en que organizas tus finanzas, objetivos, agenda y estudios.'),
  R(/Para garantir a segurança da sua conta, precisamos que confirme seu e-mail\./g,
    'To keep your account secure, please confirm your e-mail.',
    'Para garantizar la seguridad de tu cuenta, necesitamos que confirmes tu correo.'),
  R(/Abra sua caixa de entrada/g, 'Open your inbox', 'Abre tu bandeja de entrada'),
  R(/Clique no botão <strong>"CONFIRMAR MEU E-MAIL"<\/strong>/g,
    'Click the <strong>"CONFIRM MY E-MAIL"</strong> button',
    'Haz clic en el botón <strong>"CONFIRMAR MI CORREO"</strong>'),
  R(/Volte ao app — atualizamos automaticamente/g,
    'Go back to the app — it updates automatically',
    'Vuelve a la app — se actualiza automáticamente'),
  R(/CONFIRMAR MEU E-MAIL/g, 'CONFIRM MY E-MAIL', 'CONFIRMAR MI CORREO'),
  R(/Este link é válido por 24 horas\./g, 'This link is valid for 24 hours.', 'Este enlace es válido por 24 horas.'),
  R(/Se o botão não funcionar, copie e cole este link no navegador:/g,
    "If the button doesn't work, copy and paste this link into your browser:",
    'Si el botón no funciona, copia y pega este enlace en el navegador:'),
  R(/O que você pode fazer:/g, 'What you can do:', 'Lo que puedes hacer:'),
  R(/Gerenciar finanças com relatórios inteligentes/g,
    'Manage your finances with smart reports', 'Gestionar tus finanzas con informes inteligentes'),
  R(/Definir e acompanhar objetivos financeiros/g,
    'Set and track financial goals', 'Definir y seguir objetivos financieros'),
  R(/Organizar agenda, escalas e compromissos/g,
    'Organize your calendar, shifts and appointments', 'Organizar agenda, turnos y compromisos'),
  R(/Estudar com cursos e conteúdos exclusivos/g,
    'Study with exclusive courses and content', 'Estudiar con cursos y contenidos exclusivos'),
  R(/Se você não criou esta conta, pode ignorar este e-mail com segurança\. Nenhuma ação é necessária\./g,
    "If you didn't create this account, you can safely ignore this e-mail. No action is needed.",
    'Si no creaste esta cuenta, puedes ignorar este correo con seguridad. No es necesario hacer nada.'),
  R(/>Olá, ([^<!]*)!</g, '>Hello, $1!<', '>¡Hola, $1!<'),
  R(/>Olá, /g, '>Hello, ', '>Hola, '),
  R(/>Olá(?=[ <])/g, '>Hello', '>Hola'),

  // Lembretes da agenda / financeiro
  R(/ABRIR AGENDA/g, 'OPEN CALENDAR', 'ABRIR AGENDA'),
  R(/ABRIR AUDIÊNCIA/g, 'OPEN HEARING', 'ABRIR AUDIENCIA'),
  R(/ABRIR ESCALA/g, 'OPEN SHIFT', 'ABRIR TURNO'),
  R(/ABRIR FINANCEIRO/g, 'OPEN FINANCES', 'ABRIR FINANZAS'),
  R(/ACESSAR SALA \(ON LINE\)/g, 'JOIN ROOM (ONLINE)', 'ENTRAR EN LA SALA (EN LÍNEA)'),
  R(/Seu resumo para /g, 'Your summary for ', 'Tu resumen para '),
  R(/Lembrete da sua agenda\./g, 'Reminder from your calendar.', 'Recordatorio de tu agenda.'),
  R(/WISDOMAPP — Lembrete/g, 'WISDOMAPP — Reminder', 'WISDOMAPP — Recordatorio'),
  R(/📅 Data: /g, '📅 Date: ', '📅 Fecha: '),
  R(/🕒 Horário: /g, '🕒 Time: ', '🕒 Hora: '),
  R(/📅 Vencimento: /g, '📅 Due date: ', '📅 Vencimiento: '),
  R(/📍 Endereço: /g, '📍 Address: ', '📍 Dirección: '),
  R(/🔗 Link da sala: /g, '🔗 Room link: ', '🔗 Enlace de la sala: '),
  R(/💰 Valor: /g, '💰 Amount: ', '💰 Valor: '),
  R(/💵 Valor: /g, '💵 Amount: ', '💵 Valor: '),
  R(/>PRESENCIAL</g, '>IN PERSON<', '>PRESENCIAL<'),
  R(/>ON LINE</g, '>ONLINE<', '>EN LÍNEA<'),
  R(/⚖️ <strong>Audiência<\/strong>/g, '⚖️ <strong>Hearing</strong>', '⚖️ <strong>Audiencia</strong>'),
  R(/>Equipe WISDOMAPP</g, '>WISDOMAPP Team<', '>Equipo WISDOMAPP<'),

  // Aviso de renovação do plano
  R(/💰 Valor do plano/g, '💰 Plan price', '💰 Precio del plan'),
  R(/\/mês\b/g, '/month', '/mes'),
  R(/\/ano\b/g, '/year', '/año'),
  R(/Seu plano <b>([^<]*)<\/b> vence em <b>(\d+) dias<\/b>, no dia <b>([^<]*)<\/b>\./g,
    'Your <b>$1</b> plan expires in <b>$2 days</b>, on <b>$3</b>.',
    'Tu plan <b>$1</b> vence en <b>$2 días</b>, el día <b>$3</b>.'),
  R(/Seu plano <b>([^<]*)<\/b> vence <b>amanhã<\/b> \(([^)]*)\)\./g,
    'Your <b>$1</b> plan expires <b>tomorrow</b> ($2).',
    'Tu plan <b>$1</b> vence <b>mañana</b> ($2).'),
  R(/Seu plano <b>([^<]*)<\/b> vence <b>hoje<\/b> \(([^)]*)\)\./g,
    'Your <b>$1</b> plan expires <b>today</b> ($2).',
    'Tu plan <b>$1</b> vence <b>hoy</b> ($2).'),
  R(/Seu plano venceu\. Em <b>(\d+) dias<\/b> o sistema será bloqueado\. Renove agora para não perder o acesso\./g,
    'Your plan has expired. In <b>$1 days</b> the system will be blocked. Renew now so you don\'t lose access.',
    'Tu plan ha vencido. En <b>$1 días</b> el sistema será bloqueado. Renueva ahora para no perder el acceso.'),
  R(/Hoje é o <b>último dia<\/b> da carência\. <b>Amanhã<\/b> o sistema será bloqueado\. Renove agora para não perder o acesso\./g,
    'Today is the <b>last day</b> of the grace period. <b>Tomorrow</b> the system will be blocked. Renew now so you don\'t lose access.',
    'Hoy es el <b>último día</b> del período de gracia. <b>Mañana</b> el sistema será bloqueado. Renueva ahora para no perder el acceso.'),
  R(/Seu plano venceu e a carência de 3 dias terminou, por isso o acesso foi <b>bloqueado<\/b>\. Renove agora para liberar tudo de novo — a liberação é na hora\./g,
    'Your plan expired and the 3-day grace period ended, so access was <b>blocked</b>. Renew now to unlock everything again — it is released instantly.',
    'Tu plan venció y el período de gracia de 3 días terminó, por eso el acceso fue <b>bloqueado</b>. Renueva ahora para liberar todo de nuevo — la liberación es inmediata.'),
  R(/Venceu — bloqueio em (\d+) dias/g, 'Expired — blocked in $1 days', 'Vencido — bloqueo en $1 días'),
  R(/Vence em (\d+) dias/g, 'Expires in $1 days', 'Vence en $1 días'),
  R(/Vence amanhã/g, 'Expires tomorrow', 'Vence mañana'),
  R(/>(?:🔒 )?Bloqueado</g, '>Blocked<', '>Bloqueado<'),
  R(/Seu plano vence em (\d+) dias/g, 'Your plan expires in $1 days', 'Tu plan vence en $1 días'),
  R(/Seu plano vence AMANHÃ/g, 'Your plan expires TOMORROW', 'Tu plan vence MAÑANA'),
];

/** Troca os pedaços fixos de UM texto (assunto ou HTML) de e-mail. */
function traduzirTextoEmail(texto, idioma) {
  const alvo = pushIdioma.normalizar(idioma);
  if (alvo === 'pt' || typeof texto !== 'string' || !texto) return texto;
  const k = alvo === 'en' ? 1 : 2;
  let s = texto;
  for (const r of REGRAS_EMAIL) s = s.replace(r[0], r[k]);
  return pushIdioma.traduzirTextoPush(s, alvo);
}

/** { subject, html } no idioma (pt → devolve igual). */
function emailNoIdioma(subject, html, idioma) {
  return {
    subject: traduzirTextoEmail(subject, idioma),
    html: traduzirTextoEmail(html, idioma),
  };
}

module.exports = { emailNoIdioma, traduzirTextoEmail, _REGRAS_EMAIL: REGRAS_EMAIL };
