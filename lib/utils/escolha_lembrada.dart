import 'package:shared_preferences/shared_preferences.dart';

/// Escolhas de tela que o usuário faz (aba do gráfico, período, filtro) ficam
/// guardadas no aparelho e voltam na próxima abertura (dono, 19/12/2026:
/// «dos gráficos, ao usuário escolher, manter memória da escolha»).
class EscolhaLembrada {
  EscolhaLembrada._();

  static const _prefixo = 'escolha_';

  /// Lê a escolha [chave] e devolve o item de [valores] com o mesmo nome.
  static Future<T?> ler<T extends Enum>(String chave, List<T> valores) async {
    try {
      final s = (await SharedPreferences.getInstance()).getString('$_prefixo$chave');
      for (final v in valores) {
        if (v.name == s) return v;
      }
    } catch (_) {}
    return null;
  }

  static Future<String?> lerTexto(String chave) async {
    try {
      return (await SharedPreferences.getInstance()).getString('$_prefixo$chave');
    } catch (_) {
      return null;
    }
  }

  static void gravar(String chave, Object valor) {
    final s = valor is Enum ? valor.name : '$valor';
    SharedPreferences.getInstance()
        .then((p) => p.setString('$_prefixo$chave', s))
        .catchError((_) => false);
  }
}
