import 'package:flutter/material.dart';

import '../services/finance_parceiros_service.dart';
import '../theme/theme_context.dart';
import '../utils/br_masks.dart';
import 'br_datetime_input.dart' show BrDateInputFormatter;
import 'package:controle_total_premium/l10n/traducoes.dart';

const _kRoxo = Color(0xFF7C3AED);
const _kAzul = Color(0xFF0EA5E9);

IconData iconeParceiro(String tipo) =>
    tipo == FinanceParceirosService.kEmpresa ? Icons.storefront_rounded : Icons.person_rounded;

Color corParceiro(String tipo) =>
    tipo == FinanceParceirosService.kEmpresa ? _kAzul : _kRoxo;

/// Campo «Pessoa ou empresa» do lançamento (despesa e receita).
///
/// Toque abre o seletor moderno: busca, filtro Pessoas/Empresas e «Incluir»
/// ali mesmo, sem sair do lançamento (pedido do dono, 14/11/2026).
class FinanceParceiroField extends StatelessWidget {
  const FinanceParceiroField({
    super.key,
    required this.uid,
    required this.selecionado,
    required this.onChanged,
    this.receita = false,
  });

  final String uid;
  final FinanceParceiro? selecionado;
  final ValueChanged<FinanceParceiro?> onChanged;
  final bool receita;

  @override
  Widget build(BuildContext context) {
    final p = selecionado;
    final cor = p == null ? context.appTextMuted : corParceiro(p.tipo);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          final r = await escolherParceiro(context, uid: uid, receita: receita, atual: p);
          if (r == null) return;
          onChanged(r.limpar ? null : r.parceiro);
        },
        child: Ink(
          padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
          decoration: context.appPanelDecoration(radius: 16, borderAccent: p == null ? _kRoxo : cor),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                gradient: p == null
                    ? null
                    : LinearGradient(colors: [cor, Color.lerp(cor, Colors.black, 0.25)!]),
                color: p == null ? _kRoxo.withValues(alpha: 0.12) : null,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(p == null ? Icons.groups_rounded : iconeParceiro(p.tipo),
                  color: p == null ? _kRoxo : Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(trv(receita ? tr('Quem pagou (pessoa ou empresa)') : tr('Para quem (pessoa ou empresa)')),
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: context.appTextSecondary)),
                const SizedBox(height: 2),
                Text(
                  trv(p?.nome ?? 'Opcional · toque para escolher ou incluir'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: p == null ? 13.5 : 16,
                    fontWeight: p == null ? FontWeight.w600 : FontWeight.w800,
                    color: p == null ? context.appTextMuted : context.appTextPrimary,
                  ),
                ),
              ]),
            ),
            if (p != null)
              IconButton(
                tooltip: tr('Tirar'),
                icon: Icon(Icons.close_rounded, color: context.appTextMuted, size: 20),
                onPressed: () => onChanged(null),
              )
            else
              Icon(Icons.chevron_right_rounded, color: context.appTextMuted, size: 28),
          ]),
        ),
      ),
    );
  }
}

/// Resultado do seletor: [limpar] = tirar a pessoa/empresa do lançamento.
typedef EscolhaParceiro = ({FinanceParceiro? parceiro, bool limpar});

Future<EscolhaParceiro?> escolherParceiro(
  BuildContext context, {
  required String uid,
  bool receita = false,
  FinanceParceiro? atual,
}) {
  return showModalBottomSheet<EscolhaParceiro>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.appSurface,
    builder: (_) => _SeletorParceiro(uid: uid, receita: receita, atual: atual),
  );
}

class _SeletorParceiro extends StatefulWidget {
  const _SeletorParceiro({required this.uid, required this.receita, this.atual});
  final String uid;
  final bool receita;
  final FinanceParceiro? atual;

  @override
  State<_SeletorParceiro> createState() => _SeletorParceiroState();
}

class _SeletorParceiroState extends State<_SeletorParceiro> {
  final _busca = TextEditingController();
  String _filtro = '';
  late final Stream<List<FinanceParceiro>> _stream = FinanceParceirosService.stream(widget.uid);

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  Future<void> _incluir() async {
    final novo = await editarParceiro(context, uid: widget.uid, nomeInicial: _busca.text.trim());
    if (novo != null && mounted) Navigator.pop(context, (parceiro: novo, limpar: false));
  }

