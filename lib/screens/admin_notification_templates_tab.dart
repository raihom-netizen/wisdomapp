import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/theme_context.dart';
import '../utils/admin_load_guard.dart';
import '../widgets/admin/admin_ui_kit.dart';
import '../widgets/fast_text_field.dart';
import 'package:controle_total_premium/l10n/traducoes.dart';

/// Painel Admin: templates globais de push/e-mail (`app_config/notification_templates`).
class AdminNotificationTemplatesSection extends StatefulWidget {
  const AdminNotificationTemplatesSection({
    super.key,
    required this.brandBlue,
  });

  final Color brandBlue;

  @override
  State<AdminNotificationTemplatesSection> createState() =>
      _AdminNotificationTemplatesSectionState();
}

class _AdminNotificationTemplatesSectionState
    extends State<AdminNotificationTemplatesSection> {
  static final _doc = FirebaseFirestore.instance
      .collection('app_config')
      .doc('notification_templates');

  final _brandCtrl = TextEditingController(text: 'WISDOMAPP');
  final _footerCtrl = TextEditingController();
  final _introCtrl = TextEditingController();
  final _accentAudCtrl = TextEditingController(text: '#5B21B6');
  final _accentCompCtrl = TextEditingController(text: '#2563EB');
  final _accentEscCtrl = TextEditingController(text: '#EA580C');

  bool _richPush = true;
  bool _digestEnabled = true;
  bool _digestPush = true;
  int _digestHour = 20;
  bool _loading = true;
  bool _saving = false;
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _brandCtrl.dispose();
    _footerCtrl.dispose();
    _introCtrl.dispose();
    _accentAudCtrl.dispose();
    _accentCompCtrl.dispose();
    _accentEscCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted && !_loading) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final snap = await AdminLoadGuard.comPrazo(
        _doc.get(),
        oQue: 'os templates de notificação',
      );
      final d = snap.data();
      if (d != null && mounted) {
        _brandCtrl.text = (d['brandName'] ?? 'WISDOMAPP').toString();
        _footerCtrl.text = (d['emailFooter'] ?? '').toString();
        _introCtrl.text = (d['emailIntro'] ?? '').toString();
        _accentAudCtrl.text = (d['accentAudiencia'] ?? '#5B21B6').toString();
        _accentCompCtrl.text = (d['accentCompromisso'] ?? '#2563EB').toString();
        _accentEscCtrl.text = (d['accentEscala'] ?? '#EA580C').toString();
        _richPush = d['richPushEnabled'] != false;
        _digestEnabled = d['digestEnabled'] != false;
        _digestPush = d['digestPushEnabled'] != false;
        _digestHour = (d['digestHourBrasilia'] is num)
            ? (d['digestHourBrasilia'] as num).toInt()
            : 20;
      }
    } catch (e) {
      // Antes: erro calado e os campos abriam com o padrão — «Salvar»
      // gravava o padrão por cima do que estava configurado.
      _loadError = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await AdminLoadGuard.comPrazo(_doc.set({
        'brandName': _brandCtrl.text.trim(),
        'emailFooter': _footerCtrl.text.trim(),
        'emailIntro': _introCtrl.text.trim(),
        'accentAudiencia': _accentAudCtrl.text.trim(),
        'accentCompromisso': _accentCompCtrl.text.trim(),
        'accentEscala': _accentEscCtrl.text.trim(),
        'richPushEnabled': _richPush,
        'digestEnabled': _digestEnabled,
        'digestPushEnabled': _digestPush,
        'digestHourBrasilia': _digestHour.clamp(0, 23),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)), oQue: 'a gravação dos templates');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Templates de notificação salvos.'))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Erro ao salvar: {0}', [AdminLoadGuard.mensagem(e)])),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadError != null) {
      return AdminErroCard(
        erro: _loadError,
        titulo: tr('Não foi possível carregar os templates de notificação'),
        onTentar: _load,
      );
    }
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: context.isDarkMode ? context.appBorderSubtle : Colors.grey.shade300),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.palette_rounded, color: widget.brandBlue),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tr('Templates premium (push e e-mail)'),
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: widget.brandBlue,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              tr('Firestore: app_config/notification_templates — cores, rodapé, resumo diário (20h) e banners rich push.'),
              style: TextStyle(fontSize: 12, color: context.isDarkMode ? context.appTextSecondary : Colors.grey.shade600),
            ),
            const SizedBox(height: 16),
            FastTextField(
              controller: _brandCtrl,
              decoration: InputDecoration(
                labelText: tr('Nome da marca nos e-mails'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FastTextField(
              controller: _footerCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: tr('Rodapé do e-mail'),
                hintText: tr('© WISDOMAPP — …'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FastTextField(
              controller: _introCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: tr('Texto introdutório (opcional)'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Text(tr('Cores por tipo'), style: TextStyle(fontWeight: FontWeight.w700, color: widget.brandBlue)),
            const SizedBox(height: 8),
            FastTextField(
              controller: _accentAudCtrl,
              decoration: InputDecoration(
                labelText: tr('Compromisso legado (#hex)'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FastTextField(
              controller: _accentCompCtrl,
              decoration: InputDecoration(
                labelText: tr('Compromisso (#hex)'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FastTextField(
              controller: _accentEscCtrl,
              decoration: InputDecoration(
                labelText: tr('Escala (#hex)'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Rich push (imagem grande no aviso)')),
              subtitle: Text(
                  tr('Padrão Controle Total: sem imagem grande — só o ícone do WisdomApp. '
                  'A imagem grande só sai com «richPushBigImage: true» no documento.')),
              value: _richPush,
              onChanged: (v) => setState(() => _richPush = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Resumo diário por e-mail (amanhã)')),
              subtitle: Text(tr('Envio automático às {0}:00 (Brasília)', [_digestHour])),
              value: _digestEnabled,
              onChanged: (v) => setState(() => _digestEnabled = v),
            ),
            if (_digestEnabled)
              Row(
                children: [
                  Text(tr('Hora do resumo:')),
                  const SizedBox(width: 12),
                  DropdownButton<int>(
                    value: _digestHour.clamp(0, 23),
                    items: List.generate(
                      24,
                      (h) => DropdownMenuItem(value: h, child: Text('$h:00')),
                    ),
                    onChanged: (v) {
                      if (v != null) setState(() => _digestHour = v);
                    },
                  ),
                ],
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Push no resumo diário')),
              value: _digestPush,
              onChanged: _digestEnabled
                  ? (v) => setState(() => _digestPush = v)
                  : null,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.save_rounded),
              label: Text(tr('Salvar templates')),
              style: FilledButton.styleFrom(
                backgroundColor: widget.brandBlue,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
