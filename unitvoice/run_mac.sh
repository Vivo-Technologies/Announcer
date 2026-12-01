#!/bin/bash
# Vivo Announcer - build the Natural Voice v2 library on a Mac (Apple Silicon)   0.3.0.0
#
#   cd <this folder>; bash run_mac.sh            # set up, speed test, then the full build in the background
#   bash run_mac.sh --sentences 300 --dict-words 5000   # any build_phonevoice.py options pass through
#
# Needs Python 3.12 (Kokoro does not support 3.13+ yet):
#   brew install python@3.12      or the macOS installer from https://www.python.org/downloads/
# Output: out/kokoro_heart_v3/ (voice.vqa units.bin di.bin wo.bin dict.txt index.json)
#         -> upload all six to the Core (Audio/WordLib/kokoro_heart_v3/)
# Progress: tail -f build.log      Stop: kill $(cat build.pid)

set -e
cd "$(dirname "$0")"

PY=""
for c in python3.12 /opt/homebrew/bin/python3.12 /usr/local/bin/python3.12 \
         /Library/Frameworks/Python.framework/Versions/3.12/bin/python3.12; do
  if command -v "$c" >/dev/null 2>&1; then PY="$c"; break; fi
done
if [ -z "$PY" ]; then
  echo "Python 3.12 not found. Install it:  brew install python@3.12   (or python.org), then run again."
  exit 1
fi
echo "== Python: $($PY --version)"

if [ ! -x .venv/bin/python ]; then
  echo "== Creating .venv and installing Kokoro (a few minutes, ~1 GB with PyTorch)"
  "$PY" -m venv .venv
  .venv/bin/python -m pip install -q --upgrade pip
  .venv/bin/python -m pip install -q torch kokoro soundfile wordfreq numpy
fi
VPY=.venv/bin/python
export PYTORCH_ENABLE_MPS_FALLBACK=1

echo "== Downloading the Kokoro model and voice (first run only)"
"$VPY" - <<'EOF' 2>&1 | grep -v -i warn || true
import warnings; warnings.filterwarnings("ignore")
from kokoro import KPipeline
p = KPipeline(lang_code="a")
for r in p("Ready.", voice="af_heart"):
    pass
print("model ready")
EOF

PCORES=$(sysctl -n hw.perflevel0.physicalcpu 2>/dev/null || sysctl -n hw.ncpu)
CPUJOBS=$(( PCORES / 3 )); [ "$CPUJOBS" -lt 1 ] && CPUJOBS=1

bench() {  # bench <device> <jobs> -> seconds for 24 sentences
  local t0=$(date +%s)
  "$VPY" -u build_phonevoice.py --name _bench --sentences 24 --carrier-words 0 --dict-words 0 --jobs "$2" --device "$1" \
    --out .bench >/dev/null 2>&1 || { echo 99999; return; }
  echo $(( $(date +%s) - t0 ))
}
echo "== Speed test (24 sentences each)"
T_CPU=$(bench cpu "$CPUJOBS"); echo "   CPU, $CPUJOBS processes: ${T_CPU} s"
T_MPS=$(bench mps 2);          echo "   Apple GPU, 2 processes: ${T_MPS} s"
rm -rf .bench
if [ "$T_MPS" -lt "$T_CPU" ]; then DEV=mps; JOBS=2; else DEV=cpu; JOBS=$CPUJOBS; fi
echo "== Using $DEV with $JOBS processes"

ARGS=(--name kokoro_heart_v3 --label "Heart (US, female)" --voice af_heart --sentences 8000 --carrier-words 12000 --dict-words 150000)
caffeinate -i nohup "$VPY" -u build_phonevoice.py "${ARGS[@]}" --jobs "$JOBS" --device "$DEV" --out out "$@" \
  > build.log 2>&1 &
echo $! > build.pid
echo "== Full build running (pid $(cat build.pid)); the Mac stays awake until it finishes."
echo "   Progress:  tail -f \"$(pwd)/build.log\""
echo "   Result:    $(pwd)/out/kokoro_heart_v3/ (upload every file in it)"
