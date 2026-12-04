package com.genymobile.scrcpy.fold;

import com.genymobile.scrcpy.display.DisplayInfo;
import com.genymobile.scrcpy.util.Ln;
import com.genymobile.scrcpy.wrappers.FoldWindowManager;
import com.genymobile.scrcpy.wrappers.ServiceManager;

import android.os.SystemClock;
import android.system.Os;

/**
 * foldcpy: restore the display overrides of a --fold-physical session, from the clean up process.
 * <p>
 * Only the overrides of the server which started this clean up process are restored (so that the clean up of another scrcpy session does not
 * restore the overrides of a session still running).
 * <p>
 * The overrides are stored per physical panel, and only the active panel can be changed. If the device has been folded (or unfolded) in the
 * meantime, the clean up process waits for the other panel to become active again, until a new session takes over the overrides to restore.
 */
public final class FoldPhysicalCleanUp {

    private static final int DISPLAY_ID = 0;
    private static final long POLL_INTERVAL_MS = 1000;

    private final int serverPid;

    private FoldPhysicalCleanUp(int serverPid) {
        this.serverPid = serverPid;
    }

    /**
     * Must be called on start, while the server (the parent process) is still alive.
     */
    public static FoldPhysicalCleanUp prepare() {
        return new FoldPhysicalCleanUp(Os.getppid());
    }

    /**
     * Restore the overrides recorded by the server, if any. May block until all the panels have been restored.
     */
    public void restore() {
        boolean waiting = false;
        while (true) {
            FoldPhysicalState state = FoldPhysicalDisplay.load();
            if (state == null || state.getOwner() != serverPid) {
                if (waiting) {
                    Ln.i("Fold physical display: the overrides to restore have been taken over by another session");
                }
                return;
            }

            DisplayInfo displayInfo = ServiceManager.getDisplayManager().getDisplayInfo(DISPLAY_ID);
            String uniqueId = displayInfo != null ? displayInfo.getUniqueId() : null;
            FoldPhysicalState.Panel panel = state.find(uniqueId);
            if (panel != null) {
                restorePanel(panel);
                state.remove(panel);
                if (state.isEmpty()) {
                    FoldPhysicalDisplay.delete();
                    return;
                }
                try {
                    FoldPhysicalDisplay.save(state);
                } catch (Exception e) {
                    Ln.e("Fold physical display: could not save the overrides to restore", e);
                    return;
                }
            }

            if (!waiting) {
                Ln.i("Fold physical display: waiting for the other panel to restore its display: " + state.getPanels());
                waiting = true;
            }
            SystemClock.sleep(POLL_INTERVAL_MS);
        }
    }

    private static void restorePanel(FoldPhysicalState.Panel panel) {
        Ln.i("Fold physical display: restoring " + panel);
        FoldWindowManager wm = FoldWindowManager.create();
        try {
            if (panel.hasSizeOverride()) {
                wm.setForcedDisplaySize(DISPLAY_ID, panel.getWidth(), panel.getHeight());
            } else {
                wm.clearForcedDisplaySize(DISPLAY_ID);
            }
        } catch (ReflectiveOperationException e) {
            Ln.e("Fold physical display: could not restore the display size", e);
        }
        try {
            if (panel.hasDensityOverride()) {
                wm.setForcedDisplayDensity(DISPLAY_ID, panel.getDensity());
            } else {
                wm.clearForcedDisplayDensity(DISPLAY_ID);
            }
        } catch (ReflectiveOperationException e) {
            Ln.e("Fold physical display: could not restore the display density", e);
        }
    }
}