  @override
  Widget build(BuildContext context) {
    final altura = MediaQuery.sizeOf(context).height * 0.82;
    return SizedBox(
      height: altura,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 38),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.arrow_back_rounded, size: 18),
              label: Text(tr('Retornar'), style: TextStyle(fontWeight: FontWeight.w900)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(trv(widget.receita ? tr('Quem pagou') : tr('Para quem')),
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: context.appTextPrimary)),
            ),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _busca,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: tr('Buscar pessoa ou empresa'),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: '', label: Text(tr('Todos')), icon: Icon(Icons.groups_rounded)),
              ButtonSegment(value: FinanceParceirosService.kPessoa, label: Text(tr('Pessoas')), icon: Icon(Icons.person_rounded)),
              ButtonSegment(value: FinanceParceirosService.kEmpresa, label: Text(tr('Empresas')), icon: Icon(Icons.storefront_rounded)),
            ],
            selected: {_filtro},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _filtro = s.first),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _kRoxo,
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: _incluir,
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: Text(
              trv(_busca.text.trim().isEmpty ? tr('Incluir pessoa ou empresa') : tr('Incluir «{0}»', [_busca.text.trim()])),
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
          if (widget.atual != null) ...[
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: () => Navigator.pop(context, (parceiro: null, limpar: true)),
              icon: const Icon(Icons.person_off_rounded, size: 18),
              label: Text(tr('Sem pessoa/empresa neste lançamento')),
            ),
          ],
          const SizedBox(height: 6),
          Expanded(
            child: StreamBuilder<List<FinanceParceiro>>(
              stream: _stream,
              initialData: FinanceParceirosService.ultimo(widget.uid),
              builder: (context, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final q = _busca.text.trim().toLowerCase();
                final lista = snap.data!
                    .where((p) => _filtro.isEmpty || p.tipo == _filtro)
                    .where((p) => q.isEmpty || p.nome.toLowerCase().contains(q) || p.documento.contains(q))
                    .toList();
                if (lista.isEmpty) {
                  return Center(
                    child: Text(
                      trv(snap.data!.isEmpty
                          ? tr('Nenhum cadastro ainda. Toque em «Incluir» acima.')
                          : tr('Nada encontrado.')),
                      style: TextStyle(color: context.appTextSecondary),
                    ),
                  );
                }
                return ListView.separated(
                  itemCount: lista.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final p = lista[i];
                    final cor = corParceiro(p.tipo);
                    final marcado = widget.atual?.id == p.id;
                    return Material(
                      color: cor.withValues(alpha: marcado ? 0.16 : 0.07),
                      borderRadius: BorderRadius.circular(14),
                      child: ListTile(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        leading: CircleAvatar(
                          backgroundColor: cor,
                          child: Icon(iconeParceiro(p.tipo), color: Colors.white, size: 20),
                        ),
                        title: Text(trv(p.nome), style: const TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: Text(trv([
                          p.empresa ? 'Empresa' : 'Pessoa',
                          if (p.documento.isNotEmpty) p.documento,
                        ].join(' · '))),
                        trailing: marcado ? Icon(Icons.check_circle_rounded, color: cor) : null,
                        onTap: () => Navigator.pop(context, (parceiro: p, limpar: false)),
                        onLongPress: () => editarParceiro(context, uid: widget.uid, atual: p),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}

/// Formulário simples: incluir ou editar pessoa/empresa. Devolve o salvo.
Future<FinanceParceiro?> editarParceiro(
  BuildContext context, {
  required String uid,
  FinanceParceiro? atual,
  String nomeInicial = '',
}) {
  return showDialog<FinanceParceiro>(
    context: context,
    builder: (_) => _FormParceiro(uid: uid, atual: atual, nomeInicial: nomeInicial),
  );
}

class _FormParceiro extends StatefulWidget {
  const _FormParceiro({required this.uid, this.atual, this.nomeInicial = ''});
  final String uid;
  final FinanceParceiro? atual;
  final String nomeInicial;

  @override
  State<_FormParceiro> createState() => _FormParceiroState();
}

class _FormParceiroState extends State<_FormParceiro> {
  late final _nome = TextEditingController(text: widget.atual?.nome ?? widget.nomeInicial);
  late final _doc = TextEditingController(text: widget.atual?.documento ?? '');
  late final _tel = TextEditingController(text: widget.atual?.telefone ?? '');
  late final _nasc = TextEditingController(text: widget.atual?.nascimento ?? '');
  String? _erroNome;
  String? _erroNasc;
  late String _tipo = widget.atual?.tipo ?? FinanceParceirosService.kPessoa;

  @override
  void dispose() {
    _nome.dispose();
    _doc.dispose();
    _tel.dispose();
    _nasc.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    final nome = _nome.text.trim();
    // Só o nome é obrigatório; a data, se preenchida, tem de ser válida.
    final nasc = _tipo == FinanceParceirosService.kEmpresa ? '' : _nasc.text.trim();
    String? erroNasc;
    if (nasc.isNotEmpty) {
      final p = nasc.split('/');
      final d = p.length == 3 ? DateTime.tryParse('${p[2]}-${p[1].padLeft(2, '0')}-${p[0].padLeft(2, '0')}') : null;
      if (p.length != 3 || p[2].length != 4 || d == null || d.isAfter(DateTime.now())) {
        erroNasc = 'Data inválida (dd/mm/aaaa)';
      }
    }
    setState(() {
      _erroNome = nome.isEmpty ? 'Informe o nome' : null;
      _erroNasc = erroNasc;
    });
    if (nome.isEmpty || erroNasc != null) return;
    final a = widget.atual;
    FinanceParceiro salvo;
    if (a == null) {
      salvo = await FinanceParceirosService.criar(widget.uid,
          nome: nome, tipo: _tipo, documento: _doc.text, telefone: _tel.text, nascimento: nasc);
    } else {
      salvo = FinanceParceiro(
          id: a.id,
          nome: nome,
          tipo: _tipo,
          documento: _doc.text.trim(),
          telefone: _tel.text.trim(),
          nascimento: nasc);
      await FinanceParceirosService.atualizar(widget.uid, salvo);
    }
    if (mounted) Navigator.pop(context, salvo);
  }

  @override
  Widget build(BuildContext context) {
    final cor = corParceiro(_tipo);
    final empresa = _tipo == FinanceParceirosService.kEmpresa;
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Row(children: [
        Icon(iconeParceiro(_tipo), color: cor),
        const SizedBox(width: 8),
        Text(trv(widget.atual == null ? tr('Incluir') : tr('Editar')), style: const TextStyle(fontWeight: FontWeight.w900)),
      ]),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: FinanceParceirosService.kPessoa, label: Text(tr('Pessoa')), icon: Icon(Icons.person_rounded)),
              ButtonSegment(value: FinanceParceirosService.kEmpresa, label: Text(tr('Empresa')), icon: Icon(Icons.storefront_rounded)),
            ],
            selected: {_tipo},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _tipo = s.first),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _nome,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: trv(empresa ? tr('Nome da empresa *') : tr('Nome da pessoa *')),
              errorText: trvN(_erroNome),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _doc,
            keyboardType: TextInputType.number,
            // CPF (000.000.000-00) ou CNPJ (00.000.000/0000-00) automático.
            inputFormatters: [CpfCnpjInputFormatter()],
            decoration: InputDecoration(
              labelText: trv(empresa ? tr('CNPJ (opcional)') : tr('CPF (opcional)')),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _tel,
            keyboardType: TextInputType.phone,
            inputFormatters: [TelefoneInputFormatter()],
            decoration: InputDecoration(
              labelText: tr('Telefone (opcional)'),
              hintText: '(00) 00000-0000',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          if (!empresa) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _nasc,
              keyboardType: TextInputType.number,
              inputFormatters: [BrDateInputFormatter()],
              decoration: InputDecoration(
                labelText: tr('Data de nascimento (opcional)'),
                hintText: tr('dd/mm/aaaa'),
                errorText: trvN(_erroNasc),
                prefixIcon: const Icon(Icons.cake_rounded),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Retornar'))),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: cor),
          onPressed: _salvar,
          icon: const Icon(Icons.check_rounded),
          label: Text(tr('Salvar'), style: TextStyle(fontWeight: FontWeight.w900)),
        ),
      ],
    );
  }
}
