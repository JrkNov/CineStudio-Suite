public class TimelineEditorView : Gtk.Box {
    public TimelineProject project { get; private set; }
    private TimelineCanvas canvas;
    private Gtk.ScrolledWindow timeline_scroll;
    public delegate void TimelineProgressCallback (int done, int total, string label);
    public static TimelineProgressCallback? on_timeline_progress = null;
    private Gtk.Picture monitor_pic;
    private Gtk.Box loading_overlay;
    private Gtk.Spinner loading_spinner;
    private Gtk.Button play_btn;
    private Gtk.Label timecode_label;
    private Gtk.Label project_name_label;
    private Gtk.DrawingArea vu_meter;
    private double vu_left_db = -60.0;
    private double vu_right_db = -60.0;
    private double mon_last_dx = 0.0;
    private double mon_last_dy = 0.0;
    private Gtk.Label clip_info_label;
    private Gtk.DropDown speed_dd;
    private Gtk.SpinButton dur_spin;
    private ClipFilterPanel filter_panel;
    private Gtk.Scale vol_scale;
    private GES.Timeline? ges_timeline = null;
    private GES.Pipeline? ges_pipeline = null;
    private Gst.Element? persistent_sink = null;
    private bool updating_ui = false;
    private bool programmatic_scroll = false;
    private Gtk.ToggleButton follow_btn;
    private Gtk.Button zout_b;
    private Gtk.Button zin_b;
    private Gtk.Button fit_b;
    private Gtk.DropDown pv_qual_dd;
    private Gtk.ToggleButton proxy_btn;
    private double preview_rate = 1.0;
    private int64 ignore_pos_until_us = 0;
    private uint rebuild_timer_id = 0;
    private uint live_timer_id = 0;
    private Gee.HashMap<TimelineClip, GES.UriClip> ges_clip_map = new Gee.HashMap<TimelineClip, GES.UriClip> ();
    public signal void notify_msg (string msg);

    public TimelineEditorView () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        project = new TimelineProject ();
        append (build_toolbar ());
        var vpaned = new Gtk.Paned (Gtk.Orientation.VERTICAL) { position = 620, wide_handle = true, vexpand = true, shrink_start_child = false, shrink_end_child = false };
        vpaned.map.connect (() => { int h = get_height (); if (h > 300) vpaned.position = h - 225; });
        vpaned.set_start_child (build_top_monitor_and_inspector ());
        canvas = new TimelineCanvas (project);
        canvas.seek_requested.connect (seek_to);
        canvas.selection_changed.connect (on_clip_selected);
        canvas.clip_geometry_changed.connect (on_clip_selected);
        canvas.timeline_modified.connect (rebuild_ges_timeline);
        var tl_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) { vexpand = true, hexpand = true, height_request = 215 };
        var hdr_ov = new Gtk.Overlay () { child = new TimelineHeadersWidget () };
        var z_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 3) { margin_start = 2, margin_top = 2, margin_bottom = 2, halign = Gtk.Align.START, valign = Gtk.Align.START, width_request = 134, height_request = 32 };
        
        z_box.append (zout_b); z_box.append (zin_b); z_box.append (fit_b);
        hdr_ov.add_overlay (z_box); tl_box.append (hdr_ov);
        timeline_scroll = new Gtk.ScrolledWindow () { vexpand = true, hexpand = true, hscrollbar_policy = Gtk.PolicyType.ALWAYS, vscrollbar_policy = Gtk.PolicyType.NEVER, child = canvas };
        var vp = timeline_scroll.get_child () as Gtk.Viewport;
        if (vp != null) vp.scroll_to_focus = false;
        var hadj = timeline_scroll.get_hadjustment ();
        hadj.step_increment = 24.0;
        hadj.page_increment = 120.0;

        tl_box.append (timeline_scroll);
        canvas.context_menu_requested.connect (show_clip_menu);
        canvas.empty_space_menu_requested.connect (show_empty_space_menu);
        canvas.horizontal_scroll_requested.connect ((dpx) => {
            if (follow_btn != null && follow_btn.active) follow_btn.active = false;
            var adj = timeline_scroll.get_hadjustment ();
            if (adj != null) adj.value = (adj.value + dpx).clamp (0.0, double.max (0.0, adj.upper - adj.page_size));
        });
        vpaned.set_end_child (tl_box);
        append (vpaned);
        Timeout.add (80, update_playhead_timer);
        Timeout.add_seconds (60, auto_save_timer);
    }
    private Gtk.Widget build_toolbar () {
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) { margin_start = 8, margin_end = 8, margin_top = 6, margin_bottom = 6 };
        var new_b = new Gtk.Button.from_icon_name ("document-new-symbolic") { tooltip_text = "New Project" };
        new_b.clicked.connect (() => { stop (); project.clips.clear (); project.project_path = ""; update_project_title (); canvas.selected_clip = null; canvas.playhead_sec = 0; canvas.queue_draw (); rebuild_ges_timeline (); });
        var open_b = new Gtk.Button.from_icon_name ("document-open-symbolic") { tooltip_text = "Open Project..." };
        open_b.clicked.connect (open_project_dialog);
        var save_b = new Gtk.Button.from_icon_name ("document-save-symbolic") { tooltip_text = "Save Project" };
        save_b.clicked.connect (save_project_direct);
        var save_as_b = new Gtk.Button.from_icon_name ("document-save-as-symbolic") { tooltip_text = "Save Project As..." };
        save_as_b.clicked.connect (save_project_dialog);
        project_name_label = new Gtk.Label ("<b>Untitled Project</b>") { use_markup = true, margin_start = 6, margin_end = 6, ellipsize = Pango.EllipsizeMode.END, max_width_chars = 24 };
        var undo_b = new Gtk.Button.from_icon_name ("edit-undo-symbolic") { tooltip_text = "Undo (Ctrl+Z)" };
        undo_b.clicked.connect (undo_action);
        var redo_b = new Gtk.Button.from_icon_name ("edit-redo-symbolic") { tooltip_text = "Redo (Ctrl+Y)" };
        redo_b.clicked.connect (redo_action);
        var split_b = new Gtk.Button.with_label ("Split (S)") { tooltip_text = "Split selected clip at playhead (S)" };
        var trans_b = new Gtk.Button.with_label ("Transition...") { tooltip_text = "Add or edit transition with next clip" };
        trans_b.clicked.connect (open_transition_for_selected);
        split_b.clicked.connect (split_at_playhead);
        var del_b = new Gtk.Button.from_icon_name ("user-trash-symbolic") { tooltip_text = "Remove selected clip (Del)" };
        del_b.clicked.connect (delete_selected_clip);
        var gap_b = new Gtk.Button.with_label ("Gaps") { tooltip_text = "Remove empty spaces on tracks" };
        gap_b.clicked.connect (() => close_all_gaps ());
        var aud_b = new Gtk.Button.with_label ("+ Media") { tooltip_text = "Add video, photo, or audio file to timeline" };
        aud_b.clicked.connect (add_media_dialog);
        zin_b = new Gtk.Button.from_icon_name ("zoom-in-symbolic") { tooltip_text = "Zoom In" };
        zin_b.clicked.connect (() => zoom_around_playhead (1.25));
        zout_b = new Gtk.Button.from_icon_name ("zoom-out-symbolic") { tooltip_text = "Zoom Out" };
        zout_b.clicked.connect (() => zoom_around_playhead (0.8));
        bar.append (new_b); bar.append (open_b); bar.append (save_b); bar.append (save_as_b);
        bar.append (new Gtk.Separator (Gtk.Orientation.VERTICAL));
        bar.append (undo_b); bar.append (redo_b);
        bar.append (new Gtk.Separator (Gtk.Orientation.VERTICAL));
        var paste_fx_b = new Gtk.Button.with_label ("Paste FX") { tooltip_text = "Paste copied filter to selected clip(s)" };
        paste_fx_b.clicked.connect (paste_filter_to_selected);
        bar.append (split_b); bar.append (trans_b); bar.append (del_b); bar.append (gap_b); bar.append (paste_fx_b); bar.append (aud_b);
        bar.append (new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) { hexpand = true });
        follow_btn = new Gtk.ToggleButton.with_label ("Follow") { active = true, tooltip_text = "Auto-scroll timeline with playhead" };
        fit_b = new Gtk.Button.with_label ("Fit") { tooltip_text = "Fit entire timeline to window" };
        fit_b.clicked.connect (() => canvas.zoom_to_fit (timeline_scroll.get_width ()));
        var exp_b = new Gtk.Button.with_label ("Export...") { tooltip_text = "Render timeline to MP4, MKV, or WebM" };
        exp_b.add_css_class ("suggested-action");
        exp_b.clicked.connect (open_export_dialog);
        var cfg = AppConfig.get_default ();
        pv_qual_dd = new Gtk.DropDown.from_strings ({ "360p Fast", "480p Mid", "720p HD" }) { selected = cfg.preview_quality, tooltip_text = "Live Preview Resolution" };
        pv_qual_dd.focusable = false;
        pv_qual_dd.notify["selected"].connect (() => {
            cfg.preview_quality = (int) pv_qual_dd.selected;
            cfg.save ();
            stop ();
            rebuild_ges_timeline ();
        });
        proxy_btn = new Gtk.ToggleButton.with_label ("Proxy") { active = cfg.use_proxies, tooltip_text = "Use fast low-res proxy files for smooth editing (Export always uses originals)" };
        proxy_btn.focusable = false;
        proxy_btn.toggled.connect (() => {
            cfg.use_proxies = proxy_btn.active;
            cfg.save ();
            if (cfg.use_proxies) trigger_proxy_generation ();
            else { stop (); rebuild_ges_timeline (); }
        });
        bar.append (pv_qual_dd); bar.append (proxy_btn); bar.append (follow_btn); 
        bar.append (new Gtk.Separator (Gtk.Orientation.VERTICAL));
        bar.append (exp_b);
        Gtk.Button[] tbtns = { new_b, open_b, save_b, save_as_b, undo_b, redo_b, split_b, trans_b, del_b, gap_b, paste_fx_b, aud_b, exp_b };
        foreach (var tb in tbtns) tb.focusable = false;
        follow_btn.focusable = false;
        return bar;
    }

    private Gtk.Widget build_top_monitor_and_inspector () {
        var hpaned = new Gtk.Paned (Gtk.Orientation.HORIZONTAL) { position = 760, wide_handle = true, shrink_start_child = false, shrink_end_child = false };
        var mon_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        mon_box.add_css_class ("black-stage");
        var mon_ov = new Gtk.Overlay () { hexpand = true, vexpand = true, margin_start = 10, margin_end = 10, margin_top = 8, margin_bottom = 4 };
        monitor_pic = new Gtk.Picture () { hexpand = true, vexpand = true, can_shrink = true, content_fit = Gtk.ContentFit.CONTAIN };
        mon_ov.set_child (monitor_pic);
        var frame_guide = new Gtk.DrawingArea () { hexpand = true, vexpand = true, can_target = false };
        frame_guide.set_draw_func ((area, cr, w, h) => {
            double fw = double.min ((double) w, (double) h * (16.0 / 9.0));
            double fh = fw * (9.0 / 16.0);
            double fx = ((double) w - fw) * 0.5;
            double fy = ((double) h - fh) * 0.5;
            cr.set_source_rgba (0.45, 0.48, 0.54, 0.9);
            cr.set_line_width (1.5);
            cr.rectangle (fx + 0.75, fy + 0.75, double.max (1, fw - 1.5), double.max (1, fh - 1.5));
            cr.stroke ();
        });
        mon_ov.add_overlay (frame_guide);
        var mon_scroll = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL);
        mon_scroll.scroll.connect ((dx, dy) => {
            if (filter_panel != null && filter_panel.get_active_transform () != null) {
                filter_panel.apply_monitor_zoom (dy < 0 ? 0.05 : -0.05);
                return true;
            }
            return false;
        });
        mon_ov.add_controller (mon_scroll);
        var mon_drag = new Gtk.GestureDrag () { button = 1 };
        mon_drag.drag_begin.connect ((x, y) => {
            mon_last_dx = 0.0; mon_last_dy = 0.0;
            if (filter_panel != null && filter_panel.get_active_transform () != null) {
                filter_panel.apply_monitor_pan (0.0, 0.0, true);
            }
        });
        mon_drag.drag_update.connect ((ox, oy) => {
            if (filter_panel != null && filter_panel.get_active_transform () != null) {
                double fw = double.min ((double) mon_ov.get_width (), (double) mon_ov.get_height () * (16.0 / 9.0));
                double scale = (fw > 50.0) ? (1920.0 / fw) : 1.0;
                double ddx = (ox - mon_last_dx) * scale;
                double ddy = (oy - mon_last_dy) * scale;
                mon_last_dx = ox; mon_last_dy = oy;
                filter_panel.apply_monitor_pan (ddx, ddy, false);
            }
        });
        mon_ov.add_controller (mon_drag);
        loading_overlay = new Gtk.Box (Gtk.Orientation.VERTICAL, 10) { halign = Gtk.Align.CENTER, valign = Gtk.Align.CENTER, visible = false };
        loading_spinner = new Gtk.Spinner () { width_request = 48, height_request = 48 };
        var load_lbl = new Gtk.Label ("<b>Building Timeline Preview...</b>") { use_markup = true };
        loading_overlay.append (loading_spinner); loading_overlay.append (load_lbl);
        mon_ov.add_overlay (loading_overlay);
        mon_box.append (mon_ov);
        var ctrl = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8) { margin_start = 10, margin_end = 10, margin_top = 6, margin_bottom = 6 };
        var start_b = new Gtk.Button.from_icon_name ("media-skip-backward-symbolic") { tooltip_text = "Jump to Start" };
        start_b.clicked.connect (() => seek_to (0.0));
        play_btn = new Gtk.Button.from_icon_name ("media-playback-start-symbolic") { tooltip_text = "Play / Pause (Space)" };
        play_btn.clicked.connect (toggle_play);
        timecode_label = new Gtk.Label ("00:00:00.00") { hexpand = true, xalign = 0.0f };
        vu_meter = new Gtk.DrawingArea () { width_request = 170, height_request = 18, valign = Gtk.Align.CENTER, tooltip_text = "Audio Output Peak Level (dB)" };
        vu_meter.set_draw_func (draw_vu_meter);
        ctrl.append (start_b); ctrl.append (play_btn); ctrl.append (timecode_label); ctrl.append (vu_meter);
        mon_box.append (ctrl);
        hpaned.set_start_child (mon_box);
        hpaned.set_end_child (build_clip_inspector ());
        return hpaned;
    }

    private Gtk.Widget build_clip_inspector () {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8) { margin_start = 10, margin_end = 10, margin_top = 10, margin_bottom = 10 };
        box.append (new Gtk.Label ("<b>Clip Properties &amp; Filters</b>") { use_markup = true, xalign = 0.0f });
        clip_info_label = new Gtk.Label ("Select a clip on the timeline") { xalign = 0.0f, wrap = true };
        box.append (clip_info_label);
        box.append (new Gtk.Label ("<b>Duration (seconds)</b>") { use_markup = true, xalign = 0.0f, margin_top = 6 });
        dur_spin = new Gtk.SpinButton.with_range (0.2, 300.0, 0.5) { digits = 1, value = 5.0 };
        dur_spin.value_changed.connect (() => {
            if (updating_ui || canvas.selected_clip == null) return;
            double max_d = canvas.selected_clip.is_image ? 300.0 : ((canvas.selected_clip.source_duration_sec - canvas.selected_clip.in_point_sec) / canvas.selected_clip.speed);
            canvas.selected_clip.duration_sec = dur_spin.value.clamp (0.2, double.max (0.2, max_d));
            canvas.update_canvas_width (); canvas.queue_draw (); schedule_ges_rebuild ();
        });
        box.append (dur_spin);
        box.append (new Gtk.Label ("<b>Playback Speed</b>") { use_markup = true, xalign = 0.0f, margin_top = 6 });
        speed_dd = new Gtk.DropDown.from_strings ({ "0.25x", "0.5x", "1.0x", "1.5x", "2.0x" }) { selected = 2 };
        speed_dd.notify["selected"].connect (() => {
            if (updating_ui || canvas.selected_clip == null || canvas.selected_clip.is_image) return;
            double[] rates = { 0.25, 0.5, 1.0, 1.5, 2.0 };
            double old_sp = canvas.selected_clip.speed;
            double new_sp = rates[speed_dd.selected];
            canvas.selected_clip.duration_sec = canvas.selected_clip.duration_sec * (old_sp / new_sp);
            canvas.selected_clip.speed = new_sp;
            canvas.update_canvas_width (); canvas.queue_draw (); schedule_ges_rebuild ();
        });
        box.append (speed_dd);
        box.append (new Gtk.Label ("<b>Clip Volume</b>") { use_markup = true, xalign = 0.0f });
        vol_scale = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0.0, 1.5, 0.05) { draw_value = true };
        vol_scale.set_value (1.0);
        vol_scale.value_changed.connect (() => {
            if (updating_ui || canvas.selected_clip == null) return;
            canvas.selected_clip.volume = vol_scale.get_value ();
            schedule_live_update ();
        });
        box.append (vol_scale);
        var insp_scroll = new Gtk.ScrolledWindow () { width_request = 330, child = box };
        filter_panel = new ClipFilterPanel (project);
        filter_panel.filters_changed.connect (() => { canvas.queue_draw (); schedule_ges_rebuild (); });
        filter_panel.live_values_changed.connect (() => { schedule_live_update (); });
        filter_panel.filter_copied.connect ((fn) => notify_msg (@"Copied filter: $(fn)"));
        filter_panel.seek_clip_point.connect ((t) => {
            canvas.playhead_sec = double.max (0.0, t);
            update_timecode_label (canvas.playhead_sec);
            canvas.queue_draw ();
            if (rebuild_timer_id == 0 && ges_pipeline != null) seek_to (canvas.playhead_sec);
        });
        filter_panel.filter_added.connect (() => {
            Timeout.add (60, () => {
                var adj = insp_scroll.get_vadjustment ();
                if (adj != null) adj.value = adj.upper;
                return false;
            });
        });
        box.append (filter_panel);
        return insp_scroll;
    }
    private void set_loading (bool active) {
        loading_overlay.visible = active;
        if (active) loading_spinner.start (); else loading_spinner.stop ();
    }

    public void add_clips_from_library (VideoItem[] items) {
        VideoItem[] copy = {};
        foreach (var x in items) copy += x;
        int tot = copy.length;
        if (tot == 0) return;
        set_loading (true);
        if (on_timeline_progress != null) on_timeline_progress (0, tot, "Adding to Timeline");
        int idx = 0;
        Idle.add (() => {
            if (idx < tot) {
                project.add_from_library (copy[idx]);
                idx++;
                if (on_timeline_progress != null) on_timeline_progress (idx, tot, "Adding to Timeline");
                return true;
            }
            if (canvas.selected_clip == null && project.clips.size > 0) {
                canvas.selected_clip = project.clips[0];
                on_clip_selected (canvas.selected_clip);
            }
            canvas.grab_focus ();
            canvas.zoom_to_fit (timeline_scroll.get_width ());
            rebuild_ges_timeline (); trigger_proxy_generation ();
            if (on_timeline_progress != null) on_timeline_progress (0, 0, "");
            return false;
        });
    }

    public void split_at_playhead () {
        if (canvas.selected_clip == null) {
            foreach (var c in project.clips) {
                if (canvas.playhead_sec > c.start_sec + 0.1 && canvas.playhead_sec < c.end_sec () - 0.1) {
                    canvas.selected_clip = c; break;
                }
            }
        }
        if (canvas.selected_clip == null) { notify_msg ("Select a clip and place playhead inside it"); return; }
        project.push_undo ();
        var right = project.split_clip (canvas.selected_clip, canvas.playhead_sec);
        if (right != null) {
            canvas.selected_clip = right;
            on_clip_selected (right);
            canvas.queue_draw ();
            rebuild_ges_timeline ();
            notify_msg ("Clip split");
        } else {
            notify_msg ("Place red playhead inside selected clip to split");
        }
    }

    public void close_gap_at (int tr, double time_sec) {
        project.push_undo ();
        double prev_end = 0.0;
        double next_start = double.INFINITY;
        foreach (var c in project.clips) {
            if (c.track_index != tr) continue;
            if (c.end_sec () <= time_sec + 0.01 && c.end_sec () > prev_end) prev_end = c.end_sec ();
            if (c.start_sec >= time_sec - 0.01 && c.start_sec < next_start) next_start = c.start_sec;
        }
        double gap = next_start - prev_end;
        if (gap > 0.05 && next_start < double.INFINITY) {
            foreach (var c in project.clips) {
                if (c.track_index == tr && c.start_sec >= next_start - 0.01) c.start_sec = double.max (0.0, c.start_sec - gap);
            }
            canvas.update_canvas_width (); canvas.queue_draw (); schedule_ges_rebuild ();
            notify_msg ("Gap closed");
        }
    }

    public void close_all_gaps () {
        project.push_undo ();
        for (int tr = 0; tr < 3; tr++) {
            var list = new Gee.ArrayList<TimelineClip> ();
            foreach (var c in project.clips) if (c.track_index == tr) list.add (c);
            list.sort ((a, b) => (a.start_sec < b.start_sec) ? -1 : (a.start_sec > b.start_sec ? 1 : 0));
            double cursor = 0.0;
            foreach (var c in list) {
                if (c.start_sec > cursor) c.start_sec = cursor;
                cursor = double.max (cursor, c.end_sec ());
            }
        }
        canvas.update_canvas_width (); canvas.queue_draw (); schedule_ges_rebuild ();
        notify_msg ("All gaps closed");
    }

    private void show_empty_space_menu (int tr, double time_sec, double x, double y) {
        var pop = new Gtk.Popover () { has_arrow = false };
        pop.closed.connect (() => pop.unparent ());
        pop.set_parent (canvas);
        pop.set_pointing_to ({ (int) x, (int) y, 1, 1 });
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) { width_request = 190, margin_start = 4, margin_end = 4, margin_top = 4, margin_bottom = 4 };
        var b1 = new Gtk.Button.with_label ("Close This Gap"); b1.add_css_class ("flat");
        b1.clicked.connect (() => { pop.popdown (); Idle.add (() => { close_gap_at (tr, time_sec); return false; }); });
        var b2 = new Gtk.Button.with_label ("Close All Gaps"); b2.add_css_class ("flat");
        b2.clicked.connect (() => { pop.popdown (); Idle.add (() => { close_all_gaps (); return false; }); });
        box.append (b1); box.append (b2);
        pop.set_child (box); pop.popup ();
    }

    public void ripple_delete_selected_clip () {
        if (canvas.selected_clip == null) return;
        project.push_undo ();
        var target = canvas.selected_clip;
        double gap = target.duration_sec;
        double cut_start = target.start_sec;
        int tr = target.track_index;
        project.clips.remove (target);
        foreach (var c in project.clips) {
            if (c.track_index == tr && c.start_sec > cut_start) c.start_sec = double.max (0.0, c.start_sec - gap);
        }
        canvas.selected_clip = null;
        on_clip_selected (null);
        canvas.update_canvas_width ();
        canvas.queue_draw ();
        rebuild_ges_timeline ();
        notify_msg ("Ripple deleted");
    }

    private void show_clip_menu (TimelineClip clip, double x, double y) {
        var pop = new Gtk.Popover () { has_arrow = false };
        pop.closed.connect (() => pop.unparent ());
        pop.set_parent (canvas);
        pop.set_pointing_to ({ (int) x, (int) y, 1, 1 });
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) { width_request = 210, margin_start = 4, margin_end = 4, margin_top = 4, margin_bottom = 4 };
        var b_gap = new Gtk.Button.with_label ("Insert Gap Before Clip..."); b_gap.add_css_class ("flat");
        b_gap.clicked.connect (() => { pop.popdown (); Idle.add (() => { show_insert_gap_dialog (clip); return false; }); });
        var b0 = new Gtk.Button.with_label ("Merge with Next Clip"); b0.add_css_class ("flat");
        b0.clicked.connect (() => { pop.popdown (); Idle.add (() => { merge_selected_clip (); return false; }); });
        var b1 = new Gtk.Button.with_label ("Split at Playhead (S)"); b1.add_css_class ("flat");
        b1.clicked.connect (() => { pop.popdown (); Idle.add (() => { split_at_playhead (); return false; }); });
        var b_pfx = new Gtk.Button.with_label ("Paste Filter to Selected") { sensitive = (ClipFilterPanel.copied_filter != null) }; b_pfx.add_css_class ("flat");
        b_pfx.clicked.connect (() => { pop.popdown (); Idle.add (() => { paste_filter_to_selected (); return false; }); });
        var b2 = new Gtk.Button.with_label ("Remove Selected (Del)"); b2.add_css_class ("flat");
        b2.clicked.connect (() => { pop.popdown (); Idle.add (() => { delete_selected_clip (); return false; }); });
        var b3 = new Gtk.Button.with_label ("Ripple Delete (Shift+Del)"); b3.add_css_class ("flat");
        b3.clicked.connect (() => { pop.popdown (); Idle.add (() => { ripple_delete_selected_clip (); return false; }); });
        var b4 = new Gtk.Button.with_label ("Close All Gaps"); b4.add_css_class ("flat");
        b4.clicked.connect (() => { pop.popdown (); Idle.add (() => { close_all_gaps (); return false; }); });
        box.append (b1); box.append (b0); box.append (b_gap); box.append (b_pfx); box.append (b2); box.append (b3); box.append (b4);
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        var b_tr = new Gtk.Button.with_label ("Add / Edit Transition..."); b_tr.add_css_class ("flat");
        b_tr.clicked.connect (() => { pop.popdown (); Idle.add (() => { canvas.selected_clip = clip; open_transition_for_selected (); return false; }); });
        box.append (b_tr);
        pop.set_child (box); pop.popup ();
    }

    public void undo_action () {
        int sel_idx = (canvas.selected_clip != null) ? project.clips.index_of (canvas.selected_clip) : -1;
        if (project.undo ()) {
            notify_msg ("Undo");
            canvas.selected_clip = (sel_idx >= 0 && sel_idx < project.clips.size) ? project.clips[sel_idx] : null;
            on_clip_selected (canvas.selected_clip);
            canvas.update_canvas_width (); canvas.queue_draw (); rebuild_ges_timeline ();
        }
    }

    public void redo_action () {
        int sel_idx = (canvas.selected_clip != null) ? project.clips.index_of (canvas.selected_clip) : -1;
        if (project.redo ()) {
            notify_msg ("Redo");
            canvas.selected_clip = (sel_idx >= 0 && sel_idx < project.clips.size) ? project.clips[sel_idx] : null;
            on_clip_selected (canvas.selected_clip);
            canvas.update_canvas_width (); canvas.queue_draw (); rebuild_ges_timeline ();
        }
    }

    private void add_media_dialog () {
        var dlg = new Gtk.FileDialog () { title = "Add Video, Photo, or Audio File" };
        dlg.open.begin (get_root () as Gtk.Window, null, (obj, res) => {
            try {
                var f = dlg.open.end (res);
                string? p = (f != null) ? f.get_path () : null;
                if (p != null && MediaScanner.is_media_file (p)) {
                    string bn = Path.get_basename (p);
                    var it = new VideoItem () { file_path = p, folder_path = Path.get_dirname (p), file_name = bn, is_audio = MediaScanner.is_audio_file (bn), is_image = MediaScanner.is_image_file (bn) };
                    MediaScanner.probe_metadata (it);
                    project.push_undo ();
                    add_clips_from_library ({ it });
                    notify_msg ("Media added to timeline");
                }
            } catch (Error e) {}
        });
    }

    public void seek_relative (double delta) {
        seek_to (double.max (0.0, canvas.playhead_sec + delta));
        canvas.queue_draw ();
    }

    public void step_preview_rate (int delta) {
        double[] rates = { 0.5, 1.0, 1.5, 2.0 };
        int cur = 1;
        for (int i = 0; i < rates.length; i++) if (Math.fabs (preview_rate - rates[i]) < 0.05) cur = i;
        preview_rate = rates[(cur + delta).clamp (0, rates.length - 1)];
        if (ges_pipeline != null) {
            int64 pos = 0;
            ges_pipeline.query_position (Gst.Format.TIME, out pos);
            ges_pipeline.seek (preview_rate, Gst.Format.TIME, Gst.SeekFlags.FLUSH | Gst.SeekFlags.KEY_UNIT, Gst.SeekType.SET, pos, Gst.SeekType.NONE, -1);
        }
        notify_msg (@"Timeline speed: $(preview_rate)x");
    }

    public void merge_selected_clip () {
        if (canvas.selected_clip == null) return;
        if (project.merge_with_next (canvas.selected_clip)) {
            on_clip_selected (canvas.selected_clip);
            canvas.update_canvas_width (); canvas.queue_draw (); rebuild_ges_timeline ();
            notify_msg ("Clips merged");
        } else notify_msg ("No adjacent matching clip to merge");
    }

    private bool auto_save_timer () {
        if (project.clips.size > 0) {
            string auto_path = (project.project_path != "") ? (project.project_path + ".autosave") : Path.build_filename (Environment.get_user_cache_dir (), "cinestudio", "autosave.cinestudio");
            DirUtils.create_with_parents (Path.get_dirname (auto_path), 0755);
            try { FileUtils.set_contents (auto_path, project.serialize_state (true)); } catch (Error e) {}
        }
        return true;
    }

    public void paste_filter_to_selected () {
        var src_f = ClipFilterPanel.copied_filter;
        if (src_f == null) { notify_msg ("No filter copied yet"); return; }
        var targets = new Gee.ArrayList<TimelineClip> ();
        foreach (var c in canvas.selected_clips) targets.add (c);
        if (targets.size == 0 && canvas.selected_clip != null) targets.add (canvas.selected_clip);
        if (targets.size == 0) { notify_msg ("Select one or more clips first"); return; }
        project.push_undo ();
        int applied = 0;
        foreach (var t in targets) {
            bool is_aud = (t.track_index == 2 || MediaScanner.is_audio_file (t.file_path));
            if (is_aud && src_f.filter_type != "audio_fade") continue;
            if (t.is_image && src_f.filter_type == "audio_fade") continue;
            for (int i = t.filters.size - 1; i >= 0; i--) {
                if (t.filters[i].filter_type == src_f.filter_type) t.filters.remove_at (i);
            }
            t.filters.add (src_f.clone_filter ());
            applied++;
        }
        on_clip_selected (canvas.selected_clip);
        canvas.queue_draw ();
        rebuild_ges_timeline ();
        notify_msg (@"Pasted filter to $(applied) clip(s)");
    }

    public void delete_selected_clip () {
        var targets = new Gee.ArrayList<TimelineClip> ();
        foreach (var c in canvas.selected_clips) targets.add (c);
        if (targets.size == 0 && canvas.selected_clip != null) targets.add (canvas.selected_clip);
        if (targets.size == 0) return;
        project.push_undo ();
        foreach (var t in targets) project.clips.remove (t);
        canvas.selected_clips.clear ();
        canvas.selected_clip = null;
        on_clip_selected (null);
        canvas.update_canvas_width ();
        canvas.queue_draw ();
        rebuild_ges_timeline ();
        notify_msg (@"Removed $(targets.size) clip(s)");
    }

    private void on_clip_selected (TimelineClip? c) {
        updating_ui = true;
        filter_panel.set_clip (c);
        if (c == null) {
            clip_info_label.label = "Select a clip on the timeline";
        } else {
            clip_info_label.label = "%s\nStart: %.2fs • Duration: %.2fs".printf (c.title, c.start_sec, c.duration_sec);
            double[] rates = { 0.25, 0.5, 1.0, 1.5, 2.0 };
            for (int i = 0; i < rates.length; i++) if (Math.fabs (c.speed - rates[i]) < 0.01) speed_dd.selected = i;
            dur_spin.value = c.duration_sec;
            vol_scale.set_value (c.volume);
        }
        updating_ui = false;
    }

    private int preview_w () {
        int q = AppConfig.get_default ().preview_quality;
        return (q == 2) ? 1280 : ((q == 1) ? 854 : 640);
    }

    private int preview_h () {
        int q = AppConfig.get_default ().preview_quality;
        return (q == 2) ? 720 : ((q == 1) ? 480 : 360);
    }

    private void trigger_proxy_generation () {
        if (!AppConfig.get_default ().use_proxies) return;
        ProxyManager.generate_missing_async (project.clips, (n) => {
            if (n > 0) {
                notify_msg (@"Generated $(n) proxy clip(s) — switching to smooth preview");
                stop ();
                rebuild_ges_timeline ();
            }
        });
    }

    public void schedule_live_update () {
        if (ges_timeline == null || ges_pipeline == null) { schedule_ges_rebuild (); return; }
        var sel = canvas.selected_clip;
        if (sel != null) {
            foreach (var fl in sel.filters) {
                if (fl.enabled && (fl.filter_type == "text" || fl.filter_type == "transform" || (fl.animated && fl.filter_type == "color"))) {
                    schedule_ges_rebuild (); return;
                }
            }
        }
        if (live_timer_id != 0) Source.remove (live_timer_id);
        live_timer_id = Timeout.add (120, () => {
            live_timer_id = 0;
            if (ges_timeline == null || ges_pipeline == null) return false;
            foreach (var entry in ges_clip_map.entries) FilterEngine.update_live_properties (entry.value, entry.key, preview_w (), preview_h ());
            seek_to (canvas.playhead_sec);
            return false;
        });
    }

    public void schedule_ges_rebuild () {
        set_loading (true);
        if (rebuild_timer_id != 0) { Source.remove (rebuild_timer_id); rebuild_timer_id = 0; }
        rebuild_timer_id = Timeout.add (350, () => {
            rebuild_timer_id = 0;
            rebuild_ges_timeline ();
            return false;
        });
    }

    private void draw_vu_meter (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        cr.set_source_rgb (0.14, 0.14, 0.17);
        cr.rectangle (0, 0, w, h); cr.fill ();
        double[] chs = { vu_left_db, vu_right_db };
        for (int i = 0; i < 2; i++) {
            double norm = ((chs[i] + 45.0) / 45.0).clamp (0.0, 1.0);
            double bw = norm * (w - 18);
            double by = 2 + i * 8;
            if (chs[i] > -3.0) cr.set_source_rgb (0.95, 0.22, 0.22);
            else if (chs[i] > -12.0) cr.set_source_rgb (0.95, 0.78, 0.15);
            else cr.set_source_rgb (0.20, 0.78, 0.42);
            cr.rectangle (14, by, bw, 5); cr.fill ();
            cr.set_source_rgb (0.75, 0.75, 0.80); cr.set_font_size (8.5);
            cr.move_to (3, by + 5); cr.show_text (i == 0 ? "L" : "R");
        }
    }

    private void attach_vu_bus (GES.Pipeline pipe) {
        try {
            var abin = Gst.parse_bin_from_description ("level name=vu_level post-messages=true interval=50000000 ! audioconvert ! audioresample ! autoaudiosink", true);
            if (abin != null) pipe.preview_set_audio_sink (abin);
        } catch (Error e) {}
        var bus = pipe.get_bus ();
        bus.add_watch (Priority.DEFAULT, (b, msg) => {
            if (msg.type == Gst.MessageType.EOS) {
                if (ges_pipeline != null) ges_pipeline.set_state (Gst.State.PAUSED);
                play_btn.icon_name = "media-playback-start-symbolic";
                vu_left_db = -60.0; vu_right_db = -60.0; vu_meter.queue_draw ();
            } else if (msg.type == Gst.MessageType.ELEMENT) {
                unowned Gst.Structure? st = msg.get_structure ();
                if (st != null && st.get_name () == "level") {
                    unowned GLib.ValueArray? peaks = st.get_value ("peak") as GLib.ValueArray;
                    if (peaks != null && peaks.n_values > 0) {
                        vu_left_db = peaks.get_nth (0).get_double ();
                        vu_right_db = (peaks.n_values > 1) ? peaks.get_nth (1).get_double () : vu_left_db;
                        vu_meter.queue_draw ();
                    }
                }
            }
            return true;
        });
    }

    public void rebuild_ges_timeline () {
        if (ges_pipeline != null) { ges_pipeline.set_state (Gst.State.NULL); ges_pipeline = null; }
        ges_timeline = null;
        if (ges_timeline == null || ges_pipeline == null) {
            ges_timeline = new GES.Timeline.audio_video ();
            ges_timeline.set_auto_transition (true);
            foreach (var tr in ges_timeline.get_tracks ()) {
                if (tr.track_type == GES.TrackType.VIDEO) {
                    tr.set_restriction_caps (Gst.Caps.from_string (@"video/x-raw,format=RGBA,width=$(preview_w ()),height=$(preview_h ()),framerate=25/1"));
                }
            }
            ges_timeline.append_layer ();
            ges_timeline.append_layer ();
            ges_timeline.append_layer ();
            ges_timeline.append_layer ();
            ges_pipeline = new GES.Pipeline ();
            ges_pipeline.set_timeline (ges_timeline);
            persistent_sink = Gst.ElementFactory.make ("gtk4paintablesink", null);
            if (persistent_sink != null) {
                Gdk.Paintable paintable;
                persistent_sink.get ("paintable", out paintable);
                monitor_pic.set_paintable (paintable);
            }
            if (persistent_sink != null) ges_pipeline.preview_set_video_sink (persistent_sink);
            attach_vu_bus (ges_pipeline);
        }
        ges_pipeline.set_state (Gst.State.PAUSED);
        play_btn.icon_name = "media-playback-start-symbolic";
        vu_left_db = -60.0; vu_right_db = -60.0; vu_meter.queue_draw ();
        var layers = ges_timeline.get_layers ();
        foreach (var layer in layers) {
            while (layer.get_clips ().length () > 0) {
                var old_c = layer.get_clips ().nth_data (0);
                if (old_c != null) layer.remove_clip (old_c);
                else break;
            }
        }
        ges_clip_map.clear ();
        var l_txt = layers.nth_data (0);
        var l_v2 = layers.nth_data (1);
        var l_v1 = layers.nth_data (2);
        var l_a1 = layers.nth_data (3);
        FilterEngine.populate_text_layer (l_txt, project, preview_w (), preview_h ());
        foreach (var c in project.clips) {
            if (!FileUtils.test (c.file_path, FileTest.EXISTS)) continue;
            try {
                string play_p = ProxyManager.resolve_playback_path (c);
                bool baked = false;
                var f_tr = FilterEngine.find_filter (c, "transform");
                if (c.is_image && f_tr != null && f_tr.enabled && f_tr.animated) {
                    string? kb_p = ProxyManager.render_animated_photo_video (c, f_tr, preview_w (), preview_h (), 25);
                    if (kb_p != null) { play_p = kb_p; baked = true; }
                }
                string uri = Filename.to_uri (play_p);
                GES.UriClip? clip = null;
                try {
                    var asset = new GES.UriClipAsset.request_sync (uri);
                    if (asset != null) clip = asset.extract () as GES.UriClip;
                } catch (Error ae) {}
                if (clip == null) clip = new GES.UriClip (uri);
                if (clip == null) continue;
                clip.set_start ((Gst.ClockTime) (c.start_sec * Gst.SECOND));
                clip.set_inpoint ((Gst.ClockTime) (c.in_point_sec * Gst.SECOND));
                clip.set_duration ((Gst.ClockTime) (c.duration_sec * Gst.SECOND));
                if (c.track_index == 0) l_v2.add_clip (clip);
                else if (c.track_index == 2) l_a1.add_clip (clip);
                else l_v1.add_clip (clip);
                ges_clip_map[c] = clip;
                if (baked) clip.set_data<bool> ("baked_kb", true);
                FilterEngine.apply_clip_filters (clip, c, preview_w (), preview_h ());
            } catch (Error e) {}
        }
        ges_timeline.commit ();
        FilterEngine.configure_transitions (ges_timeline, project);
        Gst.State st, pend;
        ges_pipeline.set_state (Gst.State.PAUSED);
        ges_pipeline.get_state (out st, out pend, 1000 * Gst.MSECOND);
        last_seek_us = 0;
        ignore_pos_until_us = get_monotonic_time () + 250000;
        ges_pipeline.seek_simple (Gst.Format.TIME, Gst.SeekFlags.FLUSH | Gst.SeekFlags.ACCURATE, (int64) (canvas.playhead_sec * Gst.SECOND));
        Timeout.add (300, () => { set_loading (false); return false; });
    }

    public void toggle_play () {
        if (rebuild_timer_id != 0) { Source.remove (rebuild_timer_id); rebuild_timer_id = 0; rebuild_ges_timeline (); }
        if (ges_pipeline == null && project.clips.size > 0) rebuild_ges_timeline ();
        if (ges_pipeline == null) return;
        Gst.State st, pend;
        ges_pipeline.get_state (out st, out pend, 0);
        if (play_btn.icon_name == "media-playback-pause-symbolic") {
            ges_pipeline.set_state (Gst.State.PAUSED);
            vu_left_db = -60.0; vu_right_db = -60.0; vu_meter.queue_draw ();
            play_btn.icon_name = "media-playback-start-symbolic";
        } else {
            double start_at = (canvas.playhead_sec >= project.total_duration () - 0.05) ? 0.0 : canvas.playhead_sec;
            canvas.playhead_sec = start_at;
            ignore_pos_until_us = get_monotonic_time () + 220000;
            ges_pipeline.seek_simple (Gst.Format.TIME, Gst.SeekFlags.FLUSH | Gst.SeekFlags.ACCURATE, (int64) (start_at * Gst.SECOND));
            ges_pipeline.set_state (Gst.State.PLAYING);
            play_btn.icon_name = "media-playback-pause-symbolic";
        }
    }

    private int64 last_seek_us = 0;

    private void zoom_around_playhead (double factor) {
        var adj = timeline_scroll.get_hadjustment ();
        double rel_x = (adj != null) ? (canvas.playhead_sec * canvas.px_per_sec - adj.value) : 200.0;
        canvas.px_per_sec = (canvas.px_per_sec * factor).clamp (10.0, 220.0);
        canvas.update_canvas_width ();
        canvas.queue_draw ();
        if (adj != null) {
            Idle.add (() => {
                programmatic_scroll = true;
                adj.value = (canvas.playhead_sec * canvas.px_per_sec - rel_x).clamp (0.0, double.max (0.0, adj.upper - adj.page_size));
                programmatic_scroll = false;
                return false;
            });
        }
    }

    public void seek_to (double sec) {
        int64 now = get_monotonic_time ();
        ignore_pos_until_us = now + 200000;
        canvas.playhead_sec = double.max (0.0, sec);
        update_timecode_label (canvas.playhead_sec);
        if (ges_pipeline != null && (now - last_seek_us) > 40000) {
            last_seek_us = now;
            ges_pipeline.seek_simple (Gst.Format.TIME, Gst.SeekFlags.FLUSH | Gst.SeekFlags.KEY_UNIT, (int64) (canvas.playhead_sec * Gst.SECOND));
        }
    }

    public void stop () {
        if (ges_pipeline != null) { ges_pipeline.set_state (Gst.State.NULL); ges_pipeline = null; }
        vu_left_db = -60.0; vu_right_db = -60.0; vu_meter.queue_draw ();
        play_btn.icon_name = "media-playback-start-symbolic";
    }

    private void update_timecode_label (double sec) {
        int tot = (int) sec;
        int cs = (int) ((sec - tot) * 100);
        timecode_label.label = "%02d:%02d:%02d.%02d".printf (tot / 3600, (tot % 3600) / 60, tot % 60, cs);
    }

    private bool update_playhead_timer () {
        if (ges_pipeline != null) {
            Gst.State st, pend;
            ges_pipeline.get_state (out st, out pend, 0);
            if (st == Gst.State.PLAYING || play_btn.icon_name == "media-playback-pause-symbolic") {
                int64 pos = 0;
                if (ges_pipeline.query_position (Gst.Format.TIME, out pos)) {
                    canvas.playhead_sec = (double) pos / Gst.SECOND;
                    update_timecode_label (canvas.playhead_sec);
                    if (follow_btn.active) {
                        var adj = timeline_scroll.get_hadjustment ();
                        if (adj != null && adj.page_size > 10.0) {
                            double px = canvas.playhead_sec * canvas.px_per_sec;
                            double max_v = double.max (0.0, canvas.get_width () - adj.page_size);
                            if (px > adj.value + adj.page_size * 0.7 || px < adj.value) {
                                adj.value = (px - adj.page_size * 0.35).clamp (0.0, max_v);
                            }
                        }
                    }
                    canvas.queue_draw ();
                }
            }
        }
        return true;
    }

    public signal void project_title_changed (string title);

    private void update_project_title () {
        if (project_name_label == null) return;
        string name = (project.project_path != "") ? Path.get_basename (project.project_path) : "Untitled Project";
        project_title_changed (name);
    }

    private void save_project_direct () {
        if (project.project_path != "") {
            int cp = project.collect_external_media (project.project_path);
            project.save_to_file (project.project_path); update_project_title ();
            notify_msg (cp > 0 ? @"Saved (copied $(cp) external media)" : "Project saved");
        } else {
            save_project_dialog ();
        }
    }

    private void show_insert_gap_dialog (TimelineClip target) {
        var dlg = new Adw.Window () { transient_for = get_root () as Gtk.Window, modal = true, title = "Insert Gap", default_width = 320, default_height = 160 };
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10) { margin_start = 16, margin_end = 16, margin_top = 16, margin_bottom = 16 };
        box.append (new Gtk.Label ("Gap duration in seconds:") { xalign = 0.0f });
        var sp = new Gtk.SpinButton.with_range (0.2, 60.0, 0.5) { digits = 1, value = 2.0, activates_default = true };
        var ok = new Gtk.Button.with_label ("Insert Gap"); ok.add_css_class ("suggested-action");
        var sp_kc = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        sp_kc.key_pressed.connect ((kv, kc, st) => {
            if (kv == Gdk.Key.Return || kv == Gdk.Key.KP_Enter) { ok.clicked (); return true; }
            return false;
        });
        sp.add_controller (sp_kc);
        ok.clicked.connect (() => {
            sp.update (); double g = sp.value;
            double cut_t = target.start_sec;
            project.push_undo ();
            foreach (var c in project.clips) {
                if (c == target || c.start_sec >= cut_t - 0.01) c.start_sec += g;
            }
            dlg.close ();
            canvas.update_canvas_width (); canvas.queue_draw (); rebuild_ges_timeline ();
            notify_msg (@"Inserted $(g)s gap");
        });
        box.append (sp); box.append (ok);
        dlg.set_default_widget (ok); dlg.set_content (box); dlg.present ();
    }

    private void save_project_dialog () {
        var dlg = new Gtk.FileDialog () { title = "Save CineStudio Project", initial_name = "project.cinestudio" };
        dlg.save.begin (get_root () as Gtk.Window, null, (obj, res) => {
            try {
                var f = dlg.save.end (res);
                if (f != null && f.get_path () != null) { int cp = project.collect_external_media (f.get_path ()); project.save_to_file (f.get_path ()); update_project_title (); notify_msg (cp > 0 ? @"Project saved (copied $(cp) external media file(s))" : "Project saved"); }
            } catch (Error e) {}
        });
    }

    private void open_transition_for_selected () {
        var sel = canvas.selected_clip;
        if (sel == null || sel.track_index == 2) { notify_msg ("Select a video or image clip on V1 or V2 first"); return; }
        var next_c = FilterEngine.find_next_on_track (project, sel);
        if (next_c != null && double.min (sel.end_sec (), next_c.end_sec ()) > double.max (sel.start_sec, next_c.start_sec) + 0.05) {
            show_transition_dialog (sel, next_c);
            return;
        }
        if (next_c == null) { notify_msg ("No following clip on the same track"); return; }
        double dur = double.min (1.0, double.min (sel.duration_sec * 0.45, next_c.duration_sec * 0.45));
        if (dur < 0.2) { notify_msg ("Clips are too short for a transition"); return; }
        project.push_undo ();
        double shift = next_c.start_sec - (sel.end_sec () - dur);
        foreach (var c in project.clips) if (c.track_index == sel.track_index && c.start_sec >= next_c.start_sec - 0.01) c.start_sec -= shift;
        sel.transition_type = "crossfade"; next_c.transition_type = "crossfade";
        canvas.update_canvas_width (); canvas.queue_draw (); rebuild_ges_timeline ();
        show_transition_dialog (sel, next_c);
    }

    private void show_transition_dialog (TimelineClip left_c, TimelineClip right_c) {
        var dlg = new Adw.Window () { transient_for = get_root () as Gtk.Window, modal = true, title = "Clip Transition", default_width = 380, default_height = 230 };
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12) { margin_start = 18, margin_end = 18, margin_top = 16, margin_bottom = 16 };
        box.append (new Gtk.Label (@"<b>$(Path.get_basename (left_c.file_path))  →  $(Path.get_basename (right_c.file_path))</b>") { use_markup = true, ellipsize = Pango.EllipsizeMode.MIDDLE, xalign = 0.0f });
        string[] labels = { "Crossfade (Dissolve)", "Wipe Left → Right", "Barn Door Vertical", "Wipe Top → Bottom", "Barn Door Horizontal", "Box Iris", "Clock Wipe" };
        string[] ids = { "crossfade", "wipe_lr", "wipe_rl", "wipe_tb", "wipe_bt", "iris", "clock" };
        var dd = new Gtk.DropDown.from_strings (labels);
        for (int i = 0; i < ids.length; i++) if (left_c.transition_type == ids[i]) dd.selected = i;
        box.append (dd);
        double cur_ov = (left_c.end_sec () - right_c.start_sec).clamp (0.2, 5.0);
        double max_ov = double.min (5.0, double.min (left_c.duration_sec * 0.8, right_c.duration_sec * 0.8)).clamp (0.2, 5.0);
        var dur_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        dur_row.append (new Gtk.Label ("Duration (s):") { xalign = 0.0f });
        var sp = new Gtk.SpinButton.with_range (0.2, max_ov, 0.1) { digits = 1, value = cur_ov.clamp (0.2, max_ov), hexpand = true };
        dur_row.append (sp); box.append (dur_row);
        var btns = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8) { halign = Gtk.Align.END, margin_top = 6 };
        var rem_b = new Gtk.Button.with_label ("Remove"); rem_b.add_css_class ("destructive-action");
        rem_b.clicked.connect (() => {
            project.push_undo (); double gap = left_c.end_sec () - right_c.start_sec;
            foreach (var c in project.clips) if (c.track_index == left_c.track_index && c.start_sec >= right_c.start_sec - 0.01) c.start_sec += gap;
            left_c.transition_type = "crossfade"; right_c.transition_type = "crossfade";
            dlg.close (); canvas.update_canvas_width (); canvas.queue_draw (); rebuild_ges_timeline ();
        });
        var apply_b = new Gtk.Button.with_label ("Apply"); apply_b.add_css_class ("suggested-action");
        apply_b.clicked.connect (() => {
            sp.update (); project.push_undo (); string chosen = ids[dd.selected];
            left_c.transition_type = chosen; right_c.transition_type = chosen;
            double delta = (left_c.end_sec () - sp.value) - right_c.start_sec;
            foreach (var c in project.clips) if (c.track_index == left_c.track_index && c.start_sec >= right_c.start_sec - 0.01) c.start_sec += delta;
            dlg.close (); canvas.update_canvas_width (); canvas.queue_draw (); rebuild_ges_timeline ();
        });
        btns.append (rem_b); btns.append (apply_b); box.append (btns);
        dlg.set_default_widget (apply_b); dlg.set_content (box); dlg.present ();
    }

    private void open_export_dialog () {
        if (project.clips.size == 0) {
            notify_msg ("Add at least one clip to the timeline before exporting");
            return;
        }
        stop ();
        var dlg = new ExportDialog (get_root () as Gtk.Window, project);
        dlg.present ();
    }

    private void open_project_dialog () {
        var dlg = new Gtk.FileDialog () { title = "Open CineStudio Project" };
        dlg.open.begin (get_root () as Gtk.Window, null, (obj, res) => {
            try {
                var f = dlg.open.end (res);
                if (f != null && f.get_path () != null) {
                    project.load_from_file (f.get_path ()); update_project_title ();
                    canvas.grab_focus (); canvas.update_canvas_width (); canvas.queue_draw (); rebuild_ges_timeline (); trigger_proxy_generation ();
                    notify_msg ("Project loaded");
                }
            } catch (Error e) {}
        });
    }
}
