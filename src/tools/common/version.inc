; version.inc - version numbers shared by all tools; every tool includes it near its top.
;
; VERSION  the base tool version, printed by every tool on its first line of output and in its
;          messages. All tools share it. Change it here, or override it for one build. The Makefile
;          appends the short git hash of HEAD in a clone: a build prints e.g. 1.0.1-a87d7f1da:
;              make VERSION=0.9          (or: nasm -DVERSION="'0.9'" ...)
; VER775   the level of our Trio64V2 ROM: the ROM patcher writes it into the sign-on, and S3ROM
;          expects it on a Trio64V2 (its signature test and title line). This file is the one place the
;          ROM levels are kept: a new level changes only this line. Override for the tools alone (the
;          patchers read the line below, not the override):
;              make VER775=<level>   (or: nasm -DVER775="'<level>'" ...)
; VER765  the same for our Trio64V+ ROM (S3ROM on a Trio64V+; make VER765=...)
; VER764  the same for our Trio64 ROM (S3ROM on a Trio64; make VER764=...)
%ifndef VERSION
%define VERSION '1.0.6'
%endif
%ifndef VER775
%define VER775 '2.04.07-p28'
%endif
%ifndef VER765
%define VER765 '1.03-08N-p11'
%endif
%ifndef VER764
%define VER764 '1.5-07-p6'
%endif
