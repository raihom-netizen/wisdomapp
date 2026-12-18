// 🌐 Raio ⚡ entende inglês e espanhol mesmo SEM a tradução do servidor
// (dono, 18/12/2026: «tudo 100% nos três idiomas»).
//
// O entendimento local do Raio (`raio_intencao.dart`, `raio_modelo.dart`) é por
// palavras em português. Normalmente a frase em en/es é passada para pt pela
// function (`RaioService.paraPortugues`); quando ela falha (sem rede, IA fora),
// este glossário troca as palavras-chave mais comuns pelos equivalentes em
// português — as palavras em pt continuam valendo (nada é removido).

/// [en/es → pt], do mais longo para o mais curto (frases antes de palavras).
const List<(String, String)> _glossario = [
  // ── Agenda / datas ──
  ('day after tomorrow', 'depois de amanha'),
  ('pasado manana', 'depois de amanha'),
  ('pasado mañana', 'depois de amanha'),
  ('next week', 'proxima semana'),
  ('la proxima semana', 'proxima semana'),
  ('la próxima semana', 'proxima semana'),
  ('tomorrow', 'amanha'),
  ('mañana', 'amanha'),
  ('manana', 'amanha'),
  ('yesterday', 'ontem'),
  ('ayer', 'ontem'),
  ('today', 'hoje'),
  ('hoy', 'hoje'),
  ('this week', 'esta semana'),
  ('esta semana', 'esta semana'),
  ('this month', 'este mes'),
  ('este mes', 'este mes'),
  ('monday', 'segunda'), ('lunes', 'segunda'),
  ('tuesday', 'terca'), ('martes', 'terca'),
  ('wednesday', 'quarta'), ('miercoles', 'quarta'), ('miércoles', 'quarta'),
  ('thursday', 'quinta'), ('jueves', 'quinta'),
  ('friday', 'sexta'), ('viernes', 'sexta'),
  ('saturday', 'sabado'), ('sábado', 'sabado'),
  ('sunday', 'domingo'),
  ('january', 'janeiro'), ('enero', 'janeiro'),
  ('february', 'fevereiro'), ('febrero', 'fevereiro'),
  ('march', 'marco'), ('marzo', 'marco'),
  ('april', 'abril'),
  ('may', 'maio'), ('mayo', 'maio'),
  ('june', 'junho'), ('junio', 'junho'),
  ('july', 'julho'), ('julio', 'julho'),
  ('august', 'agosto'),
  ('september', 'setembro'), ('septiembre', 'setembro'),
  ('october', 'outubro'), ('octubre', 'outubro'),
  ('november', 'novembro'), ('noviembre', 'novembro'),
  ('december', 'dezembro'), ('diciembre', 'dezembro'),
  ('in the morning', 'de manha'), ('por la mañana', 'de manha'), ('de la mañana', 'da manha'),
  ('in the afternoon', 'da tarde'), ('por la tarde', 'da tarde'), ('de la tarde', 'da tarde'),
  ('at night', 'da noite'), ('in the evening', 'da noite'), ('por la noche', 'da noite'),
  ('de la noche', 'da noite'),
  ('noon', 'meio-dia'), ('mediodia', 'meio-dia'), ('mediodía', 'meio-dia'),
  ('midnight', 'meia-noite'), ('medianoche', 'meia-noite'),
  ('appointment', 'compromisso'), ('meeting', 'reuniao'), ('cita', 'compromisso'),
  ('reunion', 'reuniao'), ('reunión', 'reuniao'),
  ('reminder', 'lembrete'), ('recordatorio', 'lembrete'),
  ('calendar', 'agenda'), ('agenda', 'agenda'),
  ('shift', 'escala'), ('turno', 'escala'), ('guardia', 'plantao'),
  ('dentist', 'dentista'),
  ('doctor', 'medico'), ('médico', 'medico'),

  // ── Verbos de ação ──
  ('schedule a', 'marcar'), ('book a', 'marcar'), ('set up', 'marcar'),
  ('remind me', 'me lembre'), ('recuérdame', 'me lembre'), ('recuerdame', 'me lembre'),
  ('add', 'adicionar'), ('agregar', 'adicionar'), ('añadir', 'adicionar'), ('anadir', 'adicionar'),
  ('create', 'criar'), ('crear', 'criar'),
  ('delete', 'apagar'), ('remove', 'apagar'), ('borrar', 'apagar'), ('eliminar', 'apagar'),
  ('change', 'mudar'), ('cambiar', 'mudar'),
  ('edit', 'editar'),
  ('show me', 'mostra'), ('show', 'mostra'), ('muéstrame', 'mostra'), ('muestrame', 'mostra'),
  ('mostrar', 'mostra'),
  ('open', 'abrir'),
  ('i spent', 'gastei'), ('spent', 'gastei'), ('gasté', 'gastei'), ('gaste', 'gastei'),
  ('i paid', 'paguei'), ('paid', 'paguei'), ('pagué', 'paguei'), ('pague', 'paguei'),
  ('i received', 'recebi'), ('received', 'recebi'), ('recibí', 'recebi'), ('recibi', 'recebi'),
  ('i earned', 'ganhei'), ('earned', 'ganhei'), ('gané', 'ganhei'),
  ('i saved', 'guardei'), ('saved', 'guardei'), ('ahorré', 'guardei'), ('ahorre', 'guardei'),
  ('i bought', 'comprei'), ('bought', 'comprei'), ('compré', 'comprei'),
  ('deposit', 'depositar'), ('depositar', 'depositar'),
  ('how much', 'quanto'), ('cuánto', 'quanto'), ('cuanto', 'quanto'),
  ('what do i have', 'o que tenho'), ('qué tengo', 'o que tenho'), ('que tengo', 'o que tenho'),
  ('weather', 'clima'), ('forecast', 'previsao'), ('rain', 'chuva'), ('lluvia', 'chuva'),
  ('el tiempo', 'clima'), ('pronóstico', 'previsao'), ('pronostico', 'previsao'),

  // ── Finanças ──
  ('bills to pay', 'contas a pagar'), ('cuentas por pagar', 'contas a pagar'),
  ('to receive', 'a receber'), ('por cobrar', 'a receber'),
  ('expenses', 'despesas'), ('expense', 'despesa'), ('gastos', 'despesas'), ('gasto', 'despesa'),
  ('income', 'receita'), ('ingresos', 'receitas'), ('ingreso', 'receita'),
  ('balance', 'saldo'),
  ('summary', 'resumo'), ('resumen', 'resumo'),
  ('bill', 'conta'), ('cuenta', 'conta'), ('boleto', 'boleto'), ('invoice', 'boleto'),
  ('salary', 'salario'), ('salario', 'salario'), ('sueldo', 'salario'),
  ('rent', 'aluguel'), ('alquiler', 'aluguel'),
  ('supermarket', 'supermercado'), ('groceries', 'supermercado'),
  ('pharmacy', 'farmacia'), ('drugstore', 'farmacia'), ('farmacia', 'farmacia'),
  ('gasoline', 'gasolina'), ('fuel', 'combustivel'), ('combustible', 'combustivel'),
  ('restaurant', 'restaurante'), ('lunch', 'almoco'), ('almuerzo', 'almoco'), ('dinner', 'janta'),
  ('cena', 'janta'), ('coffee', 'cafe'),
  ('electricity', 'energia'), ('luz', 'luz'), ('water bill', 'conta de agua'), ('agua', 'agua'),
  ('internet', 'internet'), ('phone', 'telefone'), ('teléfono', 'telefone'), ('telefono', 'telefone'),
  ('gym', 'academia'), ('gimnasio', 'academia'),
  ('school', 'escola'), ('escuela', 'escola'), ('course', 'curso'),
  ('tithe', 'dizimo'), ('diezmo', 'dizimo'), ('offering', 'oferta'), ('ofrenda', 'oferta'),
  ('donation', 'doacao'), ('donación', 'doacao'), ('donacion', 'doacao'),
  ('loan', 'emprestimo'), ('préstamo', 'emprestimo'), ('prestamo', 'emprestimo'),
  ('insurance', 'seguro'),
  ('clothes', 'roupa'), ('ropa', 'roupa'),
  ('installments', 'parcelas'), ('installment', 'parcela'), ('cuotas', 'parcelas'), ('cuota', 'parcela'),
  ('credit card', 'cartao de credito'), ('tarjeta de crédito', 'cartao de credito'),
  ('tarjeta de credito', 'cartao de credito'), ('card', 'cartao'), ('tarjeta', 'cartao'),
  ('goals', 'metas'), ('goal', 'meta'), ('objetivos', 'objetivos'),
  ('52-week challenge', '52 semanas'), ('52 week challenge', '52 semanas'),
  ('reto de 52 semanas', '52 semanas'), ('52 weeks', '52 semanas'),
  ('investments', 'investimentos'), ('investment', 'investimento'), ('inversiones', 'investimentos'),
  ('inversión', 'investimento'), ('inversion', 'investimento'),
  ('savings', 'poupanca'), ('ahorros', 'poupanca'),
  ('reais', 'reais'), ('dollars', 'reais'), ('dólares', 'reais'), ('dolares', 'reais'), ('pesos', 'reais'),
  ('thousand', 'mil'),

  // ── Ligações ──
  ('at', 'as'), ('a las', 'as'), ('on', 'no'), ('for', 'de'), ('with', 'com'), ('con', 'com'),
  ('my', 'meu'), ('mi', 'meu'), ('mis', 'meus'),
];

