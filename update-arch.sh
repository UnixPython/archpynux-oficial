#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Script de actualización integral y limpieza profunda para Arch Linux + yay
# Uso:
#   ./arch_maint.sh          -> Actualización completa + limpieza segura
#   ./arch_maint.sh --deep   -> Incluye limpieza agresiva de cachés y logs
# ==============================================================================

DEEP_CLEAN=false
if [[ "${1:-}" == "--deep" ]]; then
    DEEP_CLEAN=true
fi

# Colores para salida legible
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly BLUE='\033[0;34m'
readonly NC='\033[0m'

log_info()  { echo -e "${BLUE}[INFO]${NC} $*"; }
log_ok()    { echo -e "${GREEN}[OK]${NC} $*"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[ERR]${NC} $*" >&2; }

require_cmd() {
    if ! command -v "$1" >/dev/null 2>&1; then
        log_error "Comando requerido no encontrado: $1"
        exit 1
    fi
}

cleanup_on_exit() {
    local exit_code=$?
    if [[ $exit_code -ne 0 ]]; then
        log_error "El script terminó con código de error $exit_code."
    fi
}
trap cleanup_on_exit EXIT

require_cmd sudo
require_cmd pacman
require_cmd update-ca-trust

# Evitar ejecutar todo el script como root si se va a usar yay
if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    log_error "No ejecutes este script directamente como root. Ejecútalo como usuario normal; usará sudo cuando sea necesario."
    exit 1
fi

# Mantener viva la sesión sudo durante procesos largos
sudo -v
(
    while true; do
        sudo -n true 2>/dev/null || exit 0
        sleep 50
    done
) &
SUDO_KEEPALIVE_PID=$!
trap 'kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true; cleanup_on_exit' EXIT

echo "=================================================================="
echo " 1. ACTUALIZACIÓN DE KEYRINGS, CERTIFICADOS Y REPOSITORIOS (PACMAN)"
echo "=================================================================="

log_info "Sincronizando bases de datos y actualizando archlinux-keyring primero..."
sudo pacman -Sy --noconfirm archlinux-keyring

log_info "Refrescando y poblando claves GPG de pacman..."
sudo pacman-key --populate archlinux
# Si necesitas forzar actualización de claves desde servidores (puede tardar):
# sudo pacman-key --refresh-keys

log_info "Actualizando certificados CA del sistema..."
sudo pacman -S --needed --noconfirm ca-certificates ca-certificates-mozilla ca-certificates-utils 2>/dev/null || true
sudo update-ca-trust extract --output /etc/ca-certificates/extracted

log_info "Ejecutando actualización completa del sistema (pacman -Syu)..."
sudo pacman -Syu

echo ""
echo "=================================================================="
echo " 2. ACTUALIZACIÓN DE PAQUETES AUR (YAY)"
echo "=================================================================="

HAS_YAY=false
if command -v yay >/dev/null 2>&1; then
    HAS_YAY=true
    log_info "Actualizando paquetes AUR con yay..."
    yay -Syu --answerclean None --answerdiff None || log_warn "yay reportó advertencias o no hubo cambios."
else
    log_warn "yay no está instalado; se omite la sección AUR."
fi

echo ""
echo "=================================================================="
echo " 3. LIMPIEZA DE HUÉRFANOS Y CACHÉS (PACMAN + YAY)"
echo "=================================================================="

# Eliminar paquetes huérfanos (dependencias ya no requeridas por ningún paquete)
orphans_cmd=(pacman -Qtdq)
if mapfile -t orphans < <("${orphans_cmd[@]}" 2>/dev/null) && [[ ${#orphans[@]} -gt 0 ]]; then
    log_info "Paquetes huérfanos detectados: ${orphans[*]}"
    sudo pacman -Rns "${orphans[@]}"
else
    log_ok "No hay paquetes huérfanos."
fi

# Limpiar caché de pacman usando paccache (pacman-contrib) si está disponible
if command -v paccache >/dev/null 2>&1; then
    if [[ "$DEEP_CLEAN" == true ]]; then
        log_warn "Limpieza profunda activada: eliminando TODAS las versiones antiguas de la caché de pacman..."
        sudo paccache -rk0
    else
        log_info "Conservando la última versión de cada paquete en caché de pacman..."
        sudo paccache -rk1
    fi
    log_info "Eliminando caché de paquetes desinstalados..."
    sudo paccache -ruk0
else
    log_warn "paccache no encontrado (instala 'pacman-contrib' para limpieza granular de caché)."
    if [[ "$DEEP_CLEAN" == true ]]; then
        sudo pacman -Scc --noconfirm
    fi
fi

# Limpieza de yay y caché de compilación AUR
if [[ "$HAS_YAY" == true ]]; then
    log_info "Limpiando dependencias huérfanas y caché de yay..."
    if [[ "$DEEP_CLEAN" == true ]]; then
        yay -Yc --noconfirm || true
        yay -Scc --noconfirm || true
    else
        yay -Yc || true
        # Limpia archivos fuente/build antiguos en ~/.cache/yay conservando lo necesario
        if [[ -d "$HOME/.cache/yay" ]]; then
            find "$HOME/.cache/yay" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
        fi
    fi
fi

echo ""
echo "=================================================================="
echo " 4. LIMPIEZA ADICIONAL DEL SISTEMA (JOURNALD / CACHÉ USUARIO)"
echo "=================================================================="

if command -v journalctl >/dev/null 2>&1; then
    if [[ "$DEEP_CLEAN" == true ]]; then
        log_info "Rotando y recortando logs del systemd journal a los últimos 3 días..."
        sudo journalctl --rotate
        sudo journalctl --vacuum-time=3d
    else
        log_info "Recortando logs del systemd journal a máximo 200M..."
        sudo journalctl --vacuum-size=200M
    fi
fi

if [[ "$DEEP_CLEAN" == true ]]; then
    log_info "Limpiando caché de miniaturas y archivos temporales del usuario..."
    rm -rf "${HOME:?}/.cache/thumbnails/"* 2>/dev/null || true
    sudo find /tmp /var/tmp -mindepth 1 -mtime +7 -exec rm -rf -- {} + 2>/dev/null || true
fi

log_ok "Mantenimiento completado."
