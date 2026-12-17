#!/bin/sh
# Конец распродажи Togetherly+ на lava: вернуть цену тарифа и снять подпись
# старой цены. Лежит на сервере в /opt/plus_sale, зовётся таймером
# plus-sale-restore вместе с возвратом цен Google Play.
set -e
DROP=/etc/systemd/system/pocketbase.service.d
KEY=$(grep -h LAVA_API_KEY $DROP/*.conf | head -1 | sed -E 's/.*LAVA_API_KEY=([^" ]+).*/\1/')

# Прежняя цена основного тарифа
code=$(curl -s -o /tmp/plus_sale_lava.out -w '%{http_code}' -X PATCH \
  -H "X-Api-Key: $KEY" -H 'Content-Type: application/json' \
  https://gate.lava.top/api/v2/products/ec861b44-a4b7-49e3-aa0e-e4608abdb0f0 \
  -d '{"offers":[{"id":"40364f0a-b0c5-44e8-8380-55d9cf492bb6","prices":[{"amount":900,"currency":"RUB"},{"amount":10,"currency":"EUR"},{"amount":10,"currency":"USD"}]}]}')
echo "$(date '+%F %T') lava: цена тарифа → $code $(head -c 300 /tmp/plus_sale_lava.out)"
[ "$code" = 200 ]

# Без подписи старой цены витрина перестаёт показывать скидку
rm -f $DROP/plus-sale.conf
systemctl daemon-reload
systemctl restart pocketbase
echo "$(date '+%F %T') lava: подпись скидки снята, PocketBase перезапущен"
