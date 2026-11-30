@echo off
title PassPad - update
rem Double-click to update PassPad to the newest release. Settings and the PS5 pairing are kept.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\start-host.ps1" update
