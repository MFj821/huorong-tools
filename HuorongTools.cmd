@echo off
setlocal
chcp 936 >nul 2>&1
title 火绒工具集 - 自动
cd /d "%~dp0"
echo ============================================================
echo   火绒工具集  5.0 火绒剑 / 6.0 安全分析工具
echo   自动检测驱动 -^> 推荐版本 -^> 按需切换 -^> 启动
echo ============================================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0HuorongTools.ps1" -Auto
echo.
echo 按任意键关闭...
pause >nul
