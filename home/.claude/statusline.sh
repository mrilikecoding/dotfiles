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

# model
if [ -n "$model" ]; then
  printf "\033[38;5;139m%s\033[0m" "$model"
fi

# 5-hour session limit: yellow at 70%, red at 90%, then reset time
if [ -n "$h5" ]; then
  h5=$(printf "%.0f" "$h5")
  col=109
  [ "$h5" -ge 70 ] && col=214
  [ "$h5" -ge 90 ] && col=167
  printf "\033[38;5;%sm  5h %s%%\033[0m" "$col" "$h5"
  if [ -n "$h5r" ]; then
    printf "\033[38;5;245m ↻%s\033[0m" "$(date -r "$h5r" +%R)"
  fi
fi

# weekly limit, context window
if [ -n "$d7" ]; then printf "\033[38;5;109m · 7d %.0f%%\033[0m" "$d7"; fi
if [ -n "$ctx" ]; then printf "\033[38;5;109m · ctx %.0f%%\033[0m" "$ctx"; fi
