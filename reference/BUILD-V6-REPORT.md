# BUILD-V6-REPORT — OpenWrt 25.12.6 OrangePi Zero3 (xunlong_orangepi-zero3)

**Tanggal build:** 2026-12-14 malam WITA
**Alasan:** v5 di-flash (balenaEtcher) dan board boot normal (heartbeat
LED, first-boot selesai, resize tahap 1 jalan) tapi **tidak ada eth0**,
dan rootfs tidak ter-grow (partisi 8 GiB, fs tetap 488M). Dua bug
diperbaiki di v6; tidak ada perubahan paket/modem/WiFi.
**Builder:** assembly sama persis metode v5 di Oracle VPS
(`/home/ubuntu/<hostname>-v6-build/`): staging rootfs v4 disalin, rootfs ext4
512 MiB via `fakeroot mke2fs`, shell sdcard ImageBuilder yang sama
(p2 start 45056, size 1048576), uImage baru ditanam di p1.
**Hasil:** `openwrt-25.12.6-<hostname>-v6-ext4-sdcard.img.gz`

## 1. File hasil (deliverables)

| Lokasi | File |
|---|---|
| VM `~/workspace/<hostname>-25.12.6-v6/` | `openwrt-25.12.6-<hostname>-v6-ext4-sdcard.img.gz`, `uImage-patched-ehci23-mmc-led-fixed-v5`, `v6.manifest`, `BUILD-V6-REPORT.md`, `scripts/70-rootpt-resize`, `scripts/80-rootfs-resize`, log build/simulasi |
| VPS `/home/ubuntu/<hostname>-v6/` | image + uImage standalone + manifest + `assemble-v6.log`, `sim-v6-32g.log`, `sim-logic.log`, `uimage-v5-build.log` |

- **Ukuran `.img.gz`:** 62.739.261 byte (v5: 62.732.744)
- **Ukuran `.img` hasil ekstrak:** **559.939.867 byte (~560 MB)**, sama v5
- **SHA256:** `6468ea158ec79a3a6767f66b9fabd761a4321421ddd618e9ffe40cdba9bfd556`
  (terverifikasi identik di VM dan VPS setelah transfer rsync)
- **Manifest paket:** `v6.manifest` — **333 paket, identik byte-per-byte
  dengan `v5.manifest`** (diff kosong).

## 2. Bug 1 — eth0 mati: konflik pin PI16 (LED HAT vs RGMII)

Log diag di board (v5):

```
sun50i-h616-pinctrl: pin PI16 already requested by 300b000.pinctrl:272; cannot claim for 5020000.ethernet
dwmac-sun8i 5020000.ethernet: Error applying setting, reverse things back
```

`gpio-leds` mengklaim PI16 (GPIO 272) untuk `wlan_hat_led` sebelum
ethernet probe; `ethernet@5020000` (`phy-mode = "rgmii-rxid"`,
pinctrl-0 = rgmii-pins phandle 0x18) butuh PI16 sebagai pin RGMII,
gagal klaim, probe dibatalkan → tidak ada eth0.

### Tabel konflik pin kelima LED (terverifikasi di `v4.dts`)

| LED | Pin | GPIO | Grup pin yang memuat pin ini | Node pemilik grup | Status node | Konflik? |
|---|---|---|---|---|---|---|
| led-0 `red:status` (heartbeat) | PC12 | 76 | — (tidak ada grup) | — | — | Aman, **KEEP** |
| led-1 `green:power` | PC13 | 77 | mmc2-pins (PC0 PC1 PC5 PC6 PC8–PC11 PC13–PC16) | mmc@4022000 | `disabled` | Aman, **KEEP** |
| `inet_hat_led` | PC1 | 65 | mmc2-pins | mmc@4022000 | `disabled` | Aman, **KEEP** |
| `wlan_hat_led` | **PI16** | **272** | **rgmii-pins** (PI0–PI5 PI7–PI16) | **ethernet@5020000** | **`okay`** | **KONFLIK — node dihapus** |
| `wlan2_hat_led` | PI6 | 262 | i2c0-pins (PI5 PI6) | i2c@5002000 | `disabled` | Aman, **KEEP** |

Perbaikan: **hanya** node `led-wlan-hat-green` dihapus dari DTS.
rgmii-pins, phy-mode, dan semua node lain tidak disentuh. Konsekuensi:
LED WLAN HAT (PI16) tidak ada lagi di `/sys/class/leds/` — itu harga
yang harus dibayar supaya eth0 hidup; pin fisiknya memang pin ethernet.

