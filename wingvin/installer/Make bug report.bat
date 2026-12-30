@echo off
title Make bug report
if not exist "%~dp0vise\bug-report.ps1" (
    echo Unpack the whole ZIP first, then start this file again.
    pause
    exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0vise\bug-report.ps1"
