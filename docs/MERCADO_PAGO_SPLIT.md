# Divisão automática das assinaturas no Mercado Pago (50/50 líquido)

Feito em 29/11/2026. Código: `functions/mp_split_oauth.js` (+ ganchos em `functions/index.js`)
e o cartão «Divisão automática 50/50» na aba **Mercado Pago** do Painel Admin
(`lib/widgets/admin/admin_mp_split_card.dart`).

## Como funciona (regra oficial do Mercado Pago)

Documentação: [Integrar marketplace](https://www.mercadopago.com.br/developers/pt/docs/split-payments/integration-configuration/integrate-marketplace),
[OAuth](https://www.mercadopago.com.br/developers/pt/docs/security/oauth/creation),
[Renovar token](https://www.mercadopago.com.br/developers/pt/docs/security/oauth/renewal).

- A aplicação de **Raihom** (dono) é o *marketplace*. **Johnathan Tarley** (sócio) é o *vendedor*.
- O sócio autoriza uma vez a aplicação do dono (OAuth). O servidor guarda o token dele
  **só no servidor** (`secure_config/mercado_pago_partner_oauth`).
- Cada pagamento (cartão e PIX) é criado com o token do sócio, e a parte do dono vai em
  `marketplace_fee` (cartão) ou `application_fee` (PIX).
- A tarifa do Mercado Pago sai **do vendedor** (o sócio). Por isso a parte do dono é calculada assim:
  `parte do dono = (bruto − tarifa estimada) × 50%`. Os dois ficam com o mesmo **líquido**.
- Exemplo com PIX de R$ 49,90 (tarifa 0,99% = R$ 0,49): o líquido é R$ 49,41. Raihom recebe
  R$ 24,71 e Tarley recebe R$ 24,70.
- A tarifa usada na hora de cobrar é uma **estimativa** (os percentuais são editáveis no painel).
  A tarifa **real** vem do Mercado Pago (`fee_details`) e aparece no «Resumo por pagamento».
  Se a estimativa errar, a diferença aparece como **acerto**.
- Se o sócio **não** estiver conectado, se o token falhar ou se o MP recusar a cobrança dividida,
  o cliente paga normalmente e o valor cai **só na conta do Raihom**. Fica um alerta no painel,
  e o valor devido ao sócio entra no resumo como acerto. Nenhum cliente fica sem conseguir pagar.

## Passo a passo do DONO (uma vez)

1. **Cadastrar a Redirect URL** na aplicação do WISDOMAPP:
   - Entre em <https://www.mercadopago.com.br/developers/panel/app> com a conta do **Raihom**.
   - Abra a aplicação do WISDOMAPP (Client ID `941346310248415`). Vá em **Editar** ou
     **Configurações**, no campo **URLs de redirecionamento**.
   - Cole exatamente este endereço (o painel tem um botão para copiar):
     `https://us-central1-wisdomapp-b9e98.cloudfunctions.net/mpPartnerOAuthCallback`
     O endereço não leva barra no final nem parâmetros.
   - Se a aplicação mostrar a opção **PKCE**, deixe-a **desligada**.
   - Se mostrar **escopos/permissões**, marque `offline_access` (é o que permite renovar o
     token sozinho), além de `read` e `write`.
   - Salve.
2. **Conferir as credenciais do dono** no Painel Admin › Mercado Pago › cartão do Raihom:
   o **Client ID** e o **Client Secret** precisam estar preenchidos. Esses dados ficam no
   painel do MP, em *Credenciais de produção*.
3. **Publicar** as functions (fica com o dono: `firebase deploy --only functions`). As functions
   novas são `ctMpPartnerOAuthLink`, `mpPartnerOAuthCallback`, `ctMpPartnerDisconnect`,
   `ctMpSplitSaveConfig`, `ctMpSplitStatus` e `mpPartnerOAuthRefreshScheduled`.
4. **Gerar o link do Tarley**: Painel Admin › Mercado Pago › «Divisão automática 50/50» ›
   **Gerar link de autorização do Tarley**. Depois use **WhatsApp**, **Copiar** ou **Compartilhar**.
   - O link vale 7 dias e só pode ser usado uma vez. Se precisar, gere outro (o anterior deixa de valer).
5. **O Tarley** abre o link logado na conta Mercado Pago **dele** e toca em **Permitir**.
   Aparece a mensagem «Conta conectada!».
   - Se ele abrir num navegador logado na conta do Raihom, o sistema **recusa**
     («Conta errada»). Nesse caso ele precisa sair do MP nesse navegador e usar um link novo.
   - O Tarley precisa ter uma **chave PIX** cadastrada na conta MP dele. Sem ela, o MP recusa
     o PIX dividido, e o PIX cai na conta do Raihom com um alerta.
6. **Ligar a divisão**: no mesmo cartão, ligue **Dividir automaticamente**, confira «% do líquido
   para Raihom» = 50 e as tarifas estimadas, e toque em **Salvar divisão**.
   - Tarifas padrão: PIX 0,99%; cartão à vista 4,98%; cartão parcelado 4,98%. Esses são os
     percentuais para recebimento na hora. Se a conta do Tarley usa outro prazo de recebimento
     (14 ou 30 dias), ajuste os campos para a tarifa desse prazo.

## Como conferir

- No cartão, o status mostra **Sócio conectado**, o id da conta MP dele e a validade do token.
  O token dura 180 dias e é renovado sozinho, todo dia, quando faltam menos de 20 dias.
- Faça um pagamento de teste (o PIX é o mais simples). No **Resumo por pagamento** deve aparecer
  «Dividido no MP». Quando o MP aprovar o pagamento, a etiqueta muda para «Real», com bruto,
  taxa e o líquido de cada um.
- No app do Mercado Pago: o Tarley vê a venda com o valor dele, e o Raihom vê a entrada da comissão.
- A licença do cliente é liberada como antes: o webhook, a verificação do PIX (`ctCheckMyPayment`)
  e a sincronização de 15 em 15 minutos consultam o pagamento **nas duas contas**.
- **Alertas** (lista vermelha no cartão) avisam quando algo não deu certo: sócio não conectado,
  token que não renovou, MP que recusou a divisão ou conta errada na autorização.

## Desligar ou trocar

- **Desligar a divisão**: desligue «Dividir automaticamente» e salve. Tudo volta a cair na conta do Raihom.
- **Desconectar o sócio**: botão **Desconectar** no cartão. Isso apaga os tokens dele do servidor.
  Ele também pode revogar a autorização no Mercado Pago, em *Segurança › Aplicações conectadas*.
- O bloco antigo «Divisão interna» (valor fixo ou percentual sobre o bruto) **não** divide mais
  nada no MP. Ficou só como referência de valores.

## Segurança

- Tokens, `client_secret` e `refresh_token` ficam só em `secure_config/*`, que as regras negam ao app.
  Eles nunca vão para log, retorno de callable ou relatório.
- As coleções `mp_split_ledger` (resumo) e `mp_split_alerts` não têm regra, por isso o app não as lê.
  O painel lê esses dados pela callable `ctMpSplitStatus`, que só o master pode chamar.
- O link de autorização leva um `state` aleatório. O servidor guarda só o hash dele, com validade
  de 7 dias e uso único.

## Riscos e limites (conhecidos)

- A parte do dono é fixada **antes** de o cliente escolher a forma de pagamento no Checkout Pro.
  O cartão do plano mensal usa a tarifa «à vista» e o anual (6x) usa a «parcelado». Se o cliente
  pagar com outro meio, a diferença aparece como acerto.
- Reembolso: o MP desconta do sócio e do dono na proporção de cada um. Se o sócio não tiver saldo,
  o reembolso total pode falhar (regra do MP para o modelo 1:1).
- Se o MP mudar as tarifas, atualize os percentuais no painel.