### Perbandingan firmware komunitas DBAI — bagian yang tidak bisa ditentukan

Build firmware komunitas DBAI (24.10, kernel 6.6) boot dengan LED PI16 **dan** eth0
rgmii-rxid; dmesg-nya menunjukkan ethernet probe deferred (-517) lalu
sukses, tanpa konflik PI16. **Apakah rgmii-pins firmware komunitas DBAI tidak memuat PI16,
atau urutan probe-nya berbeda, TIDAK bisa ditentukan dari dump yang
tersedia (tidak ada DTB firmware komunitas DBAI).** Jadi setting ethernet firmware komunitas DBAI tidak
disalin; v6 memakai DTB stock 25.12.6 apa adanya minus satu node LED.

### uImage v5 (`uImage-patched-ehci23-mmc-led-fixed-v5`)

- Dibangun dari `v4.dts` → `v5.dts` (hapus satu node) → `dtc` → FIT
  (`fit-led-fix-v5.its`, incbin `stock-kernel.lzma` yang sama).
- **md5:** `1ebb59373df8f463308e163c70ac4c22`, ukuran 4.578.772 byte
  (v4: `94878128725fde18da19b6aca5a04a65`, 4.578.872 — selisih −100).
- **Kernel byte-identik:** FIT kernel crc32 `c1bce0a5`, sha1
  `85fc02d9bda53bd1af39e6229fb61f3eef7cfb3f` — sama persis v4.
- dtc warning: v4 181 → v5 **180**; satu-satunya beda kelas
  `gpios_property` 8→7 (node yang dihapus), tidak ada kelas baru.
  `v4.dts` recompile byte-identik dengan `v4.dtb` (baseline valid).
- FDT diekstrak dari uImage v5 (`dumpimage -T flat_dt -p 1`) =
  `v5.dtb` byte-identik; decompile menunjukkan node `leds` tepat
  **4 entri**: led-0 status/heartbeat, led-1 power, `inet_hat_led`,
  `wlan2_hat_led`. `wlan_hat_led` = 0 kemunculan. rgmii-pins utuh
  (PI0–PI5 PI7–PI16, function emac0), phy-mode `rgmii-rxid`.

### Diff DTB v4 → v5 (decompile, satu-satunya perubahan)

```diff
1027,1032d1026
< 		led-wlan-hat-green {
< 			label = "wlan_hat_led";
< 			gpios = <0x0f 0x08 0x10 0x00>;
< 			default-state = "on";
< 		};
<
```

## 3. Bug 2 — resize tahap 2 termakan di boot pertama (silent failure)

Bukti di board v5: partisi tumbuh ke 8 GiB, fs tetap 488M, marker
`/etc/rootfs-resize` tidak ada, script 80 sudah terhapus.

Penyebab: uci-defaults jalan alfabetis dalam **satu** boot. Boot 1:
`70-rootpt-resize` memperluas partisi, menulis marker, memanggil
`reboot` (async), exit 1 → runner lanjut ke `80-rootfs-resize` di boot
yang sama. Di situ 80 kena salah satu guard (lock `/var/lock/root-resize`
masih dipegang 70, atau `resize2fs` no-op karena kernel masih melihat
ukuran partisi lama sehingga fs di bawah target) lalu **exit 0** →
runner menghapus script → boot 2 tidak ada yang meng-grow fs. Versi v5
juga menulis marker tanpa syarat di akhir, apa pun hasilnya.

Perbaikan (`scripts/80-rootfs-resize`, md5 `98e1d64ed3c2975f808531151d4df4a5`;
v5 `6c22f6fa…`):

- **Semua** kegagalan guard dan hasil di bawah target exit **non-zero**
  → script dipertahankan, retry boot berikutnya. Tahap 2 tidak pernah
  reboot, jadi tidak ada reboot loop.
- Marker `/etc/rootfs-resize` **hanya** ditulis setelah sukses
  terverifikasi (fs ≥ 90% target) atau keadaan sudah-selesai
  terverifikasi (fs sudah ≥ 90% target, mis. grow online tahap 1).
- Guard marker tahap 1 dicek **setelah** cek sudah-selesai: kalau
  `/etc/rootpt-resize` belum ada dan fs masih kecil → exit 1 (tunggu
  tahap 1), bukan exit 0.
- `logger -t root-resize` di **setiap** jalur keluar dengan alasannya.
- Logika target tidak berubah: 8 GiB persis, dibatasi ukuran kartu,
  threshold 90%.

