@echo off
setlocal
where python >nul 2>nul
if errorlevel 1 goto launcher
python -X utf8 "%~dp0datx_png.py" --mx-800um --choose-scale --no-footer %*
goto done
:launcher
py -3 -X utf8 "%~dp0datx_png.py" --mx-800um --choose-scale --no-footer %*
:done
pause
