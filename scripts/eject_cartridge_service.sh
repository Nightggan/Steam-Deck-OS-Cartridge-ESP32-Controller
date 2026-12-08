#!/usr/bin/env bash
set -u
shopt -s nullglob

# --- CONFIGURATION ---
# Set SERIAL_PORT=auto to autodetect.
SERIAL_PORT="${SERIAL_PORT:-auto}"
BAUD_RATE="${BAUD_RATE:-9600}"
READ_TIMEOUT_SEC="${READ_TIMEOUT_SEC:-1}"
PROBE_TIMEOUT_SEC="${PROBE_TIMEOUT_SEC:-1}"
PROBE_MAX_ATTEMPTS="${PROBE_MAX_ATTEMPTS:-2}"
EXCLUDE_PORT_REGEX="${EXCLUDE_PORT_REGEX:-(Valve|Steam_Controller|Steam-Controller|Valve_Software)}"
ENABLE_DEVICE_POWEROFF="${ENABLE_DEVICE_POWEROFF:-0}"
CURRENT_SERIAL_PORT=""
TARGET_DEVICE_PATH=""
TARGET_MOUNTPOINT=""
SERIAL_BOUND=0

log() {
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
}

notify_ready() {
  if command -v systemd-notify >/dev/null 2>&1; then
    systemd-notify --ready --status="Running: serial ${CURRENT_SERIAL_PORT}"
  fi
}

notify_watchdog() {
  if command -v systemd-notify >/dev/null 2>&1; then
    systemd-notify WATCHDOG=1 >/dev/null 2>&1 || true
  fi
}

unmount_device() {
  if ! find_launch_device; then
    log "No se encontro unidad removible montada con launch.sh en la raiz."
    return 1
  fi

  log "Intentando desmontar ${TARGET_DEVICE_PATH} (montaje: ${TARGET_MOUNTPOINT})..."

  if udisksctl unmount -b "${TARGET_DEVICE_PATH}" >/tmp/eject_unmount.out 2>/tmp/eject_unmount.err; then
    log "Desmontaje exitoso."

    # Optional power-off. Disabled by default because some readers are not
    # re-enumerated automatically by SteamOS after powering off the device.
    if [[ "${ENABLE_DEVICE_POWEROFF}" == "1" ]]; then
      udisksctl power-off -b "${TARGET_DEVICE_PATH}" >/tmp/eject_poweroff.out 2>/tmp/eject_poweroff.err || true
    fi
    return 0
  fi

  log "No se pudo desmontar (posible juego en uso): $(tr -d '\n' </tmp/eject_unmount.err)"
  return 1
}

mount_inserted_device() {
  local device="/dev/sdb1"
  local mountpoint
  local mount_output
  local reset_output
  local attempt=1
  local max_attempts=10

  sleep 1

  log "Reiniciando el lector USB con /usr/bin/usbreset 05e3:0749..."
  if reset_output="$(/usr/bin/usbreset 05e3:0749 2>&1)"; then
    log "Reset del lector USB completado: ${reset_output}"
  else
    log "No se pudo reiniciar el lector USB: ${reset_output}"
  fi

  while (( attempt <= max_attempts )); do
    if [[ ! -b "${device}" ]]; then
      log "Intento ${attempt}/${max_attempts}: ${device} aun no existe."
    elif mountpoint="$(lsblk -nrpo MOUNTPOINT "${device}" 2>/dev/null)"; then
      if [[ -n "${mountpoint//[[:space:]]/}" ]]; then
        log "${device} esta montado en ${mountpoint}."
        return 0
      fi

      log "Intento ${attempt}/${max_attempts}: ${device} no esta montado. Intentando montaje manual..."
      if mount_output="$(udisksctl mount -b "${device}" 2>&1)"; then
        log "Solicitud de montaje exitosa: ${mount_output}"
      else
        log "Fallo el intento de montaje ${attempt}/${max_attempts}: ${mount_output}"
      fi

      if mountpoint="$(lsblk -nrpo MOUNTPOINT "${device}" 2>/dev/null)" &&
          [[ -n "${mountpoint//[[:space:]]/}" ]]; then
        log "${device} quedo montado en ${mountpoint}."
        return 0
      fi
    else
      log "Intento ${attempt}/${max_attempts}: no se pudo consultar el estado de ${device}."
    fi

    ((attempt++))
    if (( attempt <= max_attempts )); then
      sleep 1
    fi
  done

  log "No se pudo montar ${device} tras ${max_attempts} intentos."
  return 1
}

