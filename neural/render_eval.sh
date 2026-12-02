#!/bin/zsh
# render_eval.sh <plugin.qplug> <outdir> [library name]: render neural/eval_messages.txt with the plugin's own Lua.
# PRELUDE='NvWF0 = 0.3' (Lua) sets tuning globals first; MESSAGES=file picks other messages.
R=/Users/piercemims/Claude/vivo-announcer
Q=$1; O=$2; N=${3:-kokoro_heart_v3}
mkdir -p $O
B=$(mktemp -d); W=$B/tests
mkdir -p $W; cp -R $R/tests/* $W/
cp $Q $B/Announcer.qplug
python3 - "$O" "$N" > $W/_run.lua <<'PY'
import sys
import os
msgs=[l.strip() for l in open(os.environ.get('MESSAGES','/Users/piercemims/Claude/vivo-announcer/neural/eval_messages.txt')) if l.strip()]
q=lambda s: '"'+s.replace('\\','\\\\').replace('"','\\"')+'"'
print('NV_ROOT = "/Users/piercemims/Claude/vivo-announcer/unitvoice/out"')
print('NV_NAME = %s' % q(sys.argv[2])); print('NV_OUT = %s' % q(sys.argv[1]))
print('NV_MESSAGES = {' + ','.join(q(m) for m in msgs) + '}')
import os
print(os.environ.get('PRELUDE', ''))
print('dofile("Announcer_natural_test.lua")')
PY
cd $W && py /Users/piercemims/Claude/vivo-qsys-agent-kit/plugins/qsys-kit/tools/run_test.py _run.lua 2>&1 | grep -E "natural_|heaviest|passed|FAIL|Error|error"
