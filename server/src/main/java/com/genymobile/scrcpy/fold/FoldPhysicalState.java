package com.genymobile.scrcpy.fold;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Objects;

/**
 * foldcpy: the display overrides to restore after a --fold-physical session.
 * <p>
 * The overrides set by WindowManager ("wm size", "wm density") are stored per physical panel: on a foldable device, the default display switches
 * between the cover and the main panels, and each panel keeps its own override. So the original values are recorded per panel (identified by the
 * unique id of the default display while this panel is active).
 * <p>
 * This state is saved to a file on the device before any override is applied, so that it can be restored by the clean up process even if the
 * server is killed, or by the next session if the clean up process could not restore it.
 * <p>
 * Text format (one item per line):
 * <pre>
 * owner &lt;server pid&gt;
 * panel &lt;width&gt;x&lt;height&gt;|reset &lt;density&gt;|reset &lt;unique id&gt;|-
 * </pre>
 */
public final class FoldPhysicalState {

    public static final class Panel {
        private final String uniqueId; // null if unknown (old Android versions)
        private final int width; // 0 if there was no size override
        private final int height;
        private final int density; // 0 if there was no density override

        public Panel(String uniqueId, int width, int height, int density) {
            this.uniqueId = uniqueId;
            this.width = width;
            this.height = height;
            this.density = density;
        }

        public String getUniqueId() {
            return uniqueId;
        }

        public boolean hasSizeOverride() {
            return width != 0;
        }

        public int getWidth() {
            return width;
        }

        public int getHeight() {
            return height;
        }

        public boolean hasDensityOverride() {
            return density != 0;
        }

        public int getDensity() {
            return density;
        }

        @Override
        public String toString() {
            String size = hasSizeOverride() ? width + "x" + height : "reset";
            String dpi = hasDensityOverride() ? String.valueOf(density) : "reset";
            return "panel " + (uniqueId != null ? uniqueId : "-") + ": size " + size + ", density " + dpi;
        }
    }

    private int owner;
    private final List<Panel> panels = new ArrayList<>();

    public FoldPhysicalState(int owner) {
        this.owner = owner;
    }

    public int getOwner() {
        return owner;
    }

    public void setOwner(int owner) {
        this.owner = owner;
    }

    public List<Panel> getPanels() {
        return Collections.unmodifiableList(panels);
    }

    public boolean isEmpty() {
        return panels.isEmpty();
    }

    public Panel find(String uniqueId) {
        for (Panel panel : panels) {
            if (Objects.equals(panel.uniqueId, uniqueId)) {
                return panel;
            }
        }
        return null;
    }

    public void add(Panel panel) {
        if (find(panel.uniqueId) != null) {
            throw new IllegalArgumentException("Panel already recorded: " + panel.uniqueId);
        }
        panels.add(panel);
    }

    public void remove(Panel panel) {
        panels.remove(panel);
    }

    public String serialize() {
        StringBuilder sb = new StringBuilder();
        sb.append("owner ").append(owner).append('\n');
        for (Panel panel : panels) {
            sb.append("panel ");
            if (panel.hasSizeOverride()) {
                sb.append(panel.width).append('x').append(panel.height);
            } else {
                sb.append("reset");
            }
            sb.append(' ');
            if (panel.hasDensityOverride()) {
                sb.append(panel.density);
            } else {
                sb.append("reset");
            }
            sb.append(' ').append(panel.uniqueId != null ? panel.uniqueId : "-").append('\n');
        }
        return sb.toString();
    }

    public static FoldPhysicalState parse(String text) {
        FoldPhysicalState state = null;
        for (String line : text.split("\n")) {
            line = line.trim();
            if (line.isEmpty()) {
                continue;
            }
            if (line.startsWith("owner ")) {
                if (state != null) {
                    throw new IllegalArgumentException("Duplicate owner");
                }
                state = new FoldPhysicalState(parseInt(line.substring(6).trim()));
            } else if (line.startsWith("panel ")) {
                if (state == null) {
                    throw new IllegalArgumentException("Missing owner");
                }
                // The unique id is last, it might contain spaces
                String[] tokens = line.substring(6).trim().split(" ", 3);
                if (tokens.length != 3) {
                    throw new IllegalArgumentException("Invalid panel: " + line);
                }
                int width = 0;
                int height = 0;
                if (!"reset".equals(tokens[0])) {
                    String[] size = tokens[0].split("x");
                    if (size.length != 2) {
                        throw new IllegalArgumentException("Invalid size: " + tokens[0]);
                    }
                    width = parsePositiveInt(size[0]);
                    height = parsePositiveInt(size[1]);
                }
                int density = "reset".equals(tokens[1]) ? 0 : parsePositiveInt(tokens[1]);
                String uniqueId = "-".equals(tokens[2]) ? null : tokens[2];
                state.add(new Panel(uniqueId, width, height, density));
            } else {
                throw new IllegalArgumentException("Invalid line: " + line);
            }
        }
        if (state == null) {
            throw new IllegalArgumentException("Missing owner");
        }
        return state;
    }

    private static int parseInt(String s) {
        try {
            return Integer.parseInt(s);
        } catch (NumberFormatException e) {
            throw new IllegalArgumentException("Invalid number: " + s);
        }
    }

    private static int parsePositiveInt(String s) {
        int value = parseInt(s);
        if (value <= 0) {
            throw new IllegalArgumentException("Invalid non-positive number: " + s);
        }
        return value;
    }
}
