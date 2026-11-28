@echo off
title PlantGuard - Build the Android app
rem Builds the installable Android app (APK) and puts it on the website as
rem website\webb\downloads\plantguard.apk, so "Download for Android" works.
cd /d "%~dp0"
set "FLUTTER=flutter"
where flutter >nul 2>nul || set "FLUTTER=%USERPROFILE%\dev\flutter\bin\flutter.bat"

call "%FLUTTER%" pub get || goto :fail
call "%FLUTTER%" build apk --release || goto :fail
if not exist "website\webb\downloads" mkdir "website\webb\downloads"
copy /y "build\app\outputs\flutter-apk\app-release.apk" "website\webb\downloads\plantguard.apk" >nul || goto :fail
echo.
echo Done: website\webb\downloads\plantguard.apk is ready to download.
pause
exit /b 0
:fail
echo.
echo The build failed. Scroll up for the red error and send it to Claude.
pause
exit /b 1
