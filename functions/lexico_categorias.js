"use strict";

// CÓPIA do Controle Total (functions/telegram_lexico_categorias.js, 29/11/2026)
// para categorizar as despesas que chegam do Open Finance (mp_open_finance.js).
// Ao melhorar o léxico lá, copie para cá.

/**
 * Banco de termos do bot do Telegram: o que faz «gastei 20 no pão», «paguei a
 * luz 150», «botei gasolina 100» e «caiu o salario 2500» virarem despesa ou
 * receita na categoria certa — sem palavra de comando.
 *
 * Pedido do dono (02/10/2026): «todas as possibilidades — mercado, panificadora
 * … nossos usuários usam palavras simples e jeito simples; o sistema tem que
 * interpretar». Por isso aqui entram estabelecimentos, marcas, gírias,
 * abreviações e erros de digitação comuns, tudo SEM acento (o texto passa por
 * `semAcento` antes de casar).
 *
 * Como crescer:
 *   • termo novo de uma categoria que já existe → acrescente na regex dela;
 *   • sem deploy: crie um doc em `telegram_lexico/{id}` no Firestore com
 *     `{ tipo: "expense"|"income", categoria: "Supermercado",
 *        termos: ["bretas", "atacarejo do ze"], ativo: true }` — vale em até
 *     5 minutos e é testado ANTES da lista daqui (o dono manda);
 *   • categoria nova padrão: NÃO crie aqui sozinho — ela precisa existir no app
 *     (ver `default_categories.dart` e a memória «categorias padrão em 5
 *     arquivos»), senão o lançamento aparece com uma categoria fora do dropdown.
 *
 * Ordem importa: vence a PRIMEIRA regra que casa. Por isso marketplace («mercado
 * livre») vem antes de mercado, padaria antes de supermercado, «amazon prime»
 * antes de Amazon, e as regras genéricas («loja», «parcela») no fim.
 *
 * As categorias são as padrão do app (`kDefaultExpenseCategories` /
 * `kDefaultIncomeCategories`). Regras marcadas `soSeExistir` só valem quando o
 * usuário TEM aquela categoria (ex.: «Impostos» criada por ele); sem ela, o
 * termo só decide que é despesa e a descrição continua sendo o palpite.
 */

// ── Texto ────────────────────────────────────────────────────────────────────

function normalize(s) {
  return (s || "").toString().toLowerCase().trim();
}

/** Sem acento e minúsculo: «AÇAÍ», «açaí» e «acai» caem na mesma regra. */
function semAcento(s) {
  return normalize(s).normalize("NFD").replace(/[̀-ͯ]/g, "");
}

/**
 * Jeito simples de escrever → forma que as regras entendem.
 * «qnt gastei d mercado», «oq gastei na sem», «vc», «tô devendo quanto».
 * Só troca palavra INTEIRA (nunca pedaço de outra palavra).
 */
const ABREVIACOES = [
  [/\b(?:qnt|qnto|qto|qtd|qt|qntos|qtos|quantu|cuanto|qanto)\b/g, "quanto"],
  [/\b(?:qnta|qtas|qntas)\b/g, "quantas"],
  [/\boq\b/g, "o que"],
  [/\b(?:vc|vce|voce)\b/g, "voce"],
  [/\b(?:pq|pqp)\b/g, "porque"],
  [/\b(?:tb|tbm)\b/g, "tambem"],
  [/\b(?:hj|hje)\b/g, "hoje"],
  [/\b(?:ont|onti|onte)\b/g, "ontem"],
  [/\bd\b(?=\s+[a-z])/g, "de"],
  [/\bmez\b/g, "mes"],
  [/\b(?:to|tou|tô)\s+devendo\b/g, "estou devendo"],
  [/\b(?:ess[ae]|est[ae]|nest[ae]|ness[ae]|na|da)\s+sem\b(?!\s+(?:\w))/g, "nessa semana"],
  [/\bsem\s+passada\b/g, "semana passada"],
  [/\b(?:msm|mesmu)\b/g, "mesmo"],
  [/\b(?:td|tdo)\b/g, "tudo"],
  [/\bc\/\s*/g, "com "],
  [/\bp\/\s*/g, "para "],
];

function normalizarFala(texto) {
  let t = semAcento(texto).replace(/\s+/g, " ").trim();
  for (const [re, por] of ABREVIACOES) t = t.replace(re, por);
  return t;
}

// ── Valor por extenso (fala transcrita e quem escreve por extenso) ──────────

const UNIDADES = {
  zero: 0, um: 1, uma: 1, dois: 2, duas: 2, tres: 3, quatro: 4, cinco: 5, seis: 6, sete: 7,
  oito: 8, nove: 9, dez: 10, onze: 11, doze: 12, treze: 13, quatorze: 14, catorze: 14,
  quinze: 15, dezesseis: 16, dezeseis: 16, dezessete: 17, dezoito: 18, dezenove: 19,
  vinte: 20, trinta: 30, quarenta: 40, cinquenta: 50, cincoenta: 50, sessenta: 60,
  setenta: 70, oitenta: 80, noventa: 90, cem: 100, cento: 100, duzentos: 200, duzentas: 200,
  trezentos: 300, trezentas: 300, quatrocentos: 400, quinhentos: 500, quinhentas: 500,
  seiscentos: 600, setecentos: 700, oitocentos: 800, novecentos: 900,
};

