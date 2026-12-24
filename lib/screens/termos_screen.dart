import 'package:controle_total_premium/services/ios_payments_gate.dart';
import 'package:flutter/material.dart';

import '../widgets/documento_legal_page.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Termos de Uso do WISDOMAPP (modelo moderno do Controle Total:
/// `DocumentoLegalPage`, «Retornar» no topo e no rodapé — 29/11/2026).
class TermosScreen extends StatelessWidget {
  const TermosScreen({super.key});

  static const List<SecaoLegal> secoes = [
    SecaoLegal('1. Aceitação', [
      'Ao utilizar o WISDOMAPP, você concorda com estes Termos de Uso. Se não concordar, não utilize o serviço.',
    ], Icons.handshake_rounded, Color(0xFF2563EB)),
    SecaoLegal('2. Serviço', [
      'O Wisdom App, de Johnathan Tarley, oferece ferramentas de sabedoria financeira com princípios bíblicos: módulo financeiro (receitas, despesas, contas e relatórios), objetivos financeiros e Projeto 52 semanas, investimentos, agenda com lembretes, dicas financeiras, cursos em vídeo e o Raio ⚡, Assessor Digital com inteligência artificial. Acesso pelo celular, computador ou notebook. Os módulos seguem o plano contratado.',
    ], Icons.apps_rounded, Color(0xFF7C3AED)),
    SecaoLegal('3. Conta e licença', [
      'Você é responsável por manter a confidencialidade do login. O acesso depende da licença ativa (teste, assinatura ou plano gratuito). A licença vencida restringe o uso conforme a política do app.',
    ], Icons.badge_rounded, Color(0xFF0891B2)),
    SecaoLegal('4. Uso adequado', [
      'Você se compromete a usar o app de forma lícita, sem prejudicar terceiros ou o serviço. É proibido o uso para atividades ilegais, envio de conteúdo ofensivo ou tentativas de acesso não autorizado.',
    ], Icons.rule_rounded, Color(0xFF16A34A)),
    SecaoLegal('5. Raio ⚡ Assessor Digital', [
      'As respostas do Raio são geradas por inteligência artificial e podem conter erros. Elas não são recomendação financeira, jurídica ou de investimento: confira antes de decidir. O Raio usa apenas um resumo das suas próprias finanças para responder e nunca pede senha, CPF ou dados bancários.',
    ], Icons.bolt_rounded, Color(0xFFD97706)),
    SecaoLegal('6. Propriedade intelectual', [
      'Todo o conteúdo e a tecnologia do WISDOMAPP são de propriedade do desenvolvedor. Você tem direito de usar o serviço conforme previsto nestes termos.',
    ], Icons.copyright_rounded, Color(0xFFCA8A04)),
    SecaoLegal('7. Pagamentos', [
      'Os planos pagos são processados via Mercado Pago (PIX ou cartão). As condições de reembolso seguem a política do Mercado Pago e podem ser solicitadas diretamente à plataforma.',
    ], Icons.payments_rounded, Color(0xFFEA580C)),
    SecaoLegal('8. Limitação de responsabilidade', [
      'O app é fornecido «como está». Não nos responsabilizamos por decisões tomadas com base nos dados ou relatórios gerados. Recomendamos validação por profissionais quando necessário.',
    ], Icons.warning_amber_rounded, Color(0xFFDC2626)),
    SecaoLegal('9. Alterações', [
      'Podemos alterar estes termos. Alterações significativas serão comunicadas no app. O uso continuado após as alterações indica aceitação.',
    ], Icons.update_rounded, Color(0xFFDB2777)),
    SecaoLegal('10. Contato', [
      'Dúvidas: raihom@gmail.com ou WhatsApp 62 9 9671-3032.',
    ], Icons.support_agent_rounded, Color(0xFF4F46E5)),
  ];

  /// iPhone nativo: não vende planos — a seção 7 não cita forma de pagamento.
  static List<SecaoLegal> get secoesDaPlataforma => IosPaymentsGate.shouldHidePayments
      ? [
          for (final s in secoes)
            if (s.titulo.startsWith('7.'))
              const SecaoLegal('7. Pagamentos', [
                'Este aplicativo não vende planos nem recebe pagamentos. Um plano contratado fora do aplicativo segue as condições e a política de reembolso informadas na contratação.',
              ], Icons.payments_rounded, Color(0xFFEA580C))
            else
              s,
        ]
      : secoes;

  @override
  Widget build(BuildContext context) {
    return DocumentoLegalPage(
      titulo: tr('Termos de Uso'),
      atualizacao: 'Última atualização: novembro de 2026',
      introducao: 'Leia atentamente estes Termos de Uso antes de utilizar o WISDOMAPP.',
      secoes: secoesDaPlataforma,
      icone: Icons.description_rounded,
      cores: [Color(0xFF0B1F4B), Color(0xFF122B6B), Color(0xFFB8860B)],
    );
  }
}
