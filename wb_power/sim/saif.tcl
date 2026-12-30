# xsim: log switching activity of mkCore between the two markers.
file delete -force start.txt end.txt kernel.saif
run all
if {![file exists start.txt]} { puts "ERROR: no start marker"; exit 1 }
set objs [get_objects -r /main/top/soc_top/core/*]
if {[llength $objs] == 0} { puts "ERROR: no objects under /main/top/soc_top/core"; exit 1 }
puts "SAIF objects: [llength $objs]"
open_saif kernel.saif
log_saif $objs
run all
close_saif
if {![file exists end.txt]} { puts "ERROR: no end marker"; exit 1 }
run all
exit
