#!/bin/bash
# Render the TorrentFeed play symbol and feed arcs using ImageMagick.
set -eu
cd "$(dirname "$0")/../Res"
for n in 29 40 76 152; do
    name=Icon-$n
    if [ "$n" = 152 ]; then name=Icon-76@2x; fi
    convert -size 608x608 gradient:'#107e86-#062c49' \
      -fill none -stroke '#60f4cf' -strokewidth 46 \
      -draw 'arc -262,118 490,870 270,360 arc -143,237 371,751 270,360' \
      -fill '#60f4cf' -stroke none \
      -draw 'circle 114,118 137,118 circle 490,494 513,494 circle 114,237 137,237 circle 371,494 394,494' \
      -fill white -draw "path 'M115 365 Q115 340 137 353 L265 426 Q287 439 265 452 L137 525 Q115 538 115 513 Z'" \
      -strip -resize "${n}x${n}" "PNG24:$name.png"
done