final Map<String, RegExp> _cacheRe = {};

/// Troca as palavras-chave en/es de [frase] pelas de português. Palavras em
/// português passam iguais. Só chamar quando o app está em en/es.
String raioGlossarioParaPt(String frase) {
  var s = frase;
  for (final (de, para) in _glossario) {
    if (de == para) continue;
    final re = _cacheRe.putIfAbsent(
        de, () => RegExp('(?<![\\wÀ-ÿ])${RegExp.escape(de)}(?![\\wÀ-ÿ])', caseSensitive: false));
    s = s.replaceAll(re, para);
  }
  // «$50» / «50 dollars» → «50 reais» (o valor é o que importa).
  s = s.replaceAllMapped(RegExp(r'\$\s?(\d+(?:[.,]\d+)?)'), (m) => '${m[1]} reais');
  // «3pm» / «3 pm» → «3h da tarde»; «9am» → «9h da manha».
  s = s.replaceAllMapped(RegExp(r'\b(\d{1,2})(?::(\d{2}))?\s?pm\b', caseSensitive: false),
      (m) => '${m[1]}${m[2] != null ? ':${m[2]}' : 'h'} da tarde');
  s = s.replaceAllMapped(RegExp(r'\b(\d{1,2})(?::(\d{2}))?\s?am\b', caseSensitive: false),
      (m) => '${m[1]}${m[2] != null ? ':${m[2]}' : 'h'} da manha');
  return s;
}
