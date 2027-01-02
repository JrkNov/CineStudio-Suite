public class TimelineHeadersWidget : Gtk.DrawingArea {
    private const double RULER_H = 32.0;
    private const double TRACK_H = 58.0;

    public TimelineHeadersWidget () {
        set_size_request (134, (int) (RULER_H + 3 * TRACK_H + 12));
        set_draw_func (on_draw);
    }

    private void on_draw (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        cr.set_source_rgb (0.15, 0.15, 0.18);
        cr.rectangle (0, 0, w, RULER_H); cr.fill ();
        string[] t_names = { "V2 Overlay", "V1 Video", "A1 Audio" };
        for (int t = 0; t < 3; t++) {
            double ty = RULER_H + t * TRACK_H;
            cr.set_source_rgb (0.18, 0.18, 0.21);
            cr.rectangle (0, ty, w - 2, TRACK_H - 2); cr.fill ();
            cr.set_source_rgb (0.92, 0.92, 0.95);
            cr.select_font_face ("Sans", Cairo.FontSlant.NORMAL, Cairo.FontWeight.BOLD);
            cr.set_font_size (11);
            cr.move_to (10, ty + 33); cr.show_text (t_names[t]);
        }
    }
}
