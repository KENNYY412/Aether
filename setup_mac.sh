#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

echo "=== YaMusicLite: подготовка проекта для Xcode ==="

# 1. Check Xcode / Command Line Tools
if ! xcode-select -p >/dev/null 2>&1; then
  echo "[!] Не найдены Xcode Command Line Tools."
  echo "    Установите Xcode из App Store и выполните: xcode-select --install"
  exit 1
fi

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "[!] Команда xcodebuild недоступна. Убедитесь, что установлен полный Xcode из App Store"
  echo "    и выбрана активная директория: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
  exit 1
fi

echo "[OK] Xcode найден: $(xcodebuild -version | head -n 1)"

# 2. Check / install XcodeGen via Homebrew
if ! command -v xcodegen >/dev/null 2>&1; then
  echo "[*] XcodeGen не найден, проверяю Homebrew..."
  if ! command -v brew >/dev/null 2>&1; then
    echo "[!] Homebrew не установлен."
    echo "    Установите Homebrew командой:"
    echo '    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
    echo "    После этого повторно запустите ./setup_mac.sh"
    exit 1
  fi
  echo "[*] Устанавливаю xcodegen через Homebrew..."
  brew install xcodegen
else
  echo "[OK] XcodeGen найден: $(xcodegen --version)"
fi

# 3. Generate Xcode project
echo "[*] Генерирую YaMusicLite.xcodeproj..."
xcodegen generate

if [ ! -d "YaMusicLite.xcodeproj" ]; then
  echo "[!] Не удалось создать YaMusicLite.xcodeproj"
  exit 1
fi

# 4. Open in Xcode
echo "[OK] Готово! Открываю YaMusicLite.xcodeproj в Xcode..."
open YaMusicLite.xcodeproj