/**
 * «mil e quinhentos», «vinte e cinco», «cento e vinte reais», «dois mil» →
 * número. Devolve `{ valor, texto }` com o trecho trocado por dígitos, ou null.
 * «um»/«uma» sozinhos não contam («comprei uma pizza vinte» = 20, não 1).
 */
function valorPorExtenso(texto) {
  const t = semAcento(texto);
  if (/\d/.test(t)) return null;
  const palavras = t.split(/\s+/);
  let melhor = null;
  for (let i = 0; i < palavras.length; i++) {
    if (!(palavras[i] in UNIDADES) && palavras[i] !== "mil") continue;
    let total = 0;
    let parcial = 0;
    let j = i;
    let usadas = 0;
    let ultimaFoiNumero = false;
    while (j < palavras.length) {
      const w = palavras[j];
      if (w in UNIDADES) {
        parcial += UNIDADES[w];
        usadas += 1;
        ultimaFoiNumero = true;
      } else if (w === "mil") {
        total += (parcial || 1) * 1000;
        parcial = 0;
        usadas += 1;
        ultimaFoiNumero = true;
      } else if (w === "e" && ultimaFoiNumero && j + 1 < palavras.length &&
        (palavras[j + 1] in UNIDADES || palavras[j + 1] === "mil")) {
        ultimaFoiNumero = false;
      } else {
        break;
      }
      j++;
    }
    const valor = total + parcial;
    const soUm = usadas === 1 && /^(um|uma)$/.test(palavras[i]) &&
      !/^(mil|real|reais|conto|contos|pila|pilas)$/.test(palavras[j] || "");
    if (valor > 0 && !soUm && (!melhor || valor > melhor.valor)) {
      melhor = { valor, ini: i, fim: j };
    }
  }
  if (!melhor) return null;
  // «… reais e cinquenta centavos»
  let centavos = 0;
  let fim = melhor.fim;
  const resto = palavras.slice(fim).join(" ");
  const mc = resto.match(/^(?:reais|real|conto|contos|pila|pilas)?\s*e\s+([a-z ]+?)\s+centavos?\b/);
  if (mc) {
    const c = valorPorExtenso(mc[1]);
    if (c && c.valor < 100) {
      centavos = c.valor;
      fim += mc[0].trim().split(/\s+/).length;
    }
  }
  const valor = melhor.valor + centavos / 100;
  const num = centavos ? valor.toFixed(2).replace(".", ",") : String(melhor.valor);
  const novo = [...palavras.slice(0, melhor.ini), num, ...palavras.slice(fim)].join(" ");
  return { valor, texto: novo };
}

// ── Direção do dinheiro (verbo) ─────────────────────────────────────────────

/** Verbos que dizem com certeza que o dinheiro ENTROU. */
const RE_ENTRADA_FORTE =
  /(?:^|\s)(recebi|recebemos|recebido|recebida|ganhei|ganhamos|entrou|entraram|caiu|cairam|vendi|vendemos|faturei|faturamos|lucrei|me pagou|me pagaram|me pagaram|me deu|me deram|me devolveu|me transferiu|me mandou|depositaram|pix recebido|transferencia recebida|deposito recebido)(?=\s|$)/;
/** Verbos que dizem com certeza que o dinheiro SAIU. */
const RE_SAIDA_FORTE =
  /(?:^|\s)(gastei|gastamos|paguei|pagamos|comprei|compramos|torrei|dei|botei|coloquei|abasteci|enchi o tanque|transferi|mandei|emprestei|pix enviado|saiu|sairam|debitou|debitaram|descontou|descontaram)(?=\s|$)/;
/** Palavras mais fracas (só valem sem verbo forte). */
const RE_ENTRADA_FRACA =
  /(?:^|\s)(receita|recebimento|entrada|salario|salarios|rendimentos?|rendeu|cashback|estorno|reembolso|faturamento|venda|vendas)(?=\s|$)/;
const RE_SAIDA_FRACA = /(?:^|\s)(despesa|gasto|gastos|pagamento|compra|saida|conta de|boleto)(?=\s|$)/;

/**
 * "income" | "expense" | null pelo verbo. Com os dois verbos fortes na frase
 * («recebi e paguei»), vale o que vem PRIMEIRO.
 */
function direcaoDoVerbo(texto) {
  const t = normalizarFala(texto);
  const e = t.search(RE_ENTRADA_FORTE);
  const s = t.search(RE_SAIDA_FORTE);
  if (e >= 0 && s >= 0) return e <= s ? "income" : "expense";
  if (e >= 0) return "income";
  if (s >= 0) return "expense";
  const ef = RE_ENTRADA_FRACA.test(t);
  const sf = RE_SAIDA_FRACA.test(t);
  if (ef && !sf) return "income";
  if (sf && !ef) return "expense";
  return null;
}

// ── Léxico de DESPESAS ───────────────────────────────────────────────────────

