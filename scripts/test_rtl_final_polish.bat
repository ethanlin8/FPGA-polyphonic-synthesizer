@echo off
setlocal
for %%I in ("%~dp0..") do set "REPO=%%~fI"
if not defined XILINX_VIVADO set "XILINX_VIVADO=C:\Xilinx\Vivado\2022.2"
set "VIVADO_BIN=%XILINX_VIVADO%\bin"
if not exist "%VIVADO_BIN%\xvlog.bat" (
    echo ERROR: Vivado xvlog was not found under "%VIVADO_BIN%".
    exit /b 1
)

pushd "%TEMP%"
call "%VIVADO_BIN%\xvlog.bat" -sv ^
    "%REPO%\ip_repo\hdmi_text_controller_1_1\src\midi_synth_engine.sv" ^
    "%REPO%\ip_repo\hdmi_text_controller_1_1\src\poly_synth_core.sv" ^
    "%REPO%\ip_repo\hdmi_text_controller_1_1\src\piano_mapper.sv" ^
    "%REPO%\ip_repo\hdmi_text_controller_1_1\src\hdmi_text_controller_v2_0_AXI.sv" ^
    "%REPO%\ip_repo\hdmi_text_controller_1_1\src\vga_controller.sv" ^
    "%REPO%\ip_repo\hdmi_text_controller_1_1\src\hdmi_text_controller_v2_0.sv" ^
    "%REPO%\tests\rtl_visual_regression_tb.sv" ^
    "%REPO%\tests\spectrum_orientation_tb.sv" ^
    "%REPO%\tests\audio_profile_regression_tb.sv" ^
    "%REPO%\tests\mixer_attack_regression_tb.sv" ^
    "%REPO%\tests\rtl_board_io_tb.sv"
if errorlevel 1 goto failed

call "%VIVADO_BIN%\xelab.bat" -timescale 1ns/1ps rtl_visual_regression_tb ^
    -s rtl_visual_regression
if errorlevel 1 goto failed
call "%VIVADO_BIN%\xsim.bat" rtl_visual_regression -runall
if errorlevel 1 goto failed
findstr /c:"Fatal:" "%TEMP%\xsim.log" >nul
if not errorlevel 1 (
    echo ERROR: RTL visual regression reported a fatal assertion.
    set "RESULT=1"
    goto failed
)

call "%VIVADO_BIN%\xelab.bat" -timescale 1ns/1ps spectrum_orientation_tb ^
    -s spectrum_orientation
if errorlevel 1 goto failed
call "%VIVADO_BIN%\xsim.bat" spectrum_orientation -runall
if errorlevel 1 goto failed
findstr /c:"Fatal:" "%TEMP%\xsim.log" >nul
if not errorlevel 1 (
    echo ERROR: Spectrum orientation regression reported a fatal assertion.
    set "RESULT=1"
    goto failed
)

call "%VIVADO_BIN%\xelab.bat" -timescale 1ns/1ps audio_profile_regression_tb ^
    -s audio_profile_regression
if errorlevel 1 goto failed
call "%VIVADO_BIN%\xsim.bat" audio_profile_regression -runall
if errorlevel 1 goto failed
findstr /c:"Fatal:" "%TEMP%\xsim.log" >nul
if not errorlevel 1 (
    echo ERROR: Audio profile regression reported a fatal assertion.
    set "RESULT=1"
    goto failed
)

call "%VIVADO_BIN%\xelab.bat" -timescale 1ns/1ps mixer_attack_regression_tb ^
    -s mixer_attack_regression
if errorlevel 1 goto failed
call "%VIVADO_BIN%\xsim.bat" mixer_attack_regression -runall
if errorlevel 1 goto failed
findstr /c:"Fatal:" "%TEMP%\xsim.log" >nul
if not errorlevel 1 (
    echo ERROR: Mixer/attack regression reported a fatal assertion.
    set "RESULT=1"
    goto failed
)

call "%VIVADO_BIN%\xelab.bat" -timescale 1ns/1ps rtl_board_io_tb ^
    -s rtl_board_io
if errorlevel 1 goto failed
call "%VIVADO_BIN%\xsim.bat" rtl_board_io -runall
if errorlevel 1 goto failed
findstr /c:"Fatal:" "%TEMP%\xsim.log" >nul
if not errorlevel 1 (
    echo ERROR: Board I/O regression reported a fatal assertion.
    set "RESULT=1"
    goto failed
)

popd
exit /b 0

:failed
if not defined RESULT set "RESULT=%ERRORLEVEL%"
popd
exit /b %RESULT%
