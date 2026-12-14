/**
 * Política ÚNICA de e-mail do WISDOMAPP (dono, 14/12/2026 — ajuste que
 * substitui a regra «só licença»; vale para todos os projetos):
 *
 *  1. A notificação por e-mail vem DESLIGADA por padrão para todos.
 *  2. Se o usuário LIGAR nas configurações, recebe as notificações por e-mail
 *     (agenda, resumo, financeiro, promoções…).
 *  3. SEMPRE recebe, mesmo desligado: a NOSSA licença e pagamento (vencendo,
 *     vencida, pagamento, renovação, teste acabando) e o que ele mesmo pede
 *     (verificação de e-mail, redefinir senha).
 *
 * Preferência: `users/{uid}/settings/notifications.emailNotificacoesAtivo`
 * — só `true` liga. O campo antigo `emailReminderEnabled` NÃO vale mais
 * (vinha `true` do cadastro, sem o usuário escolher).
 *
 * O filtro fica no ponto central (`sendEmailHtml` em index.js): todo envio diz
 * a CATEGORIA e, quando é opcional, se o e-mail do usuário está ligado.
 */

"use strict";

/** Saem SEMPRE (independem da preferência). */
const CATEGORIAS_SEMPRE = Object.freeze(new Set([
  "licenca", // plano vencendo/vencido, pagamento, renovação, teste acabando
  "seguranca", // verificação de e-mail, redefinir senha (pedido do usuário)
  "admin", // aviso interno para o DONO ou teste pedido pelo admin
  "teste_config", // «Enviar teste» da configuração, para o próprio e-mail de quem pediu
]));

/** Saem SÓ se o usuário ligou o e-mail nas configurações. */
const CATEGORIAS_OPCIONAIS = Object.freeze(new Set([
  "agenda", // lembretes de compromisso/audiência/escala
  "resumo", // resumo diário da agenda
  "promocao", // e-mail em massa de promoção/site
  "financeiro",
  "banco",
  "erro",
]));

/** O usuário ligou o e-mail? (doc settings/notifications) Padrão: NÃO. */
function emailLigadoNasPreferencias(notifData) {
  return !!notifData && notifData.emailNotificacoesAtivo === true;
}

/**
 * O e-mail da [categoria] pode sair?
 * - categoria «sempre»: sim;
 * - categoria opcional: só com `emailAtivo === true`;
 * - sem categoria ou desconhecida: não.
 */
function emailPermitido(categoria, { emailAtivo = false } = {}) {
  const c = String(categoria || "").trim().toLowerCase();
  if (CATEGORIAS_SEMPRE.has(c)) return true;
  if (CATEGORIAS_OPCIONAIS.has(c)) return emailAtivo === true;
  return false;
}

const MSG_BLOQUEADO =
  "E-mail não enviado: as notificações por e-mail estão desligadas nas configurações deste usuário.";

module.exports = {
  CATEGORIAS_SEMPRE,
  CATEGORIAS_OPCIONAIS,
  emailLigadoNasPreferencias,
  emailPermitido,
  MSG_BLOQUEADO,
};
