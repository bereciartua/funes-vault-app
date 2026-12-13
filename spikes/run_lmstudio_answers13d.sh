#!/bin/sh
# Phase 13d's answer gates with a local LM Studio model as the answer model (FactsAnswerLiveTests, engine=lmstudio), on
# the r3 Haiku Facts read as Haiku's and Terra's ran, then the blind Opus judge (Claude plan) and the gate scorer.
#   FUNES_LMSTUDIO_BASE=http://127.0.0.1:1235/v1 sh spikes/run_lmstudio_answers13d.sh
# Its own SwiftPM scratch folder, so it can run beside the Facts harness.
set -eu
cd "$(dirname "$0")/.."
export FUNES_ANSWER_GATE_LIVE=1 PYTHONPYCACHEPREFIX="$PWD/build/pycache"
for gate in answers spikeg; do
  FUNES_ANSWER_GATE="gate=$gate;engine=lmstudio" swift test --package-path Packages/FunesCore \
    --scratch-path build/swiftpm-answers --filter FactsAnswerLiveTests/run
done
cd spikes/people
for set in main astra busy; do
  ANS_DIR=../results-13d/answers-lmstudio python3 search_answers.py judge --set "$set" --engine r3
done
python3 score_13d.py answers --engine lmstudio || true
python3 score_13d.py spikeg --engine lmstudio || true
