import 'package:cloud_firestore/cloud_firestore.dart';

/// Ordem dos cursos/dicas (29/11/2026): campo `order` (inteiro, 0 = primeiro)
/// gravado pela aba «Gerenciamento de cursos». Quem tem `order` vem antes, na
/// ordem definida; quem não tem segue pelo mais recente (`createdAt`), como
/// era antes — nada muda para quem nunca reordenou.
abstract final class CourseOrder {
  CourseOrder._();

  static const field = 'order';

  static int? of(Map<String, dynamic> data) {
    final v = data[field];
    if (v is num) return v.toInt();
    return int.tryParse((v ?? '').toString());
  }

  static int compare(Map<String, dynamic> a, Map<String, dynamic> b) {
    final oa = of(a);
    final ob = of(b);
    if (oa != null && ob != null && oa != ob) return oa.compareTo(ob);
    if (oa != null && ob == null) return -1;
    if (oa == null && ob != null) return 1;
    final ta = a['createdAt'];
    final tb = b['createdAt'];
    if (ta is Timestamp && tb is Timestamp) return tb.compareTo(ta);
    return 0;
  }
}
