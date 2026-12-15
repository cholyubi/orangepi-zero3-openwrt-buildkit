# Build Kit v7 — OrangePi Zero3 OpenWrt (dibuat 2026-12-15, diperkuat untuk AI agent 2026-12-15)

Tujuan: builder versi OpenWrt berikutnya — manusia atau AI agent — tahu persis mana yang
di-patch, di-fix, dan di-install pada board ini, tanpa mengulang investigasi.
Basis terverifikasi: image **v6** (OpenWrt 25.12.6, kernel 6.12.112, backports 6.18.55, apk)
+ uImage SDR104, online sejak 2026-12-14, WiFi internal permanen + reboot-proven 2026-12-15.


> **Privasi:** kit ini sudah dibersihkan dari identitas pemilik (nama, network ID
> ZeroTier/Tailscale, IP pribadi, MAC, SSID, secret) — semua diganti placeholder
> `<...>` yang harus diisi builder dengan nilai board-nya sendiri. File
> `backup-opiz3-20261215.tar.gz` adalah backup config **pribadi** berisi secret +
> identitas, TIDAK termasuk dalam tar build kit, dan **jangan dibagikan** ke siapa pun.

---

## 0. Untuk AI agent — baca ini dulu

### Prasyarat
- Akses build host Linux (ImageBuilder/SDK target `sunxi/cortex-a53`), source driver
  `armbian/uwe5622`, dan kit ini utuh (cek hash file kunci di §2).
- Akses board hanya bila pemilik board meminta tes di board; build image tidak butuh board.
- Baca `reference/FREEZE-INVESTIGATION.md` §8 sebelum menyentuh driver WiFi.

### Urutan kerja (jangan dilompati)
1. Tentukan versi OpenWrt target → jalankan **Gate V** (§3) → catat kernel, backports,
   package manager.
2. Siapkan base image kecil + resize cap 8 GiB (§4.1).
3. Driver WiFi: pilih patch sesuai matriks (§3) → rebuild modul → **Gate M** (vermagic).
4. DTB/uImage dari base versi target → **Gate D** (§4.3).
5. Overlay + config uci (§4.4–4.6) → paket (§4.5) → **Gate P** (format paket).
6. Tes one-shot di board (driver manual, radio disabled dulu) → baru autoload/AP.
7. Checklist verifikasi akhir (§6) semua lolos → lapor dengan format §0.4.

### Aturan berhenti (stop conditions) — berhenti dan lapor, jangan nekat
- Gate mana pun gagal dan penyebabnya tidak jelas dari log.
- Patch tidak apply bersih (conflict) di source versi target.
- Vermagic modul ≠ kernel target.
- Board freeze / tidak merespons setelah tes driver (power cycle oleh pemilik board; image tanpa
  autoload akan boot bersih — jangan pasang autoload sebelum tes one-shot lolos).
- LAN/eth0 tidak muncul setelah boot image baru (dugaan pertama: node LED PI16, §7).
- Langkah berikutnya butuh secret yang tidak ada di kit (memang sengaja diredaksi).

### Larangan
- **Jangan catat/echo secret** (password root, ZeroTier node secret, key apa pun) ke file,
  log, chat, atau repo. Backup config berisi secret → Google Drive saja, jangan repo publik.
- **Jangan pakai kuota seluler** (modem OrangePi/RPi) untuk bulk/project — mahal. Transfer besar
  lewat VPS/<board lain>; SSH manajemen kecil boleh.
- **Jangan autoload driver WiFi** sebelum tes one-shot (insmod manual + `iw dev` selesai)
  lolos di board.
- **Backup dulu** sebelum perubahan berisiko di board (`sysupgrade -b`), dan siapkan rollback
  (uImage lama, modul stock) sebelum menimpa apa pun.
- Jangan pasang sing-box di OrangePi tanpa perintah eksplisit pemilik board. cloudflared berhenti
  fleet-wide (Tailscale saja), jangan `opkg upgrade cloudflared`.
- Jangan buat interface netifd proto-none untuk device tunnel (tailscale0/zt*) — flush IP
  tunnel saat network restart; firewall zone pakai `device` entries.
- Jangan pakai modul `.ko` / uImage dari kit untuk versi OpenWrt lain tanpa Gate M/D.

### Format laporan hasil
Laporkan: versi target + kernel/backports/package-manager hasil Gate V; patch yang dipakai
dan yang sengaja dilewati + alasannya; hasil tiap gate (lolos/gagal + bukti perintah);
hasil checklist §6 per baris; yang belum terverifikasi ditandai eksplisit. Bedakan
"terverifikasi di board" vs "hanya simulasi/build" — simulasi bukan bukti di hardware.

---

## 1. Isi kit

