@echo off
rem ===========================================================================
rem  look.bat -- capture every scene of a cart, then print the checklist to
rem              score them (Windows).
rem
rem    look.bat arcade                 every scene -> shots\look\arcade\*.png
rem    look.bat samples\hello          a cart by path
rem    look.bat arcade --dwell 90      give each scene longer to settle
rem    look.bat starter                runs <cart>\look.script if it has one
rem    look.bat starter --script x     explicit scripted capture sequence
rem    look.bat --list-carts           which carts can be looked at
rem
rem  A cart is not done until every PNG this writes passes the checklist it
rem  prints. The rules being scored are CART_STYLE.md; the checklist is the
rem  same list, in review order.
rem
rem  The capture is one engine run: --look asks the console for one screenshot
rem  per scene it registered, so no new harness is involved.
rem
rem  The engine is normally a sibling of this checkout (..\dragonruby.exe). Set
rem  DRAGONRUBY to point somewhere else, which is what a git worktree or a CI
rem  box needs.
rem
rem  This mirrors ./look exactly. Keep the two in step.
rem ===========================================================================
setlocal enabledelayedexpansion

cd /d "%~dp0.."
if errorlevel 1 (
  echo look.bat: could not enter %~dp0.. 1>&2
  exit /b 1
)
set "GAMEDIR=%CD%"

if not defined DRAGONRUBY set "DRAGONRUBY=%CD%\..\dragonruby.exe"
if not exist "%DRAGONRUBY%" set "DRAGONRUBY=%CD%\..\dragonruby"
if not exist "%DRAGONRUBY%" (
  echo look.bat: cannot find dragonruby next to the console 1>&2
  echo           expected %CD%\..\dragonruby.exe 1>&2
  echo           set DRAGONRUBY=... to point at the engine 1>&2
  exit /b 1
)

rem -- Arguments. The first bare one is the cart, --dwell is ours, and the rest
rem -- is handed to the engine untouched.
set "CART="
set "DWELL="
set "SCRIPT="
set "REST="
set "LIST="

:collect
if "%~1"=="" goto collected
set "A=%~1"
if /i "!A!"=="--dwell" (
  set "DWELL=%~2"
  shift
  shift
  goto collect
)
if /i "!A:~0,8!"=="--dwell=" (
  set "DWELL=!A:~8!"
  shift
  goto collect
)
if /i "!A!"=="--script" (
  set "SCRIPT=%~2"
  shift
  shift
  goto collect
)
if /i "!A!"=="--look-script" (
  set "SCRIPT=%~2"
  shift
  shift
  goto collect
)
if /i "!A:~0,9!"=="--script=" (
  set "SCRIPT=!A:~9!"
  shift
  goto collect
)
if /i "!A:~0,14!"=="--look-script=" (
  set "SCRIPT=!A:~14!"
  shift
  goto collect
)
if /i "!A!"=="--list-carts" (
  set "LIST=1"
  shift
  goto collect
)
if not defined CART (
  set "CART=!A!"
) else (
  set "REST=!REST! !A!"
)
shift
goto collect

:collected
if defined LIST goto do_list
if not defined CART (
  echo usage: look.bat ^<cart^> [--dwell ^<frames^>] [--script ^<file^>] 1>&2
  echo        look.bat --list-carts 1>&2
  exit /b 2
)

rem -- Resolve the cart the way the loader does: a path is a path, a bare name
rem -- is carts\<name> first and samples\<name> second.
set "CART_DIR="
echo !CART!| findstr /r /c:"[/\\]" >nul && set "CART_DIR=!CART!"
if not defined CART_DIR if exist "carts\!CART!\app\main.rb" set "CART_DIR=carts\!CART!"
if not defined CART_DIR if exist "carts\!CART!\app\!CART!.rb" set "CART_DIR=carts\!CART!"
if not defined CART_DIR if exist "samples\!CART!\app\main.rb" set "CART_DIR=samples\!CART!"
if not defined CART_DIR if exist "samples\!CART!\app\!CART!.rb" set "CART_DIR=samples\!CART!"
if not defined CART_DIR set "CART_DIR=carts\!CART!"

