@rem RUNTESTS.BAT - a test run with the tools of the clean-room distribution only: VALIDATE,
@rem VBESHOW /R and VGASHOW /R, each with /V /S, under VGALOG /M /XL, with a VGAREGS snapshot
@rem before each tool and at the end. Files left in the current folder: VALIDATE.LOG, VBESHOW.LOG,
@rem VGASHOW.LOG, the .DBG files, VGAREGS.TXT, VGALOG1.BIN (VALIDATE), VGALOG2.BIN (VBESHOW),
@rem VGALOG3.BIN (VGASHOW) and VGALOG.BIN (after the tests). The numbers match the project's full
@rem run (RUNALL.BAT on the dirty side), which writes VGALOG0.BIN for a tool that does not cross.
vgalog /M /XL
if exist vgaregs.txt del vgaregs.txt
vgaregs before tests
vgaregs before VALIDATE
VALIDATE /V /S > VALIDATE.LOG
vgalog /D
if exist vgalog1.bin del vgalog1.bin
if exist vgalog.bin ren vgalog.bin vgalog1.bin
vgalog /U
vgalog /M /XL
vgaregs before VBESHOW
VBESHOW /R /V /S > VBESHOW.LOG
vgalog /D
if exist vgalog2.bin del vgalog2.bin
if exist vgalog.bin ren vgalog.bin vgalog2.bin
vgalog /U
vgalog /M /XL
vgaregs before VGASHOW
VGASHOW /R /V /S > VGASHOW.LOG
vgalog /D
if exist vgalog3.bin del vgalog3.bin
if exist vgalog.bin ren vgalog.bin vgalog3.bin
vgalog /U
vgalog /M /XL
vgaregs after tests
vgalog /D
vgalog /U

echo 
