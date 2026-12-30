# xsim: run through both markers without logging.
file delete -force start.txt end.txt
run all
if {[file exists start.txt]} { run all }
if {[file exists end.txt]} { run all }
exit
