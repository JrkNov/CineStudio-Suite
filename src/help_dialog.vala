public class HelpDialog : Adw.Window {
    public HelpDialog (Gtk.Window parent) {
        Object (transient_for: parent, modal: true, title: "CineStudio — User Guide & Shortcuts", default_width: 680, default_height: 560);
        var toolbar = new Adw.ToolbarView ();
        toolbar.add_top_bar (new Adw.HeaderBar ());
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 14) { margin_start = 20, margin_end = 20, margin_top = 14, margin_bottom = 20 };

        box.append (section ("1. Media Library",
            "• LMB / Ctrl+LMB / Shift+LMB: Select folders or media clips (Videos, Photos, Audio)\n" +
            "• Double-Click or Enter: Open selected clip/photo in Fullscreen-ready Player\n" +
            "• F2 / Ctrl+C / Ctrl+X / Ctrl+V / Ctrl+M / Del: Rename, Copy, Cut, Paste, Move, Trash\n" +
            "• Batch Rename by Date: Rename clips using camera metadata timestamp (auto-converted from UTC to local time)\n" +
            "• F5: Refresh folder tree and scan new files"));

        box.append (section ("2. Video & Photo Player",
            "• Space or K: Play / Pause\n" +
            "• J / L: Decrease / Increase playback speed (0.25x to 2.0x)\n" +
            "• Left / Right Arrow: Seek -5s / +5s (hold Shift for -1s / +1s)\n" +
            "• PageUp / PageDown: Previous / Next item in current folder\n" +
            "• M: Mute / Unmute audio\n" +
            "• F11: Toggle Fullscreen (bars auto-hide after 2.5s of inactivity)\n" +
            "• Esc or Double-Click: Return to Media Library"));

        box.append (section ("3. Timeline Editor & Filters",
            "• Drag Clip Edges: Trim start (In-point) or end (Duration) of video/photo/audio\n" +
            "• Overlap Two Clips on Same Track: Creates an automatic Crossfade transition\n" +
            "• Space or K: Play / Pause from Playhead position\n" +
            "• J / L: Adjust preview speed | Left / Right Arrow: Seek ±1s (Shift: ±0.04s frame step)\n" +
            "• S: Split selected clip at Playhead | Del: Remove (leave gap) | Shift+Del: Ripple Delete\n" +
            "• Ctrl+Z / Ctrl+Y: Undo / Redo (up to 40 steps)\n" +
            "• + Add Filter: Size/Position/Rotate (with Start → End Keyframes), Fade In/Out, Color & Light, Text Overlay\n" +
            "• Save Project (.cinestudio): Automatically copies external files (e.g. from Downloads) into <project>_media/\n" +
            "• Export Video...: Render timeline to MP4 (H.264), MKV (H.265), or WebM (VP9) with GPU/CPU acceleration"));

        toolbar.set_content (new Gtk.ScrolledWindow () { child = box });
        set_content (toolbar);
    }

    private Gtk.Widget section (string title, string body) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        var h = new Gtk.Label (@"<b>$(Markup.escape_text (title))</b>") { use_markup = true, xalign = 0.0f };
        var t = new Gtk.Label (body) { xalign = 0.0f, wrap = true, selectable = true };
        t.add_css_class ("dim-label");
        b.append (h); b.append (t);
        return b;
    }
}
