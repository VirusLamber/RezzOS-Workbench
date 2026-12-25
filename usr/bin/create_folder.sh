#!/bin/bash
mkdir -p "$HOME/Desktop"
DIRNAME=$(zenity --entry --title="Create folder" --text="Enter folder name:" --width=300)
if [ -n "$DIRNAME" ]; then
    mkdir -p "$HOME/Desktop/$DIRNAME"
fi
