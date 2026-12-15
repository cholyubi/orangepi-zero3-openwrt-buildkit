# Alias eSIM (lpac) - output tersusun, satu panggilan lpac dalam satu waktu
# Pasang di /etc/profile.d/40-esim.sh, login ulang SSH supaya terbaca.
# Parser JSON memakai jsonfilter bawaan OpenWrt (jq di board ini rusak).

_esim_lock() {
	if ! mkdir /tmp/esim-lpac.lock 2>/dev/null; then
		echo "lpac sedang berjalan, tunggu sebentar lalu coba lagi."
		return 1
	fi
}

_esim_unlock() {
	rmdir /tmp/esim-lpac.lock 2>/dev/null
	rm -f /tmp/esim-out.json
}

# Ambil satu field dari JSON hasil lpac terakhir
_esim_get() {
	jsonfilter -i /tmp/esim-out.json -e "$1" 2>/dev/null
}

# Cek hasil lpac terakhir, cetak rapi. Return 0 kalau sukses.
_esim_check() {
	code=$(_esim_get '@.payload.code')
	msg=$(_esim_get '@.payload.message')
	if [ "$code" = "0" ]; then
		return 0
	fi
	echo "Gagal (code ${code:-?}): ${msg:-output lpac tidak terbaca}"
	return 1
}

_esim_result() {
	if _esim_check; then
		echo "Berhasil: $(_esim_get '@.payload.message')"
	fi
}

# Terima ICCID langsung, atau nomor/nickname yang dicarikan ICCID-nya.
# Memanggil lpac profile list sekali; harus di dalam lock.
_esim_resolve() {
	case "$1" in
		89*) echo "$1"; return 0 ;;
	esac
	timeout 40 lpac profile list > /tmp/esim-out.json 2>/dev/null || return 1
	i=0
	while :; do
		iccid=$(_esim_get "@.payload.data[$i].iccid")
		[ -z "$iccid" ] && break
		nick=$(_esim_get "@.payload.data[$i].profileNickname")
		if [ "$nick" = "$1" ]; then
			echo "$iccid"
			return 0
		fi
		i=$((i + 1))
	done
	return 1
}

esim-list() {
	_esim_lock || return 1
	timeout 40 lpac profile list > /tmp/esim-out.json 2>/dev/null; rc=$?
	if [ $rc -ne 0 ]; then
		_esim_unlock
		echo "lpac gagal/timeout (exit $rc)."
		return $rc
	fi
	if ! _esim_check; then
		_esim_unlock
		return 1
	fi
	echo "No  Status    Nomor/Nickname     Provider      ICCID"
	echo "--  --------  -----------------  ------------  -------------------"
	i=0
	aktif=0
	while :; do
		iccid=$(_esim_get "@.payload.data[$i].iccid")
		[ -z "$iccid" ] && break
		state=$(_esim_get "@.payload.data[$i].profileState")
		nick=$(_esim_get "@.payload.data[$i].profileNickname")
		prov=$(_esim_get "@.payload.data[$i].serviceProviderName")
		[ -z "$nick" ] && nick="-"
		[ -z "$prov" ] && prov="-"
		if [ "$state" = "enabled" ]; then
			status="AKTIF"
			aktif=$((aktif + 1))
		else
			status="nonaktif"
		fi
		printf '%-3s %-9s %-18s %-13s %s\n' "$((i + 1))" "$status" "$nick" "$prov" "$iccid"
		i=$((i + 1))
	done
	echo "Total: $i profil, $aktif aktif"
	_esim_unlock
}

esim-info() {
	_esim_lock || return 1
	timeout 40 lpac chip info > /tmp/esim-out.json 2>/dev/null; rc=$?
	if [ $rc -ne 0 ]; then
		_esim_unlock
		echo "lpac gagal/timeout (exit $rc)."
		return $rc
	fi
	if ! _esim_check; then
		_esim_unlock
		return 1
	fi
	echo "EID              : $(_esim_get '@.payload.data.eidValue')"
	echo "Firmware eUICC   : $(_esim_get '@.payload.data.EUICCInfo2.euiccFirmwareVer')"
	echo "Versi profil     : $(_esim_get '@.payload.data.EUICCInfo2.profileVersion')"
	echo "SVN              : $(_esim_get '@.payload.data.EUICCInfo2.svn')"
	echo "Memori bebas     : $(_esim_get '@.payload.data.EUICCInfo2.extCardResource.freeNonVolatileMemory') byte (non-volatile), $(_esim_get '@.payload.data.EUICCInfo2.extCardResource.freeVolatileMemory') byte (volatile)"
	echo "Root DS          : $(_esim_get '@.payload.data.EuiccConfiguredAddresses.rootDsAddress')"
	ddp=$(_esim_get '@.payload.data.EuiccConfiguredAddresses.defaultDpAddress')
	echo "Default DP       : ${ddp:--}"
	_esim_unlock
}

esim-on() {
	if [ -z "$1" ]; then echo "Pakai: esim-on <ICCID|nomor>"; return 1; fi
	_esim_lock || return 1
	iccid=$(_esim_resolve "$1")
	if [ -z "$iccid" ]; then
		_esim_unlock
		echo "Profil tidak ditemukan: $1"
		return 1
	fi
	echo "Mengaktifkan $iccid ..."
	timeout 40 lpac profile enable "$iccid" > /tmp/esim-out.json 2>/dev/null
	_esim_result
	_esim_unlock
}

esim-off() {
	if [ -z "$1" ]; then echo "Pakai: esim-off <ICCID|nomor>"; return 1; fi
	_esim_lock || return 1
	iccid=$(_esim_resolve "$1")
	if [ -z "$iccid" ]; then
		_esim_unlock
		echo "Profil tidak ditemukan: $1"
		return 1
	fi
	echo "Menonaktifkan $iccid ..."
	timeout 40 lpac profile disable "$iccid" > /tmp/esim-out.json 2>/dev/null
	_esim_result
	_esim_unlock
}

esim-del() {
	if [ -z "$1" ]; then echo "Pakai: esim-del <ICCID|nomor>"; return 1; fi
	_esim_lock || return 1
	iccid=$(_esim_resolve "$1")
	if [ -z "$iccid" ]; then
		_esim_unlock
		echo "Profil tidak ditemukan: $1"
		return 1
	fi
	printf 'Hapus permanen profil %s (%s)? Ketik YA untuk lanjut: ' "$1" "$iccid"
	read ans
	if [ "$ans" != "YA" ]; then
		_esim_unlock
		echo "Dibatalkan."
		return 1
	fi
	timeout 40 lpac profile delete "$iccid" > /tmp/esim-out.json 2>/dev/null
	_esim_result
	_esim_unlock
}

esim-dl() {
	if [ -z "$1" ]; then echo "Pakai: esim-dl '<kode aktivasi LPA:1\$...>'"; return 1; fi
	_esim_lock || return 1
	echo "Mengunduh profil, bisa makan waktu ..."
	timeout 180 lpac profile download -a "$1" > /tmp/esim-out.json 2>/dev/null
	_esim_result
	_esim_unlock
}

esim-help() {
	cat <<'EOF'
Perintah eSIM:
  esim-list                  daftar profil (tabel rapi)
  esim-info                  info eUICC
  esim-on  <ICCID|nomor>     aktifkan profil
  esim-off <ICCID|nomor>     nonaktifkan profil
  esim-del <ICCID|nomor>     hapus profil (minta konfirmasi YA)
  esim-dl  '<kode aktivasi>' unduh profil baru
Satu perintah satu waktu, jangan dijalankan beruntun/bersamaan.
EOF
}
