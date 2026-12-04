package com.genymobile.scrcpy.wrappers;

import com.genymobile.scrcpy.model.Size;

import android.graphics.Point;
import android.os.IInterface;

import java.lang.reflect.Method;

/**
 * foldcpy: display size and density overrides of IWindowManager (the API behind "wm size" and "wm density").
 * <p>
 * Sizes are in the natural orientation of the display, like "wm size".
 */
public final class FoldWindowManager {

    // android.os.UserHandle.USER_CURRENT, as used by "wm density"
    private static final int USER_CURRENT = -2;

    private final IInterface manager;

    private FoldWindowManager(IInterface manager) {
        this.manager = manager;
    }

    public static FoldWindowManager create() {
        IInterface manager = ServiceManager.getService("window", "android.view.IWindowManager");
        return new FoldWindowManager(manager);
    }

    private Size getSize(String methodName, int displayId) throws ReflectiveOperationException {
        Point point = new Point();
        manager.getClass().getMethod(methodName, int.class, Point.class).invoke(manager, displayId, point);
        return new Size(point.x, point.y);
    }

    /**
     * Return the native size of the display (without override).
     */
    public Size getInitialDisplaySize(int displayId) throws ReflectiveOperationException {
        return getSize("getInitialDisplaySize", displayId);
    }

    /**
     * Return the current size of the display (the override if any, the native size otherwise).
     */
    public Size getBaseDisplaySize(int displayId) throws ReflectiveOperationException {
        return getSize("getBaseDisplaySize", displayId);
    }

    public void setForcedDisplaySize(int displayId, int width, int height) throws ReflectiveOperationException {
        manager.getClass().getMethod("setForcedDisplaySize", int.class, int.class, int.class).invoke(manager, displayId, width, height);
    }

    public void clearForcedDisplaySize(int displayId) throws ReflectiveOperationException {
        manager.getClass().getMethod("clearForcedDisplaySize", int.class).invoke(manager, displayId);
    }

    public int getInitialDisplayDensity(int displayId) throws ReflectiveOperationException {
        return (int) manager.getClass().getMethod("getInitialDisplayDensity", int.class).invoke(manager, displayId);
    }

    public int getBaseDisplayDensity(int displayId) throws ReflectiveOperationException {
        return (int) manager.getClass().getMethod("getBaseDisplayDensity", int.class).invoke(manager, displayId);
    }

    public void setForcedDisplayDensity(int displayId, int density) throws ReflectiveOperationException {
        Class<?> cls = manager.getClass();
        try {
            // Android 7+
            Method method = cls.getMethod("setForcedDisplayDensityForUser", int.class, int.class, int.class);
            method.invoke(manager, displayId, density, USER_CURRENT);
        } catch (NoSuchMethodException e) {
            Method method = cls.getMethod("setForcedDisplayDensity", int.class, int.class);
            method.invoke(manager, displayId, density);
        }
    }

    public void clearForcedDisplayDensity(int displayId) throws ReflectiveOperationException {
        Class<?> cls = manager.getClass();
        try {
            // Android 7+
            Method method = cls.getMethod("clearForcedDisplayDensityForUser", int.class, int.class);
            method.invoke(manager, displayId, USER_CURRENT);
        } catch (NoSuchMethodException e) {
            Method method = cls.getMethod("clearForcedDisplayDensity", int.class);
            method.invoke(manager, displayId);
        }
    }
}
