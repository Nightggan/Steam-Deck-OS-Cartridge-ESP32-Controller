# Instalacion del servicio bash + systemd (SteamOS)

Todas las rutas usadas viven dentro de `$HOME` (servicio de **usuario**, no de sistema). En SteamOS, cualquier carpeta fuera de `/home` (por ejemplo `/opt`, `/usr/local`, `/etc`) puede perder su contenido personalizado tras una actualizacion mayor del sistema operativo, ya que la particion raiz es de solo lectura e inmutable. Por eso este servicio se instala completamente en `~/.local/bin` y `~/.config/systemd/user`, que si persisten entre actualizaciones.

Puedes usar el script `install-service.sh` (automatiza todos los pasos) o seguir el proceso manual:

## 1) Copiar script al host

```bash
mkdir -p ~/.local/bin
cp eject_cartridge_service.sh ~/.local/bin/
chmod +x ~/.local/bin/eject_cartridge_service.sh
```

## 2) Instalar unidad systemd (usuario)

```bash
mkdir -p ~/.config/systemd/user
cp eject-cartridge.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now eject-cartridge.service
```

Para que el servicio arranque sin necesidad de una sesion grafica activa (por ejemplo justo tras el arranque del Deck), habilita linger una sola vez:

```bash
sudo loginctl enable-linger "$USER"
```

## 3) Ver estado y logs

```bash
systemctl --user status eject-cartridge.service
journalctl --user -u eject-cartridge.service -f
```

## 4) Ajustar configuracion

Edita variables en la unidad (`~/.config/systemd/user/eject-cartridge.service`) para cambiar puerto/configuracion serial:
- `SERIAL_PORT` (usa `auto` para autodeteccion o un puerto fijo como `/dev/ttyACM0`)
- `BAUD_RATE`
- `PROBE_TIMEOUT_SEC` (segundos de espera por respuesta `ALIVE` durante el handshake)
- `PROBE_MAX_ATTEMPTS` (cantidad de intentos de `HELLO` por puerto)
- `EXCLUDE_PORT_REGEX` (regex para excluir puertos del escaneo, por defecto filtra Valve/Steam Controller)
- `ENABLE_DEVICE_POWEROFF` (`0` recomendado; usar `1` solo si quieres cortar energia del lector tras expulsar)

Seleccion de unidad para expulsar:

- El script detecta la primera particion removible montada que tenga `launch.sh` en la raiz.
- Si no encuentra ninguna, responde `ERROR` al ESP32.
- Al recibir `Cartucho insertado`, espera 1 segundo, ejecuta una vez `/usr/bin/usbreset 05e3:0749` y comprueba el montaje de `/dev/sdb1` hasta 10 veces (con 1 segundo entre intentos), solicitando el montaje con `udisksctl` cuando sea necesario. Si el reset no puede ejecutarse, registra el error y continua de todos modos con los intentos de montaje.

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
systemctl --user daemon-reload
systemctl --user restart eject-cartridge.service
```

## Notas de health/recovery

- `Restart=always`: reinicia si el proceso termina o falla.
- `WatchdogSec=20`: systemd reinicia si deja de recibir heartbeats (`WATCHDOG=1`).
- El script envia heartbeats en cada iteracion del loop.