- `backup-opiz3-20261215.tar.gz` — backup config board (`sysupgrade -b`), 16.394 B,
  SHA256 `7246ef8d36c6984d591da006e6d96e63588fdd6b685d2065784d7cd3f94c5f8c`.
  BERISI SECRET (shadow, tailscaled.state, dropbear host key, engsel .env) → Drive saja,
  jangan pernah ke repo publik.
- `patches/` — 3 patch driver UWE5622/sprdwl_ng (lihat §4.2).
- `modules/` — `sprdwl_ng-6.18-wiphyfix.ko` (541.720 B, SHA256 `59729000…b979`),
  `uwe5622_bsp_sdio.ko` (SHA256 `bed44407…a9`). **Hanya untuk kernel 6.12.112.**
- `boot/uImage-v6-sdr104` — uImage terpasang sekarang (SHA256 `857965e5…57`).
  **Hanya untuk basis v6/25.12.6.**
- `overlay/` — file rootfs apa adanya dari board (path = path di rootfs), secret teredaksi.
- `config/` — dump `uci show` wireless/dhcp/network/firewall/zerotier/lpac, secret teredaksi.
- `packages.txt` — 362 paket terpasang di board (`apk list --installed`).
- `reference/` — FREEZE-INVESTIGATION.md (root cause WiFi), BUILD-V6-REPORT.md, v6.manifest
  (333 paket image v6).
- `diag/` — script diagnosa via card reader saat board tidak terjangkau (§8):
  `98-diag-early` (uci-defaults sekali jalan), `diag-rc.local` (diagnosa penuh),
  `one-shot-test-rc.local` (pola tes marker-guarded anti-freeze).
- `CARA-RESTORE.md` — restore config dari backup.

## 2. Matriks versi

F = fakta terverifikasi (di board/build kita), I = inferensi dari pola upstream, belum terbukti.

| Aspek | 24.10 (basis firmware komunitas DBAI lama) | 25.12.6 (v6, terbukti) | Versi masa depan |
|---|---|---|---|
| Kernel | 6.6 (F) | 6.12.112 (F) | belum tahu — Gate V |
| Backports mac80211 | 6.12 (F) | 6.18.55 (F) | belum tahu — Gate V |
| Package manager | opkg / .ipk (F) | apk / .apk, opkg TIDAK ada (F) | cek Gate V/P |
| Patch wiphy-netdev | TIDAK perlu, tidak apply bersih — backports 6.12 belum punya wiphy mutex (F) | **WAJIB** — tanpa ini freeze permanen (F) | perlu bila backports ≥6.13 (I) |
| Patch set_wiphy_params | tidak dipakai (F) | dipakai, guard CPTCFG (F) | cek apply + kebutuhan (I) |
| Patch werror-fix | tidak diketahui | dipakai (F) | cek kebutuhan build (I) |
| Modul .ko di kit | TIDAK bisa dipakai | bisa dipakai apa adanya (F) | TIDAK bisa — rebuild wajib |
| uImage di kit | TIDAK bisa dipakai | bisa dipakai apa adanya (F) | TIDAK bisa — edit DTB base baru |
| engsel (tsaQB) | varian `aarch64_cortex-a53-openwrt24.ipk.zip` (F, ada di rilis) | varian `aarch64_cortex-a53-openwrt25.apk.zip`, terpasang 1.2.0-r1 (F) | pilih varian sesuai mayor versi; bila belum ada, berhenti/lapor |
| Config uci + overlay | berlaku (F, konsep sama) | berlaku (F) | berlaku, cek nama opsi berubah (I) |

Catatan: driver UWE5622 out-of-tree di semua versi OpenWrt (F) — ganti base/ImmortalWrt
tidak menyelesaikan driver; kernel dan versi OpenWrt terkunci berpasangan.

