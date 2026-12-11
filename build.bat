@echo off
setlocal EnableExtensions
cd /d "%~dp0"
title QR Reader - build

rem Make freshly installed tools visible in this window without reopening it
set "PATH=%ProgramFiles%\nodejs;%USERPROFILE%\.cargo\bin;%APPDATA%\npm;%PATH%"
set "AUTO="

echo ========================================
echo   QR Reader - build script
echo ========================================
echo.

call :ensure_base
if errorlevel 1 goto :fail

echo   1) Build Windows installer (release)
echo   2) Run in dev mode
echo   3) Build Android APK (debug, installable)
echo   4) Build Android APK (release, signed)
echo   5) Clean build files
echo   6) Install / check requirements only
echo   7) Exit
echo.
choice /c 1234567 /n /m "Choose 1-7: "
if errorlevel 7 goto :end
if errorlevel 6 goto :setup_only
if errorlevel 5 goto :clean
if errorlevel 4 goto :android_release
if errorlevel 3 goto :android_debug
if errorlevel 2 goto :dev
if errorlevel 1 goto :windows
goto :end

:windows
call :prep
if errorlevel 1 goto :fail
call yarn tauri build
if errorlevel 1 goto :retry_nsis
goto :windows_done

:retry_nsis
echo.
echo [!] Full bundle failed, retrying with the NSIS installer only...
call yarn tauri build --bundles nsis
if errorlevel 1 goto :fail

:windows_done
echo.
echo [OK] Build finished. Output:
echo     src-tauri\target\release\bundle\nsis\   - setup .exe
echo     src-tauri\target\release\bundle\msi\    - .msi
echo     src-tauri\target\release\qr-luger.exe  - portable exe
if exist "src-tauri\target\release\bundle" explorer "src-tauri\target\release\bundle"
goto :end

:dev
call :prep
if errorlevel 1 goto :fail
call yarn tauri dev
goto :end

:setup_only
call :ensure_android
if errorlevel 1 goto :fail
echo.
echo [OK] All requirements are installed.
echo     Open a NEW terminal window once so the new environment variables are picked up.
goto :end

:android_debug
set "MODE=debug"
goto :android_start

:android_release
set "MODE=release"
goto :android_start

:android_start
call :ensure_android
if errorlevel 1 goto :fail
call :prep
if errorlevel 1 goto :fail
if exist "src-tauri\gen\android\gradlew.bat" goto :android_build
echo [*] Adding Rust Android targets and initialising the Android project...
call rustup target add aarch64-linux-android armv7-linux-androideabi i686-linux-android x86_64-linux-android
if errorlevel 1 goto :fail
if exist "src-tauri\gen\android" rmdir /s /q "src-tauri\gen\android"
call yarn tauri android init
if errorlevel 1 goto :fail

:android_build
echo.
echo [i] If the build fails with a symlink error, enable Developer Mode:
echo     Windows Settings - System - For developers - Developer Mode.
echo.
if "%MODE%"=="release" goto :android_build_release
call yarn tauri android build --apk --debug
if errorlevel 1 goto :fail
echo.
echo [OK] Debug APK output:
echo     src-tauri\gen\android\app\build\outputs\apk\
if exist "src-tauri\gen\android\app\build\outputs\apk" explorer "src-tauri\gen\android\app\build\outputs\apk"
goto :end

:android_build_release
call yarn tauri android build --apk
if errorlevel 1 goto :fail

:android_sign
set "UNSIGNED="
for /r "src-tauri\gen\android\app\build\outputs\apk" %%F in (*release-unsigned.apk) do set "UNSIGNED=%%F"
if not defined UNSIGNED goto :android_nosign

set "BT="
for /d %%D in ("%ANDROID_HOME%\build-tools\*") do set "BT=%%D"
if not defined BT goto :no_buildtools

set "KEYTOOL=keytool"
if exist "%JAVA_HOME%\bin\keytool.exe" set "KEYTOOL=%JAVA_HOME%\bin\keytool.exe"

if exist "qr-luger.jks" goto :have_key
echo.
echo [*] No keystore found. Creating qr-luger.jks
echo     You will be asked for a password and your details.
echo     KEEP qr-luger.jks AND ITS PASSWORD SAFE. Every future update must use the same key.
"%KEYTOOL%" -genkeypair -v -keystore qr-luger.jks -alias qrreader -keyalg RSA -keysize 2048 -validity 10000
if errorlevel 1 goto :fail

