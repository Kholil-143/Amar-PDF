# Amar PDF

All-in-one PDF tools Android app (package `com.kholil.amarpdf`, version 1.0).
Single-file Capacitor web app (`index.html`) with pdf-lib and pdf.js bundled
locally in `lib/` — everything works fully offline except Web to PDF and
Web to Image, which need the internet by nature.

## Tools (22)

Create: Simple PDF, Colored PDF, Create PDF, Text to PDF, Contact to PDF,
Image to PDF. Convert: Web to PDF, PDF to Image, Web to Image, Compress PDF.
Edit Pages: Merge PDF, Split PDF, Insert PDF Page, Delete Page, Extract Page,
Reorder Page, Rotate PDF. Style & Finish: Header & Footer, Add Page Number,
Watermark, Redact PDF, Flatten PDF. Plus an Invoice maker (bottom bar).

Every finished file is automatically saved to the device in
`Documents/Amar PDF` and listed under Recent Files / All Files.

## Build

APKs are built by GitHub Actions (`.github/workflows/build-apk.yml`):
pushes build an artifact; manual (workflow_dispatch) runs also publish the
`v1.0` GitHub release with the APK attached. `setup/install.sh` installs the
launcher icon, sets version 1.0 (versionCode 1) and applies the fixed signing
keystore during the CI build.
