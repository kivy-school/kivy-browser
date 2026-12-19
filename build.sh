#!/bin/sh
# ./build.sh [serve]  builds the site into ./site
#   KIVY        kivy checkout (psychowasp/kivy wasm-support), default ../kivy
#   KIVY_WHEEL  its Pyodide wheel, default $KIVY/dist-wasm/kivy-*.whl
#   CARBONKIVY  CarbonKivy checkout, default ../CarbonKivy
#   KIVYMD      KivyMD checkout, default ../KivyMD
#   PYSPIRV_WASM  pyspirv.wasm, default: the one in the newest pyspirv below 0.1.0 on PyPI
set -e
cd "$(dirname "$0")"
KIVY=${KIVY:-../kivy}
CARBONKIVY=${CARBONKIVY:-../CarbonKivy}
KIVYMD=${KIVYMD:-../KivyMD}
KIVY_WHEEL=${KIVY_WHEEL:-$(ls "$KIVY"/dist-wasm/kivy-*.whl | head -1)}
KIVY_SOURCE=${KIVY_SOURCE:-https://github.com/psychowasp/kivy/blob/wasm-support/examples/}
CARBONKIVY_SOURCE=${CARBONKIVY_SOURCE:-https://github.com/CarbonKivy/CarbonKivy/blob/master/examples/}
KIVYMD_SOURCE=${KIVYMD_SOURCE:-https://github.com/kivymd/KivyMD/blob/master/}
PYSPIRV_SOURCE=${PYSPIRV_SOURCE:-https://github.com/kivy-school/kivy-browser/blob/main/pyspirv/src/kivy_pyspirv/}
WASM_INDEX=https://pypi.kivyschool.com/packages
PYPI=https://files.pythonhosted.org/packages/py3

rm -rf site build/carbonkivy build/kivymd build/ck-src build/md-src build/pyspirv build/pyspirv-stdlib
mkdir -p build

# kivy_pyspirv: pyspirv_builder compiles pyspirv/src/**/*.py to Kivy .glsl,
# with the newest pyspirv and pyspirv-stdlib below 0.1.0 from PyPI. The
# playground gets the same compiler (pyspirv.wasm, in the pyspirv wheel) and
# the same stdlib.
uv run --no-project -p '>=3.13' --refresh-package pyspirv --refresh-package pyspirv-stdlib \
    --with 'pyspirv<0.1.0' --with 'pyspirv-stdlib<0.1.0' python - <<'EOF'
import shutil
from importlib.metadata import distribution
pyspirv, stdlib = distribution('pyspirv'), distribution('pyspirv-stdlib')
print(f'pyspirv {pyspirv.version}, pyspirv-stdlib {stdlib.version}')
shutil.copy(pyspirv.locate_file('pyspirv_builder/pyspirv.wasm'), 'build/pyspirv.wasm')
shutil.copytree(stdlib.locate_file('pyspirv/stdlib'), 'build/pyspirv-stdlib/pyspirv/stdlib',
                ignore=shutil.ignore_patterns('__pycache__'))
EOF
PYSPIRV_WASM=${PYSPIRV_WASM:-build/pyspirv.wasm}
PYSPIRV_WASM=$(cd "$(dirname "$PYSPIRV_WASM")" && pwd)/$(basename "$PYSPIRV_WASM")
PYSPIRV_WASM=$PYSPIRV_WASM SOURCE_DATE_EPOCH=315532800 \
    uv build --directory pyspirv --refresh-package pyspirv --refresh-package pyspirv-stdlib --wheel --out-dir ../build/pyspirv
cp -R "$CARBONKIVY" build/ck-src
patch -s -p1 -d build/ck-src < patches/carbonkivy-kivy3.patch
SOURCE_DATE_EPOCH=315532800 uv build --wheel --out-dir build/carbonkivy build/ck-src

# kivymd minus materialshapes dep; src path must not contain "kivymd/"
cp -R "$KIVYMD" build/md-src
sed -i.orig '/"materialshapes/s/^/#/' build/md-src/setup.py
patch -s -p1 -d build/md-src < patches/kivymd-kivy3.patch
SOURCE_DATE_EPOCH=315532800 uv build --wheel --out-dir build/kivymd build/md-src
for url in \
    $WASM_INDEX/pillow-12.3.0-cp313-cp313-pyemscripten_2025_0_wasm32.whl \
    $WASM_INDEX/materialyoucolor-3.0.2-cp313-cp313-pyemscripten_2025_0_wasm32.whl \
    $PYPI/a/asyncgui/asyncgui-0.6.3-py3-none-any.whl \
    $PYPI/a/asynckivy/asynckivy-0.6.4-py3-none-any.whl \
    $PYPI/f/faker/faker-40.44.0-py3-none-any.whl; do
    curl -sSfL --output-dir build/kivymd -O "$url"
done

uvx --with mkdocs-material mkdocs build
python3 tools/pack.py --site site \
    --kivy-examples "$KIVY/examples" --kivy-list kivy_examples.txt --kivy-source "$KIVY_SOURCE" \
    --carbonkivy-examples "$CARBONKIVY/examples" --carbonkivy-source "$CARBONKIVY_SOURCE" \
    --kivymd-root build/md-src --kivymd-source "$KIVYMD_SOURCE" \
    --pyspirv-examples pyspirv/examples --pyspirv-source "$PYSPIRV_SOURCE" \
    --pyspirv-stdlib build/pyspirv-stdlib \
    "$KIVY_WHEEL" build/carbonkivy/carbonkivy-*.whl build/kivymd/*.whl build/pyspirv/kivy_pyspirv-*.whl
mkdir -p site/pyspirv
cp "$PYSPIRV_WASM" site/pyspirv/pyspirv.wasm
du -sh site site/wheels/* | sort -h

if [ "$1" = "serve" ]; then
    python3 -m http.server --directory site --bind 127.0.0.1 "${PORT:-8000}"
fi
