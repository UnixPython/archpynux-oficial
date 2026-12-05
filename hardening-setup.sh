#!/usr/bin/env bash
# hardening-setup.sh — Arch Linux kernel hardening + AppArmor profiles
# Requiere: root

set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "ERROR: ejecutar como root." >&2
  exit 1
fi

# ─── sysctl ───────────────────────────────────────────────────────────────────

cat > /etc/sysctl.d/99-security.conf << 'EOF'
net.ipv4.tcp_syncookies=1
net.ipv4.conf.all.rp_filter=1
net.ipv6.conf.all.accept_redirects=0
net.ipv4.icmp_echo_ignore_broadcasts=1
EOF

cat > /etc/sysctl.d/99-network.conf << 'EOF'
net.core.rmem_default = 1048576
net.core.rmem_max = 16777216
net.core.wmem_default = 1048576
net.core.optmem_max = 65536
net.ipv4.tcp_rmem = 4096 1048576 2097152
net.ipv4.tcp_wmem = 4096 65536 16777216
net.ipv4.udp_rmem_min = 8192
net.ipv4.udp_wmem_min = 8192
net.ipv4.tcp_max_syn_backlog = 8192
net.ipv4.tcp_max_tw_buckets = 2000000
net.ipv4.tcp_fin_timeout = 10
EOF

cat > /etc/sysctl.d/99-hardening.conf << 'EOF'
# Deshabilitar carga de módulos después del arranque (opcional, muy restrictivo)
# kernel.modules_disabled=0  disabled
# kernel.modules_disabled=1  active

#memoria
vm.mmap_min_addr = 65536

net.core.bpf_jit_harden = 2

# Evitar redirecciones ICMP (prevención de Man-in-the-Middle)
net.ipv4.tcp_rfc1337 = 1
net.ipv4.tcp_sack = 0
net.ipv4.conf.default.log_martians = 1
net.ipv6.conf.default.accept_redirects = 0

# Prevenir ataques de autoload de tty
dev.tty.ldisc_autoload = 0

#hardware
kernel.perf_event_paranoid = 2

#paquetes y logging
net.ipv4.conf.all.log_martians = 1

#secury malware kernel
kernel.yama.ptrace_scope = 2
vm.unprivileged_userfaultfd = 0
fs.suid_dumpable = 0
fs.protected_regular = 2
fs.protected_hardlinks = 1
EOF

cat > /etc/sysctl.d/99-hardened.conf << 'EOF'
net.ipv4.conf.all.secure_redirects = 0
net.ipv4.conf.default.secure_redirects = 0
net.ipv4.conf.default.log_martians = 1
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0
net.ipv6.conf.default.accept_source_route = 0
net.ipv4.tcp_synack_retries = 2
net.ipv4.tcp_syn_retries = 5
kernel.core_pattern = /dev/null
kernel.kptr_restrict = 2
kernel.unprivileged_bpf_disabled = 1
fs.protected_symlinks = 1
fs.protected_fifos = 2
kernel.randomize_va_space = 2
EOF

cat > /etc/sysctl.d/60-proc-hardening.conf << 'EOF'
kernel.dmesg_restrict = 1
kernel.perf_event_paranoid = 2
kernel.sysrq = 0
EOF

sysctl --system

# ─── AppArmor ─────────────────────────────────────────────────────────────────

if ! pacman -Qi apparmor &>/dev/null; then
  pacman -S --noconfirm apparmor
fi

mkdir -p /etc/apparmor.d

cat > /etc/apparmor.d/usr.bin.su << 'EOF'
include <tunables/global>

/usr/bin/su {
  include <abstractions/base>
  include <abstractions/authentication>
  include <abstractions/nameservice>

  capability setuid,
  capability setgid,
  capability dac_override,
  capability audit_write,

  /usr/bin/su mr,
  /etc/sudoers r,
  /etc/pam.d/** r,
  /etc/fail2ban/** r,
  /etc/shadow r,
  /etc/gshadow- r,
  /etc/group r,
  /etc/passwd r,
  /run/faillock rw,
  /run/faillock/** rw,
  /etc/security/** r,
  /etc/securetty r,
}
EOF

cat > /etc/apparmor.d/usr.bin.nano << 'EOF'
abi <abi/4.0>,

include <tunables/global>

/usr/bin/nano {
  include <abstractions/base>

  /usr/share/terminfo/** r,
  /dev/tty rw,
  /usr/bin/nano mr,
  /usr/bin/** rix,
  deny /root/** w,
  /etc/nanorc r,
  deny /etc/shadow r,
  deny /etc/sudoers r,
}
EOF

apparmor_parser -r /etc/apparmor.d/usr.bin.su
apparmor_parser -r /etc/apparmor.d/usr.bin.nano

systemctl enable --now apparmor

echo "Done."
