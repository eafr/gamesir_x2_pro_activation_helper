#!/usr/bin/env bash
set -uo pipefail

if [[ ! -t 0 ]]; then
  for term in foot alacritty kitty xfce4-terminal konsole gnome-terminal x-terminal-emulator; do
    if command -v "$term" >/dev/null 2>&1; then
      exec "$term" -e bash "$0" "$@"
    fi
  done
fi

REMOTE_SCRIPT="/sdcard/Android/data/com.xiaoji.xtouch.google/files/xiaoji.bash"
REMOTE_LOG="/data/local/tmp/com.xiaoji.xtouch.google_log.txt"
PAIR_CODE=""

pause_before_exit() {
  read -r -p "Presioná Enter para cerrar..." _ || true
}

fail() {
  echo "ERROR: $*"
  pause_before_exit
  exit 1
}

valid_endpoint() {
  local endpoint="$1"
  local ip port octet
  local -a octets

  [[ "$endpoint" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}:[0-9]{1,5}$ ]] || return 1
  ip="${endpoint%:*}"
  port="${endpoint##*:}"
  IFS='.' read -r -a octets <<< "$ip"
  for octet in "${octets[@]}"; do
    (( 10#$octet <= 255 )) || return 1
  done
  (( 10#$port >= 1 && 10#$port <= 65535 ))
}

add_connect_candidate() {
  local value="$1"
  local existing

  [[ -n "$value" ]] || return 0
  for existing in "${CONNECT_CANDIDATES[@]}"; do
    [[ "$existing" == "$value" ]] && return 0
  done
  CONNECT_CANDIDATES+=("$value")
}

add_pair_candidate() {
  local value="$1"
  local existing

  [[ -n "$value" ]] || return 0
  for existing in "${PAIR_CANDIDATES[@]}"; do
    [[ "$existing" == "$value" ]] && return 0
  done
  PAIR_CANDIDATES+=("$value")
}

find_mdns_endpoint() {
  local service="$1"
  local phone_ip="$2"
  local listing="$3"

  printf '%s\n' "$listing" |
    awk -v service="$service" -v ip="$phone_ip" \
      '$2 == service && index($3, ip ":") == 1 { print $3; exit }'
}

try_connect() {
  local endpoint="$1"

  adb connect "$endpoint" >/dev/null 2>&1 || true
  [[ "$(adb -s "$endpoint" get-state 2>/dev/null || true)" == "device" ]]
}

echo "=== Activar GameSir / V-Touch por Wi-Fi ==="
echo "La PC y el celular deben estar en la misma Wi-Fi."
echo "Ingresá los dos IP:puerto en cualquier orden."
echo

command -v adb >/dev/null 2>&1 || fail "No encuentro adb (Android platform-tools)."

read -r -p "Primer IP:puerto: " ENDPOINT_1 || fail "Faltó el primer IP:puerto."
read -r -p "Segundo IP:puerto: " ENDPOINT_2 || fail "Faltó el segundo IP:puerto."
read -r -s -p "Código temporal (Enter si ya están emparejados): " PAIR_CODE || true
printf '\n'

valid_endpoint "$ENDPOINT_1" || fail "El primer dato no tiene formato IPv4:puerto."
valid_endpoint "$ENDPOINT_2" || fail "El segundo dato no tiene formato IPv4:puerto."
[[ "$ENDPOINT_1" != "$ENDPOINT_2" ]] || fail "Ingresaste dos veces el mismo IP:puerto."

PHONE_IP="${ENDPOINT_1%:*}"
[[ "${ENDPOINT_2%:*}" == "$PHONE_IP" ]] || fail "Los dos puertos deben pertenecer a la misma IP del celular."

adb start-server >/dev/null 2>&1 || fail "No pude iniciar adb."

MDNS_LIST="$(adb mdns services 2>/dev/null || true)"
MDNS_PAIR="$(find_mdns_endpoint "_adb-tls-pairing._tcp" "$PHONE_IP" "$MDNS_LIST")"
MDNS_CONNECT="$(find_mdns_endpoint "_adb-tls-connect._tcp" "$PHONE_IP" "$MDNS_LIST")"

declare -a CONNECT_CANDIDATES=()
add_connect_candidate "$MDNS_CONNECT"
add_connect_candidate "$ENDPOINT_1"
add_connect_candidate "$ENDPOINT_2"

DEVICE=""
for endpoint in "${CONNECT_CANDIDATES[@]}"; do
  if try_connect "$endpoint"; then
    DEVICE="$endpoint"
    break
  fi
done

if [[ -z "$DEVICE" && -n "$PAIR_CODE" ]]; then
  declare -a PAIR_CANDIDATES=()
  add_pair_candidate "$MDNS_PAIR"
  add_pair_candidate "$ENDPOINT_1"
  add_pair_candidate "$ENDPOINT_2"

  PAIRED_ENDPOINT=""
  for endpoint in "${PAIR_CANDIDATES[@]}"; do
    if output="$(adb pair "$endpoint" "$PAIR_CODE" 2>&1)"; then
      printf '%s\n' "$output"
      PAIRED_ENDPOINT="$endpoint"
      break
    fi
    echo "No era el puerto de emparejamiento: $endpoint"
  done
  unset PAIR_CODE

  [[ -n "$PAIRED_ENDPOINT" ]] || fail "No pude emparejar. Reabrí la ventana de emparejamiento y usá el código vigente."

  MDNS_LIST="$(adb mdns services 2>/dev/null || true)"
  MDNS_CONNECT="$(find_mdns_endpoint "_adb-tls-connect._tcp" "$PHONE_IP" "$MDNS_LIST")"
  declare -a CONNECT_CANDIDATES=()
  add_connect_candidate "$MDNS_CONNECT"
  add_connect_candidate "$ENDPOINT_1"
  add_connect_candidate "$ENDPOINT_2"

  for endpoint in "${CONNECT_CANDIDATES[@]}"; do
    [[ "$endpoint" == "$PAIRED_ENDPOINT" ]] && continue
    if try_connect "$endpoint"; then
      DEVICE="$endpoint"
      break
    fi
  done
fi

[[ -n "$DEVICE" ]] || fail "No pude conectar ADB. Revisá que Depuración inalámbrica siga activa y que ambos estén en la misma Wi-Fi."

echo "ADB conectado a $DEVICE"
adb -s "$DEVICE" shell test -r "$REMOTE_SCRIPT" || fail "No encuentro el activador de GameSir en el celular."

echo "[1/2] Activando GameSir / V-Touch..."
if output="$(adb -s "$DEVICE" shell sh "$REMOTE_SCRIPT" pc pc 1.2.3 2>&1)"; then
  [[ -z "$output" ]] || printf '%s\n' "$output"
else
  printf '%s\n' "$output"
  fail "Falló el activador remoto."
fi

sleep 1
LOG="$(adb -s "$DEVICE" shell tail -n 10 "$REMOTE_LOG" 2>/dev/null | tr -d '\r' || true)"
echo "[2/2] Registro del teléfono:"
printf '%s\n' "$LOG"

if grep -qi "xiaoji server start success" <<< "$LOG"; then
  echo "OK. El servidor GameSir/V-Touch está activo; probá el joystick en GameSir."
else
  fail "No pude confirmar 'xiaoji server start success' en el registro."
fi

echo "Si reiniciás el celular, volvé a ejecutar este lanzador."
pause_before_exit
