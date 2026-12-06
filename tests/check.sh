#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname -- "${BASH_SOURCE[0]}")/.."
for script in install.sh uninstall.sh scripts/ipad host/ipad-auto packaging/build-host-deb.sh tests/check.sh; do
    bash -n "$script"
done
python3 - <<'PY'
from pathlib import Path
import plistlib, json
for p in Path('host').rglob('*.py'):
    compile(p.read_text(), str(p), 'exec')
with open('ios/Resources/Info.plist', 'rb') as f:
    info = plistlib.load(f)
assert info['CFBundleIdentifier'] == 'com.shuraim.link'
assert info['CFBundleExecutable'] == 'ShuraimsLink'
assert 'Package: com.shuraim.link' in Path('ios/control').read_text()
for p in Path('extensions').glob('*/metadata.json'):
    json.loads(p.read_text())
for p in ['LICENSE', 'NOTICE', 'ios/Resources/UPSTREAM-LICENSE.txt', 'ios/Resources/libjpeg-turbo-LICENSE.md', 'ios/vendor/libjpeg-turbo/README.ijg']:
    assert Path(p).is_file(), p
print('Python syntax, plist, package identity, extension metadata and license files: OK')
PY
./scripts/ipad version
./scripts/ipad help >/dev/null
python3 tests/test_ecosystem.py
echo 'All static, unit, and integration checks passed.'
