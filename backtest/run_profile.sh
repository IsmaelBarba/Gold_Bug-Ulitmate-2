#!/bin/bash
# usage: run_profile.sh PROFILE DATA_DIR
P=$1; D=$2; O=/home/user/bt/tf/$P
mkdir -p $O
cd /home/user/Gold_Bug-Ulitmate-2
export GB_TF_PROFILE=$P
s=$(date +%s)
python -m backtest.matrix_bt $D $O/mbt > $O/mbt.log 2>&1 || echo "mbt failed" >> $O/status
echo "mbt $(( $(date +%s)-s ))s" >> $O/status
python -m backtest.compare $D $O/cmp --matrix-candidates $O/mbt/candidates.csv.gz > $O/cmp.log 2>&1 || echo "cmp failed" >> $O/status
echo "cmp $(( $(date +%s)-s ))s" >> $O/status
python -m backtest.spikes $D $O/spk > $O/spk.log 2>&1 || echo "spk failed" >> $O/status
echo "spk $(( $(date +%s)-s ))s" >> $O/status
python -m backtest.open_pairs $D $O/open > $O/open.log 2>&1 || echo "open failed" >> $O/status
echo "open $(( $(date +%s)-s ))s" >> $O/status
python -m backtest.exits $D $O/exits --matrix-candidates $O/mbt/candidates.csv.gz > $O/exits.log 2>&1 || echo "exits failed" >> $O/status
echo "exits $(( $(date +%s)-s ))s done" >> $O/status
