@echo off
chcp 65001 >nul
cd /d "%~dp0"
set "CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if not exist "%CSC%" set "CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe"
if not exist "%CSC%" ( echo Не найден компилятор .NET Framework 4 > build_log.txt & type build_log.txt & pause & exit /b 1 )
if exist TVCleaner.exe del TVCleaner.exe
"%CSC%" /nologo /target:winexe /optimize+ /codepage:65001 /win32icon:app.ico /out:TVCleaner.exe /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll TVCleaner.cs > build_log.txt 2>&1
if exist TVCleaner.exe ( echo OK >> build_log.txt & echo Готово: TVCleaner.exe ) else ( echo Ошибка сборки, см. build_log.txt )
type build_log.txt
pause
