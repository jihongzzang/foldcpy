package com.genymobile.scrcpy.fold;

import org.junit.Assert;
import org.junit.Test;

public class FoldPhysicalStateTest {

    @Test
    public void testSerializeParse() {
        FoldPhysicalState state = new FoldPhysicalState(1234);
        state.add(new FoldPhysicalState.Panel("local:4619827259835644672", 0, 0, 0));
        state.add(new FoldPhysicalState.Panel("local:4619827259835644673", 1080, 2316, 420));

        String text = state.serialize();
        Assert.assertEquals("owner 1234\n"
                + "panel reset reset local:4619827259835644672\n"
                + "panel 1080x2316 420 local:4619827259835644673\n", text);

        FoldPhysicalState parsed = FoldPhysicalState.parse(text);
        Assert.assertEquals(1234, parsed.getOwner());
        Assert.assertEquals(2, parsed.getPanels().size());

        FoldPhysicalState.Panel main = parsed.find("local:4619827259835644672");
        Assert.assertNotNull(main);
        Assert.assertFalse(main.hasSizeOverride());
        Assert.assertFalse(main.hasDensityOverride());

        FoldPhysicalState.Panel cover = parsed.find("local:4619827259835644673");
        Assert.assertNotNull(cover);
        Assert.assertTrue(cover.hasSizeOverride());
        Assert.assertEquals(1080, cover.getWidth());
        Assert.assertEquals(2316, cover.getHeight());
        Assert.assertTrue(cover.hasDensityOverride());
        Assert.assertEquals(420, cover.getDensity());
    }

    @Test
    public void testUnknownUniqueId() {
        FoldPhysicalState state = new FoldPhysicalState(42);
        state.add(new FoldPhysicalState.Panel(null, 0, 0, 480));

        String text = state.serialize();
        Assert.assertEquals("owner 42\npanel reset 480 -\n", text);

        FoldPhysicalState parsed = FoldPhysicalState.parse(text);
        FoldPhysicalState.Panel panel = parsed.find(null);
        Assert.assertNotNull(panel);
        Assert.assertNull(panel.getUniqueId());
        Assert.assertFalse(panel.hasSizeOverride());
        Assert.assertEquals(480, panel.getDensity());
    }

    @Test
    public void testUniqueIdWithSpaces() {
        FoldPhysicalState state = new FoldPhysicalState(1);
        state.add(new FoldPhysicalState.Panel("some id", 100, 200, 0));
        FoldPhysicalState parsed = FoldPhysicalState.parse(state.serialize());
        Assert.assertNotNull(parsed.find("some id"));
    }

    @Test
    public void testRemove() {
        FoldPhysicalState state = new FoldPhysicalState(1);
        FoldPhysicalState.Panel panel = new FoldPhysicalState.Panel("a", 0, 0, 0);
        state.add(panel);
        Assert.assertFalse(state.isEmpty());
        state.remove(panel);
        Assert.assertTrue(state.isEmpty());
        Assert.assertNull(state.find("a"));
        Assert.assertEquals("owner 1\n", state.serialize());
    }

    @Test(expected = IllegalArgumentException.class)
    public void testDuplicatePanel() {
        FoldPhysicalState state = new FoldPhysicalState(1);
        state.add(new FoldPhysicalState.Panel("a", 0, 0, 0));
        state.add(new FoldPhysicalState.Panel("a", 100, 100, 0));
    }

    @Test
    public void testParseInvalid() {
        String[] invalid = {
                "",
                "panel reset reset a\n",
                "owner x\n",
                "owner 1\nowner 2\n",
                "owner 1\npanel reset a\n",
                "owner 1\npanel 100 reset a\n",
                "owner 1\npanel 0x100 reset a\n",
                "owner 1\npanel reset -1 a\n",
                "owner 1\nfoo\n",
        };
        for (String text : invalid) {
            try {
                FoldPhysicalState.parse(text);
                Assert.fail("Expected failure for: " + text);
            } catch (IllegalArgumentException e) {
                // expected
            }
        }
    }
}
