#!/usr/bin/env bash
# Claude Code status line. Wired up in ~/.claude/settings.json (statusLine).
# Claude Code pipes a JSON blob on stdin; each line printed is a status row.
# Fields seen in 2.1.341: model, workspace, cost, context_window, rate_limits,
# effort, prompt_cache, session_name. Not a documented schema; may change.
#
# Colors are 256-color codes: \033[38;5;<n>m.

input=$(cat)
field() { echo "$input" | jq -r "$1 // empty"; }

cwd=$(field '.workspace.current_dir // .cwd')
user=$(whoami)
model=$(field '.model.display_name')
h5=$(field '.rate_limits.five_hour.used_percentage')
h5r=$(field '.rate_limits.five_hour.resets_at')
d7=$(field '.rate_limits.seven_day.used_percentage')
ctx=$(field '.context_window.used_percentage')
effort=$(field '.effort.level')
fast=$(field '.fast_mode')
cache_warm=$(echo "$input" | jq -r '.prompt_cache.warm')   # not field(): jq's // drops false
cache_exp=$(field '.prompt_cache.expires_at')
now=$(date +%s)

# Usage snapshot for anything that can't see this JSON (hooks, a titrate skill).
# Limits are per account, so every session overwrites the same file. ts shows staleness.
if [ -n "$h5" ]; then
  snap="$HOME/.claude/usage.json"
  sid=$(field '.session_id')
  json=$(echo "$input" | jq -c --argjson ts "$now" '{
    ts: $ts,
    five_hour: .rate_limits.five_hour,
    five_hour_elapsed_pct: (if .rate_limits.five_hour.resets_at then (($ts - (.rate_limits.five_hour.resets_at - 18000)) * 100 / 18000 | floor) else null end),
    seven_day: .rate_limits.seven_day,
    model: .model.id, effort: .effort.level, fast: .fast_mode,
    session: .session_name, session_id: .session_id
  }' 2>/dev/null)
  if [ -n "$json" ]; then
    # $$ keeps concurrent sessions from sharing a tmp file.
    echo "$json" > "$snap.$$.tmp" && mv "$snap.$$.tmp" "$snap"
    # One file per session too: an idle session that redraws writes the limits it cached hours ago, so
    # nrg-titrate reads them all and takes the highest used % per window (used % only rises in a window).
    case "$sid" in
      ''|*[!A-Za-z0-9_-]*) ;;  # no id, or one that is not a plain file name
      *)
        mkdir -p "$HOME/.claude/usage"
        per="$HOME/.claude/usage/$sid.json"
        echo "$json" > "$per.tmp" && mv "$per.tmp" "$per"
        # Files older than any window are dead weight; clear them now and then (titrate skips them anyway).
        [ $((now % 100)) -eq 0 ] && find "$HOME/.claude/usage" -name '*.json' -mtime +8 -delete 2>/dev/null
        ;;
    esac
  fi
fi

dir="${cwd/#$HOME/\~}"   # \~ so bash doesn't expand it back to $HOME
if [ ${#dir} -gt 50 ]; then dir="…${dir: -47}"; fi

branch=$(cd "$cwd" 2>/dev/null && git branch --show-current 2>/dev/null)
status=""
if [ -n "$branch" ] && cd "$cwd" 2>/dev/null && [ -n "$(git status --porcelain 2>/dev/null)" ]; then
  status="●"
fi

time=$(date +%R)

# user, dir
printf "\033[38;5;166m \033[0m\033[38;5;166m %s \033[0m\033[38;5;172m %s \033[0m" "$user" "$dir"

# git branch, ● when dirty
if [ -n "$branch" ]; then
  printf "\033[38;5;72m  %s %s\033[0m" "$branch" "$status"
fi

# clock, then line 2: model and usage
printf "\033[38;5;223m  %s \033[0m\n" "$time"

# model, effort, ⚡ when fast mode is on
if [ -n "$model" ]; then
  printf "\033[38;5;139m%s\033[0m" "$model"
fi
if [ -n "$effort" ]; then printf "\033[38;5;139m · %s\033[0m" "$effort"; fi
if [ "$fast" = "true" ]; then printf "\033[38;5;214m ⚡\033[0m"; fi

# 5-hour session limit: yellow at 70%, red at 90%, then reset time
if [ -n "$h5" ]; then
  h5=$(printf "%.0f" "$h5")
  col=109
  [ "$h5" -ge 70 ] && col=214
  [ "$h5" -ge 90 ] && col=167
  printf "\033[38;5;%sm  5h %s%%\033[0m" "$col" "$h5"
  # pace: ▲ = using the limit faster than the window is passing, ▼ = slower
  if [ -n "$h5r" ]; then
    elapsed=$(( (now - (h5r - 18000)) * 100 / 18000 ))
    if [ "$h5" -gt "$elapsed" ]; then
      printf "\033[38;5;214m▲\033[0m"
    else
      printf "\033[38;5;72m▼\033[0m"
    fi
  fi
  if [ -n "$h5r" ]; then
    printf "\033[38;5;245m ↻%s\033[0m" "$(date -r "$h5r" +%R)"
  fi
fi

# weekly limit, context window
if [ -n "$d7" ]; then printf "\033[38;5;109m · 7d %.0f%%\033[0m" "$d7"; fi
if [ -n "$ctx" ]; then printf "\033[38;5;109m · ctx %.0f%%\033[0m" "$ctx"; fi

# prompt cache: minutes until it goes cold (yellow under 10m)
if [ "$cache_warm" = "true" ] && [ -n "$cache_exp" ]; then
  mins=$(( (cache_exp - now) / 60 ))
  if [ "$mins" -gt 0 ]; then
    col=109; [ "$mins" -lt 10 ] && col=214
    printf "\033[38;5;%sm · cache %sm\033[0m" "$col" "$mins"
  else
    printf "\033[38;5;245m · cache cold\033[0m"
  fi
elif [ "$cache_warm" = "false" ]; then
  printf "\033[38;5;245m · cache cold\033[0m"
fi
