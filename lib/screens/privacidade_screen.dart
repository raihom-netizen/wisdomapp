import 'package:flutter/material.dart';

import '../widgets/documento_legal_page.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Política de Privacidade do WISDOMAPP (modelo moderno do Controle Total:
/// `DocumentoLegalPage` — 29/11/2026).
class PrivacidadeScreen extends StatelessWidget {
  const PrivacidadeScreen({super.key});

  static const List<SecaoLegal> secoes = [
    SecaoLegal('1. Informações que coletamos', [
      'Coletamos os dados necessários para o funcionamento do app: nome, e-mail, CPF (opcional), dados financeiros (receitas, despesas, metas, investimentos), compromissos de agenda, progresso em cursos e configurações que você informa. O login pode ser feito por e-mail e senha, conta Google ou, no iOS, Entrar com a Apple.',
    ], Icons.inventory_2_rounded, Color(0xFF2563EB)),
    SecaoLegal('2. Uso dos dados', [
      'Utilizamos seus dados exclusivamente para: prestar os serviços do Wisdom App; personalizar sua experiência; enviar comunicações sobre a conta e planos; melhorar o app e a segurança.',
    ], Icons.insights_rounded, Color(0xFF7C3AED)),
    SecaoLegal('3. Raio ⚡ Assessor Digital (IA)', [
      'Quando você pergunta algo ao Raio, enviamos à inteligência artificial apenas a pergunta, as últimas mensagens da conversa e um RESUMO das suas finanças (totais e categorias) — nunca senha, CPF, dados bancários ou documentos. Para a previsão do tempo guardamos só a cidade que você informou.',
    ], Icons.bolt_rounded, Color(0xFFD97706)),
    SecaoLegal('4. Armazenamento e segurança', [
      'Os dados são armazenados em infraestrutura segura (Firebase/Google Cloud). Aplicamos medidas técnicas para proteger suas informações contra acesso não autorizado.',
    ], Icons.lock_rounded, Color(0xFF0891B2)),
    SecaoLegal('5. Compartilhamento', [
      'Não vendemos seus dados. Podemos compartilhar informações apenas quando exigido por lei ou para processar pagamentos via Mercado Pago.',
    ], Icons.share_rounded, Color(0xFF16A34A)),
    SecaoLegal('6. Seus direitos', [
      'Você pode solicitar acesso, correção ou exclusão dos seus dados. Para isso, entre em contato pelo e-mail ou WhatsApp indicados na página de Suporte.',
    ], Icons.verified_user_rounded, Color(0xFFCA8A04)),
    SecaoLegal('7. Biometria e reconhecimento facial (Face ID)', [
      'O app não coleta, não armazena e não envia ao servidor imagens do rosto, mapas faciais ou templates biométricos.',
      'O uso de Face ID ou impressão digital é opcional e serve apenas para desbloquear uma sessão já autenticada neste aparelho, por meio da API do sistema operacional. O processamento biométrico ocorre no dispositivo; nós não recebemos esses dados.',
    ], Icons.fingerprint_rounded, Color(0xFFEA580C)),
    SecaoLegal('8. Atualizações', [
      'Esta política pode ser atualizada. Alterações significativas serão comunicadas no app ou por e-mail. O uso continuado após alterações indica aceitação.',
    ], Icons.update_rounded, Color(0xFFDB2777)),
    SecaoLegal('9. Contato', [
      'Dúvidas sobre privacidade: raihom@gmail.com ou WhatsApp 62 9 9671-3032.',
    ], Icons.support_agent_rounded, Color(0xFF4F46E5)),
  ];

  @override
  Widget build(BuildContext context) {
    return DocumentoLegalPage(
      titulo: tr('Política de Privacidade'),
      atualizacao: 'Última atualização: novembro de 2026',
      introducao: 'Sua privacidade é importante. Veja como o WISDOMAPP trata os seus dados.',
      secoes: secoes,
      icone: Icons.shield_rounded,
      cores: [Color(0xFF0B1F4B), Color(0xFF122B6B), Color(0xFF0E7490)],
    );
  }
}
