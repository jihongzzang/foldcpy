#ifndef SC_FOLD_CONTROL_H
#define SC_FOLD_CONTROL_H

#include "common.h"

#include <stdbool.h>
#include <stdint.h>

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
// Commands are case-sensitive. Leading and trailing whitespace is ignored.
// An invalid command is ignored with a warning on stderr (there is no error
// event), and does not change the state:
//  - an unknown command or an unknown device id;
//  - a custom size out of range: the width and the height must be in
//    [100, 8000] pixels and the density in [72, 1000] dpi;
//  - a line longer than 1023 bytes (the whole line is discarded).
//
// Events are written to stdout, one per line, prefixed by "FOLDCPY ":
//
//     FOLDCPY ready
//     FOLDCPY state id=<id> cover=<0|1> width=<w> height=<h> dpi=<dpi>
//     FOLDCPY frame <w>x<h>
//     FOLDCPY screenshot <ok|error> <path>
//     FOLDCPY app-started <package>
//     FOLDCPY app-not-found <name>
//     FOLDCPY app-failed <package>
//
// "ready" is written once, when the window is shown (the first video frame is
// about to be displayed). It is immediately followed by a "state" event and a
// "frame" event describing the initial screen.
//
// "state" is written each time a screen is requested (even if it is the same
// as the current one). It describes the display requested from the device:
// the virtual display always has exactly this size and density. The id is
// "custom" for a screen set by the "size" command.
//
// With --fold-physical, there is no virtual display: the requested size and
// density are applied as overrides of the default display of the device (like
// "wm size" and "wm density"), and this display is mirrored. The commands and
// events are the same, with these differences:
//  - the overrides apply to the panel which is active on the device when the
//    screen is requested. "fold"/"unfold" only select the cover or the main
//    screen of the preset: they never fold the device. On a real foldable
//    device, folding or unfolding it physically switches to the other panel,
//    which keeps its own override (none, unless one was requested while it
//    was active), and no event reports it (only a "frame" event, if the
//    video size changes);
//  - the device may adjust the requested size (WindowManager limits each
//    dimension to [200, 2 x the native size of the panel]): the "state" event
//    still reports the requested values, compare with the "frame" event;
//  - the original size and density of each panel are restored when the
//    program exits, even if it is killed or the device is disconnected (by
//    the scrcpy clean up process on the device). If a panel is not active at
//    that time (the device has been folded or unfolded), it is restored as
//    soon as it becomes active again.
//
// "frame" is written once after "ready", then each time the size of the
// received video changes. It is the size of the video in pixels, which is
// also the size of the screenshots. It is normally equal to the state size
// (swapped if the app rotates the display), but:
//  - it may be 1 pixel smaller in a dimension, because the video size is
//    aligned to the requirement of the encoder (typically 2 pixels);
//  - it is smaller (same aspect ratio) when the video encoder of the device
//    cannot encode the screen at its full size. In that case, only the video
//    is scaled down: the display size and density on the device (so the
//    layout of the app) are still exactly those of the "state" event. This is
//    decided per screen: the other screens are not impacted.
// After a "state" event, a "frame" event follows only if the video size
// actually changes (so not when only the density changes, or when the same
// screen is requested again). It typically takes about 700ms. The frames
// displayed just after the size change may still show the previous layout
// stretched to the new size, and transient decorations (like scroll bars) may
// fade out up to 2-3 seconds later: there is no event to report that the
// content is settled, so wait a fixed delay before taking a screenshot.
//
// The "app-*" events report the result of --start-app. They are written
// asynchronously (possibly before "ready"):
//  - "app-started": the app has been found and its start has been requested;
//  - "app-not-found": no app matches the requested package (or name, as
//    given to --start-app without its '+' or '?' prefix);
//  - "app-failed": the app is installed but could not be started (for example
//    it has no launcher activity).
//
// The program quits when stdin is closed.
bool
sc_fold_control_start(struct sc_screen *screen);

// Report the result of a START_APP request (see enum sc_start_app_status)
//
// Do nothing if fold control is not started. May be called from any thread.
void
sc_fold_control_report_start_app(uint8_t status, const char *name);

#endif