> **Peringatan EOL 24.10 (sumber: pengumuman resmi OpenWrt 8 Des 2026,
> https://lists.openwrt.org/pipermail/openwrt-announce/2026-December/000091.html):**
> OpenWrt official 24.10 end-of-life sejak September 2026 dan tidak lagi menerima
> security fix; 25.12 adalah satu-satunya seri stabil yang didukung (sampai rilis
> mayor berikutnya, diperkirakan Feb 2027). Varian berbasis 24 (official maupun
> ImmortalWrt) karena itu **hanya untuk tes resep, jangan pemakaian harian**.
>
> **25.12.7 (pengumuman yang sama, 8 Des 2026):** direncanakan rilis minggu berikutnya
> (pertengahan Des 2026), kernel naik 6.12.112 → 6.12.121. Modul wiphyfix di kit ini
> vermagic 6.12.112, jadi **TIDAK bisa dipakai apa adanya di 25.12.7 — wajib rebuild**
> dari source + patch sesuai resep (§4.2, Gate M). Saat 25.12.7 rilis, jadikan itu tes
> nyata pertama resep rebuild modul.

### 2.1 Matriks 4 varian target build/tes (permintaan pemilik board 2026-12-15)

pemilik board mau mencoba empat varian. Hanya satu yang terbukti; tiga lainnya dokumentasi resep
saja — **belum dibangun, belum diflash, belum dites**.

| Varian | Base | Kernel + backports diharapkan | Paket | Patch sprdwl | Engsel | Status |
|---|---|---|---|---|---|---|
| OpenWrt official 25.12.6 | ImageBuilder official sunxi/cortex-a53 | 6.12.112 + 6.18.55 (F) | apk/.apk (F) | wiphyfix WAJIB + set_wiphy_params + werror-fix (F) | openwrt25 .apk (F) | **TERBUKTI di board** (v6, reboot-proven) |
| ImmortalWrt 25 | ImageBuilder/firmware selector ImmortalWrt 25.12 | diharapkan mengikuti upstream 25.12: kernel 6.12, backports 6.18 (I) | diharapkan apk/.apk (I) | wiphyfix wajib bila backports ≥6.13 (I); patch lain cek apply | openwrt25 .apk bila apk (I) | Belum dites — Gate V/M/D/P + tes one-shot wajib |
| OpenWrt official 24.10 | ImageBuilder official sunxi/cortex-a53 | 6.6 + backports 6.12 (F) | opkg/.ipk (F) | wiphyfix TIDAK perlu/tidak apply; set_wiphy_params tidak dipakai; werror-fix cek kebutuhan | openwrt24 .ipk (F, ada di rilis) | Belum dites dengan kit v7 — **EOL Sep 2026, tes resep saja, jangan harian** |
| ImmortalWrt 24 | ImageBuilder/firmware selector ImmortalWrt 24.10 | diharapkan kernel 6.6, backports 6.12 (I) | diharapkan opkg/.ipk (I) | sama seperti official 24.10 (I) | openwrt24 .ipk bila opkg (I) | Belum dites — Gate V/M/D/P + tes one-shot wajib; **basis 24 EOL, tes saja** |

Aturan untuk ketiga varian belum-terbukti:
- Semua nilai (I) wajib dikonfirmasi Gate V di image hasil build sebelum memilih patch;
  bila kernel/backports/package-manager meleset dari tabel, ikuti hasil Gate V, bukan tabel.
- Modul `.ko` dan uImage di kit TIDAK bisa dipakai di varian mana pun selain official
  25.12.6 — rebuild modul (Gate M) dan edit DTB base varian itu (Gate D) selalu wajib.
- Overlay/config uci berlaku semua varian, kecuali baris cek paket di
  modemmanager-autofix mengikuti package manager varian (§4.4).
- Tes one-shot driver (§4.2) wajib lolos sebelum autoload/AP di tiap varian.

**Urutan tes yang disarankan** (diperbarui 2026-12-15 mengikuti pengumuman EOL di §2):
1. ImmortalWrt 25 — paling mirip basis terbukti, patch yang sama kemungkinan besar berlaku.
2. OpenWrt official 25.12.7 saat rilis (pertengahan Des 2026, kernel 6.12.121) — tes
   nyata pertama resep rebuild modul; modul kit 6.12.112 tidak bisa dipakai apa adanya.
3. OpenWrt official 24.10 — beda generasi tapi upstream jelas; **EOL, tes resep saja**.
4. ImmortalWrt 24 — paling belakang: beda generasi + beda distro + basis EOL, tes saja.

**Flashing tiap varian butuh persetujuan + kehadiran fisik pemilik board** (dia yang flash SD,
power-cycle, dan colok perangkat). Jalan pulang selalu: image v6 official 25.12.6 +
`backup-opiz3-20261215.tar.gz` di kit ini — backup config sebelum flash varian apa pun,
dan jangan timpa satu-satunya kartu yang terbukti jalan tanpa kartu cadangan.

## 3. Gate V — cek versi sebelum memilih apa pun

Di build host / image target (atau board target bila sudah jalan):

```sh
cat /etc/openwrt_release          # DISTRIB_RELEASE, DISTRIB_TARGET
uname -r                          # versi kernel
modinfo mac80211 | grep -i version  # versi backports bila tersedia
which apk opkg                    # package manager yang ada
```

Kriteria: catat keempatnya di laporan. Bila kernel/backports tidak bisa ditentukan →
**berhenti**, jangan menebak patch. Keputusan patch mengikuti matriks §2:
backports ≥6.13 → wiphy-netdev wajib; backports ≤6.12 → lewati patch itu.

## 4. Resep build

### 4.1 Base image — berlaku semua versi
OpenWrt target sunxi/cortex-a53 (ImageBuilder), rootfs ext4, image kecil (rootfs awal
512 MiB) + auto-resize first-boot **cap 8 GiB** (sisa kartu = over-provisioning SD,
jangan fill 32 GB — permintaan pemilik board). Resize stage-2 harus exit non-zero bila belum
reboot agar di-retry boot berikutnya (bug v5 §7).

### 4.2 Driver WiFi UWE5622 — sensitif versi
Sumber: `armbian/uwe5622` master. Terapkan patch sesuai matriks §2:
- `uwe5622-6.18-wiphy-netdev.patch` — **fix freeze**: pakai
  `cfg80211_register/unregister_netdevice()` menggantikan raw `register/unregister_netdevice()`.
  Root cause: backports ≥6.13 nl80211 memegang wiphy.mtx saat del/add interface; notifier
  cfg80211 mengambil mutex yang sama → self-deadlock permanen saat netifd menghapus wlan0
  (radio disabled pun tetap di-setup mac80211.sh). Detail: reference/FREEZE-INVESTIGATION.md §8.
- `uwe5622-6.18-set_wiphy_params.patch` — guard CPTCFG set_wiphy_params.
- `uwe5622-6.12-werror-fix.patch` — fix build Werror.

Rebuild modul terhadap kernel+backports versi target. Pasang sebagai
`/lib/modules/<kver>/sprdwl_ng.ko` (timpa stock, backup stock dulu) + `uwe5622_bsp_sdio.ko`,
firmware wcnmodem.bin/-38222 + wifi_2355b001_1ant.ini. **Tanpa autoload dulu.**

**Gate M — vermagic (wajib sebelum install modul):**
```sh
modinfo -F vermagic sprdwl_ng.ko    # harus diawali versi kernel target persis
uname -r                            # di board/image target
```
Lolos: vermagic cocok kernel target. Gagal → jangan install, rebuild. Modul siap pakai di
`modules/` hanya lolos untuk 6.12.112.

**Tes one-shot di board (sebelum autoload/AP):** radio0 `disabled=1`, insmod BSP lalu
sprdwl manual, jalankan `iw dev` dan `iwinfo` — keduanya harus **selesai** (output boleh
kosong karena wlan0 dihapus netifd). Hang >10 detik = freeze = berhenti, power cycle,
jangan lanjut ke autoload.

### 4.3 DTB/uImage — sensitif versi
Kernel + DTB tertanam di uImage. Untuk versi selain basis v6: ambil DTB base versi target,
terapkan perubahan ini, jangan pakai `boot/uImage-v6-sdr104` membabi buta:
- HAPUS node LED HAT `led-wlan-hat-green` di pin PI16 — pin itu milik ethernet (rgmii);
  kalau node ini ada, eth0 tidak pernah muncul, LAN mati total (bug v5 §7).
  LED aman: PC12/PC13/PC1/PI6.
- SDIO WiFi mmc@4021000: SDR104 — max-frequency 200 MHz, `mmc-ddr-1_8v`, `sd-uhs-sdr50`,
  `sd-uhs-sdr104`; vcc33-wifi 3.3V, vcc-wifi-io 1.8V, wifi-pwrseq PG18. ehci2/3 enable.

**Gate D:** decompile DTB hasil build, pastikan (a) tidak ada node LED di PI16,
(b) node mmc@4021000 punya properti SDR104 di atas. Gagal salah satu → jangan flash.
Rollback di board sekarang: `/root/uImage-v6-backup`.

### 4.4 Overlay — berlaku semua versi
Salin `overlay/` ke rootfs. Isi kunci:
- `etc/modules.d/50-uwe5622` → autoload `sprdwl_ng debug_level=0` (menarik BSP via
  depends). Parameter WAJIB ditulis di baris modules.d ini: `etc/modprobe.d/sprdwl.conf`
  saja TIDAK terpakai saat load via modules.d (terbukti 2026-12-15 malam: debug_level
  live tetap 1, logread penuh spam kern.err sprdwl `tx_addba failed`). Pasang hanya
  setelah tes one-shot §4.2 lolos. Perbaikan live tanpa reboot:
  `echo 0 > /sys/module/sprdwl_ng/parameters/debug_level`.
- `etc/modprobe.d/sprdwl.conf` → `options sprdwl_ng debug_level=0` (pendamping di atas).
- `etc/profile.d/40-esim.sh` + `usr/bin/esim-{list,info,on,off,del,dl,help}` → alias
  eSIM output tabel rapi, satu lpac terkunci + timeout, parser `jsonfilter` bawaan
  (jq hasil transplant di board rusak: libjq hilang). Wrapper di /usr/bin wajib ada
  karena profile.d hanya dibaca login shell (sesi lama/ttyd tidak mengenal alias).
- `etc/zerotier/local.conf` → `interfacePrefixBlacklist: ["tailscale"]` (**fix kuota seluler**,
  §7) + UCI `zerotier.global.local_conf_path=/etc/zerotier/local.conf`.
- `usr/bin/modemmanager-autofix` → versi fix `apk info -e`. **Sensitif versi:** di basis
  opkg (24.10) baris cek paket harus kembali ke `opkg list-installed`; di 25.12 opkg tidak
  ada dan versi lama error tiap menit (§7).
- `etc/config/*` → config terverifikasi (secret teredaksi, isi ulang manual: zerotier
  secret, wireless key bila encryption diganti).

### 4.5 Paket — daftar berlaku, nama/format sensitif versi
Samakan dengan `packages.txt` (362) sejauh feed versi target menyediakan; nama paket bisa
berubah antar versi — yang hilang/berubah catat di laporan, jangan diam-diam dilewati.
Di luar feed resmi:
- **luci-app-engsel + engsel 1.2.0-r1** — GitHub tsaQB/luci-app-engsel rilis v1.2.0.
  Pilih varian arch `aarch64_cortex-a53` + mayor versi: `openwrt24` (.ipk) untuk 24.10,
  `openwrt25` (.apk) untuk 25.12. Install 25.12: `apk add --allow-untrusted`.
- **luci-theme-argon 3.2.2-r1 + luci-app-argon-config** — GitHub jerrykuku/luci-theme-argon
  rilis v3.2.2 (ada .apk untuk 25.12 dan .ipk untuk 24.10). Catatan: post-install argon
  mengganti tema aktif (`luci.main.mediaurlbase=/luci-static/argon`) — kembalikan manual
  bila tidak diinginkan.
- **luci-theme-alpha 3.9.7_beta2-r10 + luci-app-alpha-config** — GitHub
  derisamedia/luci-theme-alpha rilis 3.9.7-beta2 (.apk 25.12 / .ipk 24.10).
- Tema feed resmi hanya bootstrap/material/openwrt; alpha+argon tidak ada di feed resmi.
- **luci-app-tailscale-community** — ada di feed resmi 25.12, `apk add luci-app-tailscale-community`
  (terpasang 26.345.78775~a82301f). Daemon tailscale sendiri dari feed resmi.
- **luci-app-zerotier 1.2.4-r1** — tidak ada di feed resmi; GitHub Ser9ei/luci-app-zerotier
  rilis v1.2.4 menyediakan `luci-app-zerotier-1.2.4-r1_25.12_all.apk` (25.12) dan
  `..._24.10_all.ipk` (24.10). Install 25.12: `apk add --allow-untrusted`. Terverifikasi
  post-install tidak mengubah /etc/config/zerotier dan daemon tetap ONLINE. Jangan restart
  daemon/ubah config tunnel hanya untuk memasang LuCI-nya.

Driver dongle USB (semua dari feed resmi, terpasang+terverifikasi modul ada di board):
| Perangkat | Chip | Paket |
|---|---|---|
| TP-Link TL-WN722N v1 | AR9271 | kmod-ath9k-htc + ath9k-htc-firmware |
| TP-Link TL-WN722N v2/v3 | RTL8188EU | kmod-rtl8xxxu + rtl8188eu-firmware |
| TP-Link TL-WN727N | MT7601U | kmod-mt7601u + mt7601u-firmware |
| Dongle D-Link/Realtek AC | RTL8812AU / RTL8821CU | kmod-rtw88-8812au / kmod-rtw88-8821cu |
| Dongle Ralink lama | RT2800 | kmod-rt2800-usb + rt2800-usb-firmware |
| Dongle Realtek lama | RTL8192CU | kmod-rtl8192cu + rtl8192cu-firmware |
| USB-to-LAN | RTL8152/8153, ASIX, AX88179 | kmod-usb-net-rtl8152, kmod-usb-net-asix, kmod-usb-net-asix-ax88179 |
- Paket transplant firmware komunitas DBAI (183 file) + HAT hotplug scripts (20-wwan-hat dll) — lihat
  reference/BUILD-V6-REPORT.md.

**Gate P — format paket:** sebelum install paket file lokal, cocokkan ekstensi dengan
package manager hasil Gate V (.apk↔apk, .ipk↔opkg) dan cek ketersediaan di feed
(`apk search <nama>` / `opkg find <nama>`). Salah format = gagal install, jangan dipaksa.

### 4.6 Config uci wajib — berlaku semua versi (nilai persis di `config/`)
- Wireless: radio0 path `platform/unisoc_wifi`, band 5g, **channel 36, HT20, country ID,
  disabled=0**; iface AP SSID `<SSID>`, hidden=1, encryption none, network lan.
- DHCP LAN: `dhcp_option '6,8.8.8.8,192.168.2.1'` (DNS utama 8.8.8.8), **IPv6 LAN mati**
  (`ra=disabled`, `dhcpv6=disabled` — modem seluler IPv4-only; RA ULA bikin tanda seru di HP, §7).
- Firewall: zone lan `device` entries untuk tunnel (`zt<id>` + `tailscale0`).
- Modem: interface `modem` proto modemmanager, apn `aha`, ipv4; usb-mode.json entri
  DW5821 413c:81d7 dihapus; lpac backend uqmi /dev/cdc-wdm0 dengan wrapper terfix
  di `overlay/usr/bin/lpac` (lihat fix lpac di bawah).
- **Fix lpac (terverifikasi 2026-12-15)**: gejala `lpac chip info` error `euicc_init`,
  LuCI "lpac rejected the operation". Root cause: wrapper `/usr/bin/lpac` mengekspor
  `LPAC_APDU_QMI_DEVICE` + `LPAC_APDU_UQMI_DEBUG`, padahal binary `/usr/lib/lpac`
  membaca `LPAC_QMI_DEV` + `LPAC_QMI_DEBUG` — device kosong, backend uqmi gagal
  (bukan konflik ModemManager). Fix di board:
  `sed -i 's/LPAC_APDU_QMI_DEVICE/LPAC_QMI_DEV/; s/LPAC_APDU_UQMI_DEBUG/LPAC_QMI_DEBUG/' /usr/bin/lpac`
  (backup wrapper lama dulu). Wrapper terfix sudah di `overlay/usr/bin/lpac` kit ini.
  Verifikasi: `lpac chip info` success (EID + firmware terbaca), `lpac profile list`
  success. Backend AT tidak bisa dipakai modem ini (tanpa AT+CCHO) — tetap uqmi.
- **⚠️ PERINGATAN freeze eSIM manager LuCI (2026-12-15)**: setelah fix wrapper di atas,
  membuka halaman LuCI eSIM manager (`luci-app-lpac`) membuat board **freeze userspace**
  (~10:40 WITA): AP masih beacon (terdeteksi scan dari board tetangga, ch36), tapi ping
  LAN mati dan Tailscale/ZeroTier mati; pulih hanya dengan power-cycle fisik (~17:33).
  lpac lewat SSH satu-satu aman (chip info + profile list sukses 2×, termasuk setelah
  reboot). **Jangan buka eSIM manager di LuCI — pakai lpac via SSH saja.** Menu LuCI
  dinonaktifkan atas pilihan pemilik board; cara menonaktifkan di board:
  `mkdir -p /root/lpac-luci-disabled && mv /usr/share/luci/menu.d/luci-app-lpac.json /root/lpac-luci-disabled/`
  lalu bersihkan cache LuCI (`rm -f /tmp/luci-indexcache*`) dan restart rpcd
  (`/etc/init.d/rpcd restart`); lpac CLI tetap jalan. Cara mengembalikan: pindahkan
  file json itu kembali ke `/usr/share/luci/menu.d/`, bersihkan cache, restart rpcd.
  Mekanisme persis **belum terbukti** (log hilang saat power-cycle); dugaan: LuCI
  memanggil lpac beruntun/bersamaan sehingga channel UIM QMI bentrok dengan
  ModemManager, modem hang dan merembet ke userspace. Tulis dugaan ini sebagai dugaan,
  bukan fakta, sampai ada log yang membuktikannya.
- **⚠️ lpac CLI pun bisa memutus internet modem (2026-12-15 malam, terbukti dmesg)**:
  satu panggilan `esim-list` membuat modem USB disconnect/re-enumerate 2x di menit yang
  sama, internet putus lalu pulih setelah reconnect/restart modem. Sebab: backend uqmi
  lpac membuka `/dev/cdc-wdm0` langsung (`uqmi -s -d ...`, tanpa qmi-proxy) berebut
  kanal QMI dengan ModemManager. Jadi jangan jalankan lpac (termasuk list/info) saat
  internet sedang penting; switch profil memang pasti disconnect. Terkendali:
  `ifdown modem` → lpac → `ifup modem`.
- **logread `Failed to find log object`** (2026-12-15 malam): objek `log` hilang dari
  ubus setelah ubusd restart manual, logd tidak mendaftar ulang. Fix:
  `/etc/init.d/log restart` (buffer log RAM ikut ter-reset). Setiap restart ubusd
  wajib diikuti restart log.
- ZeroTier: blacklist §4.4 wajib ada di image fresh — jangan tinggalkan board online
  semalam tanpa fix kuota ini.

- **Kartu SD rusak menyamar sebagai bug firmware (2026-12-15 malam)**: board macet
  boot berulang, LAN LED mati, diag awal tidak menulis log, tapi fsck di PC/NAS
  bersih dan kartu terbaca normal. Kartu firmware lain boot aman di board yang
  sama; flash bersih terverifikasi ke kartu lama tetap tidak boot; kartu BARU
  boot normal + AP konek. Kesimpulan: kartu lama lemah di mode SDIO board.
  Pelajaran: tes kartu pembanding sebelum menyalahkan image/driver; jangan
  timpa satu-satunya kartu yang terbukti jalan.
- **Backup image utuh**: `sync; nice -n 19 dd if=/dev/mmcblk0 bs=1M
  count=<akhir partisi rootfs> | gzip -1` ke USB di board sehat (~14 mnt,
  board tetap responsif). Rootfs 8 GiB tidak sparse -> hasil ~900 MB walau
  terpakai ~200 MB. Image berisi secret: simpan privat (NAS/Drive pribadi),
  JANGAN masuk kit/repo publik. Restore sekali burn:
  `gzip -dc img.gz | dd of=/dev/sdX bs=4M conv=fsync`. dd mentah di kartu
  yang sakit bisa membekukan board; jangan transfer image lewat kuota seluler.
- **Keputusan pemilik board (2026-12-15 malam)**: menu LuCI eSIM Manager tetap
  dinonaktifkan, SQM/cake-autorate dibatalkan, `luci-app-filemanager` dari feed
  resmi ditambahkan. Total 362 paket. Larut malam: wrapper lpac diperbaiki lagi
  (tahap 1) + alias esim rapi dipasang, GUI tetap mati, lpac via SSH saja dengan
  peringatan disconnect di atas. Backup config privat terbaru memuat semua fix ini;
  backup image utuh sebelumnya BELUM memuat fix larut malam.

## 5. Status verifikasi

**Terverifikasi di board (25.12.6/v6)**: boot, LAN DHCP 192.168.2.1, modem auto-connect,
driver autoload, AP-ENABLED, HP connect iperf3 300 Mbps, reboot AP naik sendiri,
ZeroTier peers via IP publik, log bersih; engsel terpasang; autofix apk-fix jalan;
lpac chip info + profile list success setelah fix env wrapper (§4.6);
DHCP DNS + IPv6-off diterapkan (hasil tanda seru di HP belum dikonfirmasi pemilik board).

**Belum beres / belum terverifikasi**:
- VHT80 ch157 belum dites (sekarang HT20 ch36; iperf 300 Mbps sudah di atas plafon HT20,
  driver vendor diduga negoisasi lebar sendiri).
- Keputusan encryption AP (sekarang hidden/open; board firmware komunitas DBAI dulu psk2) — menunggu pemilik board.
- ZeroTier network Earth (<ZT_EARTH_ID>) masih join tanpa IP — boleh dilepas kapan-kapan.
- Backup lama `backup-orangepi-20261201.tar.gz` belum naik Drive (di luar kit ini).
- Semua baris matriks §2 bertanda (I) dan kolom 24.10 untuk kit ini: belum diuji ulang
  dengan kit v7.

## 6. Checklist verifikasi akhir (semua harus lolos, catat bukti)

| # | Perintah / aksi | Hasil diharapkan |
|---|---|---|
| 1 | Boot image baru, ping/SSH 192.168.2.1 | LAN hidup, DHCP jalan |
| 2 | `ip -4 addr show wwan0` | IP seluler, default route via modem |
| 3 | `iw dev` | selesai <10 dtk, interface `phy0-ap0` SSID <SSID> |
| 4 | `logread \| grep AP-ENABLED` | ada baris hostapd AP-ENABLED |
| 5 | HP connect SSID tersembunyi <SSID> | dapat IP 192.168.2.x, internet jalan |
| 6 | iperf3 HP↔board | catat angka (v6: 300 Mbps) |
| 7 | Reboot board, tunggu ±3 menit, ulangi #3–#4 | AP naik sendiri tanpa disentuh (uji mati lampu) |
| 8 | `logread \| grep kern.err` | tidak ada spam sprdwl baru (debug_level=0) |
| 9 | Cek peers ZeroTier | jalur via IP publik saja, tidak ada 100.x/fd7a |
| 10 | `logread \| grep -i autofix` | tidak ada `opkg: command not found` (basis apk) |

## 7. Kegagalan yang pernah terjadi — jangan diulang

- **Freeze `iw dev`** (14–15 Des 2026): board hang total di userspace setelah modprobe
  sprdwl di backports 6.18. Bukan IRQ SDIO (tes polling gagal), bukan mode SDIO
  (tes SDR104 gagal). Root cause: self-deadlock wiphy.mtx, §4.2 + FREEZE-INVESTIGATION §8.
  Gejala khas: forwarding tetap jalan, userspace mati, hanya power cycle yang menolong.
- **LAN mati total di image v5**: node LED HAT di PI16 merebut pin ethernet; eth0 tidak
  pernah ada walau link fisik up. Gate D mencegah ini.
- **Resize tidak membesar di v5**: stage-2 terkonsumsi boot 1 sebelum reboot. Fix: exit
  non-zero agar retry (§4.1).
- **Kuota seluler meledak**: ZeroTier memakai alamat Tailscale sebagai jalur direct →
  tunnel-in-tunnel, ±52 GiB terbuang seminggu. Fix blacklist §4.4 wajib di image fresh.
- **Tanda seru WiFi di HP**: LAN mengiklankan IPv6 ULA (RA/SLAAC) padahal internet modem
  IPv4-only; Android gagal cek konektivitas. Fix: IPv6 LAN mati + DNS DHCP 8.8.8.8 (§4.6).
- **`opkg: command not found` tiap menit**: script lama di 25.12 yang sudah apk.
  Cek package manager di Gate V sebelum membawa script antar versi.
- **SSH dari VM gagal "Connection reset by 198.19.0.1"**: /root/.ssh terhapus tiap VM
  diganti; perbaiki `rm -rf /root/.ssh && ln -s /home/hatch/.ssh /root/.ssh`, verifikasi
  `ssh -G <jump-host>`. DNS dari VM juga berbohong — verifikasi DNS dari VPS.

## 8. Diagnosa via card reader saat board tidak terjangkau

Bila board boot tapi tidak bisa diakses (LAN mati, tidak dapat DHCP, SSH
menolak, userspace freeze), jangan menebak. SD card adalah saksi: rootfs-nya
bisa dibaca/ditulis dari mesin Linux lain (NAS, PC, board lain) lewat card
reader, dan script diagnosa bisa ditanam ke rootfs lalu hasilnya dibaca lagi
dari card yang sama. Prosedur ini yang menemukan penyebab LAN mati di image
v5 (studi kasus di bawah).

### Mengenali card dan partisi

1. Di mesin pembaca, SEBELUM memasang card catat daftar disk (`lsblk`).
   Pasang card, `lsblk` lagi — disk yang baru muncul adalah card target.
   **Peringatan: jangan pernah menulis ke disk/HDD data mesin pembaca.**
   Semua perintah tulis di bawah hanya boleh menyasar partisi card target
   yang sudah dipastikan dari selisih `lsblk` itu. Bila ragu, berhenti.
2. Layout image kit ini: partisi 1 = FAT16 kecil (boot: `boot.scr`, `uImage`),
   partisi 2 = ext4 rootfs (resize sampai cap 8 GiB, sisa card tidak
   teralokasi). Partisi rootfs dikenali dari isinya: ada `etc/config/`,
   `etc/rc.local`, `root/`, `lib/modules/`.
3. Mount read-only dulu untuk membaca: `mount -o ro /dev/<card>p2 /mnt/card`.
   Baca log yang sudah ada (`root/*.log`), config (`etc/config/network`,
   `etc/config/wireless`), dan periksa apakah first-boot/resize selesai
   (ukuran filesystem vs partisi, sisa file uci-defaults).

### Menanam script diagnosa

Script ada di `diag/` kit ini, semuanya menulis log ke `/root/` di rootfs
card dan `sync` di tiap tahap supaya log selamat walau board freeze:

- **`98-diag-early`** → salin ke `etc/uci-defaults/98-diag-early` di rootfs,
  `chmod +x`. Berjalan sekali di boot berikutnya lalu dihapus sistem.
  Hasil: `root/diag-early.log` (device jaringan, `ip a`, dmesg).
- **`diag-rc.local`** → backup `etc/rc.local` asli, salin file ini
  menggantikannya, `chmod +x`. Diagnosa penuh di akhir boot
  (`root/diag.log`: route, ps, netstat, uci network, lsmod, dmesg, logread).
  Berjalan TIAP boot — kembalikan rc.local asli setelah selesai.
- **`one-shot-test-rc.local`** → pola tes yang berpotensi freeze (mis.
  modprobe driver kandidat + `iw dev`). Marker `/root/one-shot-test-done`
  dibuat dan di-sync SEBELUM tes, jadi boot pemulihan setelah power-cycle
  tidak menjalankan tes lagi. Perintah berisiko hang dijalankan background
  dengan watchdog 10 detik; sysrq-w menangkap stack task macet ke dmesg.
  Sesuaikan bagian TES, backup rc.local asli, salin, boot, baca
  `root/one-shot-test.log`, lalu kembalikan rc.local dan hapus marker.

Urutan kerja: mount ro → baca keadaan → remount rw hanya untuk menanam
script → `sync` → unmount bersih → pasang card ke board → boot → tunggu
cukup lama → matikan board → card kembali ke pembaca → mount ro → baca log.
Ulangi seperlunya; tiap iterasi satu perubahan.

### Studi kasus: LAN mati karena pin LED (image v5)

Gejala: board boot, LED heartbeat berkedip, link LAN fisik up 100/100, tapi
tidak ada DHCP dan ping ke IP LAN board timeout. Card dibaca lewat card
reader: first-boot terbukti selesai, config LAN/DHCP/hostname/SSH key
terbentuk, resize partisi jalan — jadi bukan image gagal boot. Script diag
ditanam, boot, log dibaca: `ls /sys/class/net` tidak memuat eth0 sama sekali,
dan dmesg memuat `pin PI16 already requested ... cannot claim for
5020000.ethernet`. Penyebab: node LED HAT di DTB mengklaim pin PI16 yang
juga dipakai ethernet (rgmii-pins), driver ethernet gagal probe, eth0 tidak
pernah ada. Fix: hapus node LED itu dari DTB (§4.3, Gate D). Tanpa akses
jaringan sama sekali, seluruh diagnosa ini selesai hanya lewat card.
