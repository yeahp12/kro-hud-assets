@echo off
chcp 65001 >nul
cd /d "D:\DeepSeek Harness\dsh-work"
"C:\Users\yangz\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe" tools\autocheck\autocheck.py all
pause