find_launch_device() {
  local line
  local -A removable_disks=()

  TARGET_DEVICE_PATH=""
  TARGET_MOUNTPOINT=""

  # First pass: collect removable disks.
  while IFS= read -r line; do
    unset NAME TYPE RM PKNAME MOUNTPOINT
    eval "${line}"

    if [[ "${TYPE:-}" == "disk" && "${RM:-0}" == "1" ]]; then
      removable_disks["${NAME}"]=1
    fi
  done < <(lsblk -P -p -o NAME,TYPE,RM,PKNAME,MOUNTPOINT)

  # Second pass: pick the first mounted removable partition containing launch.sh.
  while IFS= read -r line; do
    unset NAME TYPE RM PKNAME MOUNTPOINT
    eval "${line}"

    if [[ "${TYPE:-}" != "part" || -z "${MOUNTPOINT:-}" ]]; then
      continue
    fi

    if [[ "${RM:-0}" != "1" && -z "${removable_disks[${PKNAME:-}]:-}" ]]; then
      continue
    fi

    if [[ -f "${MOUNTPOINT}/launch.sh" ]]; then
      TARGET_DEVICE_PATH="${NAME}"
      TARGET_MOUNTPOINT="${MOUNTPOINT}"
      return 0
    fi
  done < <(lsblk -P -p -o NAME,TYPE,RM,PKNAME,MOUNTPOINT)

  return 1
}

configure_serial() {
  stty -F "${CURRENT_SERIAL_PORT}" "${BAUD_RATE}" raw -echo -echoe -echok -echoctl -echoke -icanon min 1 time 0
}

open_serial_fd() {
  exec 3<>"${CURRENT_SERIAL_PORT}"
}

normalize_serial_line() {
  local raw="$1"
  local normalized

  normalized="${raw//$'\r'/}"
  normalized="${normalized//$'\0'/}"
  printf '%s' "${normalized}"
}

