#!/bin/zsh
# web/ klasörünü sunucuya gönderir. Hedef, depoya girmeyen .yayin.env dosyasındaki
# YAYIN_HEDEF (kullanıcı@sunucu:/yol/mdtobook) değeridir.
set -e
cd "$(dirname "$0")"
source ./.yayin.env
: "${YAYIN_HEDEF:?YAYIN_HEDEF boş}"
rsync -rtz --delete --exclude .DS_Store --chmod=D755,F644 web/ "${YAYIN_HEDEF%/}/"
curl -fsS -o /dev/null -w "Yayında: %{url_effective} (%{http_code})\n" https://sidre.site/mdtobook/
