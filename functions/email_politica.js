/**
 * Política ÚNICA de e-mail do WISDOMAPP (regra do dono, 14/12/2026, vale para
 * todos os projetos): e-mail ao usuário SÓ sobre a NOSSA LICENÇA (plano
 * vencendo/vencido, pagamento, renovação, teste acabando) e sobre a SEGURANÇA
 * da conta (verificação, redefinir senha, conta já existe) — mesmo que o
 * usuário tenha ligado «notificação por e-mail». Todo o resto (agenda,
 * financeiro, banco, resumos, erros, promoções) vai só por push, sino e Raio.
 *
 * O filtro fica no ponto central (`sendEmailHtml` em index.js): todo envio diz
 * o TIPO; tipo fora da lista de permitidos — ou sem tipo — NÃO sai.
 */

"use strict";

/** Tipos que podem sair por e-mail. Qualquer outro é bloqueado. */
const TIPOS_PERMITIDOS = Object.freeze(new Set([
  "licenca", // plano vencendo/vencido, pagamento, renovação, teste acabando
  "seguranca", // verificação de e-mail, redefinir senha, conta já existe
  "admin", // aviso interno para o DONO (não vai para usuário)
  "teste_config", // «Enviar teste» da configuração de e-mail, para o próprio e-mail de quem pediu
]));

/** Tipos conhecidos que NÃO saem por e-mail (só push/sino/Raio). */
const TIPOS_BLOQUEADOS = Object.freeze(new Set([
  "agenda", // lembretes de compromisso/audiência/escala
  "resumo", // resumo diário da agenda
  "promocao", // e-mail em massa de promoção/site
  "financeiro",
  "banco",
  "erro",
]));

/** O e-mail do [tipo] pode sair? Sem tipo = não. */
function emailPermitido(tipo) {
  const t = String(tipo || "").trim().toLowerCase();
  return TIPOS_PERMITIDOS.has(t);
}

const MSG_BLOQUEADO =
  "E-mail não enviado: pela regra do app, e-mail só sai para licença (plano, pagamento, renovação) e segurança da conta. Este aviso vai por push, sino e Raio.";

module.exports = {
  TIPOS_PERMITIDOS,
  TIPOS_BLOQUEADOS,
  emailPermitido,
  MSG_BLOQUEADO,
};
