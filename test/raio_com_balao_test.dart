import 'package:controle_total_premium/widgets/raio_com_balao.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('balão «Posso ajudar? Toque em mim» aparece ao lado do Raio e cabe em 360 px', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var abriu = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        floatingActionButton: RaioComBalao(
          onTap: () => abriu++,
          child: const SizedBox(width: 66, height: 66),
        ),
      ),
    ));
    expect(find.textContaining('Toque em mim'), findsNothing);
    await t.pump(const Duration(seconds: 2));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Posso ajudar? Toque em mim'), findsOneWidget);
    expect(find.textContaining(RegExp(r'Bom dia|Boa tarde|Boa noite')), findsOneWidget);
    expect(RaioComBalao.falando.value, isTrue);
    expect(t.takeException(), isNull);
    await t.tap(find.textContaining('Toque em mim'));
    await t.pump(const Duration(milliseconds: 300));
    expect(abriu, 1);
    expect(RaioComBalao.falando.value, isFalse);
    await t.pump(const Duration(seconds: 8));
  });
}
