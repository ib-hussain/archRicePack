@echo off
setlocal
title MacTahoe Hover 2.0
python -u "%~dp0hover.py" --fixed --debug
if errorlevel 1 pause
