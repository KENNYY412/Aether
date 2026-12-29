@echo off
chcp 65001 >nul
title YaMusicLite - Build IPA via GitHub Actions

set "SCRIPT_DIR=%~dp0"
set "GH_EXE=gh"
if exist "C:\Program Files\GitHub CLI\gh.exe" set "GH_EXE=C:\Program Files\GitHub CLI\gh.exe"

echo ==================================================
echo   YaMusicLite: облачная сборка .ipa через GitHub
echo ==================================================
echo.

where "%GH_EXE%" >nul 2>&1
if errorlevel 1 (
    if not exist "%GH_EXE%" (
        echo [!] GitHub CLI (gh) не найден. Установите его командой:
        echo     winget install --id GitHub.cli -e
        pause
        exit /b 1
    )
)

echo [1/5] Проверяю вход в GitHub...
"%GH_EXE%" auth status >nul 2>&1
if errorlevel 1 (
    echo [*] Нужно один раз войти в ваш GitHub-аккаунт. Сейчас откроется браузер...
    "%GH_EXE%" auth login --web --git-protocol https --scopes repo,workflow
    if errorlevel 1 (
        echo [!] Не удалось войти в GitHub.
        pause
        exit /b 1
    )
)

for /f "delims=" %%u in ('"%GH_EXE%" api user -q .login') do set "GH_USER=%%u"
if "%GH_USER%"=="" (
    echo [!] Не удалось определить логин GitHub.
    pause
    exit /b 1
)
echo [OK] Вы вошли как: %GH_USER%

set "REPO_NAME=YaMusicLite-iOS"
set "REPO_FULL=%GH_USER%/%REPO_NAME%"

echo.
echo [2/5] Готовлю локальный git-репозиторий...
cd /d "%SCRIPT_DIR%"
if not exist ".git" (
    git init -b main
)
git config user.name "%GH_USER%"
git config user.email "%GH_USER%@users.noreply.github.com"
git add -A
git diff --cached --quiet
if errorlevel 1 (
    git commit -m "Build YaMusicLite iOS"
) else (
    git rev-parse --verify HEAD >nul 2>&1
    if errorlevel 1 (
        git commit --allow-empty -m "Build YaMusicLite iOS"
    )
)

echo.
echo [3/5] Проверяю приватный репозиторий %REPO_FULL% и пушу код...
"%GH_EXE%" repo view "%REPO_FULL%" >nul 2>&1
if errorlevel 1 (
    "%GH_EXE%" repo create "%REPO_NAME%" --private --source=. --remote=origin --push
) else (
    git remote remove origin >nul 2>&1
    "%GH_EXE%" auth setup-git
    git remote add origin "https://github.com/%REPO_FULL%.git"
    git push -u origin main --force
)
if errorlevel 1 (
    echo [!] Ошибка при загрузке кода на GitHub.
    pause
    exit /b 1
)

echo.
echo [4/5] Жду запуска и завершения сборки в GitHub Actions (~2-3 минуты)...
timeout /t 8 /nobreak >nul
for /f "delims=" %%r in ('"%GH_EXE%" run list -R "%REPO_FULL%" --limit 1 --json databaseId -q ".[0].databaseId"') do set "RUN_ID=%%r"

if "%RUN_ID%"=="" (
    echo [*] Запускаю workflow вручную...
    "%GH_EXE%" workflow run ios-check.yml -R "%REPO_FULL%"
    timeout /t 8 /nobreak >nul
    for /f "delims=" %%r in ('"%GH_EXE%" run list -R "%REPO_FULL%" --limit 1 --json databaseId -q ".[0].databaseId"') do set "RUN_ID=%%r"
)

echo [*] Слежу за сборкой #%RUN_ID%...
"%GH_EXE%" run watch "%RUN_ID%" -R "%REPO_FULL%" --exit-status
if errorlevel 1 (
    echo.
    echo [!] Сборка завершилась с ошибкой. Лог ошибки:
    "%GH_EXE%" run view "%RUN_ID%" -R "%REPO_FULL%" --log-failed
    pause
    exit /b 1
)

echo.
echo [5/5] Скачиваю готовый YaMusicLite.ipa на Рабочий стол...
set "OUT_DIR=%USERPROFILE%\Desktop"
if exist "%OUT_DIR%\YaMusicLite.ipa" del /f /q "%OUT_DIR%\YaMusicLite.ipa"
"%GH_EXE%" run download "%RUN_ID%" -R "%REPO_FULL%" -n "YaMusicLite-iOS-IPA" -D "%OUT_DIR%"
if errorlevel 1 (
    echo [!] Не удалось скачать артефакт автоматически. Скачайте его вручную во вкладке Actions репозитория %REPO_FULL%.
    pause
    exit /b 1
)

echo.
echo ==================================================
echo   ГОТОВО! Файл сохранен сюда:
echo   %OUT_DIR%\YaMusicLite.ipa
echo ==================================================
echo.
if exist "%LOCALAPPDATA%\Sideloadly\sideloadly.exe" (
    echo [*] Запускаю Sideloadly...
    start "" "%LOCALAPPDATA%\Sideloadly\sideloadly.exe"
)
echo Перетащите YaMusicLite.ipa в окно Sideloadly, введите Apple ID и нажмите Start.
pause
