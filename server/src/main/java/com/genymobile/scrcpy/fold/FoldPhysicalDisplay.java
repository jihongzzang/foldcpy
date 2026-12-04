package com.genymobile.scrcpy.fold;

import com.genymobile.scrcpy.Options;
import com.genymobile.scrcpy.display.DisplayInfo;
import com.genymobile.scrcpy.model.ConfigurationException;
import com.genymobile.scrcpy.model.NewDisplay;
import com.genymobile.scrcpy.model.Size;
import com.genymobile.scrcpy.util.Ln;
import com.genymobile.scrcpy.wrappers.FoldWindowManager;
import com.genymobile.scrcpy.wrappers.ServiceManager;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

/**
 * foldcpy: simulate a fold screen on the physical default display of the device (--fold-physical).
 * <p>
 * Instead of creating a virtual display, the size and density of the default display are overridden (like "wm size" and "wm density"), so that
 * the system UI (status bar, navigation bar or taskbar, launcher) is drawn exactly as on a real device.
 * <p>
 * Each request applies to the panel which is active at that time (on a foldable device, the default display switches between the cover and the
 * main panels when the device is folded or unfolded). Before the first override of a panel, its original values are saved to {@link #STATE_FILE},
 * so that they are restored by {@link FoldPhysicalCleanUp} when the server dies (whatever the reason).
 */
public final class FoldPhysicalDisplay {

    private static final int DISPLAY_ID = 0;

    static final File STATE_FILE = new File("/data/local/tmp/foldcpy-physical-restore.txt");

    private static FoldPhysicalDisplay instance;

    private final FoldWindowManager wm = FoldWindowManager.create();
    private final FoldPhysicalState state;

    private FoldPhysicalDisplay(FoldPhysicalState state) {
        this.state = state;
    }

    /**
     * Take ownership of the overrides to restore, then apply the initial screen.
     */
    public static synchronized FoldPhysicalDisplay start(Options options) throws IOException, ConfigurationException {
        if (instance != null) {
            throw new IllegalStateException("Already started");
        }
        if (!options.getCleanup()) {
            // The overrides are restored by the clean up process
            Ln.e("--fold-physical requires the clean up process");
            throw new ConfigurationException("--fold-physical requires the clean up process");
        }
        if (options.getDisplayId() != DISPLAY_ID || options.getNewDisplay() != null) {
            throw new ConfigurationException("--fold-physical only applies to the default display");
        }
        NewDisplay initialScreen = options.getFoldPhysical();

        int pid = android.os.Process.myPid();
        FoldPhysicalState state = load();
        if (state != null) {
            // A previous session could not restore its overrides (yet): keep the original values it recorded, they will be restored at the end of
            // this session. If its clean up process is still waiting for a panel, it will notice the owner change and give up.
            Ln.w("Fold physical display: taking over the overrides to restore from a previous session: " + state.getPanels());
            state.setOwner(pid);
        } else {
            state = new FoldPhysicalState(pid);
        }
        save(state);

        instance = new FoldPhysicalDisplay(state);

        Size size = initialScreen.getSize();
        if (size != null) {
            instance.request(size.getWidth(), size.getHeight(), initialScreen.getDpi());
        }
        return instance;
    }

    /**
     * Return the instance if --fold-physical is enabled, or {@code null}.
     */
    public static synchronized FoldPhysicalDisplay get() {
        return instance;
    }

    /**
     * Override the size and density of the active panel.
     *
     * @param width  the width in the natural orientation of the display
     * @param height the height in the natural orientation of the display
     * @param dpi    the density, or 0 to keep the current density
     */
    public synchronized void request(int width, int height, int dpi) {
        try {
            DisplayInfo displayInfo = ServiceManager.getDisplayManager().getDisplayInfo(DISPLAY_ID);
            String uniqueId = displayInfo != null ? displayInfo.getUniqueId() : null;

            Size base = wm.getBaseDisplaySize(DISPLAY_ID);
            int baseDpi = wm.getBaseDisplayDensity(DISPLAY_ID);

            if (state.find(uniqueId) == null) {
                Size initial = wm.getInitialDisplaySize(DISPLAY_ID);
                int initialDpi = wm.getInitialDisplayDensity(DISPLAY_ID);
                boolean sizeOverridden = !base.equals(initial);
                boolean dpiOverridden = baseDpi != initialDpi;
                FoldPhysicalState.Panel panel = new FoldPhysicalState.Panel(uniqueId, sizeOverridden ? base.getWidth() : 0,
                        sizeOverridden ? base.getHeight() : 0, dpiOverridden ? baseDpi : 0);
                state.add(panel);
                // Never apply an override which could not be recorded
                save(state);
                Ln.i("Fold physical display: original values recorded (" + panel + ")");
            }

            Size requested = new Size(width, height);
            if (!base.equals(requested)) {
                wm.setForcedDisplaySize(DISPLAY_ID, width, height);
            }
            if (dpi != 0 && dpi != baseDpi) {
                wm.setForcedDisplayDensity(DISPLAY_ID, dpi);
            }

            Size applied = wm.getBaseDisplaySize(DISPLAY_ID);
            int appliedDpi = wm.getBaseDisplayDensity(DISPLAY_ID);
            Ln.i("Fold physical display: " + width + "x" + height + "/" + dpi + " (panel " + uniqueId + ")");
            if (!applied.equals(requested) || (dpi != 0 && appliedDpi != dpi)) {
                // WindowManager limits each dimension to [200, 2 * native size]
                Ln.w("Fold physical display: the device applied " + applied.getWidth() + "x" + applied.getHeight() + "/" + appliedDpi
                        + " instead of " + width + "x" + height + "/" + dpi);
            }
        } catch (ReflectiveOperationException | IOException e) {
            Ln.e("Fold physical display: could not override the display", e);
        }
    }

    static FoldPhysicalState load() {
        if (!STATE_FILE.exists()) {
            return null;
        }
        try (InputStream in = new FileInputStream(STATE_FILE)) {
            ByteArrayOutputStream bos = new ByteArrayOutputStream();
            byte[] buffer = new byte[1024];
            int r;
            while ((r = in.read(buffer)) != -1) {
                bos.write(buffer, 0, r);
            }
            return FoldPhysicalState.parse(new String(bos.toByteArray(), StandardCharsets.UTF_8));
        } catch (IOException | IllegalArgumentException e) {
            Ln.e("Fold physical display: could not read " + STATE_FILE, e);
            return null;
        }
    }

    static void save(FoldPhysicalState state) throws IOException {
        // Write atomically, a partial file must never be read
        File tmp = new File(STATE_FILE.getPath() + ".tmp");
        try (FileOutputStream out = new FileOutputStream(tmp)) {
            out.write(state.serialize().getBytes(StandardCharsets.UTF_8));
            out.getFD().sync();
        }
        if (!tmp.renameTo(STATE_FILE)) {
            throw new IOException("Could not write " + STATE_FILE);
        }
    }

    static void delete() {
        if (!STATE_FILE.delete() && STATE_FILE.exists()) {
            Ln.e("Fold physical display: could not delete " + STATE_FILE);
        }
    }
}
