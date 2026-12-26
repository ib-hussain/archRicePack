@echo off
setlocal
title MacTahoe Hover 1.2
python -u "%~dp0hover.py" --fixed --debug
if errorlevel 1 pause
