#!/bin/bash

BASE_URL="http://192.168.0.1"
LOGIN_URL="$BASE_URL/login.cgi"
SMS_URL="$BASE_URL/data.ria"
COOKIE_JAR="cookies.txt"

clear
echo "===== D-Link SMS Manager ====="
echo

# Login
read -p "Username: " USERNAME
read -s -p "Password: " PASSWORD
echo
PASS_MD5=$(echo -n "$PASSWORD" | md5 | awk '{print $1}')

echo "[1] Login..."
LOGIN_RESPONSE=$(curl -s -c "$COOKIE_JAR" \
  -X POST "$LOGIN_URL" \
  -H "Content-Type: application/x-www-form-urlencoded; charset=UTF-8" \
  --data "uname=$USERNAME&passwd=$PASS_MD5")

if [[ "$LOGIN_RESPONSE" != *"remain"* ]]; then
  echo "❌ Login gagal!"
  exit 1
fi

# Ambil qSessId
QSESSID=$(grep qSessId "$COOKIE_JAR" | awk '{print $7}')

# Tambahkan cookie manual supaya SMS bisa diambil
echo -e "192.168.0.1\tFALSE\t/\tFALSE\t0\tDWRLOGGEDUSER\t$USERNAME" >> "$COOKIE_JAR"
echo -e "192.168.0.1\tFALSE\t/\tFALSE\t0\tDWRLOGGEDTIMEOUT\t300" >> "$COOKIE_JAR"
echo -e "192.168.0.1\tFALSE\t/\tFALSE\t0\tDWRLOGGEDID\t$QSESSID" >> "$COOKIE_JAR"

echo "✅ Login sukses"
echo "✅ qSessId: $QSESSID"
echo "✅ Cookie: $COOKIE_JAR"
echo

# Fungsi ambil AuthID
get_authid() {
  AUTH_RAW=$(curl -s -b "$COOKIE_JAR" "$BASE_URL/data.ria?token=1")
  AUTHID=$(echo "$AUTH_RAW" | tr -d '{}' | tr -d '"')
  if [[ -z "$AUTHID" ]]; then
    echo "❌ AuthID gagal diambil!"
    exit 1
  fi
  echo "$AUTHID"
}

# Fungsi ambil SMS
get_sms() {
  curl -s -b "$COOKIE_JAR" "$SMS_URL?CfgType=sms_action&cont=inbox"
}

# Fungsi tampil SMS
show_sms() {
  SMS_JSON="$1"
  TOTAL=$(echo "$SMS_JSON" | grep -o '"total":[0-9]*' | cut -d: -f2)
  if [[ "$TOTAL" == "" || "$TOTAL" == "0" ]]; then
    echo "📭 Tidak ada SMS"
    return 1
  fi

  echo "=== SMS INBOX ($TOTAL pesan) ==="
  echo
  TAGS=()
  for i in $(seq 1 $TOTAL); do
    M="M$i"
    PHONE=$(echo "$SMS_JSON" | grep -o "\"$M\":{[^}]*" | grep -o '"phone":"[^"]*"' | cut -d'"' -f4)
    DATE=$(echo "$SMS_JSON" | grep -o "\"$M\":{[^}]*" | grep -o '"date":"[^"]*"' | cut -d'"' -f4)
    MSG=$(echo "$SMS_JSON" | grep -o "\"$M\":{[^}]*" | grep -o '"msg":"[^"]*"' | cut -d'"' -f4)
    TAG=$(echo "$SMS_JSON" | grep -o "\"$M\":{[^}]*" | grep -o '"tag":"[^"]*"' | cut -d'"' -f4)
    TAGS+=("$TAG")

    echo "[$i]"
    echo "Dari    : $PHONE"
    echo "Tanggal : $DATE"
    echo "TAG     : $TAG"
    echo -e "Pesan   :\n$MSG"
    echo
  done
  return 0
}

# Fungsi hapus SMS per tag
delete_sms() {
  local TAG="$1"
  AUTHID=$(get_authid)
  echo "🗑 Hapus SMS dengan TAG: $TAG (AuthID: $AUTHID)"
  RESPONSE=$(curl -s -b "$COOKIE_JAR" -X POST "$BASE_URL/webpost.cgi" \
    -H "Content-Type: application/json; charset=UTF-8" \
    -H "X-Requested-With: XMLHttpRequest" \
    -H "Origin: $BASE_URL" \
    -H "Referer: $BASE_URL/controlPanel.html" \
    -d "{\"CfgType\":\"sms_action\",\"type\":\"inbox\",\"cmd\":\"del\",\"tag\":\"$TAG\",\"authID\":\"$AUTHID\"}")

  if [[ "$RESPONSE" == *"Done"* ]]; then
    echo "✅ Berhasil dihapus"
  else
    echo "❌ Gagal menghapus SMS"
  fi
}

# ===== Loop utama =====
while true; do
  echo "[3] Ambil SMS..."
  SMS_JSON=$(get_sms)
  if ! show_sms "$SMS_JSON"; then
    echo "✅ Inbox kosong. Keluar..."
    break
  fi

  read -p "Delete SMS nomor berapa? (ALL/EXIT/nomor): " CMD
  case "$CMD" in
    ALL|all)
      for TAG in "${TAGS[@]}"; do
        delete_sms "$TAG"
      done
      ;;
    EXIT|exit)
      echo "Keluar..."
      break
      ;;
    *)
      if [[ "$CMD" =~ ^[0-9]+$ ]] && (( CMD >= 1 && CMD <= ${#TAGS[@]} )); then
        INDEX=$((CMD-1))
        delete_sms "${TAGS[$INDEX]}"
      else
        echo "Input tidak valid"
      fi
      ;;
  esac
  echo
done
