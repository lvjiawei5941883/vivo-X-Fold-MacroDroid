#!/system/bin/sh
# ============================================================
# 外接屏「镜像到显示屏」确认弹窗 —— 自动点掉（v3.2）
#
# 触发方式：KSU 开机脚本 /data/adb/service.d/hdmi_autoconfirm.sh
#
# v3 变更（省电、不阻碍息屏）：
#   1. 不再周期性亮屏 + dump。常态下只每 3 秒读一次 sysfs（零开销、不点亮屏幕）。
#   2. 仅在两种时机进入「检测窗口」：
#        a) 脚本启动（开机）后一次，覆盖开机时外接屏已插着、弹窗已弹出的情况；
#        b) 检测到 HDMI/DP 热插拔状态变化。
#   3. 检测窗口内每 2 秒 dump 一次；只在真正命中弹窗节点时才点亮屏幕再点击。
#      命中 enable_display 立即点击并结束窗口。
#   4. v3.2：通道状态匹配收紧为 *"=connected;"*（分号必须引号包住，否则 mksh 报语法错），
#      修掉裸 *connected* 会命中 disconnected 子串、导致拔线也开窗空跑的问题。
#
# 识别：只看 com.android.systemui:id/enable_display 节点，动态取 bounds 中心点击。
# 安全：没命中节点绝不点击；无弹窗不亮屏。
# ============================================================

export PATH=/system/bin:/system/xbin:/vendor/bin:/debug_ramdisk
export ANDROID_ROOT=/system
export ANDROID_DATA=/data
export ANDROID_STORAGE=/storage
# uiautomator dump 依赖 ART/apex 环境变量，缺这三个会静默失败（exit 0 但不产出 XML）
export ANDROID_ART_ROOT=/apex/com.android.art
export ANDROID_I18N_ROOT=/apex/com.android.i18n
export ANDROID_TZDATA_ROOT=/apex/com.android.tzdata
export HOME=/data/local/tmp
SCRIPT_VER=v3.2

LOG=/data/local/tmp/hdmi_autoconfirm.log
XML=/data/local/tmp/hdmi_ui.xml
RID=com.android.systemui:id/enable_display
WIN_TRIES=15      # 窗口检测轮数
WIN_GAP=2         # 窗口内每轮间隔（秒）
POLL=3            # 常态轮询间隔（秒），只读 sysfs

log() { echo "$(date '+%m-%d %H:%M:%S') $*" >> "$LOG"; }

# 日志超过 200KB 截断
if [ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 204800 ]; then
    tail -n 500 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
fi

# 外接显示通道签名（HDMI / DP 都兼容），状态变化即热插拔
hdmi_sig() {
    S=""
    for F in /sys/class/drm/card0-DP-*/status /sys/class/drm/card0-HDMI-*/status; do
        [ -f "$F" ] || continue
        D=$(basename "$(dirname "$F")")
        S="$S$D=$(cat "$F" 2>/dev/null);"
    done
    echo "$S"
}

# 屏幕是否亮着
screen_on() {
    dumpsys power 2>/dev/null | grep -q 'mWakefulness=Awake'
}

# 返回 0=命中并点击 1=无弹窗/不可点 2=dump失败
try_confirm() {
    rm -f "$XML"
    MSG=$(uiautomator dump "$XML" 2>&1)
    if [ -s "$XML" ]; then
        NODE=$(grep -o "<node[^>]*$RID[^>]*>" "$XML" 2>/dev/null | head -n 1)
        if [ -n "$NODE" ]; then
            B=$(echo "$NODE" | sed -n 's/.*bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]".*/\1 \2 \3 \4/p')
            if [ -n "$B" ]; then
                set -- $B
                if [ "$3" -gt "$1" ] && [ "$4" -gt "$2" ]; then
                    CX=$(( ($1 + $3) / 2 ))
                    CY=$(( ($2 + $4) / 2 ))
                    log "hit enable_display bounds=[$1,$2][$3,$4] -> tap $CX,$CY"
                    if ! screen_on; then
                        input keyevent 224 >/dev/null 2>&1
                        sleep 1
                    fi
                    input tap "$CX" "$CY"
                    return 0
                fi
            fi
            log "node found but unusable bounds: $B"
            return 1
        fi
        log "no popup"
        return 1
    fi
    log "dump failed: ${MSG:-no output}"
    return 2
}

# 检测窗口：仅在此窗口内可能点亮屏幕
window() {
    WHY="$1"
    log "window start ($WHY) sig=[$(hdmi_sig)]"
    N=0
    MISS=0
    while [ $N -lt $WIN_TRIES ]; do
        try_confirm
        RC=$?
        if [ $RC -eq 0 ]; then
            log "window end ($WHY) hit=1"
            return 0
        fi
        # 屏幕本来就灭，且一直没看到弹窗 —— 不点亮，直接放弃本次窗口
        if ! screen_on; then
            MISS=$((MISS + 1))
            if [ $MISS -ge 3 ]; then
                log "window end ($WHY) hit=0 (screen off, abort)"
                return 1
            fi
        fi
        N=$((N + 1))
        sleep "$WIN_GAP"
    done
    log "window end ($WHY) hit=0"
    return 1
}

# 等系统启动完成（最多 10 分钟）
i=0
while [ "$(getprop sys.boot_completed)" != "1" ]; do
    sleep 2
    i=$((i + 1))
    [ $i -gt 300 ] && break
done
sleep 10
log "=== start ($SCRIPT_VER, boot_completed=$(getprop sys.boot_completed), sig=[$(hdmi_sig)]) ==="

# 开机首次窗口：仅当外接显示通道已 connected 时做（没插屏就不折腾）
# 注意：必须匹配 *"=connected;"* —— 裸 *connected* 会命中 "disconnected" 里的子串，导致拔线也开窗口
case "$(hdmi_sig)" in
    *"=connected;"*) window "boot" ;;
    *) log "boot skip window: hdmi not connected" ;;
esac

LAST=$(hdmi_sig)
while true; do
    sleep "$POLL"
    CUR=$(hdmi_sig)
    if [ "$CUR" != "$LAST" ]; then
        log "hdmi change: [$LAST] -> [$CUR]"
        LAST="$CUR"
        # 同样只认 "=connected;"，拔线（disconnected）不再开窗空跑
        case "$CUR" in
            *"=connected;"*) window "hotplug" ;;
        esac
        LAST=$(hdmi_sig)
    fi
done
