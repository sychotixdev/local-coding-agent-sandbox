@powershell -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0setup.ps1"
@set code=%errorlevel%
@pause
@exit /b %code%
