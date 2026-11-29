/// Não aplica (sem dart:html).
bool startPluggyConnectInWebPopup(
  String connectToken,
  bool includeSandbox, {
  required void Function(Map<String, dynamic>?) onDone,
  Map<String, dynamic>? extraOptions,
}) {
  onDone(null);
  return false;
}
