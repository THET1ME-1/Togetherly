#!/usr/bin/env bash
# Сеть есть, а ответа нет: чтение кэша не должно ждать поиска адреса.
# Отдельное сетевое пространство, запросы DNS уходят в никуда.
cd "$(dirname "$0")/.." || exit 1
# Обёртка snap внутри изоляции не запускается — берём сам SDK.
F="$HOME/snap/flutter/common/flutter/bin/flutter"; [ -x "$F" ] || F=$(command -v flutter)
export HOME F
R=$(mktemp); echo "nameserver 10.9.9.2" > "$R"
for OLD in 1 0; do
  OLD=$OLD unshare -Urnm bash -c "ip link set lo up; ip link add d0 type dummy; ip addr add 10.9.9.1/24 dev d0; ip link set d0 up; ip neigh add 10.9.9.2 lladdr 02:00:00:00:00:02 dev d0; ip route add default via 10.9.9.2; mount --bind $R \$(readlink -f /etc/resolv.conf); sed 's/^hosts:.*/hosts: files dns/' /etc/nsswitch.conf > $R.ns; mount --bind $R.ns /etc/nsswitch.conf; \$F test --no-pub test/services/network/host_lookup_live_probe.dart 2>&1 | grep -E 'БЫЛО|СТАЛО'"
done
rm -f "$R" "$R.ns"