Perlakuan sama untuk `70-rootpt-resize` (md5
`8bee7a1f5555b33839c15c62140c21d2`; v5 `081537a9…`) sebatas yang tidak
bisa membuat reboot loop:

- Kegagalan guard **sebelum** sfdisk (sfdisk tidak ada, lock, discovery,
  sanity mmcblk/sd, baca sektor) → log + exit 1 (retry boot berikut),
  bukan exit 0 diam-diam. Jalur ini tidak pernah reboot.
- sfdisk gagal → log + exit 1 (retry; reboot hanya setelah sfdisk
  sukses **dan** marker tertulis, jadi tetap tidak ada loop).
- Marker sudah ada → log + exit 0. Fs sudah di target → marker ditulis
  (gagal tulis = exit 1 tanpa reboot), log + exit 0.
- Anti-reboot-loop tidak dilemahkan: marker sebelum reboot, reboot
  sekali, exit 1 setelah `reboot` — sama seperti v5.

Kedua script + 99 lolos `ash -n` dengan **busybox asli image**
(`qemu-aarch64-static -L staging …/bin/busybox ash -n`) dan `sh -n` host.

## 4. `99-<hostname>-v3`: section `led_wlan` dihapus

Sysfs `wlan_hat_led` tidak ada lagi, jadi section UCI-nya dihapus dari
staging copy (bukan dari tree v4). `led_inet` dan `led_wlan2` tetap.
Diff eksplisit terhadap v5:

```diff
14,21c14,15
< uci set system.led_wlan=led
< uci set system.led_wlan.name="WLAN"
< uci set system.led_wlan.sysfs="wlan_hat_led"
< uci set system.led_wlan.trigger="netdev"
< uci set system.led_wlan.dev="phy0-ap0"
< uci add_list system.led_wlan.mode="link"
< uci add_list system.led_wlan.mode="tx"
< uci add_list system.led_wlan.mode="rx"
---
> # v6: led_wlan removed - wlan_hat_led (PI16) dropped from DTB, PI16 is
> # rgmii ethernet pin; keeping it killed eth0. led_inet + led_wlan2 stay.
```

(md5 99: v5 `fd2b20b3…` → v6 `4188838c0d81a59df607bb4062e0b2cd`.
Satu-satunya kemunculan string `wlan_hat_led` yang tersisa adalah di
komentar itu.)

## 5. Yang berubah dari v5 — persis tiga file + uImage

md5 seluruh 2238 file staging v6 vs staging v5, diff **hanya**:

| File | md5 v5 | md5 v6 |
|---|---|---|
| `etc/uci-defaults/70-rootpt-resize` | `081537a9…` | `8bee7a1f…` |
| `etc/uci-defaults/80-rootfs-resize` | `6c22f6fa…` | `98e1d64e…` |
| `etc/uci-defaults/99-<hostname>-v3` | `fd2b20b3…` | `4188838c…` |

Plus uImage di p1: v4 (`94878128…`) → v5 (`1ebb5937…`).
Tidak berubah: 333 paket (manifest identik), rootfs awal 512 MiB
(df 488M, terpakai 151M, bebas 327M), target resize 8 GiB, modem/HAT
hotplug (md5 sama), WiFi radio0 ch157 VHT80 encryption none hidden
tanpa autoload (`grep uwe5622 /etc/modules.d/` = 0), LAN 192.168.2.1,
`sprdwl_ng.ko` SHA256 `bd48897d…`, tabel partisi MBR.

## 6. Bukti simulasi (VPS)

### 6a. Kartu 32 GB, loop device, image v6 final persis (metode v5)

```
BEFORE: p2 512M, df 488M (151M terpakai, 327M bebas), uImage md5 1ebb5937…
STAGE 1: DISK_SECTORS=62500000 PART_START=45056 TARGET_SECTORS=16777216
         TARGET_KB=8388608 threshold90=7549747 FS_KB=498900 proceed=yes
         sfdisk exit=0, tabel p2 -> 16777216 sektor PERSIS (8 GiB),
         marker tertulis, resize2fs no-op (kernel ukuran lama),
         reboot-needed=yes
REBOOT SIM (detach/reattach): sysfs p2 = 16777216 sektor, fdisk p2 8G
STAGE 2: resize2fs online exit=0, df 7.9G (151M terpakai, 7.7G bebas)
         FS_KB=8238300 >= threshold90 pass=yes, block count 2097152,
         file utuh (uImage/script/hotplug/sprdwl md5 sama)
e2fsck: exit 0 bersih
SECOND RUN: kedua marker ada, already-done=yes, sfdisk+resize2fs
         idempoten exit 0, df tetap 7.9G, e2fsck exit 0
```

