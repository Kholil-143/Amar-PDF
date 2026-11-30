#!/usr/bin/env bash
# Amar PDF — project setup installer.
# Runs in GitHub Actions / local build AFTER: npm install && npx cap add android && npx cap sync android
# 1) Installs the launcher icon from icon/res (base64, split where needed)
# 2) Sets the app version (versionCode 3 / versionName "1.2")
# 3) Installs the owner's fixed signing keystore and points debug+release
#    builds at it, so every build is signed with the same key.
# 4) Permits cleartext HTTP so the Web to PDF / Web to Image tools can also
#    open plain http:// pages through the native HTTP bridge.
# 5) Registers the app as a PDF viewer (ACTION_VIEW intent-filter) and
#    installs a MainActivity that copies an opened PDF into the app cache
#    and leaves a marker file the JS side polls, so the in-app reader can
#    open files tapped in a file manager / other apps.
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
echo "Setting app version (versionName 1.2, versionCode 3)..."
python3 - "$APP/build.gradle" <<'PYEOF'
import sys, re
path = sys.argv[1]
s = open(path).read()
s, n1 = re.subn(r'versionCode\s+\d+', 'versionCode 3', s, count=1)
s, n2 = re.subn(r'versionName\s+"[^"]*"', 'versionName "1.2"', s, count=1)
if n1 != 1 or n2 != 1:
    sys.exit('ERROR: versionCode/versionName not found in ' + path)
open(path, 'w').write(s)
print('app/build.gradle: versionCode 3, versionName "1.2"')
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

# --- 5) PDF viewer: VIEW intent-filter + intent-handoff MainActivity ---------
echo "Registering Amar PDF as a PDF viewer (ACTION_VIEW / application/pdf)..."
python3 - "$APP_MAIN/AndroidManifest.xml" <<'PYEOF'
import sys, re
path = sys.argv[1]
s = open(path).read()
if 'amarpdf-view-pdf' not in s:
    intent_filter = """
            <!-- amarpdf-view-pdf -->
            <intent-filter android:label="Amar PDF">
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <data android:scheme="content" />
                <data android:scheme="file" />
                <data android:mimeType="application/pdf" />
            </intent-filter>
        </activity>"""
    # Insert the filter just before the closing tag of the MainActivity element.
    m = re.search(r'(<activity[^>]*android:name="\.MainActivity".*?)(</activity>)', s, re.S)
    if not m:
        sys.exit('ERROR: MainActivity <activity> element not found in AndroidManifest.xml')
    s = s[:m.start()] + m.group(1) + intent_filter + s[m.end():]
    open(path, 'w').write(s)
print('AndroidManifest.xml: PDF VIEW intent-filter installed')
PYEOF

JAVA_DIR="$APP/src/main/java/com/kholil/amarpdf"
mkdir -p "$JAVA_DIR"
cat > "$JAVA_DIR/MainActivity.java" <<'JAVAEOF'
package com.kholil.amarpdf;

import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import com.getcapacitor.BridgeActivity;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;

/**
 * Amar PDF — BridgeActivity that also receives "Open with" PDF intents.
 *
 * When the user taps a PDF in a file manager and chooses Amar PDF, Android
 * delivers an ACTION_VIEW intent with a content:// (or file://) URI. The
 * WebView cannot read that URI directly, so we copy the bytes into the app
 * cache directory and write a tiny marker file next to it. The app JS polls
 * the cache (Capacitor Filesystem, directory CACHE) for the marker on start
 * and on resume, opens the copied PDF in the built-in reader, and deletes
 * both files afterwards.
 */
public class MainActivity extends BridgeActivity {

    private static final String MARKER_NAME = "amar-pdf-pending.txt";

    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        stashViewIntent(getIntent());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        stashViewIntent(intent);
    }

    private void stashViewIntent(final Intent intent) {
        if (intent == null || !Intent.ACTION_VIEW.equals(intent.getAction())) {
            return;
        }
        final Uri data = intent.getData();
        if (data == null) {
            return;
        }
        new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    File cache = getCacheDir();
                    // Clear any stale handoff first.
                    File marker = new File(cache, MARKER_NAME);
                    if (marker.exists()) {
                        String old = readSmallText(marker);
                        if (old != null && old.length() > 0) {
                            new File(cache, old.trim()).delete();
                        }
                        marker.delete();
                    }
                    String outName = "incoming-" + System.currentTimeMillis() + ".pdf";
                    File out = new File(cache, outName);
                    InputStream in = getContentResolver().openInputStream(data);
                    if (in == null) {
                        return;
                    }
                    FileOutputStream fos = new FileOutputStream(out);
                    byte[] buf = new byte[8192];
                    int n;
                    while ((n = in.read(buf)) > 0) {
                        fos.write(buf, 0, n);
                    }
                    fos.close();
                    in.close();
                    if (out.length() == 0) {
                        out.delete();
                        return;
                    }
                    FileOutputStream mf = new FileOutputStream(marker);
                    mf.write(outName.getBytes("UTF-8"));
                    mf.close();
                } catch (Exception e) {
                    // Never let an intent problem crash the app; the reader
                    // simply will not auto-open this time.
                }
            }
        }).start();
    }

    private String readSmallText(File f) {
        try {
            java.io.FileInputStream fis = new java.io.FileInputStream(f);
            byte[] b = new byte[(int) Math.min(f.length(), 256)];
            int read = fis.read(b);
            fis.close();
            return read > 0 ? new String(b, 0, read, "UTF-8") : null;
        } catch (Exception e) {
            return null;
        }
    }
}
JAVAEOF
echo "MainActivity.java: PDF intent handoff installed."
echo "Setup complete."
