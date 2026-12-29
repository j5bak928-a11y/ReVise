@echo off
title Install ReVISE
if not exist "%~dp0vise\install.ps1" (
    echo Unpack the whole ZIP first, then start this file again.
    pause
    exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0vise\install.ps1"
