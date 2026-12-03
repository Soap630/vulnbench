set -x
mkdir -p /build/php /build/bin
for package in /build/debs/*.deb; do dpkg-deb -x "$package" /build/php; done
export LD_LIBRARY_PATH=/build/php/usr/lib/x86_64-linux-gnu
export PHPRC=/build/php.ini PHP_INI_SCAN_DIR=/build/empty COMPOSER_DISABLE_NETWORK=1 COMPOSER_HOME="$HOME/composer"
mkdir -p "$PHP_INI_SCAN_DIR"
extdir=$(dirname "$(find /build/php -name curl.so -print -quit)")
echo "extension_dir=$extdir" > "$PHPRC"
for ext in ctype iconv mbstring curl gd zip dom simplexml xml xmlreader xmlwriter intl fileinfo tokenizer phar; do
    if test -f "$extdir/$ext.so"; then echo "extension=$ext" >> "$PHPRC"; fi
done
ln -s /build/php/usr/bin/php8.4 /build/bin/php
export PATH="/build/bin:$PATH"
cp composer.lock /build/upstream-composer.lock
# Use the archived dist files for the exact references in the upstream lock.
python3 - <<'PY'
import json
from pathlib import Path
lock = Path("composer.lock")
data = json.loads(lock.read_text())
for pkg in data["packages"]:
    archive = Path("/build/dist") / (pkg["name"].replace("/", "--") + ".zip")
    pkg["dist"]["url"] = archive.resolve(strict=True).as_uri()
lock.write_text(json.dumps(data))
PY
php /build/composer.phar install --no-dev --prefer-dist --no-interaction --optimize-autoloader
mv /build/upstream-composer.lock composer.lock
php /build/composer.phar check-platform-reqs --no-dev
php bin/grav --version
tar czf /build/output/grav.tar.gz .
