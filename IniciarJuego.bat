@echo off
title Campo Libre
cd /d "%~dp0"
set "PHP=%~dp0..\..\php\php.exe"
if not exist "%PHP%" set "PHP=C:\xampp\php\php.exe"
if not exist "%PHP%" (echo No encuentro php.exe de XAMPP & pause & exit /b)
start "" /b "%PHP%" -S 0.0.0.0:8080 >nul 2>&1
echo En este PC:  http://localhost:8080/
echo Tu amigo:    http://TU_IPv4:8080/
ipconfig | findstr IPv4
echo No cierres esta ventana mientras juegan.
start "" http://localhost:8080/
"%PHP%" server.php
pause
