"""🌱 Dados FICTÍCIOS na conta demo das lojas (prints, vídeos e revisão da Apple).

Regra do dono (16/12/2026): tudo fictício — «Maria Fulano de Tal», «Mercado MODELO»,
telefone 99999999999. Só grava na conta marcada `contaDemoLojas: true`.

    python semear_conta_demo.py <uid>
"""
import datetime as dt, json, sys, urllib.request, uuid

sys.path.insert(0, __file__.rsplit('\\', 1)[0])
import midia  # noqa: E402

P = 'wisdomapp-b9e98'
BASE = f'https://firestore.googleapis.com/v1/projects/{P}/databases/(default)/documents'


def val(v):
    if isinstance(v, bool): return {'booleanValue': v}
    if isinstance(v, int): return {'integerValue': str(v)}
    if isinstance(v, float): return {'doubleValue': v}
    if isinstance(v, dt.datetime): return {'timestampValue': v.strftime('%Y-%m-%dT%H:%M:%SZ')}
    if isinstance(v, list): return {'arrayValue': {'values': [val(x) for x in v]}}
    if isinstance(v, dict): return {'mapValue': {'fields': {k: val(x) for k, x in v.items()}}}
    return {'stringValue': str(v)}


def req(tok, url, body=None, metodo='GET'):
    r = urllib.request.Request(url, json.dumps(body).encode() if body is not None else None,
                               {'Authorization': 'Bearer ' + tok, 'Content-Type': 'application/json',
                                'x-goog-user-project': P}, method=metodo)
    return json.load(urllib.request.urlopen(r))


def dia(y, m, d, h=12):  # meio-dia em Brasília (15h UTC): cai no dia certo em qualquer fuso do app
    return dt.datetime(y, m, d, h + 3, 0, 0)


