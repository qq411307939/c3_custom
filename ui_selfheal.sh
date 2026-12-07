#!/bin/bash
# UI 启动自愈 watchdog
# 用途：openpilot 开机时偶发卡在逗号画面（UI 进程活着但渲染未启动、心跳正常）
#       manager 自带 watchdog 无法检测此状态，本脚本检测"启动后 CPU 极低"判定卡住，
#       自动 kill UI 让 manager 重启，免去重启整机。
# 由 launch_chffrplus.sh 在 manager 启动前后台拉起。
LOGF=/data/ui_selfheal.log

log() {
  echo "[ui_selfheal] $(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOGF"
}

# ps time= (MM:SS 或 HH:MM:SS) 转秒
to_sec() {
  local t="$1"
  echo "$t" | awk -F: '{ if (NF==2) print ($1*60)+$2; else if (NF==3) print ($1*3600)+($2*60)+$3; else print 0 }'
}

log "start"

# 最多 3 轮自愈检查
for round in 1 2 3; do
  # 等待 UI 进程出现（最多 60 秒）
  UI_PID=""
  for i in $(seq 1 60); do
    UI_PID=$(pgrep -x ui 2>/dev/null | head -1)
    if [ -n "$UI_PID" ]; then
      break
    fi
    sleep 1
  done

  if [ -z "$UI_PID" ]; then
    log "round $round: no ui process within 60s, wait 30s"
    sleep 30
    continue
  fi

  # 记录 CPU 基线
  BASE_CPU=$(to_sec "$(ps -o time= -p "$UI_PID" 2>/dev/null | tr -d ' ')")

  # 观察窗口 90 秒（给正常 UI 完成初始化+渲染的时间）
  sleep 90

  # 进程是否还活着（可能被其他机制重启/退出）
  if ! kill -0 "$UI_PID" 2>/dev/null; then
    log "round $round: ui pid $UI_PID gone (manager restarted it), continue"
    continue
  fi

  NOW_CPU=$(to_sec "$(ps -o time= -p "$UI_PID" 2>/dev/null | tr -d ' ')")
  DELTA=$((NOW_CPU - BASE_CPU))

  if [ "$DELTA" -lt 2 ]; then
    log "round $round: ui pid=$UI_PID cpu_gain=${DELTA}s in 90s -> FROZEN, kill to restart"
    kill -9 "$UI_PID" 2>/dev/null
    # 等 manager 自动重启 UI
    sleep 20
  else
    log "round $round: ui ok (cpu_gain=${DELTA}s in 90s), no action needed"
    break
  fi
done

log "exit (rounds done or healthy)"