### 6b. Skenario bug boot1-consumption — script asli, perintah di-stub

Script 70/80 yang sebenarnya dijalankan (hanya konstanta path
diganti: marker/mountinfo/sysfs/lockfile ke direktori sim;
`logger`/`lock`/`df`/`resize2fs`/`sfdisk` di-stub via PATH; semua
branching/guard/exit-code/marker adalah logika asli). Log lengkap:
`sim-logic.log`.

| # | Skenario | Hasil v6 | Perilaku v5 |
|---|---|---|---|
| 1 | Boot1: 80 jalan setelah 70, lock masih dipegang | **exit 1, tanpa marker** | exit 0, script terhapus |
| 2 | Boot1: lock bebas, resize2fs no-op, fs 498900K < target | **exit 1, tanpa marker** | exit 0 + marker, terhapus |
| 3 | Boot2: partisi terlihat, resize2fs grow ke 8238300K | **exit 0 + marker** | (tidak pernah jalan) |
| 4 | Jalan lagi, marker ada | exit 0 | — |
| 5 | Marker tahap 1 belum ada, fs kecil | **exit 1, tanpa marker** | exit 0, terhapus |
| 6 | 70: lock dipegang (guard sebelum sfdisk) | **exit 1**, sfdisk tidak dipanggil | exit 0, terhapus |
| 7 | 70: marker ada | exit 0 | exit 0 |

Setiap jalur keluar menghasilkan baris `logger -t root-resize …`
dengan alasan (terbukti di log harness).

## 7. Ekspektasi first boot untuk pemilik board

1. Flash SD cadangan dengan image v6 (cocokkan SHA256 §1 dulu).
   Jangan timpa kartu firmware komunitas DBAI.
2. Nyalakan board. **Reboot otomatis sekali** di tengah first boot
   (tahap 1) — jangan matikan daya. Tunggu ±3–4 menit total.
3. **eth0 harus ada sekarang:** `ip link` menunjukkan `eth0`,
   LAN **192.168.2.1**, DHCP server jalan, LuCI `https://192.168.2.1`.
   `dmesg | grep -iE "dwmac|PI16"` tidak boleh ada lagi error
   "pin PI16 already requested".
4. **Resize harus selesai di boot kedua:** `df -h /` ≈ **7,9G**
   (bukan 488M, bukan 30G). `logread | grep root-resize` menunjukkan
   `expanding partition … to 16777216 sectors`, lalu di boot kedua
   `stage2: growing ext4 rootfs …` dan
   `rootfs expansion complete (8238300K)`. Kedua marker ada:
   `ls /etc/rootpt-resize /etc/rootfs-resize`. Di boot pertama wajar
   ada baris `stage2: … will retry next boot` — itu fix-nya bekerja,
   bukan error.
5. **LED:** `ls /sys/class/leds/` tepat 4 entri —
   `red:status` (heartbeat), `green:power`, `inet_hat_led`,
   `wlan2_hat_led`. **`wlan_hat_led` TIDAK ADA** (disengaja, PI16
   milik ethernet). UCI LED hanya `led_inet` + `led_wlan2`.
6. Modem auto-connect seperti v5 (`logread | grep usb_wwan_hat`).
   WiFi internal tetap manual: `modprobe uwe5622_bsp_sdio` lalu
   `modprobe sprdwl_ng` (tidak ada autoload, radio0 ch157 VHT80
   hidden encryption none — tidak diubah).

Kalau eth0 tetap tidak ada atau `df -h` tetap 488M setelah dua boot:
kirim `dmesg | grep -iE "dwmac|pinctrl|ethernet"`,
`logread | grep root-resize`, `ls -la /etc/*resize* /sys/class/leds/`
— jangan hapus marker sebelum dilaporkan.

## 8. Catatan / flag

- LED WLAN HAT hilang permanen di jalur DTB ini. Kalau LED itu wajib,
  satu-satunya jalan adalah membuktikan rgmii tanpa PI16 tetap jalan
  di hardware ini (butuh DTB firmware komunitas DBAI / tes board) — tidak dilakukan di v6.
- Guard permanen (device bukan mmcblk/sd, binary hilang) sekarang
  retry tiap boot dengan log, tanpa reboot. Di board ini tidak
  terpicu; kalau terpicu, log-nya jelas dan board tetap normal.
- Feed/paket tidak berubah dari v4/v5 (staging yang sama). Board live
  tidak disentuh untuk build v6.
