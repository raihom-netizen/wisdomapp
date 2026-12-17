import 'package:flutter/material.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Controle Total'))),
        body: Center(child: Text(tr('Dashboard'))),
      );
}
