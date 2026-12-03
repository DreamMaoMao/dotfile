#!/bin/bash

# grim -g "$(slurp -b '#2E2A1E55' -c '#fb751bff')" -t ppm - | satty -f -

# grim -g "$(waysip -d -w 3 -s '#fb751bff' -b '#2E2A1E55')" -t ppm - | satty -f -
  grim -f -b "#00000050" -C "#C59D3Eff" -w 3 -t ppm - | satty -f -
