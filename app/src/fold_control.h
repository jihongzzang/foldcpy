#ifndef SC_FOLD_CONTROL_H
#define SC_FOLD_CONTROL_H

#include "common.h"

#include <stdbool.h>

struct sc_screen;

// foldcpy: control the fold state from another process (typically a GUI)
//
// Commands are read from stdin, one per line:
//
//     fold                      switch to the cover screen
//     unfold                    switch to the main screen
//     toggle                    fold/unfold
//     preset <id>               switch to another fold device
//     set <id> <main|cover>     set both the device and the fold state
//     size <w>x<h>/<dpi>        switch to a custom screen
//     screenshot <path>         save the current frame as a PNG file
//     quit                      quit
//
// Events are written to stdout, one per line, prefixed by "FOLDCPY ":
//
//     FOLDCPY ready
//     FOLDCPY state id=<id> cover=<0|1> width=<w> height=<h> dpi=<dpi>
//     FOLDCPY frame <w>x<h>
//     FOLDCPY screenshot <ok|error> <path>
//
// The program quits when stdin is closed.
bool
sc_fold_control_start(struct sc_screen *screen);

#endif