def main(uid):
    tok = midia.token()
    perfil = req(tok, f'{BASE}/users/{uid}')
    if not perfil.get('fields', {}).get('contaDemoLojas', {}).get('booleanValue'):
        sys.exit('Conta NÃO marcada como contaDemoLojas — não grava.')
    agora = dt.datetime.utcnow()
    writes = []

    def criar(caminho, campos):
        writes.append({'update': {'name': f'projects/{P}/databases/(default)/documents/{caminho}',
                                  'fields': {k: val(v) for k, v in campos.items()}}})

    conta = 'demo_nubank'
    criar(f'users/{uid}/finance_accounts/{conta}', {'presetId': 'nubank', 'productType': 'checking', 'kind': 'bank',
          'nickname': 'Conta principal', 'sortOrder': 0, 'createdAt': agora, 'updatedAt': agora})

    lanc = [  # (tipo, valor, categoria, descrição, status, data)
        ('income', 4800.0, 'Salário', 'Salário de dezembro', 'paid', dia(2026, 12, 5)),
        ('income', 650.0, 'Renda extra', 'Aulas particulares', 'paid', dia(2026, 12, 12)),
        ('expense', 480.0, 'Dízimo', 'Dízimo e ofertas', 'paid', dia(2026, 12, 6)),
        ('expense', 1200.0, 'Moradia', 'Aluguel', 'paid', dia(2026, 12, 10)),
        ('expense', 612.35, 'Alimentação', 'Mercado MODELO', 'paid', dia(2026, 12, 8)),
        ('expense', 210.0, 'Transporte', 'Posto MODELO', 'paid', dia(2026, 12, 11)),
        ('expense', 89.9, 'Saúde', 'Farmácia MODELO', 'paid', dia(2026, 12, 14)),
        ('expense', 136.5, 'Lazer', 'Pizzaria MODELO', 'paid', dia(2026, 12, 16)),
        ('expense', 187.4, 'Contas', 'Conta de luz', 'pending', dia(2026, 12, 22)),
        ('expense', 99.9, 'Contas', 'Internet', 'pending', dia(2026, 12, 23)),
        ('expense', 350.0, 'Educação', 'Curso de inglês', 'pending', dia(2026, 12, 28)),
        ('income', 900.0, 'Renda extra', 'Venda de artesanato', 'pending', dia(2026, 12, 27)),
    ]
    for t, v, cat, desc, st, d in lanc:
        campos = {'type': t, 'amount': v, 'category': cat, 'description': desc, 'status': st, 'date': d,
                  'effectiveDate': d, 'recurrence': 'none', 'installmentCount': 1, 'installmentIndex': 1,
                  'financeAccountId': conta, 'addToCalendar': st == 'pending', 'createdAt': agora, 'updatedAt': agora,
                  'demo': True}
        if st == 'paid': campos['paidAt'] = d
        criar(f'users/{uid}/transactions/demo_{uuid.uuid4().hex[:12]}', campos)

    comp = [  # (título, data, hora, fim, cor, emoji)
        ('Culto de domingo', dia(2026, 12, 20), '19:00', '21:00', '#7C3AED', '⛪'),
        ('Dentista', dia(2026, 12, 21), '09:30', '10:30', '#0D9488', '🦷'),
        ('Reunião de planejamento financeiro', dia(2026, 12, 22), '14:00', '15:00', '#2563EB', '📊'),
        ('Aniversário da Maria Fulano de Tal', dia(2026, 12, 24), '20:00', '23:00', '#DB2777', '🎂'),
        ('Academia', dia(2026, 12, 23), '07:00', '08:00', '#16A34A', '🏋️'),
        ('Ceia de Natal em família', dia(2026, 12, 24), '21:00', '23:30', '#D97706', '🎄'),
        ('Estudo bíblico', dia(2026, 12, 26), '19:30', '21:00', '#0E7490', '📖'),
        ('Revisar orçamento de janeiro', dia(2026, 12, 30), '18:00', '19:00', '#1D4ED8', '💰'),
    ]
    for tit, d, h, f, cor, em in comp:
        criar(f'users/{uid}/reminders/demo_{uuid.uuid4().hex[:12]}', {
            'type': 'compromisso', 'title': tit, 'notes': '', 'linkLocalizacao': '', 'contatoWhatsApp': '',
            'date': dt.datetime(d.year, d.month, d.day, 3, 0, 0), 'time': h, 'endTime': f, 'colorHex': cor,
            'status': 'EM_ABERTO', 'done': False, 'createdAt': agora, 'agendaLoginDaySyncAt': agora,
            'commitmentSymbol': f'emoji:{em}', 'demo': True})

    g1 = 'demo_viagem'
    criar(f'users/{uid}/goals/{g1}', {'title': 'Viagem em família', 'targetAmount': 8000.0, 'financeAccountId': conta,
          'dueDate': dia(2027, 7, 1), 'reminderAporte': True, 'status': 'active', 'category': 'viagem',
          'priority': 'alta', 'interestRateMonthly': 0, 'planType': 'classic', 'emoji': '✈️', 'createdAt': agora, 'demo': True})
    for v, d in ((800.0, dia(2026, 10, 5)), (600.0, dia(2026, 11, 5)), (700.0, dia(2026, 12, 5))):
        criar(f'users/{uid}/goals/{g1}/contributions/demo_{uuid.uuid4().hex[:10]}',
              {'amount': v, 'date': d, 'createdAt': agora, 'kind': 'deposit'})
    g2 = 'demo_52semanas'
    semanas = list(range(1, 13))
    criar(f'users/{uid}/goals/{g2}', {'title': 'Reserva de emergência — 52 semanas', 'targetAmount': 6890.0,
          'financeAccountId': conta, 'dueDate': dia(2027, 9, 24), 'reminderAporte': True, 'status': 'active',
          'category': 'personalizada', 'priority': 'alta', 'interestRateMonthly': 0, 'planType': '52weeks',
          'planStartDate': dia(2026, 9, 26), 'weeklyIncrement': 5.0, 'weeksPaid': semanas, 'emoji': '🐷',
          'createdAt': agora, 'demo': True})
    for s in semanas:
        criar(f'users/{uid}/goals/{g2}/contributions/demo_s{s:02d}', {'amount': 5.0 * s,
              'date': dia(2026, 9, 26) + dt.timedelta(days=7 * (s - 1)), 'createdAt': agora, 'kind': 'deposit',
              'chosenWeeks': [s]})

    criar(f'users/{uid}/investimentos/demo_cdb', {'nome': 'CDB 110% do CDI', 'tipo': 'cdb', 'indexador': 'cdi',
          'taxa': 110.0, 'banco': 'Nubank', 'contaId': conta, 'contaNome': 'Nubank', 'vencimento': '2028-12-15',
          'liquidezDiaria': True, 'valorAtual': 0.0, 'valorAtualEm': '', 'metaId': '', 'ativo': True, 'avisos': True,
          'movimentos': [{'id': 'm1', 'tipo': 'aporte', 'data': '2026-06-15', 'valor': 5000.0, 'transacoes': [], 'origem': 'app'},
                         {'id': 'm2', 'tipo': 'aporte', 'data': '2026-11-10', 'valor': 1500.0, 'transacoes': [], 'origem': 'app'}],
          'avisosEnviados': [], 'origem': 'app', 'criadoEm': agora, 'atualizadoEm': agora, 'demo': True})

    r = req(tok, f'{BASE}:commit', {'writes': writes}, 'POST')
    print('gravados:', len(r.get('writeResults', [])))


if __name__ == '__main__':
    main(sys.argv[1])
