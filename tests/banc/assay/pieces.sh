#!/bin/sh
# `mutate-first` of assay.conf: the PIECE files go first in the automatic sabotage (only their crate
# recompiles, ~4 s; the socle redoes every crate). A piece = a `coquille_<name>::` of coquille/src/pieces.rs, outside
# the socle (same list as the old saboter.sh). Output: one pattern `coquille/src/<piece>/*` per piece.
grep -oh 'coquille_[a-z]*::' coquille/src/pieces.rs | sed 's/coquille_//; s/:://' | grep -vx socle | sort -u | sed 's|.*|coquille/src/&/*|'