for %%A in ("!CART_DIR!") do set "NAME=%%~nxA"
if not exist "!CART_DIR!\app\main.rb" if not exist "!CART_DIR!\app\!NAME!.rb" (
  echo look.bat: no cart at !CART_DIR! 1>&2
  echo look.bat: look.bat --list-carts lists the ones there are 1>&2
  exit /b 1
)

set "OUT=shots\look\!NAME!"

rem -- A stale PNG is worse than a missing one: it gets scored as this cart.
if not exist "!OUT!" mkdir "!OUT!"
del /q "!OUT!\*.png" >nul 2>&1

rem -- Capture. The path handed to --look is engine-relative, which is what the
rem -- engine writes screenshots against.
set "LOOKDIR=shots/look/!NAME!"
if defined SCRIPT (
  if defined DWELL (
    "%DRAGONRUBY%" "%GAMEDIR%" --cart "!CART_DIR!" --look "!LOOKDIR!" --look-dwell !DWELL! --look-script "!SCRIPT!" !REST!
  ) else (
    "%DRAGONRUBY%" "%GAMEDIR%" --cart "!CART_DIR!" --look "!LOOKDIR!" --look-script "!SCRIPT!" !REST!
  )
) else if defined DWELL (
  "%DRAGONRUBY%" "%GAMEDIR%" --cart "!CART_DIR!" --look "!LOOKDIR!" --look-dwell !DWELL! !REST!
) else (
  "%DRAGONRUBY%" "%GAMEDIR%" --cart "!CART_DIR!" --look "!LOOKDIR!" !REST!
)
set "STATUS=%ERRORLEVEL%"

set /a COUNT=0
for %%F in ("!OUT!\*.png") do if exist "%%~fF" set /a COUNT+=1

echo.
if %COUNT%==0 (
  echo look.bat: no PNGs were written to !OUT! -- the capture failed. 1>&2
  echo look.bat: run run.bat !CART! once and read the error on screen. 1>&2
  exit /b 1
)

for %%F in ("!OUT!\*.png") do if exist "%%~fF" echo   %%~nxF  ^(%%~zF bytes^)
echo.
echo look: %COUNT% capture^(s^) in !OUT!
echo.
call :checklist
endlocal & exit /b %STATUS%

:do_list
for %%G in (carts samples) do (
  if exist "%%G" for /d %%D in ("%%G\*") do (
    if exist "%%~fD\app\main.rb" echo %%~fD
    if not exist "%%~fD\app\main.rb" if exist "%%~fD\app\%%~nxD.rb" echo %%~fD
  )
)
endlocal & exit /b 0

:checklist
echo CART_STYLE.md checklist -- score every PNG above, on every frame:
echo.
echo   [ ] 1  art direction: one sentence at the top of the cart file, naming
echo          subject, light, palette and mood
echo   [ ] 2  type: role: only; nothing under 16px except a tracked :caption
echo   [ ] 3  type: at most three roles on one screen; body is :body or larger
echo   [ ] 4  type: exactly one :display or :title, and it is the subject
echo   [ ] 5  surfaces: filled, rounded (4-8px), elevated -- never border-only
echo   [ ] 6  empty space: no panel more than 40%% empty
echo   [ ] 7  colour: one accent plus one highlight; accent means interactive
echo   [ ] 8  colour is never the only state signal
echo   [ ] 9  targets: controls at least 40px tall, primaries at least 52px
echo   [ ] 10 two primary actions are never adjacent
echo   [ ] 11 containment: nothing overlaps, no text leaves its container
echo   [ ] 12 states: resting/hover/focus/pressed for every control ^(pressed while held^)
echo   [ ] 13 every state change has motion or a flash ^(eased, not an instant jump^)
echo   [ ] 14 banned: default-face body text, more than three type sizes, a
echo          flat single-colour background, colour-only state, empty cards
echo.
echo The rules behind each line are in CART_STYLE.md. A cart is not done until
echo every line passes on every PNG: fix the cart, then run look.bat again.
exit /b 0
