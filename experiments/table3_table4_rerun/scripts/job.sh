#!/bin/bash
# usage: job.sh SCRIPT. Runs one of the brief's scripts with the tools and env.sh loaded.
export HOME=/home/ziaulc USER=ziaulc LANG=en_US.UTF-8 PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin
source /wrk/xhdhdnobkup4/ziaulc/piccolo_tools/env_rerun.sh; source /wrk/xhdhdnobkup4/ziaulc/Piccolo/rerun_work/env.sh
clang --version | head -1; echo "start $(date +%T)"; bash "$1"; echo "JOB_DONE rc=$? $(date +%T)"
