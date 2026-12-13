#!/bin/sh
# The Facts gate runs (Phase 13 plan, Gates step, H1–H5) on a local LM Studio model through the app's own client,
# two reads, at the cloud limit the Haiku reads used (Internal), so the inputs are the same.
#   FUNES_LMSTUDIO_BASE=http://127.0.0.1:1235/v1 sh spikes/run_lmstudio_facts.sh [model] [reads]
# Output: build/facts-harness/swift-lmstudio-<model>-gates-r<N>/<set>.jsonl, with score.py's and score_facts.py's reports.
set -u
cd "$(dirname "$0")/.."
MODEL="${1:-qwen/qwen4-35b-a3b}"
READS="${2:-1 2}"
export FUNES_FACTS_HARNESS_LIVE=1
for r in $READS; do
  for set in main astra persons; do
    sh scripts/facts_harness.sh "$set" "live=lmstudio:$MODEL;groups=people;limit=internal;tag=gates-r$r" || echo "FAILED $set r$r"
  done
  for set in mixed work13; do
    sh scripts/facts_harness.sh "$set" "live=lmstudio:$MODEL;limit=internal;tag=gates-r$r" || echo "FAILED $set r$r"
  done
done
echo "facts gates on $MODEL done"
