# UWE5622 sprdwl_ng freeze — INVESTIGATION (14 Des 2026)

**Gejala (board live, image v6, kernel 6.12.112, cfg80211 backports 6.18.55):**
`modprobe uwe5622_bsp_sdio` + `modprobe sprdwl_ng` (sprdwl_ng-6.18.ko,
SHA256 `bd48897d…`) berhasil: firmware WCN terunduh ("marlin download
finished and run ok"), `.ini` ter-load, chip 0x2355, MAC <MAC>,
`unisoc_wifi wlan0` terdaftar. Tapi sesudah itu userspace membeku progresif
(LuCI mati, SSH baru timeout banner, sesi modprobe menggantung >90 dtk),
`iw dev` membekukan sesi yang masih hidup. Forwarding/modem tetap jalan.
Power cycle pulih bersih (tidak ada autoload). Konsisten dengan kegagalan
boot v1 yang memakai autoload.

## Kesimpulan utama

**Mismatch layout cfg80211_ops/wiphy BUKAN penyebabnya** — teori awal ini
gugur oleh bukti build. Freeze hampir pasti di jalur **AP bring-up /
perintah firmware** (netifd+hostapd otomatis menaikkan AP radio0 begitu
wlan0 muncul) dan/atau **jalur data/IRQ SDIO**, dengan `iw dev` sebagai
korban (menunggu lock cfg80211 yang dipegang jalur yang macet, dan/atau
CPU kelaparan oleh IRQ storm), bukan pemicunya. Belum ada fix kode yang
cukup jelas untuk di-build; yang dibutuhkan satu tes isolasi terkendali
(§4) sebelum memutuskan perbaikan.

## 1. Bukti ABI cfg80211 cocok

- Board benar menjalankan backports 6.18.55: string
  `backports-6.18.55/net/wireless/core.c` di
  `/lib/modules/6.12.112/cfg80211.ko` board (dicek read-only via SSH).
- Modul di-build dengan header backports 6.18.55 di depan include path —
  terkonfirmasi dari `.cfg80211.o.cmd` di VPS
  (`-I.../backports-6.18.55/backport-include/ -I.../include/ -include
  .../backport.h -DCPTCFG_KERNEL_VERSION="v6.18.55-0-g725bd2f3c"` sebelum
  path kernel). Jadi `struct wiphy` (1376), `struct cfg80211_ops` (1016,
  termasuk `nan_set_local_sched` di 808), `station_info`,
  `ieee80211_sband_iftype_data` semuanya layout 6.18, sama dengan core.
- Tabel ops memakai designated initializer (cfg80211.c:3849), jadi offset
  tiap pointer mengikuti header 6.18 secara otomatis. Driver tidak
  mengimplementasikan `get_interface` — jalur dump `iw dev`
  (NL80211_CMD_GET_INTERFACE) murni di core cfg80211 dan tidak memanggil
  fungsi driver; tidak ada pointer ops yang bisa "salah lompat" di jalur
  itu. `dump_station` tidak terdaftar (guard ≥7.1), `get_station`
  terdaftar dengan signature yang sama di 6.12/6.18.
- Guard versi lain di antara 6.12–6.18 hanya rename API timer
  (6.15 `timer_delete_sync`, 6.16 `timer_container_of`) — jalur lama
  (`del_timer_sync`/`from_timer`) tetap valid di kernel 6.12 dan tidak
  diubah backports. Signature fungsi cfg80211 yang dipanggil driver
  cocok (build bersih dengan `-Werror`; mismatch signature akan gagal
  compile).
- Modul ter-load tanpa keluhan simbol/CRC; `depends` mencakup `compat`
  dan `compat.ko` stock ada. Firmware `wcnmodem.bin` md5 identik firmware komunitas DBAI
  (`82ddc1a6…`), `.ini` sama. Pesan
  `sprdwl_get_fw_info length mismatch: len_count=83, r_len=89` juga
  muncul di jalur normal (drv/fw version terbaca, MAC benar) — tidak
  signifikan.

## 2. Yang berbeda dari setup firmware komunitas DBAI yang jalan

| Aspek | firmware komunitas DBAI (jalan) | Kita v6 (freeze) |
|---|---|---|
| Kernel / cfg80211 | 6.6.122 + backports | 6.12.112 + backports 6.18.55 |
| SDIO WiFi | **SDR104, 200 MHz** | high-speed, max-frequency 150 MHz, tanpa sd-uhs-sdr50/sdr104, tanpa mmc-ddr-1_8v |
| cap-sdio-irq | ada | **ada** (sudah di DTB stock, terverifikasi di /proc/device-tree board) |
| AP config | radio0 ch157 VHT80 (iwinfo lapor NOHT) | sama, tapi netifd auto-naik begitu wlan0 muncul |
| Firmware/ini | sama | sama (md5 identik) |

Download firmware oleh BSP berhasil di mode high-speed, jadi SDIO dasar
jalan. Yang belum terbukti: jalur perintah/data sprdwl sesudahnya
(inband IRQ: dmesg `sdio_config irq:[inband]`) dan perintah AP
(start_ap → perintah ke firmware). Perintah driver memakai
`wait_for_completion_timeout` (cmdevt.c:490), jadi satu perintah macet
seharusnya timeout — freeze userspace menyeluruh lebih cocok dengan
IRQ storm / spin di handler SDIO atau lock cfg80211 dipegang jalur
start_ap yang berulang-ulang retry oleh hostapd/netifd.

Catatan timeline mendukung ini: sesi SSH modprobe sudah menggantung
sebelum `iw dev` dijalankan; LuCI mati sementara sesi SSH LAN lama masih
bisa `dmesg`. Itu pola kelaparan CPU/lock progresif, bukan crash
seketika di satu panggilan `iw`.

## 3. Yang sudah gugur

- Layout cfg80211_ops/wiphy/station_info mismatch (§1).
- cap-sdio-irq hilang (ada di DTB live).
- Firmware/ini salah versi (md5 sama dengan firmware komunitas DBAI; chip+MAC terbaca).
- Simbol/CRC modul (ter-load bersih).
- SDIO bus mati total (enumerasi `mmc1: new high speed SDIO card`,
  download firmware selesai).

## 4. Tes isolasi aman berikutnya (butuh persetujuan + pemilik board di dekat board)

Tujuan: pisahkan (a) driver core/IRQ vs (b) AP bring-up hostapd.

1. Matikan radio dulu supaya netifd/hostapd TIDAK menaikkan AP saat
   wlan0 muncul:
   `uci set wireless.radio0.disabled=1; uci commit wireless; wifi down`
2. Pasang penangkap log ke file (bertahan walau freeze, dibaca via NAS
   sesudah power cycle): script rc.local yang menjalankan
   `modprobe uwe5622_bsp_sdio; modprobe sprdwl_ng debug_level=7;
   sleep 5; iw dev; iwinfo; dmesg; logread; cat /proc/interrupts;
   top -bn1` menulis ke `/root/wifi-test.log` + `sync` tiap tahap
   (tulis marker tahap sebelum tiap perintah, sync sesudahnya).
   `/proc/interrupts` dua kali berselang 5 dtk membuktikan IRQ storm
   atau tidak.
3. Boot, tunggu 3 menit. Kalau board tetap responsif dan `iw dev`
   di log normal → biang = jalur AP (lanjut tes 5). Kalau freeze
   juga → biang = driver core/IRQ SDIO (lanjut tes 6).
4. Power cycle untuk pulih; baca log via <NAS> bila perlu.
5. Bila (b): naikkan AP manual bertahap — HT20 dulu, channel 36,
   encryption none, tanpa VHT80 — untuk tahu apakah VHT80/ch157 yang
   membuat perintah firmware macet.
6. Bila (a): coba DTB SDR104/200 MHz (Fase 3, heatsink wajib) karena
   itu satu-satunya perbedaan jalur SDIO tersisa vs firmware komunitas DBAI; atau
   bandingkan perilaku inband IRQ (polling) di source BSP.

Jangan aktifkan autoload sebelum salah satu jalur ini terbukti stabil
minimal satu siklus boot + AP naik + klien connect.

## 5. Status modul

Tidak ada modul koreksi yang di-build: tidak ditemukan cacat kode/ABI
yang jelas untuk diperbaiki, dan menebak patch tanpa bukti tes §4
berisiko mengulang freeze. `sprdwl_ng-6.18.ko` yang ada tetap kandidat
yang sama untuk tes §4.

## 6. UPDATE 14 Des 22:35 — tes isolasi: teori AP MATI, freeze di driver core

Tes aman §4 dijalankan (radio0 `disabled=1`, TIDAK ada hostapd/AP
bring-up, script boot sekali-jalan, log sync per tahap). Hasil
`/root/wifi-test.log`: `bsp rc=0`, `sprdwl rc=0`
(`modprobe sprdwl_ng debug_level=7` kembali normal), `sleep 5`
selesai, lalu marker `=== iw dev ===` dan TIDAK ADA apa-apa lagi —
freeze di dalam `iw dev` itu sendiri / tepat sesudah probe.
Userspace mati, power cycle pulih. **Teori AP bring-up (§2) gugur.**
Biang ada di driver core sesudah `wlan0` terdaftar.

### 6.1 Jalur `iw dev` dan lock yang bisa menahannya

- Backports 6.18.55 `nl80211_dump_interface` (GET_INTERFACE):
  `rtnl_lock()` lalu per-wiphy `guard(wiphy)` = `wiphy_lock()`
  (mutex wiphy model baru; `nl80211_pre_doit` juga ambil
  rtnl→wiphy_lock lalu lepas rtnl). Jadi `iw dev` menggantung bila
  rtnl ATAU wiphy mutex dipegang tak berujung, atau CPU kelaparan.
- Driver TIDAK pernah memanggil `wiphy_lock` sendiri; `rtnl_lock`
  hanya di add/del iface (main.c:1562/1612/1622), semua berpasangan
  dan probe selesai (rc=0). Perintah firmware memakai
  `wait_for_completion_timeout` (cmdevt.c:490), jadi
  `reg_notify → sprdwl_set_regdom` (async sesudah wiphy_register,
  di bawah wiphy_lock di model 6.18) tidak bisa menahan lock
  selamanya lewat jalur itu.
- **Perbedaan versi backports terbukti:** firmware komunitas DBAI = backports Linux
  **v6.12.61** di kernel 6.6.122 (dmesg wisnu-dump: "Loading modules
  backported from Linux version v6.12.61"), model locking rtnl lama.
  Kita = backports **6.18.55** di kernel 6.12.112, model wiphy
  mutex (6.13+). Guard versi di source memakai `LINUX_VERSION_CODE`
  (6.12) bukan versi backports; tidak ada guard khusus model
  locking. Ini perbedaan struktural nyata, tapi belum ada jalur
  deadlock konkret yang terbukti dari kode.

### 6.2 Handler IRQ SDIO: bukan deadlock claim

`sdiohal_irq_handler_data` (sdiohal_main.c:1519) memanggil
`sdio_claim_host()` padahal kontrak `sdio_claim_irq` bilang host
sudah ter-claim saat handler dipanggil. Ternyata TIDAK deadlock:
`__mmc_claim_host` rekursif untuk task yang sama
(`host->claimer == current` / `mmc_ctx_matches`, claim_cnt).
Teori ini gugur oleh source mmc core.

### 6.3 Tersangka terkuat sekarang: IRQ storm / starvasi CPU

Pola freeze progresif (LuCI/SSH mati bertahap, forwarding hidup,
sesi lama sempat jalan) cocok dengan thread FIFO yang berputar:
`ksdioirqd` (SCHED_FIFO) + `sdiohal_rx_thread`
(`sched_set_fifo_low`) + tx thread. Bila inband IRQ tetap asserted
(data CP tidak pernah terkuras — mis. baca ADMA gagal di mode
high-speed 150 MHz/3,3 V, atau ack IRQ sunxi-mmc 6.12 beda),
ksdioirqd berputar terus memanggil handler dan userspace kelaparan;
`iw dev` hanya korban pertama yang tercatat. Pemicu beda vs firmware komunitas DBAI
yang tersisa: **SDR104 200 MHz + mmc-ddr-1_8v (firmware komunitas DBAI, clock
terbukti 200000000 di dmesg) vs high-speed 150 MHz tanpa
sd-uhs-sdr50/104 dan tanpa mmc-ddr-1_8v (kita)**; ADMA TX/RX aktif
di kedua build (`adma_tx:1, adma_rx:1, irq type:data` identik).
Download firmware + perintah probe (sync_version, ini, fw_info)
berhasil, jadi SDIO dasar jalan; yang belum terbukti jalur
IRQ/RX sesudah registrasi.

### 6.4 Kandidat perbaikan terurut + artefak yang sudah dibangun

1. **BSP polling (diagnostik + workaround, tanpa ubah DTB):**
   `uwe5622_bsp_sdio-polling.ko` — build sama persis kecuali
   `CONFIG_SDIO_INBAND_INT` → `CONFIG_SDIO_INBAND_POLLING`
   (terverifikasi di `.sdiohal_main.o.cmd`, rx_thread poll 300 ms,
   inband IRQ tidak pernah di-claim). Vermagic 6.12.112, 339.176 B
   strip-debug, SHA256
   `1368ad333f87e636c4891701b72f596a9edfa250abff019b89c5c8aa24e50f86`,
   di `~/workspace/<hostname>-25.12.6/uwe5622/`. Bila board stabil
   dengan ini → biang terbukti jalur inband IRQ.
2. **DTB SDR104 persis firmware komunitas DBAI (Fase 3, heatsink wajib):**
   `uImage-v6-sdr104` — uImage v6 + hanya 4 baris DTB berubah di
   mmc@4021000 (max-frequency 150→200 MHz, +mmc-ddr-1_8v,
   +sd-uhs-sdr50, +sd-uhs-sdr104; diff terverifikasi, kernel
   byte-identik stock-kernel.lzma). 4.578.848 B, SHA256
   `857965e594356ace91997fa6f3638588a872237d567fc47d120422e55c04957b`,
   di folder yang sama. **Belum di-flash, jangan pasang tanpa
   heatsink + persetujuan pemilik board.**
3. ADMA-off build (buang SDIO_TX/RX_ADMA_MODE) — cadangan bila
   polling stabil tapi data path tetap macet.
4. Patch locking cfg80211 — TIDAK ada target konkret; jangan tebak.

### 6.5 Tes aman berikutnya (persis, butuh pemilik board di dekat board)

Tes A dulu (polling, tanpa risiko heatsink): radio tetap disabled,
script boot sekali-jalan seperti kemarin tapi urutan dibalik —
dump `/proc/interrupts`, `uptime`, `/proc/loadavg` SEBELUM `iw`,
lalu `insmod` BSP polling + sprdwl dari path file (bukan modprobe,
supaya modul lama tidak terpakai), sleep 5, dump interrupts lagi,
`iw dev` di background + watchdog 10 dtk yang menulis `ps`,
`/proc/interrupts`, `dmesg | tail`, dan `echo w >
/proc/sysrq-trigger` (dump blocked tasks) ke log, sync per tahap.
Stabil + `iw dev` normal → lanjut naikkan AP manual bertahap
(HT20/ch36 dulu). Freeze juga → biang bukan IRQ; lanjut Tes B
(SDR104, heatsink) dengan script yang sama memakai modul stock.
Autoload tetap DILARANG sampai satu siklus boot + AP + klien
connect terbukti.

## 7. UPDATE 14 Des 23:16 — repo armbian/uwe5622 (temuan pemilik board)

pemilik board menemukan https://github.com/armbian/uwe5622.git (master
42f2b31, 9 Des 2026). Hasil perbandingan md5 seluruh file
.c/.h/Makefile/Kconfig (211 file kita vs 209 master, selisih hanya
file generated .mod.c): **source kita di VPS
(/home/ubuntu/uwe5622-build/src) praktis identik dengan master
terkini** — hanya SATU file beda, `unisocwifi/cfg80211.c`, dan
bedanya hanya dua patch kita sendiri: (1) guard helper AP 7.1
(setara commit upstream 42f2b31, penempatan sedikit beda, efek
sama), (2) guard CPTCFG pada `set_wiphy_params` (baris 2482) yang
upstream TIDAK punya — tanpa patch ini build melawan header
backports 6.18.55 memakai signature lama yang salah.

Konsekuensi: semua commit hang-relevant yang pemilik board sorot
(aa33e85 loopcheck cancel-dari-diri-sendiri — deadlock nyata kelas
freeze kita, edab736/1520623 CP2 reset, 9c47207 reset chip,
a789c17 release card, 40a0aa8 kompat <6.12) **sudah ada di source
yang kita build**. Freeze kita bukan bug-bug itu. Rebuild dari
master akan menghasilkan modul yang secara fungsional identik
(bahkan kehilangan guard CPTCFG), jadi BUKAN kandidat perbaikan.
Kandidat utama tetap §6.4: BSP polling (Tes A) lalu DTB SDR104
(Tes B). Kredit: pemilik board yang menemukan repo ini; nilainya
memastikan source kita mutakhir dan menutup jalur "update driver"
sebagai dugaan.

## 8. UPDATE 15 Des — ROOT CAUSE KETEMU: deadlock wiphy mutex di del_virtual_intf

Tes A (BSP polling) dan Tes B (SDR104) sama-sama freeze di `iw dev`;
teori IRQ dan SDIO mode gugur. Dump sysrq-w Tes B
(`wifi-testB.log`) + simbolisasi offset (base modul page-aligned;
dua modul independen cocok):

- `task:ucode` D: `cfg80211_remove_virtual_intf` →
  `sprdwl_cfg80211_del_iface+0x110` → `sprdwl_del_iface+0x48` →
  `unregister_netdevice` → notifier `cfg80211_netdev_notifier_call`
  menunggu.
- `task:iw` D: `nl80211_send_iface` menunggu lock yang sama.
- ps Tes B: PID 6910 `ucode ./mac80211.sh mac80211 setup radio0
  {"disabled":true,...}`, PID 6941 `ucode
  /usr/share/hostap/wdev.uc phy0 set_config {}` (D), wpa_supplicant
  global juga D.

### 8.1 Rantai pemicu (userspace)

Radio `disabled=1` TIDAK menghentikan netifd: setup pertama
`antenna_changed` (data kosong) → `reset_config()` di
`/lib/netifd/wireless/mac80211.sh` → `wdev.uc phy0 set_config '{}'`
→ config kosong menghapus wlan0 yang ada → `wdev_remove()` =
`NL80211_CMD_DEL_INTERFACE`. Lead pemilik board dari DBAI (Insomnia,
Apr 2024: WiFi beres hanya ganti mac80211.sh) konsisten: script
lama/patched DBAI menghindari jalur ini. ULO-Builder
(armarchindo, temuan pemilik board; dibaca teks saja, tidak dijalankan)
tidak punya overlay mac80211.sh di `device/h618-orangepi-zero3/`
— hanya `modules.d` autoload uwe5622_bsp_sdio/sprdwl_ng/
sprdbt_tty; ada tarball `jamu_wifi-on_*` di `patch/` (tidak
dibuka). wisnu-dump tidak menangkap mac80211.sh; config wireless
firmware komunitas DBAI radio0 enabled (AP), jadi jalur DEL_INTERFACE tidak
terpicu di sana.

### 8.2 Deadlock (kernel)

Model locking cfg80211 6.13+/backports 6.18: `nl80211_del_interface`
unlock wiphy.mtx → dev_close → **lock lagi** →
`cfg80211_remove_virtual_intf` → driver `del_virtual_intf` di
bawah wiphy mutex. Driver vendor memanggil `unregister_netdevice()`
mentah (main.c:1503) → notifier NETDEV_UNREGISTER
`guard(wiphy)` → mutex yang sama, task yang sama = self-deadlock
permanen. `iw dev` dan semua nl80211 berikutnya antre di
wiphy_lock. Di backports 6.12 firmware komunitas DBAI tidak ada wiphy mutex,
notifier hanya rtnl, jadi jalan. Jalur add simetris:
`add_virtual_intf` di bawah wiphy lock + `register_netdevice()`
mentah (main.c:1481) → notifier NETDEV_REGISTER guard(wiphy) =
deadlock yang sama saat AP dinaikkan netifd. Probe lolos karena
hanya rtnl, tanpa wiphy lock.

API yang benar (header cfg80211 6.18): "In contexts coming from
cfg80211 callbacks, you must call cfg80211_register_netdevice()
rather than register_netdevice()" dan pasangan
`cfg80211_unregister_netdevice()`.

### 8.3 Fix ter-build

Patch 2 baris `main.c` (guard `>=6.13 || CPTCFG_CFG80211*`):
`register_netdevice`→`cfg80211_register_netdevice`,
`unregister_netdevice`→`cfg80211_unregister_netdevice`.
File: `uwe5622-6.18-wiphy-netdev.patch`;
modul `sprdwl_ng-6.18-wiphyfix.ko` 541.720 B strip-debug,
vermagic 6.12.112, depends cfg80211,uwe5622_bsp_sdio,compat,
simbol undefined `cfg80211_register_netdevice` +
`cfg80211_unregister_wdev` terverifikasi, SHA256
`59729000f9df9887c3193d17509eb3edf30b4537ad6d7dde86d6fa4adb98b979`.
Source build di VPS `src-wiphyfix/` (src asli tidak diubah),
log `build-wifi-wiphyfix.log` exit 0. Belum di-load di board.

Catatan: jalur probe kini juga lewat cfg80211_register_netdevice
(lockdep_assert wiphy.mtx; board tanpa lockdep, fungsional sama).
Bila muncul WARN, ambil wiphy_lock di sprdwl_core_init.

### 8.4 Tes berikutnya (sekali-jalan, pemilik board di dekat board)

1. Script boot: insmod BSP stock + `sprdwl_ng-6.18-wiphyfix.ko`
   dari file, dmesg penuh ke log SEBELUM iw, lsmod, sleep 5,
   `iw dev` watchdog 10 dtk, sysrq-w, lalu `iwinfo`.
   Sukses = iw dev finished (netifd reset_config DEL_INTERFACE
   tidak lagi deadlock).
2. Lanjut bertahap: enable radio0 AP HT20/ch36 dulu, cek hostapd
   naik + klien connect, baru VHT80/ch157.
3. Workaround tanpa modul baru (cadangan): hapus config wireless
   radio0 supaya netifd tidak setup phy sama sekali — membuktikan
   teori tapi AP tidak bisa dikelola netifd; bukan solusi akhir.
4. Autoload tetap dilarang sampai boot+AP+klien terbukti.
