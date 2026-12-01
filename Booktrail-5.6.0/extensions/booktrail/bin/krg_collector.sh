#!/bin/sh
OUT="${KRG_OUT:-/mnt/us/extensions/booktrail}"
LOG="${KRG_LOG:-/var/log/messages}"
TRACE_FILE="${KRG_TRACE_FILE:-${KRG_OUT:-/mnt/us/extensions/booktrail}/log/collector_trace.log}"
APPENDER="${BOOKTRAIL_SESSION_APPENDER:-$OUT/bin/booktrail-session-append}"
TIME_CONVERTER="${BOOKTRAIL_TIME_CONVERTER:-$APPENDER}"
DB_PATH="${BOOKTRAIL_DB_PATH:-$OUT/booktrail.db}"
GENERATION_FILE="${KRG_GENERATION_FILE:-$OUT/etc/collector_generation}"
GENERATION_LOCK="${KRG_GENERATION_LOCK:-$OUT/etc/collector_generation.lock}"
WATERMARK_FILE="${KRG_WATERMARK_FILE:-$OUT/etc/collector_watermark}"
mkdir -p "$OUT/log" "$OUT/etc" || exit 1
trace_shell() { printf '%s collector %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$TRACE_FILE"; }
trace_shell "event=process_start out=$OUT input_log=$LOG db=$DB_PATH"
SIGNATURE_FILE="$OUT/etc/collector_signature"
COLLECTOR_SIGNATURE=$(cksum "$0" 2>/dev/null | awk '{print $1 ":" $2}') || exit 1
[ -n "$COLLECTOR_SIGNATURE" ] || exit 1

AWK_PROG=$(cat <<'AWK_EOF'
function trace(message, path) {
    path=trace_file
    if (path=="") path=OUT "/log/collector_trace.log"
    print message >> path
    close(path)
}
function local_epoch(stamp,    cmd,value,status) {
    if (TIME_CONVERTER !~ /^[[:alnum:]_\/.:-]+$/ ||
        stamp !~ /^[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]$/) return -1
    cmd="\"" TIME_CONVERTER "\" --local-epoch " stamp
    status=(cmd | getline value); close(cmd)
    if (status<=0 || value !~ /^[0-9]+$/) return -1
    return value/1000
}
function field_number(name,text,pat,value) {
    pat=name "[[:space:]]*:[[:space:]]*[0-9]+"
    if (!match(text,pat)) return -1
    value=substr(text,RSTART,RLENGTH); sub("^[^:]*:[[:space:]]*","",value); return value+0
}
function field_text(name,text,pat,value) {
    pat=name "[[:space:]]*[:=][[:space:]]*[^[:space:],]+"
    if (!match(text,pat)) return ""
    value=substr(text,RSTART,RLENGTH); sub("^[^:=]*[:=][[:space:]]*","",value); return value
}
function page_turn_direction(text,value) {
    if (index(text,"SchemaName[ereader_book_page_turn]")==0 && index(text,"SchemaName[ereader_book_linear_page_actions]")==0) return ""
    if (!match(text,/"action_id"[[:space:]]*:[[:space:]]*"[^"]+"/)) return ""
    value=substr(text,RSTART,RLENGTH)
    if (value ~ /Next/) return "forward"
    if (value ~ /Prev/) return "back"
    return ""
}
function stable_hash(text, i, code, first, second, ch) {
    first=7; second=19
    for (i=1; i<=length(text); i++) {
        ch=substr(text,i,1); code=index(ascii_chars,ch)
        first=(first*131+code)%2147483629
        second=(second*137+code)%2147483587
    }
    return int(first) ":" int(second)
}
function fastmetrics_key(text,value) {
    if (index(text,"fastmetrics:emitPayload:")==0) return ""
    if (!match(text,/Payload key (item_asin|cde_key|book_asin) value [^ ]+/)) return ""
    value=substr(text,RSTART,RLENGTH); sub(/^Payload key (item_asin|cde_key|book_asin) value /,"",value)
    # Kindle may emit an internal hashed item_asin (for example, *<sha1>).
    # It is not a book cdeKey and must not replace a known book identifier.
    if (value ~ /^\*/) return ""
    return value
}
function usable_cdekey(value) {
    return value!="" && value!="N/A" && value!="n/a" && value!="-" && value!="0" && value ~ /^[[:alnum:]_*.-]+$/
}
function saver_overlap(start,end,    i,a,b,total) {
    total=0
    for (i=1; i<=saver_count; i++) {
        a=saver_start[i]; b=saver_end[i]
        if (a<end && b>start) {
            if (a<start) a=start
            if (b>end) b=end
            if (b>a) total+=b-a
        }
    }
    if (screen_saver_active && screen_saver_started<end) {
        a=screen_saver_started; b=end
        if (a<start) a=start
        if (b>end) b=end
        if (b>a) total+=b-a
    }
    return total
}
function record_saver_start(at) {
    if (screen_saver_active) return
    if (cur_e!="") {
        flush_interval(cur_s,cur_e,cur_cdekey,cur_day,cur_keys)
        cur_s=""; cur_e=""; cur_cdekey=""; cur_day=""; cur_keys=""
    }
    # Lock/screen saver ends a logical reading session. The periodic checkpoint
    # below never ends the session; it only persists the current accumulated row.
    close_session()
    screen_saver_active=1; screen_saver_started=at
}
function record_saver_end(at) {
    if (!screen_saver_active) return
    if (at<screen_saver_started) at=screen_saver_started
    if (at>screen_saver_started) {
        saver_count++
        saver_start[saver_count]=screen_saver_started
        saver_end[saver_count]=at
    }
    screen_saver_active=0; screen_saver_started=0
}
function close_idle_session(at, gap) {
    if (cur_e!="" && at>cur_e+MAX_IDLE_GAP_SECONDS) {
        gap=at-cur_e
        flush_interval(cur_s,cur_e,cur_cdekey,cur_day,cur_keys)
        cur_s=""; cur_e=""; cur_cdekey=""; cur_day=""; cur_keys=""
        trace("event=session_boundary reason=idle_gap gap_seconds=" gap)
        if (sess_s!="") close_session()
    } else if (cur_e=="" && sess_s!="" &&
               at>sess_e+MAX_IDLE_GAP_SECONDS) {
        gap=at-sess_e
        trace("event=session_boundary reason=idle_gap gap_seconds=" gap)
        close_session()
    }
}
function persist_keys(keys,    count,key_index,values,key) {
    count=split(keys,values,"\n")
    for (key_index=1; key_index<=count; key_index++) {
        key=values[key_index]
        if (key!="") print key >> state_file
    }
    close(state_file)
    if (seen_next>0 && seen_next%MAX_SEEN==0) {
        for (key_index=0; key_index<MAX_SEEN; key_index++) {
            key=seen_order[(seen_next-MAX_SEEN+key_index)%MAX_SEEN]
            if (key_index==0) print key > state_file
            else print key >> state_file
        }
        close(state_file)
    }
}
function release_keys(keys,    count,key_index,values,key) {
    count=split(keys,values,"\n")
    for (key_index=1; key_index<=count; key_index++) {
        key=values[key_index]
        if (key!="") delete seen[key]
    }
}
function append_session(ck,s,e,d,keys,pages_read,is_final,cmd,status,attempt,error_log) {
    if (ck=="" || d<=0) return
    if (ck !~ /^[[:alnum:]_*.-]+$/ || DB_PATH !~ /^[[:alnum:]_\/.:-]+$/ || APPENDER !~ /^[[:alnum:]_\/.:-]+$/ || generation !~ /^[[:alnum:]_.:-]+$/ || GENERATION_FILE !~ /^[[:alnum:]_\/.:-]+$/ || GENERATION_LOCK !~ /^[[:alnum:]_\/.:-]+$/) {
        print "collector sqlite append rejected unsafe argument cdeKey=" ck >> (OUT "/log/collector_errors.log")
        close(OUT "/log/collector_errors.log")
        append_failures++
        return 0
    }
    cmd="BOOKTRAIL_DB_PATH=\"" DB_PATH "\" BOOKTRAIL_SESSION_GENERATION=\"" generation "\" BOOKTRAIL_GENERATION_FILE=\"" GENERATION_FILE "\" BOOKTRAIL_GENERATION_LOCK=\"" GENERATION_LOCK "\" \"" APPENDER "\" \"" ck "\" " int(s*1000+0.5) " " int(e*1000+0.5) " " int(d*1000+0.5) " krds-session " pages_read (is_final ? " closed" : "")
    error_log=(OUT "/log/collector_errors.log")
    attempt=1
    status=1
    while (attempt<=3) {
        status=system(cmd " 2>>\"" error_log "\"")
        if (status==0) break
        if (attempt<3) system("sleep 1")
        attempt++
    }
    if (status!=0) {
        trace("event=db_append status=failed exit=" status " attempts=" (attempt-1) " duration_ms=" int(d*1000+0.5) " has_book_key=1")
        print "collector sqlite append failed cdeKey=" ck " status=" status " attempts=" (attempt-1) >> error_log
        release_keys(keys)
        append_failures++
        return 0
    }
    trace("event=db_append status=ok duration_ms=" int(d*1000+0.5) " has_book_key=1")
    persist_keys(keys)
    return 1}
function record_watermark(t) {
    if (t > watermark_epoch) watermark_epoch=t
}
function checkpoint_session(is_final, seconds, ck, start, end, keys, append_ok, pages_read) {
    if (sess_s=="") return 1
    # Duration is accumulated from reader intervals. Gaps between page events
    # do not end a logical session, and the locked interval is excluded.
    seconds=sess_duration/1000
    if (seconds<0) seconds=0
    ck=sess_cdekey; start=sess_s; end=sess_e; keys=sess_keys
    if (ck=="") print "cdeKey unavailable start=" int(start*1000+0.5) " end=" int(end*1000+0.5) " duration=" int(seconds*1000+0.5) >> (OUT "/log/collector_errors.log")
    pages_read=sess_pages_read+page_forward
    append_ok=1
    if (ck!="" && seconds>0) append_ok=append_session(ck,start,end,seconds,keys,pages_read,is_final)
    if (!append_ok) {
        fatal_append=1
        print "collector will replay pending events after database append failure" >> (OUT "/log/collector_errors.log")
        close(OUT "/log/collector_errors.log")
        return 0
    }
    sess_keys=""
    sess_pages_read=pages_read
    page_forward=0
    return 1
}
function close_session(seconds) {
    if (sess_s=="") return
    seconds=sess_duration/1000
    # Keep the accumulated session in memory across checkpoints. Only an
    # explicit reader close, screen lock, book switch, or collector shutdown
    # ends it and permits the next session to start with a new timestamp.
    if (!checkpoint_session(1)) return
    total+=seconds
    sess_s=""; sess_e=""; sess_n=0; sess_cdekey=""; sess_keys=""
    sess_duration=0; sess_pages_read=0
}
function flush_interval(s,e,ck,event_day,keys,dur,ep,yy,mm) {
    dur=int(((e-s)-saver_overlap(s,e))*1000+0.5); if (dur<=0) return
    if (sess_s=="") {
        sess_s=s; sess_cdekey=ck; sess_keys=pending_turn_keys; pending_turn_keys=""
        sess_duration=0; sess_pages_read=0
    } else if (sess_cdekey=="" && ck!="") sess_cdekey=ck
    # A gap between page events does not end the logical session. Keep it as
    # one session until the reader closes or the screen locks; only measured
    # reader intervals contribute to duration.
    sess_e=e; sess_n++; sess_keys=sess_keys keys; sess_duration+=dur
    ep=int(e); yy=substr(event_day,3,2); mm=substr(event_day,5,2)
}
BEGIN {
    MAX_SEEN=4096; seen_next=0
    while ((getline lastkey < state_file)>0) {
        if (lastkey=="" || seen[lastkey]) continue
        slot=seen_next%MAX_SEEN; old_key=seen_order[slot]
        if (old_key!="") delete seen[old_key]
        seen_order[slot]=lastkey; seen[lastkey]=1; seen_next++
    }
    close(state_file); total=0
    watermark_epoch=0; replay_after_epoch=0
    while ((getline watermark < watermark_file)>0) {
        if (watermark ~ /^[0-9]+$/) replay_after_epoch=watermark+0
    }
    close(watermark_file)
    screen_saver_active=0; screen_saver_started=0
    saver_count=0; append_failures=0; fatal_append=0
    sess_duration=0
    MAX_IDLE_GAP_SECONDS=300
    page_forward=0
    sess_pages_read=0
    pending_turn_keys=""
    ascii_chars=""
    for (ascii_code=32; ascii_code<=126; ascii_code++) ascii_chars=ascii_chars sprintf("%c",ascii_code)
    trace("event=processor_start journal_enabled=" journal_enabled)
}
{
    line=$0; event_key=""; key_from_context=fastmetrics_key(line)
    turn_direction=page_turn_direction(line)
    if (turn_direction!="") {
        turn_stamp_count=split($1,turn_stamp,":")
        if (turn_stamp_count!=2 || length(turn_stamp[1])!=6 ||
            length(turn_stamp[2])!=6) next
        turn_epoch=local_epoch(turn_stamp[1] turn_stamp[2])
        if (turn_epoch<0) next
        if (replay_after_epoch>0 && FILENAME==history_file &&
            turn_epoch<=replay_after_epoch) next
        close_idle_session(turn_epoch)
        if (journal_enabled) {
            print line >> journal_file
            close(journal_file)
        }
        record_watermark(turn_epoch)
        # A key change is also a session boundary. Flush pending work for the old book
        # interval before assigning this event, so a B event cannot extend A's
        # interval or be discarded while the old session is still open.
        if (current_cdekey!="" &&
            ((sess_s!="" && sess_cdekey!="" && current_cdekey!=sess_cdekey) ||
             (cur_e!="" && cur_cdekey!="" && current_cdekey!=cur_cdekey))) {
            if (cur_e!="") {
                flush_interval(cur_s,cur_e,cur_cdekey,cur_day,cur_keys)
                cur_s=""; cur_e=""; cur_cdekey=""; cur_day=""; cur_keys=""
            }
            if (sess_s!="") close_session()
        }
        turn_book_key=current_cdekey
        if (turn_book_key=="") {
            turn_book_key=(sess_s!="" ? sess_cdekey : cur_cdekey)
        }
        if (turn_book_key!="") {
            # Persist a stable event identity with its actual timestamp. The
            # DB uniqueness constraint handles replay even after process restart.
            turn_event_key="rt:" int(turn_epoch*1000+0.5) ":" turn_direction ":" stable_hash(line) ":" stable_hash(turn_book_key)
            turn_key="v3|turn|" turn_event_key "|cde:" length(turn_book_key) ":" turn_book_key
            if (!seen[turn_key]) {
                slot=seen_next%MAX_SEEN; old_key=seen_order[slot]
                if (old_key!="") delete seen[old_key]
                seen_order[slot]=turn_key; seen[turn_key]=1; seen_next++
                if (turn_direction=="forward") page_forward++
                if (sess_s!="" && turn_book_key==sess_cdekey) {
                    sess_keys=sess_keys turn_key "\n"
                } else {
                    pending_turn_keys=pending_turn_keys turn_key "\n"
                }
            }
        }
        next
    }
    metric_count=split(line,metric_fields,",")
    is_metric=(metric_count>=8 && metric_fields[6]=="com.lab126.booklet.reader.activeDuration" && metric_fields[2] ~ /^[0-9]+$/ && metric_fields[7] ~ /^[0-9]+$/)
    is_power=index(line,"BOOKTRAIL_POWERD goingToScreenSaver")==1 || index(line,"BOOKTRAIL_POWERD outOfScreenSaver")==1
    is_reader=index(line,"ReadingTimerController:Information::NextPage")>0 || index(line,"ReadingTimerController:Information::CloseBook")>0
    if (journal_enabled && (key_from_context!="" || is_power || is_reader || is_metric)) { print line >> journal_file; close(journal_file) }
    if (index(line,"fastmetrics:emitPayload:")>0) {
        if (usable_cdekey(key_from_context)) {
            current_cdekey=key_from_context
            key_event_time=-1
            split($1,key_stamp,":")
            if (length(key_stamp[1])==6 && length(key_stamp[2])==6) key_event_time=local_epoch(key_stamp[1] key_stamp[2])
            # Metric and book-key events can arrive from separate streams. During replay,
            # the metric file is processed first, so a key logged near the interval start
            # may arrive after the interval has been opened. Match the whole active range,
            # with a small lead/lag tolerance, rather than only matching the interval end.
            if (cur_e!="" && cur_cdekey=="" && key_event_time>=cur_s-5 && key_event_time<=cur_e+5) {
                cur_cdekey=key_from_context
                trace("event=reader_key status=attached source=fastmetrics target=current_interval")
            }
            if (sess_s!="" && sess_cdekey=="" && key_event_time>=sess_s-5 && key_event_time<=sess_e+5) {
                sess_cdekey=key_from_context
                trace("event=reader_key status=attached source=fastmetrics target=current_session")
            }
            trace("event=book_key status=accepted source=fastmetrics")
        } else if (key_from_context!="") trace("event=book_key status=rejected source=fastmetrics")
        next
    }
    if (index(line,"BOOKTRAIL_POWERD goingToScreenSaver")==1) {
        split(line,powerd_fields," ")
        trace("event=screen_lock status=received epoch=" powerd_fields[3])
        record_saver_start(powerd_fields[3])
        next
    }
    if (index(line,"BOOKTRAIL_POWERD outOfScreenSaver")==1) {
        split(line,powerd_fields," ")
        trace("event=screen_unlock status=received epoch=" powerd_fields[3])
        record_saver_end(powerd_fields[3])
        next
    }
    is_nb=index(line,"ReadingTimerController:Information::NextPage")>0 || is_metric
    is_cb=index(line,"ReadingTimerController:Information::CloseBook")>0
    if (!is_nb && !is_cb) next
    trace("event=reader_event type=" (is_metric?"activeDuration":(is_cb?"CloseBook":"NextPage")) " source=" (is_metric?"reader_metrics":"system_log"))
    if (is_metric) {
        t=metric_fields[2]+0; I=metric_fields[7]+0; event_cdekey=metric_fields[8]
        if (!usable_cdekey(event_cdekey)) event_cdekey=current_cdekey
        if (!usable_cdekey(event_cdekey)) event_cdekey=""
        trace("event=reader_key status=" (event_cdekey!=""?"available":"missing") " source=activeDuration")
        event_day="000000"; event_identity=metric_fields[2] "|" metric_fields[7] "|" event_cdekey
    } else {
        split($1,ta,":"); event_day=ta[1]; hms=ta[2]; if (length(event_day)!=6 || length(hms)!=6) next
        t=local_epoch(event_day hms); if (t<0) { print "collector local time conversion failed timestamp=" event_day hms >> (OUT "/log/collector_errors.log"); next }
        I=field_number("IntervalTime",line)
        event_cdekey=field_text("cdeKey",line); if (!usable_cdekey(event_cdekey)) event_cdekey=field_text("cde_key",line); if (!usable_cdekey(event_cdekey)) event_cdekey=field_text("item_asin",line); if (!usable_cdekey(event_cdekey)) event_cdekey=field_text("book_asin",line); if (!usable_cdekey(event_cdekey)) event_cdekey=current_cdekey; if (!usable_cdekey(event_cdekey)) event_cdekey=""
        event_identity=$1
    }
    if (replay_after_epoch>0 && FILENAME==history_file && t<=replay_after_epoch) next
    record_watermark(t)
    key=""
    if (event_cdekey!="") {
        key="v3|" (is_metric?"activeDuration":(is_cb?"CloseBook":"NextPage")) "|" event_identity "|" I "|cde:" length(event_cdekey) ":" event_cdekey
        if (seen[key]) next
        slot=seen_next%MAX_SEEN; old_key=seen_order[slot]
        if (old_key!="") delete seen[old_key]
        seen_order[slot]=key; seen[key]=1; seen_next++
        event_key=key "\n"
    }
    if (I<=0) { if (is_cb) { if (cur_e!="") { flush_interval(cur_s,cur_e,cur_cdekey,cur_day,cur_keys); cur_s=""; cur_e=""; cur_keys="" }; if (sess_s!="") { sess_keys=sess_keys event_key; close_session() } else persist_keys(event_key); current_cdekey=""; cur_cdekey=""; cur_keys="" }; next }
    s=t-I/1000; e=t
    # Screen-lock notifications are primary; the same idle-gap guard is
    # applied here in case the powerd event was missed.
    close_idle_session(s)
    if (sess_s!="" && event_cdekey!="" && event_cdekey!=sess_cdekey) {
        if (cur_e!="") {
            flush_interval(cur_s,cur_e,cur_cdekey,cur_day,cur_keys)
            cur_s=""; cur_e=""; cur_cdekey=""; cur_day=""; cur_keys=""
        }
        close_session()
    }
    if (cur_e!="" && s<=cur_e+0.5) { if (e>cur_e) cur_e=e; if (event_cdekey!="") cur_cdekey=event_cdekey; cur_day=event_day; cur_keys=cur_keys event_key }
    else { if (cur_e!="") { flush_interval(cur_s,cur_e,cur_cdekey,cur_day,cur_keys); cur_keys="" }; cur_s=s; cur_e=e; cur_cdekey=event_cdekey; cur_day=event_day; cur_keys=event_key }
    # Checkpoint the current logical session every five minutes without ending it.
    if (cur_e!="" && cur_e-cur_s>=300 && cur_cdekey!="") {
        flush_interval(cur_s,cur_e,cur_cdekey,cur_day,cur_keys)
        cur_s=""; cur_e=""; cur_cdekey=""; cur_day=""; cur_keys=""
        checkpoint_session()
    }
    if (is_cb) { if (cur_e!="") { flush_interval(cur_s,cur_e,cur_cdekey,cur_day,cur_keys); cur_s=""; cur_e=""; cur_keys="" }; close_session(); current_cdekey=""; cur_cdekey="" }
    if (fatal_append) exit 1
}
END {
    if (fatal_append) exit 1
    if (cur_e!="") flush_interval(cur_s,cur_e,cur_cdekey,cur_day,cur_keys)
    close_session()
    if (fatal_append || append_failures>0) exit 1
    if (watermark_epoch>0) {
        print int(watermark_epoch) > watermark_file
        close(watermark_file)
    }
}
AWK_EOF
)

LOCK_FILE="$OUT/etc/collector.lock"
IFS=' ' read -r SELF_PID _ < /proc/self/stat || exit 1
LOCK_OWNER_FILE="$OUT/etc/collector.lock.pid"
collector_process_exists() {
    if [ -s "$LOCK_OWNER_FILE" ]; then
        active_pid=$(sed -n '1p' "$LOCK_OWNER_FILE" 2>/dev/null)
    elif [ -s "$OUT/etc/collector.pid" ]; then
        # Backward compatibility with a collector started by an older release.
        active_pid=$(sed -n '1p' "$OUT/etc/collector.pid" 2>/dev/null)
    else
        return 1
    fi
    case "$active_pid" in *[!0-9]*|'') return 1 ;; esac
    [ "$active_pid" != "$SELF_PID" ] || return 1
    kill -0 "$active_pid" 2>/dev/null || return 1
    [ -r "/proc/$active_pid/cmdline" ] || return 1
    active_cmdline=$(tr '\000' ' ' < "/proc/$active_pid/cmdline" 2>/dev/null) || return 1
    case "$active_cmdline" in *krg_collector.sh*) ;; *) return 1 ;; esac
    for fd_path in "/proc/$active_pid"/fd/*; do
        target=$(readlink "$fd_path" 2>/dev/null) || continue
        [ "$target" = "$LOCK_FILE" ] && return 0
    done
    return 1
}
signal_orphaned_lock_holders() {
    signal="$1"
    for proc_dir in /proc/[0-9]*; do
        proc_pid=$(basename "$proc_dir")
        [ "$proc_pid" = "$SELF_PID" ] && continue
        for fd_path in "$proc_dir"/fd/*; do
            target=$(readlink "$fd_path" 2>/dev/null) || continue
            if [ "$target" = "$LOCK_FILE" ]; then
                kill "-$signal" "$proc_pid" 2>/dev/null || true
                break
            fi
        done
    done
}
exec 9>"$LOCK_FILE" || exit 1
if ! flock -n 9; then
    attempt=0
    while [ "$attempt" -lt 5 ] && ! collector_process_exists; do
        (exec 9>&-; sleep 0.1)
        attempt=$((attempt + 1))
    done
    if collector_process_exists; then
        trace_shell "event=lock status=busy"
        exit 0
    fi

    trace_shell "event=lock status=stale_children_recovery"
    signal_orphaned_lock_holders TERM
    attempt=0
    while ! flock -n 9 && [ "$attempt" -lt 20 ]; do
        (exec 9>&-; sleep 0.1)
        attempt=$((attempt + 1))
    done
    if ! flock -n 9; then
        signal_orphaned_lock_holders KILL
        if ! flock -n 9; then
            trace_shell "event=lock status=recovery_failed"
            exit 1
        fi
    fi
    trace_shell "event=lock status=stale_children_recovered"
fi
printf '%s\n' "$SELF_PID" > "$LOCK_OWNER_FILE" || exit 1
trace_shell "event=lock status=acquired"
if [ ! -s "$GENERATION_FILE" ]; then
    printf '%s-%s\n' "$(date +%s)" "$$" > "$GENERATION_FILE" || exit 1
fi
GENERATION=$(sed -n '1p' "$GENERATION_FILE")
[ -n "$GENERATION" ] || exit 1
JOURNAL="$OUT/etc/collector_pending_events"
run_awk() {
    journal_enabled="$1"
    shift
    exec 3>&-
    awk -v OUT="$OUT" -v DB_PATH="$DB_PATH" -v APPENDER="$APPENDER" -v TIME_CONVERTER="$TIME_CONVERTER" -v generation="$GENERATION" -v GENERATION_FILE="$GENERATION_FILE" -v GENERATION_LOCK="$GENERATION_LOCK" -v state_file="$OUT/etc/collector_last_event" -v journal_file="$JOURNAL" -v journal_enabled="$journal_enabled" -v watermark_file="$WATERMARK_FILE" -v history_file="$LOG" -v trace_file="$TRACE_FILE" "$AWK_PROG" "$@"
}
if [ "${1:-}" = "replay" ]; then
    if [ -s "$JOURNAL" ]; then
        if (exec 9>&-; run_awk 0 "$JOURNAL"); then : > "$JOURNAL"; fi
    fi
    if (exec 9>&-; run_awk 1 "$2"); then : > "$JOURNAL"; exit 0; else exit 1; fi
fi
EVENT_FIFO="$OUT/etc/collector.events"
rm -f "$EVENT_FIFO"
mkfifo "$EVENT_FIFO" || { trace_shell "event=fifo status=create_failed"; exit 1; }
trace_shell "event=fifo status=created"
TAIL_JOB=""; AWK_JOB=""; GOING_JOB=""; OUT_JOB=""
METRIC_TAIL_JOBS=""
WATCHED_METRIC_LOGS="
"
start_metric_log_watchers() {
    mode="$1"
    for file in "$OUT"/log/metrics_reader_*; do
        [ -f "$file" ] || continue
        case "$WATCHED_METRIC_LOGS" in
            *"$file
"*) continue ;;
        esac
        if [ "$mode" = "startup" ]; then
            (exec 9>&-; tail -q -F -n 0 "$file" 2>/dev/null >&3) &
        else
            # A month file can contain events before the watcher discovers it.
            (exec 9>&-; tail -q -F -n +1 "$file" 2>/dev/null >&3) &
        fi
        METRIC_TAIL_JOBS="$METRIC_TAIL_JOBS $!"
        WATCHED_METRIC_LOGS="$WATCHED_METRIC_LOGS$file
"
    done
}
cleanup() {
    trap - EXIT TERM INT
    [ -n "$TAIL_JOB" ] && kill "$TAIL_JOB" 2>/dev/null || true
    for watcher_pid in $METRIC_TAIL_JOBS; do
        kill "$watcher_pid" 2>/dev/null || true
    done
    [ -n "$GOING_JOB" ] && kill "$GOING_JOB" 2>/dev/null || true
    [ -n "$OUT_JOB" ] && kill "$OUT_JOB" 2>/dev/null || true
    exec 3>&-
    [ -n "$TAIL_JOB" ] && wait "$TAIL_JOB" 2>/dev/null || true
    for watcher_pid in $METRIC_TAIL_JOBS; do
        wait "$watcher_pid" 2>/dev/null || true
    done
    [ -n "$GOING_JOB" ] && wait "$GOING_JOB" 2>/dev/null || true
    [ -n "$OUT_JOB" ] && wait "$OUT_JOB" 2>/dev/null || true
    [ -n "$AWK_JOB" ] && wait "$AWK_JOB" 2>/dev/null || true
    rm -f "$EVENT_FIFO" "$OUT/etc/collector.pid" "$LOCK_OWNER_FILE"
    if [ "$(cat "$SIGNATURE_FILE" 2>/dev/null)" = "$COLLECTOR_SIGNATURE" ]; then
        rm -f "$SIGNATURE_FILE"
    fi
}
trap 'exit 0' TERM INT
trap cleanup EXIT
printf '%s\n' "$COLLECTOR_SIGNATURE" > "$SIGNATURE_FILE" || exit 1
echo "$$" > "$OUT/etc/collector.pid"
renice 5 "$$" >/dev/null 2>&1 || true
exec 3<>"$EVENT_FIFO"
(exec 9>&-; tail -q -F -n 0 "$LOG" 2>/dev/null >&3) & TAIL_JOB=$!
trace_shell "event=system_log_tail status=started pid=$TAIL_JOB path=$LOG"
start_metric_log_watchers startup
trace_shell "event=collector_ready status=running pid=$$"

powerd_watch() {
    exec 9>&-
    event="$1"
    watch_pid=""
    stop_powerd_watch() {
        trap - TERM INT
        if [ -n "$watch_pid" ]; then
            kill "$watch_pid" 2>/dev/null || true
            wait "$watch_pid" 2>/dev/null || true
        fi
        exit 0
    }
    trap stop_powerd_watch TERM INT
    while :; do
        lipc-wait-event -m com.lab126.powerd "$event" >/dev/null 2>&1 &
        watch_pid=$!
        if wait "$watch_pid"; then
            watch_pid=""
            printf 'BOOKTRAIL_POWERD %s %s\n' "$event" "$(date +%s)" >&3
        else
            watch_pid=""
            sleep 5 &
            watch_pid=$!
            wait "$watch_pid" 2>/dev/null || true
            watch_pid=""
        fi
    done
}
if command -v lipc-wait-event >/dev/null 2>&1; then
    powerd_watch goingToScreenSaver 2>/dev/null & GOING_JOB=$!
    powerd_watch outOfScreenSaver 2>/dev/null & OUT_JOB=$!
fi

# Keep the collector alive if a transient SQLite error makes the AWK processor
# stop. Replay the durable journal first, then rescan monthly logs with event-key
# deduplication before returning to the live FIFO.
while :; do
    if [ -s "$JOURNAL" ]; then
        if (exec 9>&-; run_awk 0 "$JOURNAL"); then
            : > "$JOURNAL"
        else
            echo "collector journal replay failed; retrying" >> "$OUT/log/collector_errors.log"
            (exec 9>&-; sleep 1)
            continue
        fi
    fi

    set --
    if [ -s "$WATERMARK_FILE" ]; then
        set -- "$LOG"
    fi
    for file in "$OUT"/log/metrics_reader_*; do
        [ -f "$file" ] || continue
        set -- "$@" "$file"
    done
    set -- "$@" "$EVENT_FIFO"
    (exec 9>&-; run_awk 1 "$@") & AWK_JOB=$!

    while kill -0 "$AWK_JOB" 2>/dev/null; do
        start_metric_log_watchers new
        (exec 9>&-; sleep 1)
    done
    if wait "$AWK_JOB" 2>/dev/null; then
        : > "$JOURNAL"
        echo "collector processor exited; restarting live reader" >> "$OUT/log/collector_errors.log"
    else
        echo "collector processor stopped after an append error; pending events retained for replay" >> "$OUT/log/collector_errors.log"
    fi
    AWK_JOB=""
    (exec 9>&-; sleep 1)
done

