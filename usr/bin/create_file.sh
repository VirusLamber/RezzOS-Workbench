#!/bin/bash
mkdir -p "$HOME/Desktop"
FILENAME=$(zenity --entry --title="Create file" --text="Enter file name:" --width=300)
if [ -n "$FILENAME" ]; then
    touch "$HOME/Desktop/$FILENAME"
fi
