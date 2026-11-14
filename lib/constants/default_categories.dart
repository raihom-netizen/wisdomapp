/// Categorias padrão para despesas domésticas e receitas.
/// O usuário pode usar estas ou criar as suas (particularidade).
///
/// ——— DESPESAS ———
/// Energia, Água, Gás, Combustível, Alimentação, Farmácia, Internet, Escola,
/// Academia, Dízimos, Ofertas, Doações, Contribuições, Juros, Supermercado,
/// Cartão, Empréstimo, Consórcio, Transporte, Lazer, Seguros, Telefone,
/// TV/Streaming, Cursos, Vestuário, Manutenção, Pet, Plano de saúde, IPTU/Condomínio,
/// Cuidados pessoais, Compras online, IPVA/Licenciamento.
///
/// ——— RECEITAS ———
/// Salários, Horas extras, Bônus, Investimentos, Freelance, Aluguel recebido,
/// Venda, Rendimentos, Comissão.
library;

// ==================== DESPESAS ====================
const List<String> kDefaultExpenseCategories = [
  'Energia',
  'Água',
  'Gás',
  'Combustível',
  'Alimentação',
  'Farmácia',
  'Internet',
  'Escola',
  'Academia',
  'Dízimos',
  'Ofertas',
  'Doações',
  'Contribuições',
  'Juros',
  'Supermercado',
  'Cartão',
  'Empréstimo',
  'Consórcio',
  'Transporte',
  'Lazer',
  'Seguros', // despesa: seguro auto, residencial, vida, etc.
  'Telefone',
  'TV / Streaming',
  'Cursos',
  'Vestuário',
  'Manutenção',
  'Pet',
  'Plano de saúde',
  'IPTU / Condomínio',
  // Faltavam no rol e caíam em "Outros" (ou viravam categoria improvisada):
  // salão/barbearia, compra em marketplace e o imposto do veículo.
  'Cuidados pessoais',
  'Compras online',
  'IPVA / Licenciamento',
];

// ==================== RECEITAS ====================
const List<String> kDefaultIncomeCategories = [
  'Salários',
  'Horas extras',
  'Bônus',
  'Investimentos',
  'Freelance',
  'Aluguel recebido',
  'Venda',
  'Rendimentos',
  'Comissão',
];
