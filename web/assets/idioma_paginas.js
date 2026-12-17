/* 🌐 Páginas do site (termos, privacidade, suporte) em pt-BR · English · Español.
 * Idioma: ?lang=en|es|pt  →  escolha feita no app (shared_preferences web:
 * localStorage "flutter.app_idioma")  →  idioma do navegador  →  pt-BR.
 * Dono, 17/12/2026: «mudança total do app para o idioma escolhido». */
(function () {
  function escolher() {
    var q = (location.search.match(/[?&]lang=(pt|en|es)/) || [])[1];
    if (q) return q;
    try {
      var v = JSON.parse(localStorage.getItem('flutter.app_idioma') || 'null');
      if (v === 'en' || v === 'es') return v;
      if (v === 'pt_BR') return 'pt';
    } catch (e) {}
    var ls = navigator.languages || [navigator.language || 'pt-BR'];
    for (var i = 0; i < ls.length; i++) {
      var c = String(ls[i] || '').slice(0, 2).toLowerCase();
      if (c === 'pt' || c === 'en' || c === 'es') return c;
    }
    return 'pt';
  }
  var alvo = escolher();
  if (alvo === 'pt') return;

  var T = {
    'Termos de Uso — WISDOMAPP': ['Terms of Use — WISDOMAPP', 'Términos de uso — WISDOMAPP'],
    'Política de Privacidade — WISDOMAPP': ['Privacy Policy — WISDOMAPP', 'Política de privacidad — WISDOMAPP'],
    'Suporte — WISDOMAPP': ['Support — WISDOMAPP', 'Soporte — WISDOMAPP'],
    'Termos de Uso': ['Terms of Use', 'Términos de uso'],
    'Política de Privacidade': ['Privacy Policy', 'Política de privacidad'],
    'Suporte': ['Support', 'Soporte'],
    'WISDOMAPP — Última atualização: março de 2026': ['WISDOMAPP — Last updated: March 2026', 'WISDOMAPP — Última actualización: marzo de 2026'],
    'WISDOMAPP — Sabedoria financeira baseada nos princípios bíblicos': ['WISDOMAPP — Financial wisdom based on biblical principles', 'WISDOMAPP — Sabiduría financiera basada en principios bíblicos'],
    '© 2026 Wisdom App — Todos os direitos reservados.': ['© 2026 Wisdom App — All rights reserved.', '© 2026 Wisdom App — Todos los derechos reservados.'],
    'Precisa de ajuda? Fale com a gente — respondemos o mais rápido possível.': ['Need help? Talk to us — we reply as soon as possible.', '¿Necesitas ayuda? Habla con nosotros — respondemos lo antes posible.'],
    'E-mail': ['Email', 'Correo electrónico'],

    // Termos
    'Ao utilizar o WISDOMAPP você concorda com estes Termos de Uso. Sabedoria financeira baseada nos princípios bíblicos.': [
      'By using WISDOMAPP you agree to these Terms of Use. Financial wisdom based on biblical principles.',
      'Al usar WISDOMAPP aceptas estos Términos de uso. Sabiduría financiera basada en principios bíblicos.'],
    '1. Aceitação': ['1. Acceptance', '1. Aceptación'],
    'Ao utilizar o WISDOMAPP, você concorda com estes Termos de Uso. Se não concordar, não utilize o serviço.': [
      'By using WISDOMAPP, you agree to these Terms of Use. If you do not agree, do not use the service.',
      'Al usar WISDOMAPP, aceptas estos Términos de uso. Si no estás de acuerdo, no utilices el servicio.'],
    '2. Serviço': ['2. Service', '2. Servicio'],
    'O Wisdom App oferece ferramentas de sabedoria financeira com princípios bíblicos: módulo financeiro (receitas, despesas, metas e relatórios), agenda com lembretes e cursos financeiros. Acesso pelo celular, computador ou notebook. Os planos e funcionalidades seguem o plano Premium contratado.': [
      'Wisdom App offers financial wisdom tools with biblical principles: a finance module (income, expenses, goals and reports), a calendar with reminders and financial courses. Access from your phone, computer or laptop. Plans and features follow the Premium plan you subscribed to.',
      'Wisdom App ofrece herramientas de sabiduría financiera con principios bíblicos: módulo financiero (ingresos, gastos, metas e informes), agenda con recordatorios y cursos financieros. Acceso desde el móvil, el ordenador o el portátil. Los planes y funciones siguen el plan Premium contratado.'],
    '3. Conta e licença': ['3. Account and license', '3. Cuenta y licencia'],
    'Você é responsável por manter a confidencialidade do login. O acesso depende da licença ativa (trial, assinatura ou plano gratuito). A licença vencida restringe o uso conforme a política do app.': [
      'You are responsible for keeping your login confidential. Access depends on an active license (trial, subscription or free plan). An expired license restricts use according to the app policy.',
      'Eres responsable de mantener la confidencialidad de tu acceso. El acceso depende de una licencia activa (prueba, suscripción o plan gratuito). Una licencia vencida restringe el uso según la política de la app.'],
    '4. Uso adequado': ['4. Proper use', '4. Uso adecuado'],
    'Você se compromete a usar o app de forma lícita, sem prejudicar terceiros ou o serviço. É proibido o uso para atividades ilegais, envio de conteúdo ofensivo ou tentativas de acesso não autorizado.': [
      'You agree to use the app lawfully, without harming third parties or the service. Use for illegal activities, sending offensive content or attempts at unauthorized access is prohibited.',
      'Te comprometes a usar la app de forma lícita, sin perjudicar a terceros ni al servicio. Está prohibido su uso para actividades ilegales, el envío de contenido ofensivo o los intentos de acceso no autorizado.'],
    '5. Propriedade intelectual': ['5. Intellectual property', '5. Propiedad intelectual'],
    'Todo o conteúdo e a tecnologia do WISDOMAPP são de propriedade do desenvolvedor. Você tem direito de usar o serviço conforme previsto nestes termos.': [
      'All WISDOMAPP content and technology belong to the developer. You have the right to use the service as provided in these terms.',
      'Todo el contenido y la tecnología de WISDOMAPP son propiedad del desarrollador. Tienes derecho a usar el servicio según lo previsto en estos términos.'],
    '6. Pagamentos': ['6. Payments', '6. Pagos'],
    'Os planos pagos são processados via Mercado Pago (PIX ou cartão). As condições de reembolso seguem a política do Mercado Pago e podem ser solicitadas diretamente à plataforma.': [
      'Paid plans are processed through Mercado Pago (PIX or card). Refund conditions follow Mercado Pago policy and can be requested directly from the platform.',
      'Los planes de pago se procesan a través de Mercado Pago (PIX o tarjeta). Las condiciones de reembolso siguen la política de Mercado Pago y pueden solicitarse directamente a la plataforma.'],
    '7. Limitação de responsabilidade': ['7. Limitation of liability', '7. Limitación de responsabilidad'],
    'O app é fornecido "como está". Não nos responsabilizamos por decisões tomadas com base nos dados ou relatórios gerados. Recomendamos validação por profissionais quando necessário.': [
      'The app is provided "as is". We are not responsible for decisions made based on the data or reports generated. We recommend validation by professionals when necessary.',
      'La app se ofrece "tal cual". No nos responsabilizamos por decisiones tomadas con base en los datos o informes generados. Recomendamos la validación por profesionales cuando sea necesario.'],
    '8. Alterações': ['8. Changes', '8. Cambios'],
    'Podemos alterar estes termos. Alterações significativas serão comunicadas no app. O uso continuado após as alterações indica aceitação.': [
      'We may change these terms. Significant changes will be announced in the app. Continued use after the changes indicates acceptance.',
      'Podemos modificar estos términos. Los cambios importantes se comunicarán en la app. El uso continuado tras los cambios implica su aceptación.'],
    '9. Contato': ['9. Contact', '9. Contacto'],

    // Privacidade
    'O WISDOMAPP ("nós", "nosso") respeita sua privacidade. Esta política descreve como tratamos seus dados pessoais. Sabedoria financeira baseada nos princípios bíblicos.': [
      'WISDOMAPP ("we", "our") respects your privacy. This policy describes how we handle your personal data. Financial wisdom based on biblical principles.',
      'WISDOMAPP ("nosotros", "nuestro") respeta tu privacidad. Esta política describe cómo tratamos tus datos personales. Sabiduría financiera basada en principios bíblicos.'],
    '1. Informações que coletamos': ['1. Information we collect', '1. Información que recopilamos'],
    'Coletamos os dados necessários para o funcionamento do app: nome, e-mail, CPF (opcional), dados financeiros (receitas, despesas, metas), compromissos de agenda, progresso em cursos e configurações que você informa. O login pode ser feito por e-mail e senha, conta Google ou, no iOS, Entrar com a Apple.': [
      'We collect the data needed for the app to work: name, email, CPF (optional), financial data (income, expenses, goals), calendar appointments, course progress and settings you provide. You can sign in with email and password, a Google account or, on iOS, Sign in with Apple.',
      'Recopilamos los datos necesarios para el funcionamiento de la app: nombre, correo electrónico, CPF (opcional), datos financieros (ingresos, gastos, metas), citas de la agenda, progreso en cursos y la configuración que indiques. Puedes iniciar sesión con correo y contraseña, cuenta de Google o, en iOS, Iniciar sesión con Apple.'],
    '2. Uso dos dados': ['2. Use of data', '2. Uso de los datos'],
    'O WISDOMAPP (Wisdom App) oferece sabedoria financeira baseada nos princípios bíblicos. Utilizamos seus dados exclusivamente para: prestar os serviços do Wisdom App; personalizar sua experiência; enviar comunicações sobre a conta e planos; melhorar o app e a segurança.': [
      'WISDOMAPP (Wisdom App) offers financial wisdom based on biblical principles. We use your data exclusively to: provide the Wisdom App services; personalize your experience; send communications about your account and plans; improve the app and security.',
      'WISDOMAPP (Wisdom App) ofrece sabiduría financiera basada en principios bíblicos. Usamos tus datos exclusivamente para: prestar los servicios de Wisdom App; personalizar tu experiencia; enviar comunicaciones sobre la cuenta y los planes; mejorar la app y la seguridad.'],
    '3. Armazenamento e segurança': ['3. Storage and security', '3. Almacenamiento y seguridad'],
    'Os dados são armazenados em infraestrutura segura (Firebase/Google Cloud). Aplicamos medidas técnicas para proteger suas informações contra acesso não autorizado.': [
      'Data is stored on secure infrastructure (Firebase/Google Cloud). We apply technical measures to protect your information against unauthorized access.',
      'Los datos se almacenan en una infraestructura segura (Firebase/Google Cloud). Aplicamos medidas técnicas para proteger tu información contra accesos no autorizados.'],
    '4. Compartilhamento': ['4. Sharing', '4. Compartir'],
    'Não vendemos seus dados. Podemos compartilhar informações apenas quando exigido por lei ou para processar pagamentos via Mercado Pago.': [
      'We do not sell your data. We may share information only when required by law or to process payments through Mercado Pago.',
      'No vendemos tus datos. Solo podemos compartir información cuando lo exija la ley o para procesar pagos a través de Mercado Pago.'],
    '5. Seus direitos': ['5. Your rights', '5. Tus derechos'],
    'Você pode solicitar acesso, correção ou exclusão dos seus dados. Para isso, entre em contato pelo e-mail ou WhatsApp indicados na página de Suporte.': [
      'You can request access to, correction or deletion of your data. To do so, contact us by the email or WhatsApp shown on the Support page.',
      'Puedes solicitar el acceso, la corrección o la eliminación de tus datos. Para ello, contáctanos por el correo o WhatsApp indicados en la página de Soporte.'],
    '6. Atualizações': ['6. Updates', '6. Actualizaciones'],
    'Esta política pode ser atualizada. Alterações significativas serão comunicadas no app ou por e-mail. O uso continuado após alterações indica aceitação.': [
      'This policy may be updated. Significant changes will be announced in the app or by email. Continued use after changes indicates acceptance.',
      'Esta política puede actualizarse. Los cambios importantes se comunicarán en la app o por correo. El uso continuado tras los cambios implica su aceptación.'],
    '7. Biometria e reconhecimento facial (Face ID)': ['7. Biometrics and facial recognition (Face ID)', '7. Biometría y reconocimiento facial (Face ID)'],
    'O app não coleta, não armazena e não envia ao servidor imagens do rosto, mapas faciais ou templates biométricos.': [
      'The app does not collect, store or send to the server face images, facial maps or biometric templates.',
      'La app no recopila, no almacena ni envía al servidor imágenes del rostro, mapas faciales ni plantillas biométricas.'],
    'O uso de Face ID ou impressão digital é opcional e serve apenas para desbloquear uma sessão já autenticada neste aparelho, por meio da API LocalAuthentication do sistema operacional (Apple). O processamento biométrico ocorre no dispositivo (Secure Enclave); nós não recebemos esses dados.': [
      'Using Face ID or fingerprint is optional and only unlocks a session already authenticated on this device, through the operating system LocalAuthentication API (Apple). Biometric processing happens on the device (Secure Enclave); we do not receive this data.',
      'El uso de Face ID o huella digital es opcional y solo sirve para desbloquear una sesión ya autenticada en este dispositivo, mediante la API LocalAuthentication del sistema operativo (Apple). El procesamiento biométrico ocurre en el dispositivo (Secure Enclave); no recibimos esos datos.'],
    'Não compartilhamos dados faciais com terceiros porque não temos acesso a eles. Podemos guardar apenas uma preferência sua (por exemplo, se o desbloqueio por biometria está ativado), sem dados biométricos.': [
      'We do not share facial data with third parties because we have no access to it. We may only store a preference of yours (for example, whether biometric unlock is on), with no biometric data.',
      'No compartimos datos faciales con terceros porque no tenemos acceso a ellos. Solo podemos guardar una preferencia tuya (por ejemplo, si el desbloqueo biométrico está activado), sin datos biométricos.'],
    'Não há retenção de dados faciais por parte do Wisdom App, pois esses dados não são transmitidos aos nossos sistemas.': [
      'Wisdom App does not retain facial data, since this data is not transmitted to our systems.',
      'Wisdom App no conserva datos faciales, ya que esos datos no se transmiten a nuestros sistemas.'],
    '8. Contato': ['8. Contact', '8. Contacto'],
  };
  // Pedaços das linhas de contato (o endereço e o telefone ficam como estão).
  var PEDACOS = [
    ['Dúvidas sobre privacidade:', 'Privacy questions:', 'Dudas sobre privacidad:'],
    ['Dúvidas:', 'Questions:', 'Dudas:'],
    [' ou WhatsApp ', ' or WhatsApp ', ' o WhatsApp '],
  ];
  var k = alvo === 'en' ? 0 : 1;

  function traduzir(s) {
    var t = s.trim();
    if (T[t]) return s.replace(t, T[t][k]);
    var out = s;
    PEDACOS.forEach(function (p) { out = out.split(p[0]).join(p[k + 1]); });
    return out;
  }

  function aplicar() {
    document.documentElement.lang = alvo === 'en' ? 'en' : 'es';
    document.title = traduzir(document.title);
    var w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    var n;
    while ((n = w.nextNode())) {
      if (n.nodeValue.trim()) n.nodeValue = traduzir(n.nodeValue);
    }
    // Links entre as páginas levam o idioma junto.
    Array.prototype.forEach.call(document.querySelectorAll('a[href$=".html"]'), function (a) {
      a.setAttribute('href', a.getAttribute('href') + '?lang=' + alvo);
    });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', aplicar);
  else aplicar();
})();