:have_key
set "ALIGNED=%TEMP%\qr-luger-aligned.apk"
set "OUT=%~dp0QR-Luger-release.apk"
if exist "%ALIGNED%" del "%ALIGNED%"
if exist "%OUT%" del "%OUT%"
"%BT%\zipalign.exe" -p -f 4 "%UNSIGNED%" "%ALIGNED%"
if errorlevel 1 goto :fail
echo.
echo [*] Signing APK - enter the keystore password when asked...
call "%BT%\apksigner.bat" sign --ks "qr-luger.jks" --ks-key-alias qrreader --out "%OUT%" "%ALIGNED%"
if errorlevel 1 goto :fail
call "%BT%\apksigner.bat" verify "%OUT%"
if errorlevel 1 goto :fail
del "%ALIGNED%"
echo.
echo [OK] Signed release APK:
echo     %OUT%
explorer /select,"%OUT%"
goto :end

:android_nosign
echo.
echo [OK] Build finished, but no unsigned release APK was found to sign.
echo     Check: src-tauri\gen\android\app\build\outputs\apk\
if exist "src-tauri\gen\android\app\build\outputs\apk" explorer "src-tauri\gen\android\app\build\outputs\apk"
goto :end

:no_buildtools
echo [ERROR] No Android build-tools found in %ANDROID_HOME%\build-tools
echo         Choose option 6 to install the requirements.
goto :fail

:clean
if exist dist rmdir /s /q dist
if exist src-tauri\target rmdir /s /q src-tauri\target
echo [OK] Cleaned dist and src-tauri\target.
goto :end

:prep
echo [*] Installing dependencies...
call yarn install
if errorlevel 1 exit /b 1
if exist "src-tauri\icons\icon.ico" exit /b 0
echo [*] Generating icons from app-icon.png...
call yarn tauri icon app-icon.png
if errorlevel 1 exit /b 1
exit /b 0

rem ======================================================================
rem  Requirements: Node.js, Yarn, Visual Studio Build Tools (C++), Rust
rem ======================================================================
:ensure_base
where node >nul 2>nul
if not errorlevel 1 goto :eb_yarn
call :need_winget
if errorlevel 1 exit /b 1
call :ask_install "Node.js"
if errorlevel 1 exit /b 1
echo [*] Installing Node.js LTS...
winget install -e --id OpenJS.NodeJS.LTS --accept-source-agreements --accept-package-agreements
set "PATH=%ProgramFiles%\nodejs;%PATH%"
where node >nul 2>nul
if errorlevel 1 goto :eb_restart

:eb_yarn
where yarn >nul 2>nul
if not errorlevel 1 goto :eb_vs
call :ask_install "Yarn"
if errorlevel 1 exit /b 1
echo [*] Installing Yarn...
call npm i -g yarn
set "PATH=%APPDATA%\npm;%PATH%"
where yarn >nul 2>nul
if errorlevel 1 goto :eb_restart

