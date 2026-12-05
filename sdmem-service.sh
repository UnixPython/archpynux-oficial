# Crear el servicio
sudo tee /etc/systemd/system/limpieza.service > /dev/null <<'EOF'
[Unit]
Description=Limpieza automatica de Arch

[Service]
Type=oneshot
ExecStart=/usr/bin/paccache -r
ExecStart=/usr/bin/journalctl --vacuum-time=7d
ExecStart=/usr/bin/rm -rf /tmp/*
EOF

# Crear el timer para que corra cada semana
sudo tee /etc/systemd/system/limpieza.timer > /dev/null <<'EOF'
[Unit]
Description=Correr limpieza cada semana

[Timer]
OnCalendar=weekly
Persistent=true

[Install]
WantedBy=timers.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now limpieza.timer
sudo systemctl status limpieza.timer
