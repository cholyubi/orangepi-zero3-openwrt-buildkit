# Cara Restore — OrangePi Zero3 (build kit v7, 2026-12-15)

## Restore config saja (board/image sama)
1. Salin `backup-opiz3-20261215.tar.gz` ke board (scp/LuCI System → Backup/Flash firmware).
2. Di board: `sysupgrade -r /tmp/backup-opiz3-20261215.tar.gz` lalu reboot.
3. Verifikasi: LAN 192.168.2.1, modem connect, AP <SSID> naik, ZeroTier/Tailscale online.
   Backup ini file **pribadi** berisi secret + identitas (shadow, host key, state
   Tailscale/ZeroTier) — jangan dibagikan, tidak termasuk tar build kit.

## Build ulang dari nol (versi OpenWrt baru)
Ikuti resep di README-BUILDKIT.md: base ImageBuilder → patch driver UWE5622 (3 patch) →
DTB/uImage (hapus LED PI16, SDR104) → overlay/ → paket (packages.txt + engsel dari GitHub tsaQB) →
config uci → verifikasi boot+AP+client+reboot. Setelah image jalan, restore config di atas
boleh dipakai sebagai jalan pintas, tapi periksa beda versi config dulu.
