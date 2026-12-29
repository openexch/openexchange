#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Checks a running demo through its public API: two new accounts trade against the bots and their balances must match their fills."""
import json
import sys
import time
import urllib.error
import urllib.request
import uuid
from decimal import Decimal

API = (sys.argv[1] if len(sys.argv) > 1 else 'http://localhost:3000') + '/api/v2'


def wait_for_market():
    """The exchange opens and the bots fund themselves first; the market is open for the check once BTC trades."""
    for _ in range(120):
        if is_ready() and candles():
            return
        time.sleep(1)
    sys.exit('no trade on BTC-USD within two minutes')


def is_ready():
    """While the exchange starts, the trading screen answers 502 or does not answer at all."""
    try:
        with urllib.request.urlopen(API + '/status', timeout=10) as answer:
            return json.load(answer)['ready']
    except OSError:
        return False


def candles():
    url = API.replace('/api/v2', '/api/candles') + '?marketId=1&interval=1m&limit=5'
    try:
        with urllib.request.urlopen(url, timeout=10) as answer:
            return json.load(answer).get('candles')
    except urllib.error.HTTPError:
        return None


def call(method, path, body=None, token=None):
    headers = {'Content-Type': 'application/json'} if body is not None else {}
    if token:
        headers['Authorization'] = 'Bearer ' + token
    if path == '/orders' and method == 'POST':
        headers['Idempotency-Key'] = str(uuid.uuid4())
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(API + path, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=10) as answer:
            return json.load(answer)
    except urllib.error.HTTPError as error:
        sys.exit(f'{method} {path}: {error.code} {error.read().decode()}')


def balances(token):
    return {row['assetId']: Decimal(row['total']) for row in call('GET', '/balances', token=token)['assets']}


def wait_for_locked(token, asset, amount):
    """The gateway answers balance reads from a short cache, so the change may take a moment to show."""
    for _ in range(20):
        rows = call('GET', '/balances', token=token)['assets']
        locked = next(Decimal(row['locked']) for row in rows if row['assetId'] == asset)
        if locked == Decimal(amount):
            return
        time.sleep(0.5)
    sys.exit(f'{locked} of asset {asset} is on hold, expected {amount}')


def main():
    wait_for_market()
    names = ['check_' + uuid.uuid4().hex[:10] for _ in range(2)]
    seller, buyer = (call('POST', '/auth/register', {'username': n, 'password': uuid.uuid4().hex})['token'] for n in names)
    before = [balances(t) for t in (seller, buyer)]
    # A resting order holds the funds and gives them back when it is cancelled; then both accounts trade with the bots.
    order = {'marketId': '1', 'type': 'LIMIT', 'quantity': '0.001'}
    # Far enough above the market to rest, and inside the 50% price collar.
    far_price = str(int(Decimal(candles()[-1]['close']) * Decimal('1.3')))
    sell = call('POST', '/orders', {**order, 'side': 'SELL', 'price': far_price, 'timeInForce': 'GTC'}, seller)
    assert sell['hold']['amount'] == '0.001', sell
    wait_for_locked(seller, '1', '0.001')
    call('DELETE', '/orders/' + sell['orderId'], token=seller)
    wait_for_locked(seller, '1', '0')
    print('a resting order held 0.001 BTC and its cancellation gave it back')
    call('POST', '/orders', {**order, 'side': 'BUY', 'type': 'MARKET', 'timeInForce': 'IOC'}, buyer)
    call('POST', '/orders', {**order, 'side': 'SELL', 'type': 'MARKET', 'timeInForce': 'IOC'}, seller)
    for _ in range(20):
        time.sleep(0.5)
        fills = [call('GET', '/fills', token=t)['items'] for t in (seller, buyer)]
        if all(sum(Decimal(f['quantity']) for f in rows) == Decimal('0.001') for rows in fills):
            break
    else:
        sys.exit(f'the orders did not fill: {fills}')
    after = [balances(t) for t in (seller, buyer)]
    for sign, rows, was, now in zip((-1, 1), fills, before, after):
        cost = sum(Decimal(f['price']) * Decimal(f['quantity']) for f in rows)
        assert now['1'] - was['1'] == sign * Decimal('0.001'), (was, now)
        assert now['0'] - was['0'] == -sign * cost, (was, now, cost)
        print(f"{'sold' if sign < 0 else 'bought'} 0.001 BTC for {cost} USD, balances match the fills")


if __name__ == '__main__':
    main()
