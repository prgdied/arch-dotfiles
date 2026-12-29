#!/bin/bash

# --- Script requirements ---
# Install fastfetch & foot

if [[ -z "${RUN_FROM_FOOT:-}" ]]; then
  export RUN_FROM_FOOT=1
  exec foot -a foot-fastfetch -T "Terminal" -- zsh -ic "'$0'; exec zsh"
fi

fastfetch
