@echo off
title gtowifi USB tunnel (keep this window open)
powershell -NoProfile -NoExit -ExecutionPolicy Bypass -File "%~dp0start-tunnel.ps1" %*
