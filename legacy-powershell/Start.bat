@echo off
chcp 65001 >nul
cd /d "%~dp0"
rem Снимаем пометку «скачано из интернета», иначе Windows может заблокировать скрипт
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -LiteralPath '%~dp0' -Recurse -File | Unblock-File" >nul 2>&1
start "TV Cleaner" /min powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0TVCleaner.ps1"
