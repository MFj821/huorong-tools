@echo off
setlocal
chcp 936 >nul 2>&1
title 火绒工具集 - 菜单
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0HuorongTools.ps1"
echo.
echo 按任意键关闭...
pause >nul
