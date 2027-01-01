public class ClipFilterPanel : Gtk.Box {
    private TimelineClip? clip = null;
    private TimelineProject project;
    private Gtk.Box stack_box;
    private bool rebuilding = false;
    private bool slider_undo_pending = false;
    private uint slider_undo_timer = 0;
    public ClipFilter? expanded_filter { get; private set; default = null; }
    private bool user_collapsed_all = false;
    public static ClipFilter? copied_filter = null;
    public bool editing_end_keyframe { get; set; default = false; }

    private Gtk.Box? active_start_box = null;
    private Gtk.Box? active_end_box = null;
    private Gtk.Scale? sc_z1 = null;
    private Gtk.Scale? sc_x1 = null;
    private Gtk.Scale? sc_y1 = null;
    private Gtk.Scale? sc_z2 = null;
    private Gtk.Scale? sc_x2 = null;
    private Gtk.Scale? sc_y2 = null;

    public signal void filters_changed ();
    public signal void live_values_changed ();
    public signal void filter_added ();
    public signal void filter_copied (string fname);
    public signal void seek_clip_point (double target_sec);

    public ClipFilterPanel (TimelineProject proj) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 6);
        project = proj;
        var hdr = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) { margin_top = 6 };
        hdr.append (new Gtk.Label ("<b>Filters (Shotcut Stack)</b>") { use_markup = true, xalign = 0.0f, hexpand = true });
        var add_btn = new Gtk.MenuButton () { label = "+ Add Filter" };
        add_btn.popover = build_add_popover ();
        hdr.append (add_btn);
        append (hdr);
        stack_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        append (stack_box);
    }

    public ClipFilter? get_active_transform () {
        if (clip == null || expanded_filter == null) return null;
        if (expanded_filter.enabled && expanded_filter.filter_type == "transform") return expanded_filter;
        return null;
    }

    private void update_keyframe_highlight () {
        if (active_start_box != null) {
            if (!editing_end_keyframe) { active_start_box.remove_css_class ("keyframe-box"); active_start_box.add_css_class ("keyframe-active"); }
            else { active_start_box.remove_css_class ("keyframe-active"); active_start_box.add_css_class ("keyframe-box"); }
        }
        if (active_end_box != null) {
            if (editing_end_keyframe) { active_end_box.remove_css_class ("keyframe-box"); active_end_box.add_css_class ("keyframe-active"); }
            else { active_end_box.remove_css_class ("keyframe-active"); active_end_box.add_css_class ("keyframe-box"); }
        }
    }

    public void apply_monitor_zoom (double delta_z) {
        var f = get_active_transform ();
        if (f == null || clip == null) return;
        record_slider_undo ();
        rebuilding = true;
        if (f.animated && editing_end_keyframe) {
            f.end_val1 = (f.end_val1 + delta_z).clamp (0.3, 4.0);
            if (sc_z2 != null) sc_z2.set_value (f.end_val1);
        } else {
            f.val1 = (f.val1 + delta_z).clamp (0.3, 4.0);
            if (sc_z1 != null) sc_z1.set_value (f.val1);
        }
        rebuilding = false;
        live_values_changed ();
    }

    public void apply_monitor_pan (double dx, double dy, bool commit_undo) {
        var f = get_active_transform ();
        if (f == null || clip == null) return;
        if (commit_undo) record_slider_undo ();
        rebuilding = true;
        if (f.animated && editing_end_keyframe) {
            f.end_val2 = (f.end_val2 + dx).clamp (-2500.0, 2500.0);
            f.end_val3 = (f.end_val3 + dy).clamp (-2500.0, 2500.0);
            if (sc_x2 != null) sc_x2.set_value (f.end_val2);
            if (sc_y2 != null) sc_y2.set_value (f.end_val3);
        } else {
            f.val2 = (f.val2 + dx).clamp (-2500.0, 2500.0);
            f.val3 = (f.val3 + dy).clamp (-2500.0, 2500.0);
            if (sc_x1 != null) sc_x1.set_value (f.val2);
            if (sc_y1 != null) sc_y1.set_value (f.val3);
        }
        rebuilding = false;
        live_values_changed ();
    }
    private Gtk.Popover build_add_popover () {
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) { width_request = 230, margin_start = 4, margin_end = 4, margin_top = 4, margin_bottom = 4 };
        var b_tr = add_item_btn ("Size, Position & Rotate", "transform", pop);
        var b_fd = add_item_btn ("Video Fade In / Out", "fade", pop);
        var b_cl = add_item_btn ("Color & Light", "color", pop);
        var b_tx = add_item_btn ("Text / Title Overlay", "text", pop);
        var b_af = add_item_btn ("Audio Fade In / Out & Gain", "audio_fade", pop);
        box.append (b_tr); box.append (b_fd); box.append (b_cl); box.append (b_tx);
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        box.append (b_af);
        pop.show.connect (() => {
            bool is_aud = (clip != null && (clip.track_index == 2 || MediaScanner.is_audio_file (clip.file_path)));
            bool is_img = (clip != null && clip.is_image);
            b_tr.sensitive = !is_aud; b_fd.sensitive = !is_aud; b_cl.sensitive = !is_aud; b_tx.sensitive = !is_aud;
            b_af.sensitive = !is_img;
        });
        pop.set_child (box);
        return pop;
    }

    private Gtk.Widget add_item_btn (string title, string ftype, Gtk.Popover pop) {
        var b = new Gtk.Button.with_label (title); b.add_css_class ("flat");
        b.clicked.connect (() => {
            pop.popdown ();
            if (clip == null) return;
            foreach (var ex in clip.filters) {
                if (ex.filter_type == ftype) { expanded_filter = ex; user_collapsed_all = false; set_clip (clip); return; }
            }
            slider_undo_pending = false;
            project.push_undo ();
            var f = new ClipFilter () { filter_type = ftype, enabled = true };
            if (ftype == "transform") { f.val1 = 1.0; f.end_val1 = 1.0; }
            else if (ftype == "fade") { f.val1 = 1.0; f.val2 = 1.0; }
            else if (ftype == "audio_fade") { f.val1 = 1.0; f.val2 = 1.0; f.val3 = 1.0; }
            else if (ftype == "color") { f.val1 = 0.0; f.val2 = 1.0; f.val3 = 1.0; f.end_val2 = 1.0; f.end_val3 = 1.0; }
            else if (ftype == "text") { f.val1 = 44.0; f.val2 = 0.0; f.text_val = "Title"; }
            clip.filters.add (f);
            expanded_filter = f;
            user_collapsed_all = false;
            editing_end_keyframe = false;
            set_clip (clip);
            seek_clip_point (clip.start_sec + 0.02);
            filters_changed ();
            filter_added ();
        });
        return b;
    }

    private void record_slider_undo () {
        if (!slider_undo_pending) {
            project.push_undo ();
            slider_undo_pending = true;
        }
        if (slider_undo_timer != 0) Source.remove (slider_undo_timer);
        slider_undo_timer = Timeout.add (1200, () => {
            slider_undo_pending = false;
            slider_undo_timer = 0;
            return false;
        });
    }

    public void set_clip (TimelineClip? c) {
        clip = c;
        rebuilding = true;
        active_start_box = null; active_end_box = null;
        sc_z1 = null; sc_x1 = null; sc_y1 = null;
        sc_z2 = null; sc_x2 = null; sc_y2 = null;
        Gtk.Widget? ch;
        while ((ch = stack_box.get_first_child ()) != null) stack_box.remove (ch);
        if (clip == null) { expanded_filter = null; rebuilding = false; return; }
        if (expanded_filter != null && !clip.filters.contains (expanded_filter)) expanded_filter = null;
        if (!user_collapsed_all && expanded_filter == null && clip.filters.size > 0) expanded_filter = clip.filters[clip.filters.size - 1];
        foreach (var f in clip.filters) stack_box.append (build_filter_card (f, f == expanded_filter));
        rebuilding = false;
    }

    private Gtk.Widget build_filter_card (ClipFilter f, bool is_expanded) {
        var card = new Gtk.Box (Gtk.Orientation.VERTICAL, 4) { margin_top = 1, margin_bottom = 1 };
        card.add_css_class ("card");
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4) { margin_start = 6, margin_end = 4, margin_top = 4, margin_bottom = 4 };
        var chk = new Gtk.CheckButton () { active = f.enabled };
        chk.toggled.connect (() => {
            if (!rebuilding) {
                project.push_undo ();
                f.enabled = chk.active;
                if (f.enabled && clip != null) seek_clip_point (clip.start_sec + 0.02);
                filters_changed ();
            }
        });
        var exp_btn = new Gtk.Button.with_label ((is_expanded ? "▾ " : "▸ ") + f.display_name ()) { hexpand = true };
        exp_btn.add_css_class ("flat");
        (exp_btn.get_child () as Gtk.Label)?.set_xalign (0.0f);
        exp_btn.clicked.connect (() => {
            if (is_expanded) { expanded_filter = null; user_collapsed_all = true; }
            else { expanded_filter = f; user_collapsed_all = false; }
            editing_end_keyframe = false;
            set_clip (clip);
        });
        var cp = new Gtk.Button.from_icon_name ("edit-copy-symbolic") { tooltip_text = "Copy Filter (Paste to selected clips via RMB)" };
        cp.add_css_class ("flat");
        cp.clicked.connect (() => { copied_filter = f.clone_filter (); filter_copied (f.display_name ()); });
        var rm = new Gtk.Button.from_icon_name ("window-close-symbolic") { tooltip_text = "Remove Filter" };
        rm.add_css_class ("flat");
        rm.clicked.connect (() => {
            project.push_undo ();
            if (expanded_filter == f) expanded_filter = null;
            clip.filters.remove (f);
            set_clip (clip);
            filters_changed ();
        });
        top.append (chk); top.append (exp_btn); top.append (cp); top.append (rm);
        card.append (top);
        if (!is_expanded) return card;

        var inner = new Gtk.Box (Gtk.Orientation.VERTICAL, 6) { margin_start = 8, margin_end = 8, margin_top = 2, margin_bottom = 8 };
        if (f.filter_type == "transform") {
            var preset_dd = new Gtk.DropDown.from_strings ({
                "Preset: Custom", "Fill Frame (Crop Borders)", "Fit Frame (100% Center)",
                "Tower Tilt Up (Bottom → Top)", "Tower Tilt Down (Top → Bottom)",
                "Ken Burns Zoom In (Fill)", "Ken Burns Zoom Out (Fill)",
                "Pan Left → Right (Fill)", "Pan Right → Left (Fill)",
                "PiP Corner: Top-Right (V2)", "PiP Corner: Bottom-Right (V2)"
            });
            preset_dd.notify["selected"].connect (() => {
                if (rebuilding || preset_dd.selected == 0 || clip == null) return;
                project.push_undo ();
                double aspect = (clip.orig_w > 0 && clip.orig_h > 0) ? ((double) clip.orig_w / (double) clip.orig_h) : (16.0 / 9.0);
                double fill_z = (aspect < (16.0 / 9.0)) ? ((16.0 / 9.0) / aspect) : (aspect / (16.0 / 9.0));
                if (fill_z < 1.0) fill_z = 1.0;
                double max_pan_y = double.max (0.0, (1080.0 * fill_z - 1080.0) * 0.5);
                f.val2 = 0; f.val3 = 0; f.val4 = 0; f.end_val2 = 0; f.end_val3 = 0; f.end_val4 = 0;
                int sel = (int) preset_dd.selected;
                if (sel == 1) { f.animated = false; f.val1 = fill_z; }
                else if (sel == 2) { f.animated = false; f.val1 = 1.0; }
                else if (sel == 3) { f.animated = true; f.val1 = fill_z; f.val3 = -max_pan_y; f.end_val1 = fill_z * 1.15; f.end_val3 = max_pan_y * 1.15; }
                else if (sel == 4) { f.animated = true; f.val1 = fill_z * 1.15; f.val3 = max_pan_y * 1.15; f.end_val1 = fill_z; f.end_val3 = -max_pan_y; }
                else if (sel == 5) { f.animated = true; f.val1 = fill_z; f.end_val1 = fill_z * 1.22; }
                else if (sel == 6) { f.animated = true; f.val1 = fill_z * 1.22; f.end_val1 = fill_z; }
                else if (sel == 7) { f.animated = true; f.val1 = fill_z * 1.20; f.val2 = 180; f.end_val1 = fill_z * 1.20; f.end_val2 = -180; }
                else if (sel == 8) { f.animated = true; f.val1 = fill_z * 1.20; f.val2 = -180; f.end_val1 = fill_z * 1.20; f.end_val2 = 180; }
                else if (sel == 9) { f.animated = false; f.val1 = 0.30; f.val2 = 620; f.val3 = -340; }
                else if (sel == 10) { f.animated = false; f.val1 = 0.30; f.val2 = 620; f.val3 = 340; }
                editing_end_keyframe = false;
                set_clip (clip);
                seek_clip_point (clip.start_sec + 0.02);
                filters_changed ();
            });
            inner.append (preset_dd);

            var start_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
            if (f.animated) {
                active_start_box = start_box;
                start_box.add_css_class (!editing_end_keyframe ? "keyframe-active" : "keyframe-box");
                start_box.append (new Gtk.Label ("<b>▶ Start Keyframe</b>") { use_markup = true, xalign = 0.0f });
                var sclick = new Gtk.GestureClick ();
                sclick.pressed.connect (() => { if (clip != null) { editing_end_keyframe = false; update_keyframe_highlight (); seek_clip_point (clip.start_sec + 0.02); } });
                start_box.add_controller (sclick);
            }
            start_box.append (slider_row ("Zoom", 0.3, 4.0, 0.02, 1.0, f.val1, out sc_z1, (v) => { f.val1 = v; if (f.animated && clip != null && editing_end_keyframe) { editing_end_keyframe = false; update_keyframe_highlight (); seek_clip_point (clip.start_sec + 0.02); } }));
            start_box.append (slider_row ("Pos X", -2500, 2500, 5, 0.0, f.val2, out sc_x1, (v) => { f.val2 = v; if (f.animated && clip != null && editing_end_keyframe) { editing_end_keyframe = false; update_keyframe_highlight (); seek_clip_point (clip.start_sec + 0.02); } }));
            start_box.append (slider_row ("Pos Y", -2500, 2500, 5, 0.0, f.val3, out sc_y1, (v) => { f.val3 = v; if (f.animated && clip != null && editing_end_keyframe) { editing_end_keyframe = false; update_keyframe_highlight (); seek_clip_point (clip.start_sec + 0.02); } }));
            inner.append (start_box);

            Gtk.Scale? dummy_rot;
            inner.append (slider_row ("Rotate°", -180, 180, 1, 0.0, f.val4, out dummy_rot, (v) => { f.val4 = v; }));

            var anim_chk = new Gtk.CheckButton.with_label ("Animate (Start → End Keyframes)") { active = f.animated };
            var end_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4) { visible = f.animated };
            active_end_box = end_box;
            end_box.add_css_class (editing_end_keyframe ? "keyframe-active" : "keyframe-box");
            end_box.append (new Gtk.Label ("<b>⏹ End Keyframe</b>") { use_markup = true, xalign = 0.0f });
            var eclick = new Gtk.GestureClick ();
            eclick.pressed.connect (() => { if (clip != null) { editing_end_keyframe = true; update_keyframe_highlight (); seek_clip_point (double.max (clip.start_sec, clip.end_sec () - 0.05)); } });
            end_box.add_controller (eclick);
            end_box.append (slider_row ("End Zoom", 0.3, 4.0, 0.02, 1.0, f.end_val1, out sc_z2, (v) => { f.end_val1 = v; if (clip != null && !editing_end_keyframe) { editing_end_keyframe = true; update_keyframe_highlight (); seek_clip_point (double.max (clip.start_sec, clip.end_sec () - 0.05)); } }));
            end_box.append (slider_row ("End X", -2500, 2500, 5, 0.0, f.end_val2, out sc_x2, (v) => { f.end_val2 = v; if (clip != null && !editing_end_keyframe) { editing_end_keyframe = true; update_keyframe_highlight (); seek_clip_point (double.max (clip.start_sec, clip.end_sec () - 0.05)); } }));
            end_box.append (slider_row ("End Y", -2500, 2500, 5, 0.0, f.end_val3, out sc_y2, (v) => { f.end_val3 = v; if (clip != null && !editing_end_keyframe) { editing_end_keyframe = true; update_keyframe_highlight (); seek_clip_point (double.max (clip.start_sec, clip.end_sec () - 0.05)); } }));
            anim_chk.toggled.connect (() => {
                if (!rebuilding) {
                    project.push_undo ();
                    f.animated = anim_chk.active;
                    if (f.animated) { f.end_val1 = f.val1; f.end_val2 = f.val2; f.end_val3 = f.val3; f.end_val4 = f.val4; editing_end_keyframe = false; }
                    set_clip (clip);
                    filters_changed ();
                }
            });
            inner.append (anim_chk); inner.append (end_box);
        } else if (f.filter_type == "fade") {
            Gtk.Scale? d1, d2;
            inner.append (slider_row ("Fade In (s)", 0.0, 5.0, 0.1, 1.0, f.val1, out d1, (v) => { f.val1 = v; }));
            inner.append (slider_row ("Fade Out (s)", 0.0, 5.0, 0.1, 1.0, f.val2, out d2, (v) => { f.val2 = v; }));
        } else if (f.filter_type == "audio_fade") {
            Gtk.Scale? d1, d2, d3;
            inner.append (slider_row ("Fade In (s)", 0.0, 5.0, 0.1, 1.0, f.val1, out d1, (v) => { f.val1 = v; }));
            inner.append (slider_row ("Fade Out (s)", 0.0, 5.0, 0.1, 1.0, f.val2, out d2, (v) => { f.val2 = v; }));
            inner.append (slider_row ("Gain", 0.0, 2.0, 0.05, 1.0, (f.val3 > 0.01 ? f.val3 : 1.0), out d3, (v) => { f.val3 = v; }));
        } else if (f.filter_type == "color") {
            Gtk.Scale? d1, d2, d3, d4, d5, e1, e2, e3, e4;
            var sbox = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
            if (f.animated) {
                active_start_box = sbox;
                sbox.add_css_class (!editing_end_keyframe ? "keyframe-active" : "keyframe-box");
                sbox.append (new Gtk.Label ("<b>▶ Start Color</b>") { use_markup = true, xalign = 0.0f });
                var sc1 = new Gtk.GestureClick ();
                sc1.pressed.connect (() => { if (clip != null) { editing_end_keyframe = false; update_keyframe_highlight (); seek_clip_point (clip.start_sec + 0.02); } });
                sbox.add_controller (sc1);
            }
            sbox.append (slider_row ("Brightness", -0.5, 0.5, 0.01, 0.0, f.val1, out d1, (v) => { f.val1 = v; }));
            sbox.append (slider_row ("Contrast", 0.4, 2.0, 0.02, 1.0, f.val2, out d2, (v) => { f.val2 = v; }));
            sbox.append (slider_row ("Saturation", 0.0, 2.0, 0.02, 1.0, f.val3, out d3, (v) => { f.val3 = v; }));
            sbox.append (slider_row ("Temp (K)", -0.5, 0.5, 0.01, 0.0, f.val4, out d4, (v) => { f.val4 = v; }));
            if (!f.animated) sbox.append (slider_row ("Tint (G/M)", -0.5, 0.5, 0.01, 0.0, f.end_val1, out d5, (v) => { f.end_val1 = v; }));
            inner.append (sbox);

            var canim = new Gtk.CheckButton.with_label ("Animate (Start → End Keyframes)") { active = f.animated };
            var ebox = new Gtk.Box (Gtk.Orientation.VERTICAL, 4) { visible = f.animated };
            active_end_box = ebox;
            ebox.add_css_class (editing_end_keyframe ? "keyframe-active" : "keyframe-box");
            ebox.append (new Gtk.Label ("<b>⏹ End Color</b>") { use_markup = true, xalign = 0.0f });
            var ec1 = new Gtk.GestureClick ();
            ec1.pressed.connect (() => { if (clip != null) { editing_end_keyframe = true; update_keyframe_highlight (); seek_clip_point (double.max (clip.start_sec, clip.end_sec () - 0.05)); } });
            ebox.add_controller (ec1);
            ebox.append (slider_row ("End Bright", -0.5, 0.5, 0.01, 0.0, f.end_val1, out e1, (v) => { f.end_val1 = v; }));
            ebox.append (slider_row ("End Contr", 0.4, 2.0, 0.02, 1.0, f.end_val2, out e2, (v) => { f.end_val2 = v; }));
            ebox.append (slider_row ("End Satur", 0.0, 2.0, 0.02, 1.0, f.end_val3, out e3, (v) => { f.end_val3 = v; }));
            ebox.append (slider_row ("End Temp", -0.5, 0.5, 0.01, 0.0, f.end_val4, out e4, (v) => { f.end_val4 = v; }));
            canim.toggled.connect (() => {
                if (!rebuilding) {
                    project.push_undo ();
                    f.animated = canim.active;
                    if (f.animated) { f.end_val1 = f.val1; f.end_val2 = f.val2; f.end_val3 = f.val3; f.end_val4 = f.val4; editing_end_keyframe = false; }
                    set_clip (clip);
                    filters_changed ();
                }
            });
            inner.append (canim); inner.append (ebox);
        } else if (f.filter_type == "text") {
            var te = new Gtk.Entry () { text = f.text_val, placeholder_text = "Enter title text..." };
            te.changed.connect (() => { if (!rebuilding) { record_slider_undo (); f.text_val = te.text; live_values_changed (); } });
            inner.append (te);
            Gtk.Scale? d1;
            inner.append (slider_row ("Font Size", 18, 96, 2, 44.0, f.val1, out d1, (v) => { f.val1 = v; }));
            var pos_dd = new Gtk.DropDown.from_strings ({ "Bottom", "Center", "Top" }) { selected = ((int) f.val2).clamp (0, 2) };
            pos_dd.notify["selected"].connect (() => { if (!rebuilding) { f.val2 = (double) pos_dd.selected; filters_changed (); } });
            inner.append (pos_dd);
        }
        card.append (inner);
        return card;
    }

    private delegate void ValFn (double v);
    private Gtk.Widget slider_row (string lbl, double min, double max, double step, double def_val, double val, out Gtk.Scale scale_out, owned ValFn on_val) {
        var hb = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        hb.append (new Gtk.Label (lbl) { width_request = 68, xalign = 0.0f });
        var sc = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, min, max, step) { hexpand = true, draw_value = true, digits = (step < 0.1) ? 2 : 1, tooltip_text = "Double-click to reset to default" };
        sc.adjustment.page_increment = step;
        sc.set_value (val);
        var dbl = new Gtk.GestureClick () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        dbl.pressed.connect ((n, x, y) => {
            if (n == 2) {
                sc.set_value (def_val);
                dbl.set_state (Gtk.EventSequenceState.CLAIMED);
            }
        });
        sc.add_controller (dbl);
        sc.value_changed.connect (() => { if (!rebuilding) { record_slider_undo (); on_val (sc.get_value ()); live_values_changed (); } });
        hb.append (sc);
        scale_out = sc;
        return hb;
    }
}