const EXPENSE_LEXICON = [
  // Combustível — o posto e o que se compra nele.
  [/gasolin|gazolin|gasolna|gasosa\b|combustivel|conbustivel|cumbustivel|combustive\b|etanol|\balcool\b|diesel|disel\b|\bgnv\b|\barla\b|abastec|\bposto\b|auto ?posto|ipiranga|\bshell\b|petrobras|\bbr mania\b|\bales\b|raizen|enchi o tanque|encher o tanque|tanque cheio/, "Combustível"],

  // Streaming que leva nome de loja: antes do marketplace («amazon prime» não é compra).
  [/amazon prime|prime video|primevideo|youtube premium|apple tv|apple music|disney ?\+|disney plus|star ?\+|star plus/, "TV / Streaming"],

  // Comida do dia a dia. Vem ANTES do supermercado: "padaria" e "mercadinho"
  // aparecem no mesmo texto, e pão do dia não é compra do mês.
  [/padaria|padoca|padria\b|padari\b|\bpao\b(?! de acucar)|\bpaes\b|\bpaozinho\b|\bpaezinhos?\b|panific|panificadora|panificacao|casa do pao|pao quente|padeiro|confeitaria|doceria|docinho|\bbolo\b|\bbolos\b|salgaderia|sorveter|sorvete|picole|paleta mexicana|\bacai\b|acaiteria|milk ?shake|\brosca\b|\bsonho\b/, "Alimentação"],
  [/lanchonete|lanchonet|lanche|lanxe|salgad|coxinha|pastel|pastelaria|esfiha|esfirra|hamburg|burger|burguer|sanduich|sanduba|\bxis\b|\bx ?(?:tudo|burguer|bacon|salada|egg)\b|hot ?dog|cachorro quente|dogao|tapioca|cuscuz|pamonha|pipoca|churros|crepe|mc ?donalds|\bmequi\b|\bmc\b|burger king|\bbk\b|subway|habibs|\bbobs\b|giraffas|spoleto|outback|madero|coco bambu|\bkfc\b|pizza hut|dominos|china in box|jeronimo/, "Alimentação"],
  [/restaurante|restaurant|resturante|restorante|pizzaria|pizza|sushi|temaki|comida japonesa|japa\b|churrascaria|churrasco|espetinho|espeteria|marmit|quentinha|self ?service|buffet|rodizio|cantina|refeicao|almoc|\bjanta|jantei|comida|food ?truck|prato feito|\bpf\b|feijoada|galeto|\brango\b|\bboteco do almoco\b/, "Alimentação"],
  [/ifood|i ?food|ifod\b|rappi|uber ?eats|ze ?delivery|aiqfome|99 ?food|delivery much|delivery|deliveri|entrega de comida|tele ?entrega|disk ?entrega/, "Alimentação"],
  [/cafeteria|\bcafe\b|\bcafezinho\b|coffee|starbucks|capuccino|cappuccino|chocolate quente|\bcha\b/, "Alimentação"],
  [/agua de coco|agua mineral|refrigerante|\brefri\b|\bsuco\b|guarana|coca ?cola|energetico|garrafao de agua|galao de agua/, "Alimentação"],

  // Marketplace vem antes do mercado: "mercado livre 250" não é compra do mês.
  [/mercado ?livre|\bmeli\b|mercado ?pago|shopee|shoppe\b|\bxopi\b|amazon|amazom|aliexpress|ali ?express|\bshein\b|\btemu\b|magalu|magazine luiza|americanas|casas bahia|submarino|kabum|netshoes|dafiti|zattini|compra online|compra na internet|comprei na internet|loja online/, "Compras online"],
  [/barbearia|barbeiro|\bbarba\b|\bsalao\b|salao de beleza|cabeleireir|cabelereir|cabeleleir|\bcabelo\b|escova progressiva|progressiva|manicure|manicur|pedicure|\bunha\b|\bunhas\b|sobrancelha|\bcilios\b|depilacao|estetica|massagem|\bspa\b|perfumaria|\bperfume\b|maquiagem|cosmetico|boticario|\bnatura\b|\bavon\b|eudora|sephora|corte de cabelo/, "Cuidados pessoais"],
  [/\bipva\b|licenciamento|licenciament|detran|\bdpvat\b|multa de transito|multa do carro|multa da moto|infracao de transito|transferencia de veiculo|emplacamento|\bcrlv\b|vistoria do carro/, "IPVA / Licenciamento"],

  // Compra de mantimento — mercado, feira e o varejo de bairro.
  [/supermercad|supermecad|supermerc|super mercado|hipermercad|mercadinho|mercearia|mini ?mercado|atacad|atacarejo|assai|\basai\b|carrefour|pao de acucar|bompreco|sams club|makro|tenda atacad|comper|zaffari|angeloni|muffato|savegnago|bretas|guanabara|prezunic|\bcondor\b|\bmercad(?!o livre|olivre|o pago)|\bmercdo\b|\bmecado\b|\bmerkado\b|\bmercao\b/, "Supermercado"],
  [/\bcarne\b|\bcarnes\b|frango|linguica|costela|picanha|\bpeixe\b|\bovos\b|\bovo\b|\bleite\b|\bqueijo\b|\bfrios\b|\barroz\b|\bfeijao\b|\bmantimento|cesta basica|\bfrutas?\b|\bverduras?\b|\blegumes?\b/, "Supermercado"],
  [/hortifrut|hortfrut|horti ?fruti|sacolao|quitanda|verdurao|feira livre|\bfeira\b|peixaria|acougue|acogue|asougue|casa de carne|frigorific|avicola|\bgranja\b|emporio|armazem|compras do mes|\brancho\b|\bfeirinha\b/, "Supermercado"],

  // Pet antes da farmácia: «vacina do cachorro» é do pet, não da farmácia.
  [/racao|veterinar|\bvet\b|pet ?shop|banho e tosa|\btosa\b|\bpetz\b|cobasi|agropet|castracao|vacina d[oa] (?:cachorro|gato|cao|cachorra|gata|pet)/, "Pet"],

  [/farmacia|farmcia|famacia|farmasia|drogaria|drogasil|droga ?raia|pague menos|pacheco|panvel|nissei|venancio|ultrafarma|extrafarma|remedio|medicamento|vacina|\bsoro\b|curativo|dipirona|antibiotico/, "Farmácia"],
  [/plano de saude|unimed|hapvida|amil|sulamerica|bradesco saude|notredame|odontoprev|consulta medica|\bconsulta\b|\bmedico\b|\bmedica\b|dentista|odontolog|ortodont|aparelho dos dentes|\bexame|laboratorio|\bclinica|hospital|pronto socorro|\bupa\b|fisioterap|psicolog|psiquiatr|\bterapia\b|fonoaudiolog|nutricionist|pediatra|oftalmolog|dermatolog|ginecolog|cardiolog|ultrassom|raio ?x|cirurgia/, "Plano de saúde"],

  [/\benergia\b|conta de luz|\bluz\b|enel|cemig|celpa|celesc|equatorial|energisa|\bcpfl\b|copel|\blight\b|neoenergia|coelba|cosern|celpe|eletrobras|eletropaulo|\bedp\b|elektro|amazonas energia/, "Energia"],
  [/\bagua\b|conta de agua|saneago|sabesp|caesb|cagece|embasa|copasa|corsan|cedae|sanepar|casan|compesa|cosanpa|caern|cagepa|\bsaae\b|saneamento|aguas de/, "Água"],
  [/\bgas\b|\bgaz\b|botij|gas de cozinha|ultragaz|liquigas|copagaz|supergasbras|nacional gas|gas encanado|comgas/, "Gás"],
  [/internet|intenet|internete|wi-?fi|\bwifi\b|fibra|banda larga|provedor|net virtua|vivo fibra|oi fibra|claro net|starlink|brisanet/, "Internet"],
  [/telefone|celular|\bcelula\b|recarga(?! d[oa] (?:cartao|bilhete))|credito no celular|\bchip\b|\b(?:tim|vivo|claro)\b|plano de celular|pre ?pago|pos ?pago|conta da oi|recarga oi|plano oi/, "Telefone"],
  [/netflix|netflis|netiflix|spotify|spotfy|streaming|\bdisney\b|\bhbo\b|globoplay|globo play|deezer|youtube|crunchyroll|paramount|telecine|\bsky\b|claro tv|tv a cabo|iptv|assinatura mensal/, "TV / Streaming"],

  [/\buber\b|\bubr\b|\b99\s?(?:pop|taxi|app|moto|corrida)\b|indrive|cabify|blablacar|taxi|moto ?taxi|onibus|busao|buzao|passagem|rodoviari|metro\b|\bbrt\b|\bvlt\b|\btrem\b|bilhete unico|cartao de onibus|vale transporte|recarga d[oa] (?:cartao|bilhete)|estacionament|estaciomento|zona azul|pedagio|sem parar|conectcar|veloe|patinete|transporte|\bfrete\b|\bcorrida\b|mudanca/, "Transporte"],

  [/academia|crossfit|personal|pilates|musculacao|jiu ?jitsu|muay thai|natacao|\byoga\b|smart ?fit|bio ?ritmo|bluefit|selfit|\bfuncional\b|aula de danca/, "Academia"],
  [/escola|colegio|creche|faculdade|\bfacul\b|universidade|mensalidade|material escolar|uniforme escolar|apostila|matricula|livro didatico|papelaria|\bfies\b|pos ?graduacao|\bmba\b/, "Escola"],
  [/\bcurso|cursinho|treinamento|workshop|alura|udemy|hotmart|coursera|aula particular|auto ?escola|\bcnh\b|idiomas|\bingles\b|wizard|\bccaa\b|\bfisk\b|kumon/, "Cursos"],

  [/dizimo|dizmo|igreja|paroquia|congregacao|assembleia de deus|ministerio|\bculto\b|\bmissa\b/, "Dízimos"],
  [/oferta/, "Ofertas"],
  [/doacao|doacoes|\bdoei\b|vaquinha|caridade|\bong\b|esmola/, "Doações"],
  [/contribui/, "Contribuições"],
  [/juros|multa|\bmora\b|\biof\b|tarifa|anuidade|taxa bancaria|taxa do banco|cesta de servicos|pacote de servicos|encargo/, "Juros"],
  [/emprestimo|financiamento|prestacao|consignado|crediario|\bparcela do (?:carro|apartamento|apto|casa|lote|terreno|financiamento)\b/, "Empréstimo"],
  [/consorcio/, "Consórcio"],

  [/cinema|\bcine\b|teatro|\bshow\b|\bfesta\b|balada|\bbar\b|barzinho|boteco|cerveja|\bcerva\b|\bbreja\b|\bchopp?\b|\bchope\b|\badega\b|choperia|distribuidora de bebida|\bbebida|viagem|\bhotel\b|pousada|airbnb|passeio|\bparque\b|ingresso|sympla|eventim|\bgame\b|\bjogo\b|playstation|\bxbox\b|\bsteam\b|nintendo|boliche|sinuca|lazer|presente|aniversario|lembrancinha|\brole\b|\bpraia\b|\bclube\b|pesqueiro/, "Lazer"],
  [/seguro|seguradora|porto seguro/, "Seguros"],
  [/roupa|vestuario|calcado|\btenis\b|sapato|sandalia|chinelo|havaianas|camisa|camiseta|\bcalca\b|bermuda|\bshort\b|vestido|blusa|jaqueta|casaco|\bmeia\b|cueca|calcinha|sutia|lingerie|pijama|\bbolsa\b|mochila|\bcinto\b|\bbone\b|renner|riachuelo|\bc&a\b|\bcea\b|marisa|pernambucanas|centauro|hering|\bzara\b|brecho|boutique|\bmodas\b|confeccoes/, "Vestuário"],

  [/oficina|mecanic|auto ?pecas|borracharia|borracheiro|funilaria|lanternagem|lava ?jato|lava ?rapido|lavagem do carro|revisao|\bpneu|oleo do carro|troca de oleo|alinhament|balanceament|retifica|bateria do carro|embreagem|pastilha de freio|guincho/, "Manutenção"],
  // Obra e reforma inteiras em Manutenção — é a categoria que o app tem para
  // isso, e quem lança fala o material ou o profissional, não «manutenção».
  [/manutencao|conserto|consertei|reparo|reparos|assistencia tecnica|ferragem|ferragist|material de constr|materiais de constr|casa d[aeo]s? constr|\bconstrucao\b|\bconstrucoes\b|\bobra\b|\bobras\b|reforma|home ?center|deposito de material|\bcimento\b|argamassa|\btijolo|\bareia e brita\b|\bbrita\b|\btelha\b|\btelhas\b|\bgesso\b|drywall|granito|marmoraria|revestimento|\bpiso\b|\btinta|pintura da casa|marceneir|marcenaria|vidracaria|serralheria|chaveiro|eletricista|encanador|pedreiro|\bpintor\b|gesseiro|soldador|dedetiza|ar ?condicionado|refrigeracao|leroy merlin|telhanorte|balaroti|madeireira/, "Manutenção"],

  [/\bpet\b|\bcachorro\b|\bgato\b/, "Pet"],
  [/iptu|condominio|aluguel|aluguer|alugel|\bmoradia\b/, "IPTU / Condomínio"],

  // Genéricas — só quando nada acima casou. «Cartão» aqui: «roupa no cartão»
  // é Vestuário (o cartão é o meio de pagamento, não o gasto).
  [/fatura|cartao de credito|\bcartao\b/, "Cartão"],
  [/\bloja\b|\blojas\b|shopping/, "Vestuário"],
  [/\bparcela\b|\bparcelas\b|\bprestacoes\b/, "Empréstimo"],

  // Só quando o usuário TEM a categoria (o app não traz «Impostos» por padrão).
  [/imposto|\bdarf\b|\birpf\b|imposto de renda|\binss\b|\bfgts\b|simples nacional|\bdas\b(?= ?(?:mei|do mei|simples|mensal))|guia do das|(?:paguei|pagar|pagamento) (?:o |do )?das\b|\bmei\b/, "Impostos", { soSeExistir: true }],
];

