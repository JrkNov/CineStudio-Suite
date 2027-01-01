public class VideoCardWidget : Gtk.Box {
    public VideoItem? item = null;
    public Gtk.Picture picture;
    public Gtk.Label title_label;
    public Gtk.Label sub_label;
    public Gtk.DrawingArea overlay_area;
    public signal void rating_changed (VideoItem item, int rating);
    public signal void double_clicked (VideoItem item);

    public VideoCardWidget () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 3);
        width_request = 228;
        overflow = Gtk.Overflow.HIDDEN;
        margin_start = 4; margin_end = 4; margin_top = 4; margin_bottom = 4;
        var frame = new Gtk.AspectFrame (0.5f, 0.5f, 16.0f / 9.0f, false) { width_request = 220, height_request = 124, overflow = Gtk.Overflow.HIDDEN };
        frame.add_css_class ("card");
        var overlay = new Gtk.Overlay ();
        picture = new Gtk.Picture () { content_fit = Gtk.ContentFit.COVER, can_shrink = true, hexpand = true, vexpand = true };
        overlay.set_child (picture);
        overlay_area = new Gtk.DrawingArea () { hexpand = true, vexpand = true };
        overlay_area.set_draw_func (draw_overlay);
        overlay.add_overlay (overlay_area);
        frame.set_child (overlay);
        append (frame);
        title_label = new Gtk.Label ("") { ellipsize = Pango.EllipsizeMode.END, xalign = 0.0f, max_width_chars = 24, single_line_mode = true };
        title_label.add_css_class ("caption");
        append (title_label);
        sub_label = new Gtk.Label ("") { ellipsize = Pango.EllipsizeMode.END, xalign = 0.0f, max_width_chars = 26, single_line_mode = true };
        sub_label.add_css_class ("caption");
        sub_label.add_css_class ("dim-label");
        append (sub_label);
        setup_click ();
    }
    private void setup_click () {
        var click = new Gtk.GestureClick () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        click.pressed.connect ((n, x, y) => {
            if (item == null) return;
            int h = overlay_area.get_height ();
            if (y >= h - 26 && x <= 105) {
                int star = ((int) ((x - 6) / 18.0)) + 1;
                if (star >= 1 && star <= 5) {
                    int next = (item.rating == star) ? 0 : star;
                    item.rating = next;
                    overlay_area.queue_draw ();
                    rating_changed (item, next);
                }
                click.set_state (Gtk.EventSequenceState.CLAIMED);
                return;
            }
            if (n == 2) {
                click.set_state (Gtk.EventSequenceState.CLAIMED);
                double_clicked (item);
            }
        });
        overlay_area.add_controller (click);
    }

    public void refresh_info () {
        if (item == null) return;
        string sz = item.format_size ();
        string fps_s = (item.fps > 0) ? "%.0f fps".printf (item.fps) : "";
        sub_label.label = (sz != "" && fps_s != "") ? @"$sz • $fps_s" : (sz + fps_s);
        overlay_area.queue_draw ();
    }

    private void draw_overlay (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        if (item == null) return;
        double lx = 6;
        bool is_aud = item.is_audio || MediaScanner.is_audio_file (item.file_name);
        if (is_aud) {
            cr.set_source_rgb (0.12, 0.34, 0.28); cr.rectangle (0, 0, w, h); cr.fill ();
            cr.set_source_rgba (1, 1, 1, 0.85);
            cr.select_font_face ("Sans", Cairo.FontSlant.NORMAL, Cairo.FontWeight.BOLD);
            cr.set_font_size (42);
            cr.move_to (w * 0.5 - 15, h * 0.5 + 14);
            cr.show_text ("♫");
            draw_pill (cr, lx, 6, 52, 18, "AUDIO", false); lx += 56;
        } else if (!item.is_image && !item.has_audio) { draw_pill (cr, lx, 6, 46, 18, "MUTE", true); lx += 50; }
        if (item.has_embedded_date) { draw_pill (cr, lx, 6, 40, 18, item.is_image ? "EXIF" : "REC", false); }
        string res = item.format_resolution_badge ();
        if (res != "") draw_pill (cr, w - 48, 6, 42, 18, res, false);
        if (item.duration_sec > 0) draw_pill (cr, w - 58, h - 24, 52, 18, (item.is_audio || MediaScanner.is_audio_file (item.file_name)) ? "%02d:%02d".printf ((int) item.duration_sec / 60, (int) item.duration_sec % 60) : item.format_duration (), false);
        for (int i = 0; i < 5; i++) {
            double sx = 8 + i * 18, sy = h - 8;
            string glyph = (i < item.rating) ? "★" : "☆";
            cr.select_font_face ("Sans", Cairo.FontSlant.NORMAL, Cairo.FontWeight.BOLD);
            cr.set_font_size (14);
            cr.set_source_rgba (0, 0, 0, 0.85);
            cr.move_to (sx + 1, sy + 1);
            cr.show_text (glyph);
            cr.set_source_rgb (i < item.rating ? 1.0 : 0.88, i < item.rating ? 0.84 : 0.88, i < item.rating ? 0.12 : 0.88);
            cr.move_to (sx, sy);
            cr.show_text (glyph);
        }
    }

    private void draw_pill (Cairo.Context cr, double x, double y, double w, double h, string txt, bool warn) {
        cr.set_source_rgba (warn ? 0.72 : 0.0, warn ? 0.12 : 0.0, warn ? 0.12 : 0.0, 0.85);
        cr.rectangle (x, y, w, h);
        cr.fill ();
        cr.set_source_rgb (1, 1, 1);
        cr.select_font_face ("Sans", Cairo.FontSlant.NORMAL, Cairo.FontWeight.BOLD);
        cr.set_font_size (9.5);
        cr.move_to (x + 5, y + 13);
        cr.show_text (txt);
    }
}
