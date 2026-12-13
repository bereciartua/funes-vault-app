#!/bin/sh
# Every Python spike, on a local LM Studio chat model (lmstudio.py), on the fixtures the other engines ran:
#   sh spikes/run_lmstudio.sh answers   Spike G, both sets (run alone: its latencies are gated)
#   sh spikes/run_lmstudio.sh memories  Spike E's shipped rule (v2) and the C3 prompt, both sets, and tidy-up v2
#   sh spikes/run_lmstudio.sh episodes  Spike F's C3 extraction on the episodes (the judge is a separate step)
# FUNES_LMSTUDIO_BASE, FUNES_LMSTUDIO_MODEL: see lmstudio.py. Each step resumes where it stopped.
set -eu
cd "$(dirname "$0")"
export PYTHONPYCACHEPREFIX="$PWD/../build/pycache"
case "$1" in
answers)
  cd search-answers
  python3 run.py lmstudio --set main
  python3 run.py lmstudio --set astra ;;
memories)
  cd memory-processing
  for set in "" astra; do
    export SPIKE_SET=$set
    python3 run.py lmstudio extract-v2 --jobs 2
    python3 run.py lmstudio decide-v2 --jobs 2
    python3 run.py lmstudio tidy-v2 --jobs 2
    python3 run.py lmstudio extract-fC3 --jobs 2
    python3 run.py lmstudio decide-fC3 --jobs 2
  done ;;
episodes)
  cd memory-processing
  python3 spike_f.py extract lmstudio C3 --jobs 2 ;;
esac
