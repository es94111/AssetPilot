@echo off
cd /d "%~dp0"
if not exist web-dist\shell.html call npm run build || exit /b 1
npm start
