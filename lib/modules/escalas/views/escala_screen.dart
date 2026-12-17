import 'package:flutter/material.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

class EscalaScreen extends StatelessWidget {
  const EscalaScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Minhas Escalas'))),
        body: Center(child: Text(tr('Escalas'))),
      );
}
