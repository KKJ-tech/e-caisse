#!/usr/bin/env bash
# À lancer UNE FOIS sur le Mac, dans ce dossier :  bash setup_ios.sh
# - génère les dossiers ios/ et android/ (flutter create) sans toucher à lib/ ni pubspec.yaml
# - autorise la caméra (obligatoire sur iOS, sinon l'app plante au scan)
# - règle la version minimale d'iOS et le nom affiché de l'app
set -e
cd "$(dirname "$0")"

if [ ! -d ios ]; then
  cp pubspec.yaml /tmp/pubspec.keep && cp -R lib /tmp/lib.keep
  flutter create . --org com.caisse --project-name e_caissier --platforms=ios,android
  cp /tmp/pubspec.keep pubspec.yaml && rm -rf lib && cp -R /tmp/lib.keep lib
fi

flutter pub get
dart run flutter_launcher_icons || true

PLIST=ios/Runner/Info.plist
/usr/libexec/PlistBuddy -c "Delete :NSCameraUsageDescription" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :NSCameraUsageDescription string La caméra sert uniquement à scanner les codes-barres et QR codes des produits." "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName Caisse" "$PLIST" 2>/dev/null || \
/usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string Caisse" "$PLIST"

# iOS 15.5 minimum (lecteur de codes-barres)
if [ -f ios/Podfile ]; then
  sed -i '' "s/^# platform :ios, .*/platform :ios, '15.5'/" ios/Podfile
  sed -i '' "s/^platform :ios, .*/platform :ios, '15.5'/" ios/Podfile
fi

echo "OK. Ensuite : copie env.json.example en env.json (avec ton URL Neon), puis voir README.md"