// ── Léxico de RECEITAS ──────────────────────────────────────────────────────

const INCOME_LEXICON = [
  [/salario|salarios|salaro\b|contracheque|holerite|provento|vencimento|folha de pagamento|adiantamento salarial|\badiantamento\b|decimo terceiro|\b13o? salario|\b13 ?o\b|\bdecimo\b|\bferias\b|pro.?labore|prolabore|aposentadoria|pensao recebida|beneficio do inss|seguro desemprego/, "Salários"],
  [/hora extra|horas extras|\bhe\b|plantao pago|plantao extra/, "Horas extras"],
  [/bonus|bonificacao|gratifica|premiacao|\bplr\b|\bppr\b|participacao nos lucros|\babono\b/, "Bônus"],
  // Aplicar/resgatar com palavra de investimento é a Carteira (telegram_investimentos,
  // antes daqui); estes termos valem para o que sobrar (ex.: «caiu 300 do CDB»).
  [/investimento|\bacoes\b|tesouro|\bcdb\b|\bcdi\b|\blci\b|\blca\b|caixinhas?\b|cofrinhos?\b|poupanca|\baplicac(?:ao|oes)\b|\baplicar\b|\bresgat(?:e|ei|ar|ou)\b|cripto|bitcoin|fundo de investimento/, "Investimentos"],
  [/freela|freelance|\bfrila\b|\bbico\b|servico prestado|prestacao de servico|gorjeta/, "Freelance"],
  [/aluguel recebido|recebi.*aluguel|aluguel.*recebi|inquilino|locatario/, "Aluguel recebido"],
  // «cliente» só com verbo de entrada: «almoço com cliente 80» é despesa.
  [/vendi|venda|vendas|revenda|(?:recebi|recebido|pagou|pagaram)\b.*\bclientes?\b|\bclientes?\b.*\b(?:pagou|pagaram)\b|\blicencas?\b|\bassinatura vendida\b/, "Venda"],
  // Rendimento é RECEITA (23/09/2026: «Rendimentos» do Mercado Pago entrou como saída).
  [/rendimento|\brendeu\b|\brenderam\b|juros recebid|recebi .*juros|remuneracao|\bcdi\b|dividendo|\bjcp\b|cashback|restituicao|resgate/, "Rendimentos"],
  [/comissao|comissoes/, "Comissão"],
];

