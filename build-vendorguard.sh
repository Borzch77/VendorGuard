#!/system/bin/sh
# Собирает zip всех версий VendorGuard и публикует их в Documents/VendorGuard/<ver>/
# Запуск: sh build-vendorguard.sh
set -e

BASE=$(cd "$(dirname "$0")" && pwd)
DOCS=/data/media/0/Documents/VendorGuard
ZIP=/data/data/com.termux/files/usr/bin/zip

build() {
    name="$1"; ver="$2"
    src="$BASE/$name/module"
    out="$BASE/$name/VendorGuard-$ver.zip"
    [ -d "$src" ] || { echo "нет $src"; exit 1; }
    rm -f "$out"
    ( cd "$src" && "$ZIP" -r -X "$out" . \
        -x 'module.log*' 'state/*' 'state/.*' \
           'system/*' 'vendor/*' 'product/*' 'system_ext/*' 'odm/*' >/dev/null )
    echo "built: $out ($(wc -c < "$out" | tr -d ' ') bytes)"
}

publish() {
    name="$1"; ver="$2"
    zip="$BASE/$name/VendorGuard-$ver.zip"
    dir="$BASE/$name"
    su -c "mkdir -p '$DOCS/$ver' && cp -f '$zip' '$DOCS/$ver/' && cp -f '$dir'/*.md '$DOCS/$ver/' 2>/dev/null; [ -d '$dir/module' ] && { rm -rf '$DOCS/$ver/source'; cp -a '$dir/module' '$DOCS/$ver/source'; rm -rf '$DOCS/$ver/source/state' '$DOCS/$ver/source/system' '$DOCS/$ver/source/vendor' '$DOCS/$ver/source/product' '$DOCS/$ver/source/system_ext' '$DOCS/$ver/source/odm'; rm -f '$DOCS/$ver/source/module.log'*; cp -f '$dir'/*.md '$dir/install.sh' '$DOCS/$ver/source/' 2>/dev/null; }; chmod 0644 '$DOCS/$ver/'* 2>/dev/null; find '$DOCS/$ver' -type d -exec chmod 2770 {} + 2>/dev/null; find '$DOCS/$ver' -type f -name '*.sh' -exec chmod 0775 {} + 2>/dev/null; chown -R 10232:1023 '$DOCS/$ver' 2>/dev/null; true"
    echo "published: $DOCS/$ver/"
}

V3VER=$(sed -n 's/^version=//p' "$BASE/VendorGuard_v3.0/module/module.prop")
[ -n "$V3VER" ] || V3VER=v3.0

build VendorGuard_v3.0 "$V3VER"

su -c "mkdir -p '$DOCS'"
publish VendorGuard_v3.0 "$V3VER"

echo "done"
