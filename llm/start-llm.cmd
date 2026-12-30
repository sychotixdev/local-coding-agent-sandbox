@echo off
cd /d "%~dp0"
set NO_PROXY=localhost,127.0.0.1
if not exist logs mkdir logs
llama.cpp\llama-server.exe --models-preset presets.ini --models-max 1 --host 127.0.0.1 --port {{LLM_PORT}} --log-file logs\llama-server.log
if %errorlevel%==0 exit /b
echo.
echo The model server stopped with an error. The end of "%cd%\logs\llama-server.log" says why.
pause
