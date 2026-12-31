#!/usr/bin/env bash
# Cuts the full font files down to the letters the app writes: Latin with its
# accents, punctuation, currency signs, arrows and simple maths. Marathi and
# Hindi are not in these fonts anyway; Flutter fetches those when they appear.
#
#   pip install fonttools
#   bash tool/subset_fonts.sh <folder with the full files>
#
# The names must stay "Family-Weight.ttf": that is how google_fonts finds a
# bundled file instead of downloading one.
set -euo pipefail
from="$1"
to="$(cd "$(dirname "$0")/.." && pwd)/assets/google_fonts"
for font in Manrope-Regular Manrope-Medium Manrope-SemiBold Manrope-Bold Manrope-ExtraBold BricolageGrotesque-ExtraBold; do
  python3 -m fontTools.subset "$from/$font.ttf" --output-file="$to/$font.ttf" \
    --unicodes="U+0020-007E,U+00A0-017F,U+02C6,U+02DA,U+02DC,U+2000-206F,U+20A0-20CF,U+2100-214F,U+2190-21FF,U+2200-22FF,U+25A0-25FF" \
    --layout-features='*' --name-IDs='*' --notdef-outline --glyph-names
done
