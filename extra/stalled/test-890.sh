#!/usr/bin/env bash
# Test plugin stalled states.
#
# A background process generates a TS containing only a TDT every 2 seconds
# containing the current time. The output is an SRT listener. The process can be
# run with default settings (no stalled plugins, packets wait) or with option
# --drop-on-stalled-plugin (stalled SRT output when no SRT caller is connected,
# input packets continue to flow and are dropped just before the SRT output plugin).
#
# 3 SRT callers sequentially connect to the SRT listener. TDT time is logged
# with a timestamp. Therefore, we can check if the TDT is "correct", i.e. it
# contains the same time as current time in the log timestamp. We log during
# 6 seconds and exit. We wait 5 seconds before the next SRT caller.
#
# With the default settings (no stalled plugin, no dropped packet), the generated
# TDT are blocked in the tsp buffer when no SRT caller is connected. When the
# SRT caller connects the second and third time, the first few TDT must be
# incorrect because they have been blocked waiting in the tsp buffer. When all
# previously blocked TDT are all gone, the new TDT become synchronous again.
#
# With option --drop-on-stalled-plugin, no packet is blocked in the tsp buffer
# while the output SRT plugin is stalled, waiting for an SRT caller. All TDT
# continue to be generated in real time and all received TDT must be correct,
# all the time, even just after a second and third SRT reconnection.
#
# Then do the same scenario with http output plugin.

source $(dirname $0)/../../common/testrc.sh
cd "$SCRIPTDIR"

TS_BITRATE=1000000
TDT_INTERVAL=2 # seconds
TDT_BITRATE=$(( (188 * 8) / $TDT_INTERVAL ))
TDTXML="<?xml version='1.0' encoding='UTF-8'?><tsduck><TDT UTC_time='2000-01-01 00:00:00'/></tsduck>"

# Ports are sequentially allocated.
PORTFILE="$TMPDIR/$SCRIPT.port.txt"
echo 11111 >"$PORTFILE"
new_port() {
    local port=$(( $(cat "$PORTFILE") + 1 ))
    echo $port | tee "$PORTFILE"
}

one_test() {
    local global="$1"
    local out="$2"
    local in="$3"
    local ctrl_port=$(new_port)

    $(tspath tsp) $global --timed-log --bitrate $TS_BITRATE --control 127.0.0.1:$ctrl_port --control-reuse-port \
        -I null \
        -P regulate \
        -P inject "$TDTXML" --pid 20 --bitrate $TDT_BITRATE --stuffing \
        -P timeref --system-synchronous \
        -O $out &
    pid=$!
    sleep 0.5

    nbsession=3
    for ((i=1; $i<=$nbsession; i++)); do
        echo
        echo "--- session #$i"
        echo
        $(tspath tsp) --timed-log --bitrate $TS_BITRATE \
            -I $in \
            -P tables -a -p 20 --log \
            -P until --seconds 6 \
            -O drop
        [[ $i < $nbsession ]] && sleep 5
    done

    tspcontrol --tsp 127.0.0.1:$ctrl_port exit --abort
    wait $pid
}

srt_tests() {
    local port=$(new_port)
    echo
    echo "====== SRT: without dropping packets"
    one_test "" "srt --multiple --enforce-burst --listener 127.0.0.1:$port" "srt --caller 127.0.0.1:$port"

    port=$(new_port)
    echo
    echo "====== SRT: dropping packets on stalled plugin"
    one_test "--drop-on-stalled-plugin" "srt --multiple --enforce-burst --listener 127.0.0.1:$port" "srt --caller 127.0.0.1:$port"
}

rist_tests() {
    local port=$(new_port)
    echo
    echo "====== RIST: without dropping packets"
    one_test "" "rist --multiple --enforce-burst rist://@127.0.0.1:$port" "rist rist://127.0.0.1:$port"

    port=$(new_port)
    echo
    echo "====== RIST: dropping packets on stalled plugin"
    one_test "--drop-on-stalled-plugin" "rist --multiple --enforce-burst rist://@127.0.0.1:$port" "rist rist://127.0.0.1:$port"
}

http_tests() {
    local port=$(new_port)
    echo
    echo "====== HTTP: without dropping packets"
    one_test "" "http --multiple --server 127.0.0.1:$port" "http http://127.0.0.1:$port/"

    port=$(new_port)
    echo
    echo "====== HTTP: dropping packets on stalled plugin"
    one_test "--drop-on-stalled-plugin" "http --multiple --server 127.0.0.1:$port" "http http://127.0.0.1:$port/"
}

srt_tests
rist_tests
http_tests