:eb_vs
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
set "VSPATH="
if not exist "%VSWHERE%" goto :eb_vs_install
for /f "usebackq delims=" %%I in (`"%VSWHERE%" -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VSPATH=%%I"
if defined VSPATH goto :eb_rust

:eb_vs_install
call :need_winget
if errorlevel 1 exit /b 1
call :ask_install "Visual Studio Build Tools with the C++ workload"
if errorlevel 1 exit /b 1
echo [*] Installing Visual Studio Build Tools - several GB, this takes a while.
echo     Accept the administrator prompt if Windows shows one.
winget install -e --id Microsoft.VisualStudio.2022.BuildTools --accept-source-agreements --accept-package-agreements --override "--wait --passive --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"

:eb_rust
rem Tauri needs rustup itself (not just cargo) to add the Android targets
set "RUSTUP_INIT_SKIP_PATH_CHECK=yes"
where rustup >nul 2>nul
if not errorlevel 1 exit /b 0
call :ask_install "Rustup (Rust toolchain manager)"
if errorlevel 1 exit /b 1
echo [*] Downloading rustup...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ProgressPreference='SilentlyContinue'; Invoke-WebRequest -Uri 'https://win.rustup.rs/x86_64' -OutFile '%TEMP%\rustup-init.exe'"
if errorlevel 1 exit /b 1
echo [*] Installing Rust...
"%TEMP%\rustup-init.exe" -y --default-toolchain stable
if errorlevel 1 exit /b 1
set "PATH=%USERPROFILE%\.cargo\bin;%PATH%"
where rustup >nul 2>nul
if errorlevel 1 goto :eb_restart
exit /b 0

:eb_restart
echo.
echo [!] Installed, but this window cannot see the new tool yet.
echo     Close this window, open a new terminal and run build.bat again.
exit /b 1

rem ======================================================================
rem  Android requirements: JDK 17, Android SDK, NDK, env variables
rem ======================================================================
:ensure_android
if not defined JAVA_HOME goto :ea_find_java
if exist "%JAVA_HOME%\bin\java.exe" goto :ea_sdk

:ea_find_java
call :find_java
if defined JAVA_HOME goto :ea_java_ok
call :need_winget
if errorlevel 1 exit /b 1
call :ask_install "JDK 17 (Eclipse Temurin)"
if errorlevel 1 exit /b 1
echo [*] Installing JDK 17...
winget install -e --id EclipseAdoptium.Temurin.17.JDK --accept-source-agreements --accept-package-agreements
call :find_java
if not defined JAVA_HOME goto :eb_restart

:ea_java_ok
setx JAVA_HOME "%JAVA_HOME%" >nul

:ea_sdk
if not defined ANDROID_HOME set "ANDROID_HOME=%LOCALAPPDATA%\Android\Sdk"
set "SDKM=%ANDROID_HOME%\cmdline-tools\latest\bin\sdkmanager.bat"
if exist "%SDKM%" goto :ea_pkgs
call :ask_install "Android SDK command-line tools"
if errorlevel 1 exit /b 1
echo [*] Downloading Android command-line tools...
if not exist "%ANDROID_HOME%" mkdir "%ANDROID_HOME%"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ProgressPreference='SilentlyContinue'; Invoke-WebRequest -Uri 'https://dl.google.com/android/repository/commandlinetools-win-11076708_latest.zip' -OutFile '%TEMP%\cmdline-tools.zip'"
if errorlevel 1 exit /b 1
if exist "%ANDROID_HOME%\cmdline-tools\_tmp" rmdir /s /q "%ANDROID_HOME%\cmdline-tools\_tmp"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Expand-Archive -Force -Path '%TEMP%\cmdline-tools.zip' -DestinationPath '%ANDROID_HOME%\cmdline-tools\_tmp'"
if errorlevel 1 exit /b 1
move "%ANDROID_HOME%\cmdline-tools\_tmp\cmdline-tools" "%ANDROID_HOME%\cmdline-tools\latest" >nul
rmdir /s /q "%ANDROID_HOME%\cmdline-tools\_tmp"
if not exist "%SDKM%" exit /b 1

:ea_pkgs
set "NDK_FOUND="
for /d %%D in ("%ANDROID_HOME%\ndk\*") do set "NDK_FOUND=%%D"
if not defined NDK_FOUND goto :ea_install_pkgs
if not exist "%ANDROID_HOME%\platform-tools" goto :ea_install_pkgs
if not exist "%ANDROID_HOME%\build-tools" goto :ea_install_pkgs
goto :ea_env

:ea_install_pkgs
call :ask_install "Android SDK packages: platform-tools, platforms, build-tools, NDK"
if errorlevel 1 exit /b 1
echo [*] Accepting Android SDK licenses...
(for /l %%i in (1,1,40) do @echo y) | "%SDKM%" --sdk_root="%ANDROID_HOME%" --licenses >nul
echo [*] Installing Android SDK packages - about 1-2 GB, please wait...
call "%SDKM%" --sdk_root="%ANDROID_HOME%" "platform-tools" "platforms;android-34" "platforms;android-36" "build-tools;34.0.0" "ndk;27.0.12077973"
if errorlevel 1 exit /b 1

:ea_env
if defined NDK_HOME if exist "%NDK_HOME%\toolchains" goto :ea_setx
set "NDK_HOME="
for /d %%D in ("%ANDROID_HOME%\ndk\*") do set "NDK_HOME=%%D"
if not defined NDK_HOME exit /b 1

:ea_setx
setx ANDROID_HOME "%ANDROID_HOME%" >nul
setx NDK_HOME "%NDK_HOME%" >nul
exit /b 0

:find_java
for /d %%D in ("%ProgramFiles%\Eclipse Adoptium\jdk-17*" "%ProgramFiles%\Microsoft\jdk-17*" "%ProgramFiles%\Java\jdk-17*" "%ProgramFiles%\Android\Android Studio\jbr") do if exist "%%~D\bin\java.exe" set "JAVA_HOME=%%~D"
exit /b 0

:need_winget
where winget >nul 2>nul
if errorlevel 1 (
  echo [ERROR] winget was not found. Update "App Installer" in the Microsoft Store, then run again.
  exit /b 1
)
exit /b 0

:ask_install
if "%AUTO%"=="1" exit /b 0
echo.
echo [!] Missing requirement: %~1
choice /c YN /m "Install ALL missing requirements automatically"
if errorlevel 2 goto :ask_no
set "AUTO=1"
exit /b 0

:ask_no
echo [ERROR] Not installed. Install it manually and run build.bat again.
exit /b 1

:fail
echo.
echo [FAILED] See the messages above.
pause
exit /b 1

:end
echo.
pause
endlocal