// ── Termos extras editáveis sem deploy (`telegram_lexico`) ───────────────────

let extrasCache = [];
let extrasEm = 0;
const TTL_EXTRAS_MS = 5 * 60 * 1000;

function escaparRegex(s) {
  return String(s).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

/** Converte os docs do Firestore em regras no mesmo formato das listas. */
function compilarExtras(docs) {
  const out = [];
  for (const d of docs || []) {
    if (!d || d.ativo === false) continue;
    const tipo = d.tipo === "income" || d.tipo === "receita" ? "income" : "expense";
    const categoria = String(d.categoria || "").trim();
    const termos = (Array.isArray(d.termos) ? d.termos : [])
      .map((x) => semAcento(x).replace(/\s+/g, " ").trim())
      .filter((x) => x.length >= 2);
    if (!categoria || !termos.length) continue;
    const re = new RegExp(`(?:^|[^a-z0-9])(?:${termos.map(escaparRegex).join("|")})(?=[^a-z0-9]|$)`);
    out.push({ re, categoria, tipo });
  }
  return out;
}

/**
 * Lê `telegram_lexico` (cache de 5 min). Nunca rejeita: sem banco ou sem
 * coleção, vale só a lista do código.
 */
async function carregarExtras(db) {
  if (Date.now() - extrasEm < TTL_EXTRAS_MS) return extrasCache;
  extrasEm = Date.now();
  try {
    const snap = await db.collection("telegram_lexico").get();
    const docs = [];
    snap.forEach((doc) => docs.push(doc.data() || {}));
    extrasCache = compilarExtras(docs);
  } catch (_) {
    // mantém o que havia
  }
  return extrasCache;
}

/** Para teste: injeta extras sem Firestore. */
function definirExtras(docs) {
  extrasCache = compilarExtras(docs);
  extrasEm = Date.now();
}

// ── Classificação ───────────────────────────────────────────────────────────

function normCat(s) {
  return semAcento(s).replace(/\s+/g, " ").trim();
}

/**
 * Categoria + tipo da frase.
 *
 * `opts.direcao` ("income"|"expense") procura primeiro no lado do verbo —
 * «paguei aluguel» é despesa mesmo com «aluguel» nas receitas. Se só o OUTRO
 * lado casar, devolve o tipo do verbo e `category: null` (a categoria do outro
 * lado ficaria errada: «paguei comissão» não é a receita «Comissão»).
 *
 * `opts.categoriasUsuario` = { despesa: [...], receita: [...] }: libera as
 * regras `soSeExistir`. Devolve null quando nada casa.
 */
function classificar(texto, opts = {}) {
  const t = normalizarFala(texto);
  const direcao = opts.direcao || null;
  const tem = (lista, nome) => (lista || []).some((c) => normCat(c) === normCat(nome));
  const usuario = opts.categoriasUsuario || null;

  const procurar = (lado) => {
    // Termos do dono (Firestore) primeiro.
    for (const x of extrasCache) {
      if (x.tipo === lado && x.re.test(t)) return { type: lado, category: x.categoria, origem: "extra" };
    }
    const lista = lado === "income" ? INCOME_LEXICON : EXPENSE_LEXICON;
    for (const regra of lista) {
      const [re, cat, o] = regra;
      if (!re.test(t)) continue;
      if (o && o.soSeExistir) {
        const listaUsuario = usuario ? (lado === "income" ? usuario.receita : usuario.despesa) : null;
        if (!tem(listaUsuario, cat)) return { type: lado, category: null, origem: "tipo" };
      }
      return { type: lado, category: cat, origem: "lexico" };
    }
    return null;
  };

  const ordem = direcao === "expense" ? ["expense", "income"] : ["income", "expense"];
  for (const lado of ordem) {
    const hit = procurar(lado);
    if (!hit) continue;
    if (direcao && lado !== direcao) return { type: direcao, category: null, origem: "contrario", contrario: hit };
    return hit;
  }
  return null;
}

// ── Aproximação (erro de digitação que nenhuma regra previu) ────────────────

/** Palavra-chave → categoria. Usada só para SUGERIR (o bot pergunta antes). */
const PALAVRAS_CHAVE = {
  supermercado: "Supermercado", mercado: "Supermercado", mercadinho: "Supermercado", atacadao: "Supermercado",
  hortifruti: "Supermercado", sacolao: "Supermercado", acougue: "Supermercado", quitanda: "Supermercado",
  padaria: "Alimentação", panificadora: "Alimentação", lanchonete: "Alimentação", restaurante: "Alimentação",
  pizzaria: "Alimentação", sorveteria: "Alimentação", confeitaria: "Alimentação", hamburguer: "Alimentação",
  marmita: "Alimentação", delivery: "Alimentação", almoco: "Alimentação", lanche: "Alimentação",
  farmacia: "Farmácia", drogaria: "Farmácia", remedio: "Farmácia", medicamento: "Farmácia",
  gasolina: "Combustível", combustivel: "Combustível", etanol: "Combustível", diesel: "Combustível", abastecimento: "Combustível",
  energia: "Energia", equatorial: "Energia", energisa: "Energia", neoenergia: "Energia", saneamento: "Água",
  saneago: "Água", sabesp: "Água", internet: "Internet", provedor: "Internet", celular: "Telefone", telefone: "Telefone",
  netflix: "TV / Streaming", spotify: "TV / Streaming", globoplay: "TV / Streaming", streaming: "TV / Streaming",
  academia: "Academia", musculacao: "Academia", escola: "Escola", faculdade: "Escola", mensalidade: "Escola",
  colegio: "Escola", curso: "Cursos", treinamento: "Cursos", dentista: "Plano de saúde", hospital: "Plano de saúde",
  consulta: "Plano de saúde", exame: "Plano de saúde", laboratorio: "Plano de saúde", veterinario: "Pet",
  racao: "Pet", petshop: "Pet", barbearia: "Cuidados pessoais", cabeleireiro: "Cuidados pessoais",
  manicure: "Cuidados pessoais", estacionamento: "Transporte", pedagio: "Transporte", onibus: "Transporte",
  passagem: "Transporte", oficina: "Manutenção", mecanico: "Manutenção", borracharia: "Manutenção",
  conserto: "Manutenção", construcao: "Manutenção", condominio: "IPTU / Condomínio", aluguel: "IPTU / Condomínio",
  roupa: "Vestuário", calcado: "Vestuário", sapato: "Vestuário", camiseta: "Vestuário", shopping: "Vestuário",
  cinema: "Lazer", cerveja: "Lazer", viagem: "Lazer", presente: "Lazer", dizimo: "Dízimos", igreja: "Dízimos",
  doacao: "Doações", emprestimo: "Empréstimo", financiamento: "Empréstimo", consorcio: "Consórcio",
  seguro: "Seguros", licenciamento: "IPVA / Licenciamento", shopee: "Compras online", amazon: "Compras online",
};
const PALAVRAS_RECEITA = {
  salario: "Salários", pagamento: null, freelance: "Freelance", comissao: "Comissão", rendimento: "Rendimentos",
  dividendos: "Rendimentos", cashback: "Rendimentos", bonificacao: "Bônus", gratificacao: "Bônus",
};

function distancia(a, b) {
  if (a === b) return 0;
  const m = a.length;
  const n = b.length;
  if (Math.abs(m - n) > 2) return 99;
  let ant = Array.from({ length: n + 1 }, (_, j) => j);
  for (let i = 1; i <= m; i++) {
    const cur = [i];
    for (let j = 1; j <= n; j++) {
      const custo = a[i - 1] === b[j - 1] ? 0 : 1;
      cur[j] = Math.min(ant[j] + 1, cur[j - 1] + 1, ant[j - 1] + custo);
      // troca de duas letras vizinhas («farmcaia») conta como 1
      if (i > 1 && j > 1 && a[i - 1] === b[j - 2] && a[i - 2] === b[j - 1]) cur[j] = Math.min(cur[j], ant[j - 2] + 1);
    }
    ant = cur;
  }
  return ant[n];
}

/**
 * Sugestão por aproximação: «farmasia» → Farmácia, «supermecadu» →
 * Supermercado. Palavra de 5+ letras aceita 1 erro; de 8+, 2. Devolve
 * `{ type, category, palavra, termo }` ou null.
 */
function sugerirPorAproximacao(texto) {
  const palavras = normalizarFala(texto).split(/[^a-z]+/).filter((w) => w.length >= 5);
  let melhor = null;
  for (const w of palavras) {
    for (const [dic, type] of [[PALAVRAS_CHAVE, "expense"], [PALAVRAS_RECEITA, "income"]]) {
      for (const [chave, category] of Object.entries(dic)) {
        if (!category) continue;
        const lim = chave.length >= 8 ? 2 : 1;
        const d = distancia(w, chave);
        if (d === 0 || d > lim) continue;
        if (!melhor || d < melhor.d) melhor = { d, type, category, palavra: w, termo: chave };
      }
    }
  }
  return melhor ? { type: melhor.type, category: melhor.category, palavra: melhor.palavra, termo: melhor.termo } : null;
}

// ── Categorias do próprio usuário ───────────────────────────────────────────

/** «licenças» → «licenc», «salário» → «salari», «mercados» → «mercad». */
function raiz(palavra) {
  let w = semAcento(palavra).replace(/[^a-z0-9]/g, "");
  if (w.length > 4 && /(oes|aes)$/.test(w)) w = w.slice(0, -3) + "a";
  if (w.length > 4 && /s$/.test(w)) w = w.slice(0, -1);
  if (w.length > 5 && /[aeo]$/.test(w)) w = w.slice(0, -1);
  return w;
}

const PALAVRAS_VAZIAS = new Set([
  "de", "da", "do", "das", "dos", "e", "a", "o", "as", "os", "em", "no", "na", "com", "para", "pra", "pro",
  "por", "um", "uma", "meu", "minha", "app",
]);

function palavrasDe(s) {
  return semAcento(s).split(/[^a-z0-9]+/).filter((w) => w.length >= 2 && !PALAVRAS_VAZIAS.has(w));
}

/** A palavra `w` do texto casa a raiz `r`? Raiz curta (≤4) exige a palavra inteira (plural aceito). */
function casaRaiz(textoNorm, r) {
  if (!r) return false;
  if (r.length <= 4) return new RegExp(`(^|[^a-z0-9])${escaparRegex(r)}(s|es)?([^a-z0-9]|$)`).test(textoNorm);
  return new RegExp(`(^|[^a-z0-9])${escaparRegex(r)}`).test(textoNorm);
}

/**
 * Categorias do usuário citadas na frase.
 * Inteira: TODAS as palavras do nome aparecem («licença premium» → «Licença
 * Premium»). Parcial: a PRIMEIRA palavra do nome aparece («licença» →
 * «Licença Premium» e «Licença Pro»). Devolve `{ inteiras, parciais }` com
 * `{ nome, tipo }`.
 */
function categoriasCitadas(texto, categorias, { qualquerPalavra = false } = {}) {
  const t = normalizarFala(texto);
  const inteiras = [];
  const parciais = [];
  const lados = [[(categorias && categorias.despesa) || [], "expense"], [(categorias && categorias.receita) || [], "income"]];
  // Consulta («quanto faturei com licença»): vale também a palavra do TEXTO
  // como começo de uma palavra do nome («licen» → «Licença Premium»).
  const doTexto = qualquerPalavra ? palavrasDe(t).filter((w) => w.length >= 3).map(raiz) : [];
  for (const [lista, tipo] of lados) {
    for (const nome of lista) {
      // No NOME da categoria «Pro» é palavra de verdade («Licença Pro»), não
      // a preposição — por isso não usa `palavrasDe` aqui.
      const ps = semAcento(nome).split(/[^a-z0-9]+/).filter((w) => w.length >= 3 && !/^(das|dos|com|para|por)$/.test(w));
      if (!ps.length) continue;
      const nomeNorm = semAcento(nome);
      const casa = ps.map((w) => casaRaiz(t, raiz(w)) ||
        doTexto.some((r) => r.length >= 4 && casaRaiz(w, r)));
      const textoTodo = doTexto.length > 0 && doTexto.every((r) => casaRaiz(nomeNorm, r));
      if (casa.every(Boolean) || textoTodo) inteiras.push({ nome, tipo, tam: ps.length });
      else if (qualquerPalavra ? casa.some((c, i) => c && ps[i].length >= 4) : casa[0]) {
        parciais.push({ nome, tipo, tam: ps.length });
      }
    }
  }
  inteiras.sort((a, b) => b.tam - a.tam);
  return { inteiras, parciais };
}

/**
 * Categoria PERSONALIZADA citada no lançamento («licença premium 49,90» →
 * receita «Licença Premium»). Só as personalizadas: as padrão já estão no
 * léxico, e «cartão» citado como meio de pagamento não pode virar a categoria.
 * `direcao` filtra o lado. Devolve `{ nome, tipo }`, `{ ambiguas: [...] }` ou null.
 */
function categoriaPersonalizada(texto, custom, direcao = null) {
  const c = custom || {};
  const r = categoriasCitadas(texto, { despesa: c.expense || c.despesa || [], receita: c.income || c.receita || [] });
  const doLado = (l) => (direcao ? l.filter((x) => x.tipo === direcao) : l);
  const inteiras = doLado(r.inteiras);
  if (inteiras.length) return { nome: inteiras[0].nome, tipo: inteiras[0].tipo };
  const parciais = doLado(r.parciais);
  if (parciais.length === 1) return { nome: parciais[0].nome, tipo: parciais[0].tipo };
  if (parciais.length > 1) return { ambiguas: parciais.slice(0, 4).map((x) => ({ nome: x.nome, tipo: x.tipo })) };
  return null;
}

/** Categorias personalizadas (cru, como o app grava). Nunca rejeita. */
async function carregarPersonalizadas(db, uid) {
  try {
    const snap = await db.doc(`users/${uid}/settings/custom_categories`).get();
    const d = (snap && snap.data && snap.data()) || {};
    const lista = (v) => (Array.isArray(v) ? v.map((x) => String(x || "").trim()).filter(Boolean) : []);
    return { income: lista(d.income), expense: lista(d.expense) };
  } catch (_) {
    return { income: [], expense: [] };
  }
}

module.exports = {
  EXPENSE_LEXICON,
  INCOME_LEXICON,
  RE_ENTRADA_FORTE,
  RE_SAIDA_FORTE,
  normalize,
  semAcento,
  normalizarFala,
  valorPorExtenso,
  direcaoDoVerbo,
  classificar,
  sugerirPorAproximacao,
  distancia,
  raiz,
  palavrasDe,
  casaRaiz,
  categoriasCitadas,
  categoriaPersonalizada,
  carregarPersonalizadas,
  carregarExtras,
  definirExtras,
  compilarExtras,
};