gather_serial_candidates() {
  local candidates=()
  local filtered=()
  local by_id
  local acm
  local usb
  local candidate

  if [[ "${SERIAL_PORT}" != "auto" ]]; then
    if [[ -e "${SERIAL_PORT}" ]]; then
      candidates+=("${SERIAL_PORT}")
    fi
  else
    for by_id in /dev/serial/by-id/*; do
      candidates+=("${by_id}")
    done

    for acm in /dev/ttyACM*; do
      candidates+=("${acm}")
    done

    for usb in /dev/ttyUSB*; do
      candidates+=("${usb}")
    done
  fi

  for candidate in "${candidates[@]}"; do
    if should_exclude_port "${candidate}"; then
      log "Descartando puerto por filtro: ${candidate}"
      continue
    fi
    filtered+=("${candidate}")
  done

  printf '%s\n' "${filtered[@]}"
}

should_exclude_port() {
  local port="$1"
  local props

  if [[ "${port}" =~ ${EXCLUDE_PORT_REGEX} ]]; then
    return 0
  fi

  if props="$(udevadm info -q property -n "${port}" 2>/dev/null)"; then
    if printf '%s' "${props}" | grep -Eiq '^ID_VENDOR=.*(Valve|Steam)|^ID_VENDOR_FROM_DATABASE=.*(Valve|Steam)|^ID_MODEL=.*(Steam|Controller)|^ID_MODEL_FROM_DATABASE=.*(Steam|Controller)'; then
      return 0
    fi
  fi

  return 1
}

probe_serial_port() {
  local port="$1"
  local probe_fd
  local line
  local normalized
  local attempt=1
  local start_ts

  if ! stty -F "${port}" "${BAUD_RATE}" raw -echo -echoe -echok -echoctl -echoke -icanon min 1 time 0 2>/dev/null; then
    return 1
  fi

  if ! exec {probe_fd}<>"${port}"; then
    return 1
  fi

  while (( attempt <= PROBE_MAX_ATTEMPTS )); do
    printf 'HELLO\n' >&${probe_fd}
    start_ts=${SECONDS}

    while (( SECONDS - start_ts < PROBE_TIMEOUT_SEC )); do
      if IFS= read -r -t 0.2 line <&${probe_fd}; then
        normalized="$(normalize_serial_line "${line}")"
        if [[ "${normalized}" == ALIVE* ]]; then
          exec {probe_fd}>&-
          exec {probe_fd}<&-
          return 0
        fi
      fi
    done

    ((attempt++))
  done

  exec {probe_fd}>&-
  exec {probe_fd}<&-
  return 1
}

resolve_serial_port() {
  local candidate

  # Keep current binding if still present.
  if [[ "${SERIAL_BOUND}" == "1" && -n "${CURRENT_SERIAL_PORT}" && -e "${CURRENT_SERIAL_PORT}" ]]; then
    return 0
  fi

  while IFS= read -r candidate; do
    [[ -z "${candidate}" ]] && continue

    log "Probando puerto serial: ${candidate}"
    if probe_serial_port "${candidate}"; then
      CURRENT_SERIAL_PORT="${candidate}"
      SERIAL_BOUND=1
      log "Handshake valido recibido en ${CURRENT_SERIAL_PORT}."
      return 0
    fi
  done < <(gather_serial_candidates)

  if [[ "${SERIAL_PORT}" != "auto" ]]; then
    log "SERIAL_PORT fijo sin handshake valido: ${SERIAL_PORT}"
  fi

  SERIAL_BOUND=0
  CURRENT_SERIAL_PORT=""
  return 1
}

send_line() {
  local message="$1"
  printf '%s\n' "${message}" >&3
}

process_command() {
  local line="$1"
  local normalized

  normalized="$(normalize_serial_line "${line}")"

  if [[ "${normalized}" == "Cartucho insertado" ]]; then
    log "Cartucho insertado. Esperando 1s, reiniciando el lector y luego reintentando el montaje de /dev/sdb1 hasta 10 veces..."
    mount_inserted_device
    return
  fi

  # Ignore debug/status chatter emitted by the ESP32 on the same serial link.
  case "${normalized}" in
    ""|"Botón de expulsión liberado"|"Cartucho ejectado"|"Host sin respuesta (ALIVE). Se asume apagado."|"Host apagado. Se permite la expulsión."|"El juego puede ser expulsado de manera segura."|"Error: El juego aún está en uso y no se puede expulsar."|"Timeout: SteamOS no respondió a tiempo."|"Respuesta inesperada al HELLO.")
      return
      ;;
  esac

  case "${normalized}" in
    HELLO*)
      log "HELLO recibido. Respondiendo ALIVE..."
      send_line "ALIVE"
      ;;
    EJECT_STATUS*)
      log "EJECT_STATUS recibido. Solicitando desmontaje a SteamOS..."
      if unmount_device; then
        log "Desmontaje OK. Enviando SAFE_TO_EJECT..."
        send_line "SAFE_TO_EJECT"
      else
        log "Desmontaje fallo. Enviando ERROR..."
        send_line "ERROR"
      fi
      ;;
    '')
      ;;
    *)
      log "Ignorando mensaje no-protocolo: ${normalized}"
      ;;
  esac
}

main_loop() {
  local line

  while true; do
    if IFS= read -r -t "${READ_TIMEOUT_SEC}" line <&3; then
      process_command "${line}"
    fi

    # Keep systemd watchdog satisfied while loop is healthy.
    notify_watchdog
  done
}

main() {
  log "Iniciando servicio de expulsión (bash + serial)."
  log "Puerto serial (config): ${SERIAL_PORT}, baud: ${BAUD_RATE}"

  while true; do
    if ! resolve_serial_port; then
      log "No se encontro puerto serial utilizable. Reintentando en 2s..."
      sleep 2
      continue
    fi

    log "Puerto serial seleccionado: ${CURRENT_SERIAL_PORT}"

    if ! configure_serial; then
      log "No se pudo configurar el puerto serial. Reintentando en 2s..."
      SERIAL_BOUND=0
      sleep 2
      continue
    fi

    if ! open_serial_fd; then
      log "No se pudo abrir el puerto serial. Reintentando en 2s..."
      SERIAL_BOUND=0
      sleep 2
      continue
    fi

    notify_ready
    log "Escuchando comandos del ESP32..."

    if ! main_loop; then
      log "Loop principal finalizado inesperadamente. Reintentando en 2s..."
    fi

    # If serial connection breaks, close fd and reconnect.
    exec 3>&-
    exec 3<&-
    sleep 2
  done
}

main "$@"
