#!/bin/zsh
# run.sh with DEVICE -> chrome (Chrome is at /Applications/Google Chrome.app on the remote).
# Usage: run-web.sh [--bench] <folder> <command... DEVICE ...>
exec ${0:A:h}/run.sh "${@/#%DEVICE/chrome}"
