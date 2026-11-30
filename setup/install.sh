#!/usr/bin/env bash
# Amar PDF — project setup installer.
# Runs in GitHub Actions / local build AFTER: npm install && npx cap add android && npx cap sync android
# 1) Installs the launcher icon from icon/res (base64, split where needed)
# 2) Sets the app version (versionCode 1 / versionName "1.0")
# 3) Installs the owner's fixed signing keystore and points debug+release
#    builds at it, so every build is signed with the same key.
# 4) Permits cleartext HTTP so the Web to PDF / Web to Image tools can also
#    open plain http:// pages through the native HTTP bridge.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_MAIN="$ROOT/android/app/src/main"
APP="$ROOT/android/app"

if [ ! -d "$APP" ]; then
  echo "ERROR: $APP not found. Run 'npx cap add android' first." >&2
  exit 1
fi

# --- 1) Launcher icon -------------------------------------------------------
echo "Installing Amar PDF launcher icon..."
ICON_RES="$ROOT/icon/res"
if [ -d "$ICON_RES" ]; then
  for density_dir in "$ICON_RES"/mipmap-*; do
    density="$(basename "$density_dir")"
    mkdir -p "$APP_MAIN/res/$density"
    for b64 in "$density_dir"/*.png.b64; do
      [ -e "$b64" ] || continue
      out="$APP_MAIN/res/$density/$(basename "${b64%.b64}")"
      base64 --decode "$b64" > "$out"
      echo "  $density/$(basename "$out")"
    done
    for first in "$density_dir"/*.png.b64.part-0; do
      [ -e "$first" ] || continue
      target="$(basename "$first" .part-0)"
      out="$APP_MAIN/res/$density/${target%.b64}"
      cat "$density_dir/$target".part-* | base64 --decode > "$out"
      echo "  $density/$(basename "$out")"
    done
  done
  if [ -f "$ICON_RES/values/ic_launcher_background.xml" ]; then
    mkdir -p "$APP_MAIN/res/values"
    cp "$ICON_RES/values/ic_launcher_background.xml" "$APP_MAIN/res/values/"
    echo "  values/ic_launcher_background.xml"
  fi
  echo "Launcher icon installation complete."
else
  echo "WARNING: $ICON_RES not found; default Capacitor icon kept." >&2
fi

# --- 2) App version -----------------------------------------------------------
echo "Setting app version (versionName 1.0, versionCode 1)..."
python3 - "$APP/build.gradle" <<'PYEOF'
import sys, re
path = sys.argv[1]
s = open(path).read()
s, n1 = re.subn(r'versionCode\s+\d+', 'versionCode 1', s, count=1)
s, n2 = re.subn(r'versionName\s+"[^"]*"', 'versionName "1.0"', s, count=1)
if n1 != 1 or n2 != 1:
    sys.exit('ERROR: versionCode/versionName not found in ' + path)
open(path, 'w').write(s)
print('app/build.gradle: versionCode 1, versionName "1.0"')
PYEOF

# --- 3) Fixed signing keystore ------------------------------------------------
echo "Installing fixed signing keystore..."
base64 --decode "$ROOT/signing/daily-islam.p12.b64" > "$APP/daily-islam.p12"
python3 - "$APP/build.gradle" <<'PYEOF'
import sys, re
path = sys.argv[1]
s = open(path).read()
if 'daily-islam.p12' not in s:
    signing = """
    signingConfigs {
        fixed {
            storeFile file('daily-islam.p12')
            storePassword 'dailyislam143'
            keyAlias 'android'
            keyPassword 'dailyislam143'
            storeType 'PKCS12'
        }
    }
"""
    if 'android {' not in s:
        sys.exit('ERROR: android { not found in app/build.gradle')
    s = s.replace('android {', 'android {' + signing, 1)
    bt = s.find('buildTypes {')
    if bt < 0:
        sys.exit('ERROR: buildTypes { not found in app/build.gradle')
    region = s[bt:]
    if not re.search(r'\bdebug\s*\{', region):
        s = s[:bt] + 'buildTypes {\n        debug {\n            signingConfig signingConfigs.fixed\n        }' + s[bt+len('buildTypes {'):]
    else:
        s = re.sub(r'(\bdebug\s*\{)', r'\1\n            signingConfig signingConfigs.fixed', s, count=1)
    s = re.sub(r'(\brelease\s*\{)', r'\1\n            signingConfig signingConfigs.fixed', s, count=1)
    open(path, 'w').write(s)
print('app/build.gradle: fixed signing config OK')
PYEOF
grep -q "daily-islam.p12" "$APP/build.gradle"

# --- 4) Cleartext HTTP (Web tools can open http:// pages) ---------------------
echo "Allowing cleartext HTTP (web tools)..."
mkdir -p "$APP_MAIN/res/xml"
cat > "$APP_MAIN/res/xml/network_security_config.xml" <<'XEOF'
<?xml version="1.0" encoding="utf-8"?>
<network-security-config>
    <base-config cleartextTrafficPermitted="true" />
</network-security-config>
XEOF
python3 - "$APP_MAIN/AndroidManifest.xml" <<'PYEOF'
import sys
path = sys.argv[1]
s = open(path).read()
if 'usesCleartextTraffic' not in s:
    if '<application' not in s:
        sys.exit('ERROR: <application not found in AndroidManifest.xml')
    s = s.replace('<application',
                  '<application\n        android:usesCleartextTraffic="true"\n        android:networkSecurityConfig="@xml/network_security_config"',
                  1)
    open(path, 'w').write(s)
print('AndroidManifest.xml: cleartext HTTP permitted')
PYEOF
echo "Setup complete."
