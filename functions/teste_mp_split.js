/**
 * Teste offline da divisão do Mercado Pago (mp_split_oauth.js) — Node puro, sem rede.
 *
 *   node teste_mp_split.js
 *
 * Regra: o pagamento é do sócio (vendedor OAuth); a tarifa do MP sai dele;
 * o dono recebe o application_fee. fee ≈ (bruto − tarifa) × 50% → líquido igual.
 */
const assert = require("assert");
const { computeNetSplit, buildLedgerFromPayment } = require("./mp_split_oauth");

const cfg = { enabled: true, ownerNetPercent: 50, feePixPercent: 0.99, feeCardUpfrontPercent: 4.98, feeCardInstallmentsPercent: 4.98 };

// PIX R$ 49,90: tarifa 0,49 → líquido 49,41 → 24,70 / 24,71
const pix = computeNetSplit(49.9, "pix", cfg);
assert.strictEqual(pix.estFee, 0.49);
assert.strictEqual(pix.netEst, 49.41);
assert.ok(Math.abs(pix.ownerNetEst - pix.partnerNetEst) <= 0.0101, "PIX meio a meio");
assert.strictEqual(+(pix.ownerNetEst + pix.partnerNetEst).toFixed(2), pix.netEst);

// Cartão R$ 478,80 (anual): tarifa 4,98% = 23,84 → líquido 454,96 → 227,48 cada
const card = computeNetSplit(478.8, "card_installments", cfg);
assert.strictEqual(card.estFee, 23.84);
assert.strictEqual(card.marketplaceFee, 227.48);
assert.strictEqual(card.partnerNetEst, 227.48);

// Valor ínfimo nunca deixa o sócio com zero/negativo.
const tiny = computeNetSplit(0.02, "pix", cfg);
assert.ok(tiny.partnerNetEst >= 0 && tiny.marketplaceFee <= tiny.netEst);

// Webhook real: fee_details com a tarifa do MP e a comissão do marketplace.
const real = buildLedgerFromPayment(
  {
    id: 1,
    status: "approved",
    transaction_amount: 49.9,
    metadata: { split_owner_net_percent: 50, split_owner_fee: 24.71 },
    fee_details: [
      { type: "mercadopago_fee", amount: 0.49, fee_payer: "collector" },
      { type: "application_fee", amount: 24.71, fee_payer: "collector" },
    ],
  },
  "partner",
  cfg,
);
assert.strictEqual(real.mpFeeReal, 0.49);
assert.strictEqual(real.ownerNetReal, 24.71);
assert.strictEqual(real.partnerNetReal, 24.7);
assert.ok(Math.abs(real.acertoDonoDeveAoSocio) <= 0.0101);

// Fallback (só conta do dono): o dono fica devendo metade do líquido ao sócio.
const fb = buildLedgerFromPayment(
  {
    id: 2,
    status: "approved",
    transaction_amount: 49.9,
    metadata: { split_fallback: "true", split_owner_net_percent: 50 },
    fee_details: [{ type: "mercadopago_fee", amount: 0.49, fee_payer: "collector" }],
  },
  "owner",
  cfg,
);
assert.strictEqual(fb.ownerNetReal, 49.41);
assert.strictEqual(fb.acertoDonoDeveAoSocio, 24.71);

console.log("teste_mp_split: OK", { pix, card: { fee: card.marketplaceFee, socio: card.partnerNetEst } });
