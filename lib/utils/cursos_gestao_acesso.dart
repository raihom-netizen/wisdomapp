import 'package:firebase_auth/firebase_auth.dart';

import '../services/admin_permissions_service.dart';

/// Quem vê as abas «Gerenciamento de cursos» e «Acessos» DENTRO do módulo
/// Cursos (29/11/2026, pedido do dono):
///  - os donos (raihom@gmail.com e isabelle.krdoso@gmail.com), pelo e-mail do
///    LOGIN verificado — [AdminMasterConfig] via [AdminPermissionsService];
///  - o editor de conteúdo (`users/{uid}.role == 'editor_conteudo'`): o
///    Johnathan Tarley (tarleypmgo@gmail.com), criador dos cursos.
///
/// Mesmo mecanismo do Painel Admin (`AdminPermissionsService.capabilityFor`).
/// O papel vale só para o PRÓPRIO login: um sub-login (compartilhamento)
/// abre o perfil do titular e não herda o papel dele. O servidor confere de
/// novo (callables `ctAdminUpsertCourseVideo` / `wisdomCursosAcessos`, regras
/// do Storage) — esconder aqui é só para não oferecer o que daria «negado».
abstract final class CursosGestaoAcesso {
  CursosGestaoAcesso._();

  static const _perm = AdminPermissionsService();

  static AdminCapability? _capacidade({
    required String role,
    required String uidDoPerfil,
    String? adminLevel,
    String? adminCapability,
  }) {
    final u = FirebaseAuth.instance.currentUser;
    if (u == null) return null;
    final proprioLogin = u.uid == uidDoPerfil;
    return _perm.capabilityFor(
      role: proprioLogin ? role : '',
      email: u.email,
      emailVerified: u.emailVerified,
      adminLevel: proprioLogin ? adminLevel : null,
      adminCapabilityOverride: proprioLogin ? adminCapability : null,
    );
  }

  /// Mostra as abas de gestão (dono ou editor de conteúdo).
  static bool podeGerenciar({
    required String role,
    required String uidDoPerfil,
    String? adminLevel,
    String? adminCapability,
  }) {
    final c = _capacidade(
      role: role,
      uidDoPerfil: uidDoPerfil,
      adminLevel: adminLevel,
      adminCapability: adminCapability,
    );
    return c == AdminCapability.superAdmin || c == AdminCapability.contentEditor;
  }

  /// Dono = vê também métricas do painel admin e os textos do módulo; o
  /// editor de conteúdo fica só com os vídeos (mesmo `somenteVideos` do
  /// Painel Admin).
  static bool ehDono() {
    final u = FirebaseAuth.instance.currentUser;
    if (u == null) return false;
    return _perm.isMaster(_perm.capabilityFor(
      role: '',
      email: u.email,
      emailVerified: u.emailVerified,
    ));
  }
}
