#!/usr/bin/env bash
# Generates the seven Armour of God emblems used by the retention message image.
# Run from the project root. Output: screenshots/retention/emblems/<piece>.png
set -euo pipefail
OUT=screenshots/retention/emblems
mkdir -p "$OUT"

STYLE="Entirely polished antique gold, every part gold metal including straps and crest, no other colours, no leather, no red, no hearts. Single engraved gold emblem, centered, front view, polished antique gold metal with fine engraved line detail and soft warm highlights, \
sitting on a perfectly flat deep midnight navy background (#0A102A), no border, no circle, no frame, no text, no letters, \
no people, generous empty margin around the object, consistent studio lighting from upper left, heraldic devotional style, crisp and minimal."

declare -A PIECES=(
  [belt]="a soldier's wide belt laid flat in a gentle curve, a square buckle at its centre engraved with a small simple cross, laurel engraving along the band"
  [breastplate]="an armoured breastplate cuirass with a small simple cross and laurel engraving at the chest"
  [sandals]="a single Roman caliga sandal in gold metal straps, three-quarter view"
  [shield]="a tall rounded shield with a simple cross relief"
  [helmet]="a Roman helmet in side profile with a gold crest ridge and no plume"
  [sword]="an upright straight short sword, point down"
  [prayer]="two hands pressed together in prayer with soft light rays"
)

for piece in ${PIECES_TO_RUN:-belt breastplate sandals shield helmet sword prayer}; do
  rork ai image "${PIECES[$piece]}. $STYLE" --opaque --name "armour_$piece" -o "$OUT/$piece.png" &
done
wait
