@echo off
setlocal
cd /d "%~dp0"
set "RUBY=C:\Ruby41-yjit\bin\ruby.exe"
set "DEPS=C:\ruby-yjit\ruby-4.1.0-preview1\vcpkg_installed\x64-windows\bin"
if exist "%RUBY%" goto ready
tasklist /FI "IMAGENAME eq nmake.exe" | find /I "nmake.exe" >nul
if not errorlevel 1 (
  echo A compilacao do Ruby com YJIT ainda esta em andamento.
  echo O jogo abre quando o ruby.exe ficar pronto. Rode o run.bat de novo depois.
  exit /b 1
)
call C:\ruby-yjit\build-yjit.bat
if errorlevel 1 exit /b 1
:ready
set "PATH=C:\Ruby41-yjit\bin;%DEPS%;%PATH%"
"%RUBY%" -e "require 'ffi'" >nul 2>&1
if not errorlevel 1 goto game
call "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
set "PATH=C:\Ruby41-yjit\bin;%DEPS%;%USERPROFILE%\.cargo\bin;%PATH%"
gem install ffi --no-document
if errorlevel 1 exit /b 1
:game
"%RUBY%" --yjit main.rb %*
exit /b %ERRORLEVEL%
