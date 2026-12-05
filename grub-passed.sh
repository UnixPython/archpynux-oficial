#!/usr/bin/env bash
set -euo pipefail

CUSTOM_FILE="/etc/grub.d/40_custom"
GRUB_CFG="/boot/grub/grub.cfg"

if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    echo "Ejecútalo como usuario normal (usará sudo internamente)." >&2
    exit 1
fi

for cmd in sudo grub-mkpasswd-pbkdf2 grub-mkconfig; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Falta el comando requerido: $cmd" >&2
        exit 1
    fi
done

sudo -v

echo "1) Establecer o cambiar contraseña de GRUB"
echo "2) Quitar contraseña configurada en $CUSTOM_FILE"
read -r -p "Elige una opción [1/2]: " choice

# Respaldo antes de modificar
BACKUP_FILE="${CUSTOM_FILE}.bak.$(date +%Y%m%d_%H%M%S)"
sudo cp "$CUSTOM_FILE" "$BACKUP_FILE"
echo "Respaldo creado en: $BACKUP_FILE"

case "$choice" in
    1)
        read -r -p "Nombre de superusuario GRUB [arch]: " grub_user
        grub_user="${grub_user:-arch}"

        echo "Introduce la contraseña para '$grub_user':"
        # Extrae la última línea que empieza con grub.pbkdf2.
        hash_line="$(grub-mkpasswd-pbkdf2 | awk '/^grub\.pbkdf2\./ {print $NF}' | tail -n 1)"

        if [[ -z "$hash_line" ]]; then
            echo "No se pudo generar el hash PBKDF2." >&2
            exit 1
        fi

        tmp_file="$(mktemp)"
        trap 'rm -f "$tmp_file"' EXIT

        # Conserva el encabezado de 40_custom y elimina definiciones previas de superusers/password_pbkdf2
        awk '
            !/^[[:space:]]*set[[:space:]]+superusers=/ && !/^[[:space:]]*password_pbkdf2[[:space:]]+/ { print }
        ' "$CUSTOM_FILE" > "$tmp_file"

        {
            echo "set superusers=\"${grub_user}\""
            echo "password_pbkdf2 ${grub_user} ${hash_line}"
        } >> "$tmp_file"

        sudo install -m 0755 "$tmp_file" "$CUSTOM_FILE"
        ;;
    2)
        tmp_file="$(mktemp)"
        trap 'rm -f "$tmp_file"' EXIT

        awk '
            !/^[[:space:]]*set[[:space:]]+superusers=/ && !/^[[:space:]]*password_pbkdf2[[:space:]]+/ { print }
        ' "$CUSTOM_FILE" > "$tmp_file"

        sudo install -m 0755 "$tmp_file" "$CUSTOM_FILE"
        ;;
    *)
        echo "Opción no válida." >&2
        exit 1
        ;;
esac

echo "Regenerando $GRUB_CFG..."
sudo grub-mkconfig -o "$GRUB_CFG"
echo "Listo. Verifica con: sudo grep -nE \"password|superusers\" $CUSTOM_FILE $GRUB_CFG"
