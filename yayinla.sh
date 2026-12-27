#!/bin/zsh
# web/ klasörünü sunucuya gönderir. Hedef, depoya girmeyen .yayin.env dosyasındaki
# YAYIN_HEDEF (kullanıcı@sunucu:/yol/mdtobook) değeridir.
set -e
cd "$(dirname "$0")"
source ./.yayin.env
: "${YAYIN_HEDEF:?YAYIN_HEDEF boş}"
chmod -R u=rwX,go=rX web
rsync -rptz --delete --exclude .DS_Store web/ "${YAYIN_HEDEF%/}/"
curl -fsS https://sidre.site/mdtobook/ | cmp - web/index.html && echo "Yayında: https://sidre.site/mdtobook/"
