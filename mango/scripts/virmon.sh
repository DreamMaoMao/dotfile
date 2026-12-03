#!/bin/bash

# Virtual output name
VIRTUAL_DISPLAY="virmon"

# Function to find the virtual display
find_virtual_display() {
    wlr-randr --json | jq -r --arg name "$VIRTUAL_DISPLAY" '.[] | select(.name == $name) | .name' | head -n 1
}

# Get the virtual display
VIRTUAL_OUTPUT=$(find_virtual_display)

if [ -z "$VIRTUAL_OUTPUT" ]; then
    mmsg dispatch create_virtual_output,"$VIRTUAL_DISPLAY"
    notify-send "Creating virtual monitor"
    sunshine &
    notify-send "Sunshine on"
else
    pkill sunshine
    notify-send "Sunshine off"
    mmsg dispatch destroy_all_virtual_output
    notify-send "Removed virtual monitor"
    wlr-randr --output eDP-1 --pos 0,0 --scale 1
fi

