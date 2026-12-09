#!/usr/bin/env bash
# mkimages.sh [OUTDIR]: rebuild 32K program images and unidasm listings for bzone, bzonea
# and bzonec from $BZ_ROMS/bzone.zip (required). Output is ROM-derived:
# it goes to ext/derived (gitignored) and must not be committed.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
out=${1:-$here/ext/derived}; roms=${BZ_ROMS:?set BZ_ROMS to the folder holding your own bzone.zip}
mkdir -p "$out/zip"; unzip -oq "$roms/bzone.zip" -d "$out/zip"
python3 -I - "$out" <<'PY'
import sys, os
out = sys.argv[1]; z = os.path.join(out, "zip")
common = [(0x5800, "036413-01.h1"), (0x6000, "036412-01.j1"), (0x6800, "036411-01.k1"),
          (0x7000, "036410-01.lm1"), (0x7800, "036409-01.n1"), (0x3000, "036422-01.bc3"), (0x3800, "036421-01.a3")]
sets = {
  "bzone": common + [(0x5000, "036414-02.e1")],
  "bzonea": common + [(0x5000, "bzonea/036414-01.e1")],
  "bzonec": [(0x4800, "bzonec/bz1g4800"), (0x5000, "bzonec/bz1f5000"), (0x5800, "bzonec/bz1e5800"),
             (0x6000, "bzonec/bz1d6000"), (0x6800, "bzonec/bz1c6800"), (0x7000, "bzonec/bz1b7000"),
             (0x7800, "bzonec/bz1a7800"), (0x3000, "036422-01.bc3"), (0x3800, "bzonec/bz3b3800")],
}
for name, files in sets.items():
    m = bytearray(0x8000)
    for off, f in files:
        d = open(os.path.join(z, f), "rb").read(); m[off:off + len(d)] = d
    open(os.path.join(out, name + ".bin"), "wb").write(m)
    lo = 0x4800 if name == "bzonec" else 0x5000
    open(os.path.join(out, name + ".prg"), "wb").write(m[lo:0x8000])
PY
for n in bzone bzonea; do unidasm "$out/$n.prg" -arch m6502 -basepc 5000 > "$out/$n.dis"; done
unidasm "$out/bzonec.prg" -arch m6502 -basepc 4800 > "$out/bzonec.dis"
ls -la "$out"
