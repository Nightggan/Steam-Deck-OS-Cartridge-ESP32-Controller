# Instalacion del servicio bash + systemd (SteamOS)

## 1) Copiar script al host

```bash
sudo mkdir -p /opt/steamdeck-cartridge
sudo cp eject_cartridge_service.sh /opt/steamdeck-cartridge/
sudo chmod +x /opt/steamdeck-cartridge/eject_cartridge_service.sh
```

## 2) Instalar unidad systemd

```bash
sudo cp eject-cartridge.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now eject-cartridge.service
```

## 3) Ver estado y logs

```bash
systemctl status eject-cartridge.service
journalctl -u eject-cartridge.service -f
```

## 4) Ajustar configuracion

Edita variables en la unidad para cambiar puerto/configuracion serial:
- `SERIAL_PORT` (usa `auto` para autodeteccion o un puerto fijo como `/dev/ttyACM0`)
- `BAUD_RATE`
- `PROBE_TIMEOUT_SEC` (segundos de espera por respuesta `ALIVE` durante el handshake)
- `PROBE_MAX_ATTEMPTS` (cantidad de intentos de `HELLO` por puerto)
- `EXCLUDE_PORT_REGEX` (regex para excluir puertos del escaneo, por defecto filtra Valve/Steam Controller)
- `ENABLE_DEVICE_POWEROFF` (`0` recomendado; usar `1` solo si quieres cortar energia del lector tras expulsar)

Seleccion de unidad para expulsar:

- El script detecta la primera particion removible montada que tenga `launch.sh` en la raiz.
- Si no encuentra ninguna, responde `ERROR` al ESP32.

Modo recomendado:

- Deja `SERIAL_PORT=auto` para que el script pruebe en este orden:
	- `/dev/serial/by-id/*`
	- `/dev/ttyACM*`
	- `/dev/ttyUSB*`
- Valor recomendado inicial: `PROBE_TIMEOUT_SEC=2` y `PROBE_MAX_ATTEMPTS=3`.
- El filtro por defecto evita puertos de Valve para no hacer probes innecesarios.
- Recomendado: `ENABLE_DEVICE_POWEROFF=0` para que SteamOS detecte nuevas inserciones sin reiniciar.

Despues de cambios:

```bash
sudo systemctl daemon-reload
sudo systemctl restart eject-cartridge.service
```

## Notas de health/recovery

- `Restart=always`: reinicia si el proceso termina o falla.
- `WatchdogSec=20`: systemd reinicia si deja de recibir heartbeats (`WATCHDOG=1`).
- El script envia heartbeats en cada iteracion del loop.
