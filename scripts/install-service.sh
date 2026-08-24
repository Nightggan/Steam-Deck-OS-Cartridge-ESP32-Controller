#!/bin/bash
ORIGEN="$(dirname "$0")"
DESTINOSERVSH="/opt/steamdeck-cartridge/eject_cartridge_service.sh"
DESTINOSERV="/etc/systemd/system/eject-cartridge.service"
echo "                                                  "
echo "=================================================="
echo "            INICIANDO CHEQUEO PREVIO              "
echo "=================================================="
echo "                                                  "
echo "1. Comprobando si el script eject_cartridge_service.sh ya existe en /opt/steamdeck-cartridge/..."
if [ -f "$DESTINOSERVSH" ]; then
    systemctl stop eject-cartridge.service
    systemctl disable eject-cartridge.service
    sudo rm "$DESTINOSERVSH"
    echo "  [OK] Servicio detenido y eliminado correctamente..."
else
    echo "  [INFO] No se encontró el script en la ruta destino. Continuando..."
fi

echo "                                                  "
echo "2. Comprobando si el servicio eject-cartridge.service ya existe en /etc/systemd/system/..."
if [ -f "$DESTINOSERV" ]; then
    systemctl stop eject-cartridge.service
    systemctl disable eject-cartridge.service
    sudo rm "$DESTINOSERV"
    echo "  [OK] Servicio detenido y eliminado correctamente..."
else
    echo "  [INFO] No se encontró el servicio en la ruta destino. Continuando..."
fi
echo "                                                  "
echo "3. Desbloqueando sistema de archivos de SteamOS (Seguridad)..."
sudo steamos-readonly disable
echo "                                                  "
echo "================================================================="
echo "  INICIANDO INSTALACION DE SISTEMA DE CARTUCHOS PARA STEAM DECK  "
echo "================================================================="
echo "                                                  "

echo "1. Copiando script para el servicio a la ruta /opt/steamdeck-cartridge/"
if [ -f "$ORIGEN/eject_cartridge_service.sh" ]; then
    sudo mkdir -p /opt/steamdeck-cartridge
    sudo cp "$ORIGEN/eject_cartridge_service.sh" /opt/steamdeck-cartridge/
    sudo chmod +x /opt/steamdeck-cartridge/eject_cartridge_service.sh
    echo "  [OK] Script copiado correctamente."
else
    echo "  [ERROR] No se encontró el script eject_cartridge_service.sh en la carpeta del script."
    exit 0
fi
echo "                                                  "

echo "2. Copiando archivo de servicio a la ruta /etc/systemd/system/"
if [ -f "$ORIGEN/eject-cartridge.service" ]; then
    sudo cp "$ORIGEN/eject-cartridge.service" /etc/systemd/system/
    echo "  [OK] Archivo de servicio copiado correctamente."
else
    echo "  [ERROR] No se encontró eject-cartridge.service en la carpeta del script."
    exit 0
fi
echo "                                                  "
echo "3. Recargando daemons de systemd y habilitando servicio..."
sudo systemctl daemon-reload
sudo systemctl enable --now eject-cartridge.service
echo "                                                  "
echo "4. Verificando estado del servicio..."
if systemctl is-active --quiet eject-cartridge.service; then
    echo "  [OK] Servicio eject-cartridge.service está activo."
else
    echo "  [ERROR] Servicio eject-cartridge.service no está activo. Verifica los logs con: journalctl -u eject-cartridge.service -f"
    exit 0
fi
echo "                                                  "
echo "  [INFO] Ajusta la configuración del servicio si es necesario editando el archivo /etc/systemd/system/eject-cartridge.service y luego recargando los daemons con: sudo systemctl daemon-reload && sudo systemctl restart eject-cartridge.service"
echo "                                                  "
echo "5. Bloqueando sistema de archivos de SteamOS (Seguridad)..."
sudo steamos-readonly enable
echo "                                                  "
echo "--------------------------------------------------"
echo "          ¡PROCESO FINALIZADO CON ÉXITO!          "
echo "               Servicio instalado.                "
echo "=================================================="