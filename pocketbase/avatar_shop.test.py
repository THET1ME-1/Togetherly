"""Живая проверка покупок аватара «Дней вместе» (13.12.2026) тестовой парой.

    python3 pocketbase/avatar_shop.test.py

Проверяет на проде: вещь в подарок один раз, повторный подарок — отказ,
покупка за монеты, поцелуй в подарок партнёру, чужую пару — отказ. Тестовой
паре остаются купленные ключи и списанные монеты — это её назначение.
Входы — ~/keys/togetherly-test-pair.txt (пароль не печатается).
"""
import json
import re
import sys
import urllib.error
import urllib.request

BASE = 'https://togetherly.day'
txt = open('/home/alelx/keys/togetherly-test-pair.txt', encoding='utf-8').read()
rows = re.findall(r'^([AB]): (\S+) / (\S+)\s+id (\S+)', txt, re.M)
PAIR = re.search(r'Пара: (\S+)', txt).group(1)
acc = {r[0]: {'email': r[1], 'pw': r[2], 'id': r[3]} for r in rows}


def call(method, path, body=None, token=None):
    req = urllib.request.Request(BASE + path, method=method, data=json.dumps(body).encode() if body is not None else None)
    req.add_header('content-type', 'application/json')
    if token:
        req.add_header('authorization', token)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.status, json.loads(r.read() or b'{}')
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b'{}')


for k, a in acc.items():
    s, j = call('POST', '/api/collections/users/auth-with-password', {'identity': a['email'], 'password': a['pw']})
    assert s == 200, (k, s)
    a['token'] = j['token']
    a['owned'] = json.loads(j['record'].get('owned_features') or '[]') if isinstance(j['record'].get('owned_features'), str) else (j['record'].get('owned_features') or [])
    a['coins'] = j['record'].get('coins', 0)

A, B = acc['A'], acc['B']
ok = 0


def check(name, cond, extra=''):
    global ok
    print(('✓' if cond else '✗'), name, extra)
    if cond:
        ok += 1
    else:
        sys.exit(1)


buy = lambda who, fid: call('POST', '/api/coins/purchase-feature', {'featureId': fid}, who['token'])

# подарок: одна вещь даром, если ещё не брали
if 'ava_first' not in A['owned']:
    s, j = buy(A, 'ava_first:ava:top_stand')
    check('вещь в подарок', s == 200 and 'ava:top_stand' in j.get('ownedFeatures', []) and 'ava_first' in j['ownedFeatures'] and j['coins'] == A['coins'], str(s))
s, j = buy(A, 'ava_first:ava:top_cuff')
check('второй подарок — отказ', s == 409 and j.get('error') == 'first_used', str(s))
s, j = buy(A, 'ava_first:days_widget_photos')
check('подарок не из аватара — отказ', s == 400, str(s))

# покупка за монеты
s, j = buy(A, 'ava:acc_glasses')
if j.get('alreadyOwned'):
    check('очки уже куплены', s == 200)
elif s == 402:
    check('не хватает монет — 402', j.get('error') == 'insufficient')
else:
    check('очки за 20 монет', s == 200 and 'ava:acc_glasses' in j['ownedFeatures'], str(s))

# поцелуй партнёру
s, j = buy(A, 'ava_kiss@' + PAIR)
check('поцелуй партнёру', s in (200, 402), f'{s} {j}')
if s == 200:
    s2, me = call('POST', '/api/collections/users/auth-refresh', {}, B['token'])
    owned = me['record'].get('owned_features') or []
    owned = json.loads(owned) if isinstance(owned, str) else owned
    check('поцелуй лёг партнёру', 'ava:acc_kiss' in owned)
s, j = buy(A, 'ava_kiss@неттакойпары')
check('чужая пара — отказ', s == 403, str(s))
s, j = buy(A, 'ava:back_b9')
check('незнакомая вещь — отказ', s == 400, str(s))
print('проверок пройдено:', ok)
