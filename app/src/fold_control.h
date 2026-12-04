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
//     touch <down|move|up> <x> <y>
//                               press, move or release the pointer
//     scroll <x> <y> <hscroll> <vscroll>
//                               scroll (like a mouse wheel)
//     key <down|up> <keycode> [<metastate>]
//                               press or release an Android key
//     text <text>               type a UTF-8 text
//     back                      press BACK (or turn the screen on)
//     home                      press HOME
//     quit                      quit
//
// Commands are case-sensitive. Leading and trailing whitespace is ignored
// (except for "text", see below). A line ends with "\n" or "\r\n".
// An invalid command is ignored with a warning on stderr (there is no error
// event), and does not change the state:
//  - an unknown command or an unknown device id;
//  - a custom size out of range: the width and the height must be in
//    [100, 8000] pixels and the density in [72, 1000] dpi;
//  - a line longer than 1023 bytes (the whole line is discarded).
//
// Input commands
// --------------
//
// The input commands inject events into the mirrored display (the virtual
// display, or the main display with --fold-physical). They work with or
// without --fold-embed. They are ignored with a warning if control is disabled
// (--no-control) or before the first video frame.
//
// Coordinates are in pixels of the video frame, as reported by the last
// "frame <w>x<h>" event ((0, 0) is the top-left corner, x < w and y < h). They
// may be decimal numbers (rounded to the nearest pixel). The device maps them
// to the display (the video may be smaller than the display). An event sent
// while the video size is changing (just after a "state" event, before the
// matching "frame" event) may be dropped by the device.
//
//  - "touch": a single pointer, like the left mouse button in scrcpy (the
//    device receives it as a finger). Send "down", then any number of "move",
//    then "up". A "down" outside the frame is ignored; "move" and "up" are
//    clamped to the frame (a drag may leave it). "move" and "up" without a
//    previous "down" are ignored.
//  - "scroll": hscroll and vscroll are decimal numbers with the same scale as
//    an SDL mouse wheel event, as scrcpy forwards it (1 is one wheel notch;
//    positive vscroll scrolls up, like a wheel turned away from the user).
//    Each value is clamped to [-16, 16].
//    The position must be inside the frame.
//  - "key": an Android KeyEvent. keycode is a decimal Android key code
//    (KeyEvent.KEYCODE_*, for example 66 for ENTER, 67 for DEL), metastate a
//    decimal Android meta state (KeyEvent.META_*, default 0). Send "down" then
//    "up".
//  - "text": the text is the rest of the line after "text " (a single space),
//    verbatim, including leading and trailing spaces. It is injected as
//    scrcpy injects text (the device generates key events for each
//    character): ASCII text works, but characters which do not exist on the
//    virtual keyboard map of the device (like Korean) are not injected (the
//    device logs "Could not inject char"). Use "key" for ENTER, DEL, etc.
//  - "back": like scrcpy's right-click (or MOD+b): press BACK, or turn the
//    screen on if it is off.
//  - "home": like scrcpy's MOD+h: press HOME. On a virtual display (without
//    --fold-physical), the device may ignore it: on the Android 17 emulator,
//    an injected HOME does nothing on the virtual display (the same as
//    "adb shell input -d <id> keyevent HOME"), while the home button of the
//    taskbar works (with "touch"). It works with --fold-physical.
//
// Embedded video (--fold-embed=<path>)
// ------------------------------------
//
// With --fold-embed, the window is never shown (and the process does not
// become the foreground app on macOS). Instead, every decoded video frame is
// converted to BGRA and written to a memory-mapped file at <path>. The engine
// creates it (or truncates it) with mode 0600 once connected to the device,
// before "ready", and deletes it on exit (except if the engine is killed with
// SIGKILL or crashes). The reader should open it after "ready".
//
// File layout (integers are little endian):
//
//     offset  size  field
//          0     8  magic "FCPYFRM1"
//          8     4  version = 1
//         12     4  header_size = 64 (the pixels start at this offset)
//         16     4  width (pixels)
//         20     4  height (pixels)
//         24     4  stride (bytes per row, >= width * 4)
//         28     4  format = 1 (BGRA8: bytes B, G, R, A; A is always 255)
//         32     8  seq
//         40    24  reserved (zero)
//         64     -  pixels: height rows of stride bytes
//
// "seq" is a seqlock. It is 0 until the first frame is written. The writer
// sets it to an odd value (seq + 1) before writing the header fields and the
// pixels of a frame, and to the next even value (seq + 2) once the frame is
// complete (with release semantics). To read a frame:
//  1. read seq (acquire); if it is odd, 0 or the last value read, retry later;
//  2. read width, height and stride, and copy the pixels;
//  3. read seq again (after an acquire fence); if it changed, discard the copy
//     (a new frame has been written meanwhile) and retry later.
// Read width, height and stride for each frame: they change when the video
// size changes (like the "frame" event).
//
// The file is always at least 64 + stride * height bytes long. When a frame
// needs more space, the file is grown (ftruncate) before the frame is written;
// it never shrinks while the engine is running. So if 64 + stride * height is
// larger than the mapping of the reader, it must fstat the file and map it
// again (the new size is larger or equal).
//
// Only the last frame matters: if the reader is slower than the device, it
// just misses intermediate frames (the writer never waits). There is no event
// per frame on stdout. "ready" is written as without --fold-embed; at that
// time, seq may still be 0 (the first frame is written a few milliseconds
// later). The "screenshot" command works the same.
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
// about to be displayed; with --fold-embed, when it would be shown). It is
// immediately followed by a "state" event and a "frame" event describing the
// initial screen.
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
