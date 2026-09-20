#!/bin/bash
set -u
ORIGEN="$(cd "$(dirname "$0")" && pwd)"
BIN_DIR="$HOME/.local/bin"
UNIT_DIR="$HOME/.config/systemd/user"
DESTINOSERVSH="$BIN_DIR/eject_cartridge_service.sh"
DESTINOSERV="$UNIT_DIR/eject-cartridge.service"
echo "                                                  "
echo "=================================================="
echo "            INICIANDO CHEQUEO PREVIO              "
echo "=================================================="
echo "                                                  "
echo "1. Comprobando si el servicio ya esta instalado..."
if [ -f "$DESTINOSERV" ]; then
    systemctl --user stop eject-cartridge.service 2>/dev/null
    systemctl --user disable eject-cartridge.service 2>/dev/null
    echo "  [OK] Servicio detenido y deshabilitado correctamente..."
else
    echo "  [INFO] No se encontró el servicio instalado previamente. Continuando..."
fi
echo "                                                  "
echo "2. Preparando directorios en $HOME/.local/bin y $HOME/.config/systemd/user (persisten tras actualizaciones de SteamOS, a diferencia de rutas fuera de /home)..."
mkdir -p "$BIN_DIR" "$UNIT_DIR"
echo "                                                  "
echo "================================================================="
echo "  INICIANDO INSTALACION DE SISTEMA DE CARTUCHOS PARA STEAM DECK  "
echo "================================================================="
echo "                                                  "

echo "1. Copiando script para el servicio a la ruta $BIN_DIR/"
if [ -f "$ORIGEN/eject_cartridge_service.sh" ]; then
    cp "$ORIGEN/eject_cartridge_service.sh" "$DESTINOSERVSH"
    chmod +x "$DESTINOSERVSH"
    echo "  [OK] Script copiado correctamente."
else
    echo "  [ERROR] No se encontró el script eject_cartridge_service.sh en la carpeta del script."
    exit 1
fi
echo "                                                  "

echo "2. Copiando archivo de servicio a la ruta $UNIT_DIR/"
if [ -f "$ORIGEN/eject-cartridge.service" ]; then
    cp "$ORIGEN/eject-cartridge.service" "$DESTINOSERV"
    echo "  [OK] Archivo de servicio copiado correctamente."
else
    echo "  [ERROR] No se encontró eject-cartridge.service en la carpeta del script."
    exit 1
fi
echo "                                                  "
echo "3. Recargando daemons de usuario y habilitando servicio..."
systemctl --user daemon-reload
systemctl --user enable eject-cartridge.service
# --no-block: no esperar a READY=1 (el ESP32 puede tardar/estar desconectado durante la instalación)
systemctl --user start --no-block eject-cartridge.service
echo "                                                  "
echo "4. Habilitando linger para que el servicio arranque sin necesidad de sesión activa..."
if command -v loginctl >/dev/null 2>&1; then
    sudo loginctl enable-linger "$USER" 2>/dev/null && echo "  [OK] Linger habilitado para $USER." \
        || echo "  [AVISO] No se pudo habilitar linger automáticamente. Ejecuta manualmente: sudo loginctl enable-linger $USER"
fi
echo "                                                  "
echo "5. Verificando estado del servicio (hasta 15s, puede tardar si el ESP32 aún no está conectado)..."
SERVICE_READY=0
for i in $(seq 1 15); do
    if systemctl --user is-active --quiet eject-cartridge.service; then
        SERVICE_READY=1
        break
    fi
    sleep 1
done
if [ "$SERVICE_READY" -eq 1 ]; then
    echo "  [OK] Servicio eject-cartridge.service está activo."
else
    echo "  [AVISO] El servicio aún no está activo (posiblemente esperando a que se conecte el ESP32)."
    echo "          Con Restart=always seguirá reintentando solo. Verifica el estado con: systemctl --user status eject-cartridge.service"
fi
echo "                                                  "
echo "  [INFO] Ajusta la configuración del servicio si es necesario editando el archivo $DESTINOSERV y luego recargando los daemons con: systemctl --user daemon-reload && systemctl --user restart eject-cartridge.service"
echo "                                                  "
echo "--------------------------------------------------"
echo "          ¡PROCESO FINALIZADO CON ÉXITO!          "
echo "               Servicio instalado.                "
echo "=================================================="