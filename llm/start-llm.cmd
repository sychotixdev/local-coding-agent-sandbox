@echo off
cd /d "%~dp0"
set NO_PROXY=localhost,127.0.0.1
if not exist logs mkdir logs
start /min ssh {{SANDBOX}}.sbx warm
llama.cpp\llama-server.exe --models-preset presets.ini --models-max 1 --host 127.0.0.1 --port 8080 --log-file logs\llama-server.log
if %errorlevel%==0 exit /b
echo.
echo The model server stopped with an error. The end of "%cd%\logs\llama-server.log" says why.
pause
