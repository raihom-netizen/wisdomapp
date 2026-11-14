import 'package:flutter/services.dart';

/// Máscaras brasileiras para digitação (CPF/CNPJ e telefone).
///
/// Monta o texto a partir só dos dígitos e deixa o cursor no fim — simples e
/// sem pular caractere ao apagar.
String _soDigitos(String s) => s.replaceAll(RegExp(r'\D'), '');

String _aplicar(String digitos, String modelo) {
  final b = StringBuffer();
  var i = 0;
  for (final ch in modelo.split('')) {
    if (i >= digitos.length) break;
    if (ch == '#') {
      b.write(digitos[i++]);
    } else {
      b.write(ch);
    }
  }
  return b.toString();
}

/// CPF (000.000.000-00) até 11 dígitos; CNPJ (00.000.000/0000-00) depois.
String formatarCpfCnpj(String texto) {
  final d = _soDigitos(texto);
  if (d.length <= 11) return _aplicar(d, '###.###.###-##');
  return _aplicar(d.substring(0, d.length > 14 ? 14 : d.length), '##.###.###/####-##');
}

/// Telefone: (00) 0000-0000 ou (00) 00000-0000.
String formatarTelefone(String texto) {
  var d = _soDigitos(texto);
  if (d.length > 11) d = d.substring(0, 11);
  if (d.length <= 10) return _aplicar(d, '(##) ####-####');
  return _aplicar(d, '(##) #####-####');
}

class _MascaraFormatter extends TextInputFormatter {
  _MascaraFormatter(this._fn);
  final String Function(String) _fn;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final t = _fn(newValue.text);
    return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }
}

class CpfCnpjInputFormatter extends _MascaraFormatter {
  CpfCnpjInputFormatter() : super(formatarCpfCnpj);
}

class TelefoneInputFormatter extends _MascaraFormatter {
  TelefoneInputFormatter() : super(formatarTelefone);
}
