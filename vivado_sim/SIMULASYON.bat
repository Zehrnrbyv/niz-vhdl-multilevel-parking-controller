@echo off
setlocal EnableDelayedExpansion
title Otopark VHDL - Vivado Simulasyonu

rem ---------------------------------------------------------------
rem  Bu dosyaya cift tiklayin. Vivado simulatoru (xsim) ile secilen
rem  testbench derlenir, calistirilir ve dalga ekrani acilir.
rem ---------------------------------------------------------------
set "VIVADO=C:\Xilinx\Vivado\2022.2\bin"
set "HERE=%~dp0"
set "SRC=%HERE%..\vhdl\src"
set "TB=%HERE%..\vhdl\tb"
set "WORK=%HERE%calisma"

if not exist "%VIVADO%\xsim.bat" (
  echo HATA: Vivado bulunamadi: %VIVADO%
  echo Vivado baska bir klasordeyse bu dosyadaki VIVADO satirini duzeltin.
  pause
  exit /b 1
)
if not exist "%WORK%" mkdir "%WORK%"
cd /d "%WORK%"

:menu
cls
echo ==============================================================
echo   COK KATLI OTOPARK - VIVADO SIMULASYONU
echo ==============================================================
echo   1  tb_senaryolar       17 uc durum senaryosu (en kapsamli)
echo   2  tb_parking_top      Uctan uca sistem testi (3 kat x 10)
echo   3  tb_entry_fsm        Giris kapisi FSM
echo   4  tb_exit_fsm         Cikis kapisi FSM
echo   5  tb_floor_fsm        Rampa (kat gecis) FSM
echo   6  tb_occupancy        Sayim, doluluk, en bos kat
echo   7  tb_sensor_debounce  Sensor filtresi
echo.
echo   8  HEPSINI TEST ET (dalga ekrani acmadan, sadece sonuc)
echo   0  Cikis
echo ==============================================================
set "SECIM="
set /p "SECIM=Seciminiz (0-8): "
if "%SECIM%"=="0" exit /b 0
if "%SECIM%"=="1" set "TBN=tb_senaryolar"
if "%SECIM%"=="2" set "TBN=tb_parking_top"
if "%SECIM%"=="3" set "TBN=tb_entry_fsm"
if "%SECIM%"=="4" set "TBN=tb_exit_fsm"
if "%SECIM%"=="5" set "TBN=tb_floor_fsm"
if "%SECIM%"=="6" set "TBN=tb_occupancy"
if "%SECIM%"=="7" set "TBN=tb_sensor_debounce"
if "%SECIM%"=="8" goto hepsi
if not defined TBN goto menu

call :derle || goto hata
echo.
echo [2/3] %TBN% hazirlaniyor (elaborate)...
call "%VIVADO%\xelab.bat" -debug typical %TBN% -s %TBN%_snap > elab.log 2>&1
if errorlevel 1 ( type elab.log & goto hata )
echo [3/3] Dalga ekrani aciliyor. Vivado penceresinin acilmasi 20-40 saniye surebilir.
echo       Pencereyi kapatinca bu menuye geri donersiniz.
set "TCLF=%HERE%dalga\%TBN%.tcl"
set "TCLF=!TCLF:\=/!"
call "%VIVADO%\xsim.bat" %TBN%_snap -gui -tclbatch "!TCLF!" > xsim_gui.log 2>&1
set "TBN="
goto menu

:hepsi
call :derle || goto hata
echo.
for %%T in (tb_sensor_debounce tb_entry_fsm tb_exit_fsm tb_floor_fsm tb_occupancy tb_parking_top tb_senaryolar) do (
  call "%VIVADO%\xelab.bat" -debug typical %%T -s %%T_snap > elab_%%T.log 2>&1
  call "%VIVADO%\xsim.bat" %%T_snap -R > sonuc_%%T.log 2>&1
  findstr /C:"Error:" sonuc_%%T.log > nul
  if errorlevel 1 (
    findstr /C:"TAMAMLANDI" sonuc_%%T.log > nul
    if errorlevel 1 ( echo   %%T  : CALISMADI - sonuc_%%T.log dosyasina bakin ) else ( echo   %%T  : GECTI ^(0 hata^) )
  ) else (
    echo   %%T  : HATA VAR - sonuc_%%T.log dosyasina bakin
  )
)
echo.
pause
goto menu

:derle
echo.
echo [1/3] VHDL dosyalari derleniyor (VHDL-2008)...
call "%VIVADO%\xvhdl.bat" --2008 "%SRC%\parking_pkg.vhd" "%SRC%\sensor_debounce.vhd" "%SRC%\entry_fsm.vhd" "%SRC%\exit_fsm.vhd" "%SRC%\floor_fsm.vhd" "%SRC%\occupancy.vhd" "%SRC%\floor_alloc.vhd" "%SRC%\parking_top.vhd" "%TB%\tb_sensor_debounce.vhd" "%TB%\tb_entry_fsm.vhd" "%TB%\tb_exit_fsm.vhd" "%TB%\tb_floor_fsm.vhd" "%TB%\tb_occupancy.vhd" "%TB%\tb_parking_top.vhd" "%TB%\tb_senaryolar.vhd" > derle.log 2>&1
if errorlevel 1 ( type derle.log & exit /b 1 )
exit /b 0

:hata
echo.
echo Bir hata olustu. Ayrintilar "%WORK%" klasorundeki .log dosyalarinda.
pause
goto menu
