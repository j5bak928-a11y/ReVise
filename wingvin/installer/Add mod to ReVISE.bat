@echo off
title Add mod to ReVISE
if not exist "%~dp0vise\add-mod.ps1" (
    echo Unpack the whole ZIP first, then start this file again.
    pause
    exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0vise\add-mod.ps1"
