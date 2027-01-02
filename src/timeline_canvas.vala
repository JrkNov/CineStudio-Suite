public class TimelineCanvas : Gtk.DrawingArea {
    public TimelineProject project;
    public TimelineClip? selected_clip = null;
    public Gee.HashSet<TimelineClip> selected_clips = new Gee.HashSet<TimelineClip> ();
    public double playhead_sec = 0.0;
    public double px_per_sec = 36.0;
    private const double RULER_H = 32.0;
    private const double TRACK_H = 58.0;
    private Gee.HashMap<string, Gdk.Pixbuf?> thumb_cache = new Gee.HashMap<string, Gdk.Pixbuf?> ();

    private int drag_mode = 0;
    private bool drag_moved = false;
    private double drag_start_x = 0.0;
    private double orig_start_sec = 0.0;
    private double orig_in_sec = 0.0;
    private double orig_dur_sec = 0.0;
    private double snap_line_sec = -1.0;
    private double insert_line_sec = -1.0;
    private Gee.HashMap<TimelineClip, double?> orig_s_map = new Gee.HashMap<TimelineClip, double?> ();
    private Gee.HashMap<TimelineClip, double?> orig_e_map = new Gee.HashMap<TimelineClip, double?> ();
    private double hover_x = 200.0;

    public signal void seek_requested (double sec);
    public signal void horizontal_scroll_requested (double delta_px);
    public signal void selection_changed (TimelineClip? clip);
    public signal void transition_clicked (TimelineClip left_clip, TimelineClip right_clip);
    public signal void clip_geometry_changed (TimelineClip clip);
    public signal void timeline_modified ();
    public signal void context_menu_requested (TimelineClip clip, double x, double y);
    public signal void empty_space_menu_requested (int track_idx, double time_sec, double x, double y);

    public TimelineCanvas (TimelineProject proj) {
        project = proj;
        hexpand = true; vexpand = true; focusable = true; can_focus = true;
        set_size_request (600, (int) (RULER_H + 3 * TRACK_H + 12));
        set_draw_func (on_draw);
        setup_interactions ();
    }

    private Gdk.Pixbuf? get_clip_thumb (TimelineClip c) {
        if (thumb_cache.has_key (c.file_path)) return thumb_cache[c.file_path];
        if (c.track_index == 2 || MediaScanner.is_audio_file (c.file_path)) { thumb_cache[c.file_path] = null; return null; }
        string src = c.is_image ? c.file_path : MediaScanner.get_thumb_path (c.file_path);
        if (!c.is_image && !FileUtils.test (src, FileTest.EXISTS)) {
            MediaScanner.ensure_thumbnail (new VideoItem () { file_path = c.file_path, file_name = c.title, is_image = c.is_image });
        }
        if (!FileUtils.test (src, FileTest.EXISTS)) { thumb_cache[c.file_path] = null; return null; }
        try {
            var raw = new Gdk.Pixbuf.from_file (src);
            var rot = c.is_image ? raw.apply_embedded_orientation () : raw;
            int rw = rot.get_width (), rh = rot.get_height ();
            double sc = double.min (68.0 / rw, 44.0 / rh);
            int nw = int.max (1, (int) Math.round (rw * sc));
            int nh = int.max (1, (int) Math.round (rh * sc));
            var pb = rot.scale_simple (nw, nh, Gdk.InterpType.BILINEAR);
            thumb_cache[c.file_path] = pb;
            return pb;
        } catch (Error e) { thumb_cache[c.file_path] = null; return null; }
    }

    public void zoom_to_fit (double viewport_width) {
        double tot = project.total_duration ();
        if (tot <= 0.5) tot = 10.0;
        double avail = double.max (300.0, viewport_width - 40.0);
        px_per_sec = (avail / tot).clamp (22.0, 180.0);
        update_canvas_width ();
        queue_draw ();
    }

    public void ensure_playhead_visible (Gtk.ScrolledWindow sc) {
        var adj = sc.get_hadjustment ();
        if (adj == null) return;
        double px = playhead_sec * px_per_sec;
        double center_offset = adj.page_size * 0.5;
        if (px > center_offset) {
            adj.value = (px - center_offset).clamp (0.0, double.max (0.0, adj.upper - adj.page_size));
        } else if (px < adj.value) {
            adj.value = double.max (0.0, px - 20.0);
        }
    }

    private double find_snap (double candidate, TimelineClip ignore, out bool snapped) {
        snapped = false;
        double thresh = 10.0 / px_per_sec;
        double best = candidate;
        double best_dist = thresh;
        if (Math.fabs (candidate - 0.0) < best_dist) { best = 0.0; best_dist = Math.fabs (candidate); snapped = true; }
        if (Math.fabs (candidate - playhead_sec) < best_dist) { best = playhead_sec; best_dist = Math.fabs (candidate - playhead_sec); snapped = true; }
        foreach (var c in project.clips) {
            if (c == ignore) continue;
            double d1 = Math.fabs (candidate - c.start_sec);
            if (d1 < best_dist) { best = c.start_sec; best_dist = d1; snapped = true; }
            double d2 = Math.fabs (candidate - c.end_sec ());
            if (d2 < best_dist) { best = c.end_sec (); best_dist = d2; snapped = true; }
        }
        return best;
    }
    private void setup_interactions () {
        var motion = new Gtk.EventControllerMotion ();
        motion.motion.connect ((x, y) => {
            hover_x = x;
            int edge;
            var hit = hit_test_clip (x, y, out edge);
            if (hit != null && (edge == 1 || edge == 2)) set_cursor_from_name ("ew-resize");
            else if (hit != null) set_cursor_from_name ("grab");
            else set_cursor_from_name ("default");
        });
        add_controller (motion);

        var rmb = new Gtk.GestureClick () { button = 3, propagation_phase = Gtk.PropagationPhase.CAPTURE };
        rmb.pressed.connect ((n, x, y) => {
            var hadj_keep = get_parent () as Gtk.Viewport;
            double keep_x = (hadj_keep != null && hadj_keep.hadjustment != null) ? hadj_keep.hadjustment.value : -1.0;
            grab_focus ();
            if (keep_x >= 0.0 && hadj_keep != null && hadj_keep.hadjustment != null) hadj_keep.hadjustment.value = keep_x;
            int edge;
            var hit = hit_test_clip (x, y, out edge);
            if (hit != null) {
                if (!selected_clips.contains (hit)) { selected_clips.clear (); selected_clips.add (hit); }
                selected_clip = hit;
                selection_changed (hit);
                queue_draw ();
                rmb.set_state (Gtk.EventSequenceState.CLAIMED);
                context_menu_requested (hit, x, y);
            } else if (y > RULER_H) {
                int tr = ((int) ((y - RULER_H) / TRACK_H)).clamp (0, 2);
                rmb.set_state (Gtk.EventSequenceState.CLAIMED);
                empty_space_menu_requested (tr, x / px_per_sec, x, y);
            }
        });
        add_controller (rmb);

        var scroll = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.BOTH_AXES) { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        scroll.scroll.connect ((dx, dy) => {
            var st = scroll.get_current_event_state ();
            if ((st & Gdk.ModifierType.CONTROL_MASK) != 0) {
                var vp = get_parent () as Gtk.Viewport;
                var adj = (vp != null) ? vp.hadjustment : null;
                double anchor_sec = hover_x / px_per_sec;
                double rel_x = (adj != null) ? (hover_x - adj.value) : 200.0;
                px_per_sec = (px_per_sec * (dy < 0 ? 1.25 : 0.8)).clamp (10.0, 220.0);
                int nw = int.max (700, (int) ((project.total_duration () + 10.0) * px_per_sec));
                set_size_request (nw, (int) (RULER_H + 3 * TRACK_H + 12));
                queue_draw ();
                if (adj != null) {
                    adj.set_upper (double.max (adj.page_size, (double) nw));
                    adj.set_value ((anchor_sec * px_per_sec - rel_x).clamp (0.0, double.max (0.0, (double) nw - adj.page_size)));
                }
                return true;
            }
            double delta = (Math.fabs (dx) > Math.fabs (dy)) ? dx : dy;
            horizontal_scroll_requested (delta * 55.0);
            return true;
        });
        add_controller (scroll);

        var drag = new Gtk.GestureDrag () { button = 1 };
        drag.drag_begin.connect ((x, y) => {
            var hadj_keep = get_parent () as Gtk.Viewport;
            double keep_x = (hadj_keep != null && hadj_keep.hadjustment != null) ? hadj_keep.hadjustment.value : -1.0;
            grab_focus ();
            if (keep_x >= 0.0 && hadj_keep != null && hadj_keep.hadjustment != null) hadj_keep.hadjustment.value = keep_x;
            drag_start_x = x;
            drag_moved = false;
            snap_line_sec = -1.0;
            if (y <= RULER_H) {
                drag_mode = 1;
                playhead_sec = double.max (0.0, x / px_per_sec);
                seek_requested (playhead_sec);
                queue_draw ();
                return;
            }
            int edge;
            var hit = hit_test_clip (x, y, out edge);
            var st = drag.get_current_event_state ();
            bool ctrl = (st & Gdk.ModifierType.CONTROL_MASK) != 0;
            bool shift = (st & Gdk.ModifierType.SHIFT_MASK) != 0;
            if (hit != null && !ctrl && !shift) {
                var partner = FilterEngine.find_overlapping_partner (project, hit);
                if (partner != null) {
                    var lc = (hit.start_sec <= partner.start_sec) ? hit : partner;
                    var rc = (lc == hit) ? partner : hit;
                    double cs = x / px_per_sec;
                    if (cs >= rc.start_sec && cs <= double.min (lc.end_sec (), rc.end_sec ())) {
                        selected_clips.clear (); selected_clips.add (lc); selected_clip = lc;
                        selection_changed (lc); queue_draw (); transition_clicked (lc, rc); return;
                    }
                }
            }
            if (hit != null) {
                if (ctrl) {
                    if (selected_clips.contains (hit)) selected_clips.remove (hit);
                    else selected_clips.add (hit);
                } else if (shift && selected_clip != null) {
                    double t_min = double.min (selected_clip.start_sec, hit.start_sec);
                    double t_max = double.max (selected_clip.end_sec (), hit.end_sec ());
                    foreach (var c in project.clips) {
                        if (c.track_index == hit.track_index && c.start_sec >= t_min - 0.05 && c.end_sec () <= t_max + 0.05) selected_clips.add (c);
                    }
                } else if (!selected_clips.contains (hit)) {
                    selected_clips.clear ();
                    selected_clips.add (hit);
                }
            }
            if (hit != null) {
                selected_clip = hit;
                selection_changed (hit);
            }
            if (hit != null) {
                orig_start_sec = hit.start_sec; orig_in_sec = hit.in_point_sec; orig_dur_sec = hit.duration_sec;
                orig_s_map.clear (); orig_e_map.clear (); foreach (var c in project.clips) { orig_s_map[c] = c.start_sec; orig_e_map[c] = c.end_sec (); }
                drag_mode = (edge == 1) ? 3 : ((edge == 2) ? 4 : 2);
            } else {
                drag_mode = 0;
                playhead_sec = double.max (0.0, x / px_per_sec);
                seek_requested (playhead_sec);
            }
            queue_draw ();
        });
        drag.drag_update.connect ((ox, oy) => {
            if (drag_mode >= 2 && !drag_moved) {
                if (Math.fabs (ox) < 4.0 && Math.fabs (oy) < 4.0) return;
                drag_moved = true;
                project.push_undo ();
            }
            double cur_x = drag_start_x + ox;
            double dt = ox / px_per_sec;
            snap_line_sec = -1.0;
            if (drag_mode == 1) {
                playhead_sec = double.max (0.0, cur_x / px_per_sec);
                seek_requested (playhead_sec);
            } else if (drag_mode == 2 && selected_clip != null) {
                double raw_start = double.max (0.0, orig_start_sec + dt);
                bool sn_start, sn_end;
                double s1 = find_snap (raw_start, selected_clip, out sn_start);
                double s2 = find_snap (raw_start + selected_clip.duration_sec, selected_clip, out sn_end);
                if (sn_start) { selected_clip.start_sec = s1; snap_line_sec = s1; }
                else if (sn_end) { selected_clip.start_sec = double.max (0.0, s2 - selected_clip.duration_sec); snap_line_sec = s2; }
                else selected_clip.start_sec = raw_start;
                if (selected_clip.track_index <= 1) {
                    if (oy < -TRACK_H * 0.5) selected_clip.track_index = 0;
                    else if (oy > TRACK_H * 0.5) selected_clip.track_index = 1;
                }
                if (selected_clip.track_index == 1) {
                    insert_line_sec = selected_clip.start_sec;
                } else { insert_line_sec = -1.0; }
            } else if (drag_mode == 3 && selected_clip != null) {
                double max_trim = orig_dur_sec - 0.2;
                double min_trim = selected_clip.is_image ? -orig_start_sec : -(orig_in_sec / selected_clip.speed);
                double trim = dt.clamp (double.max (-orig_start_sec, min_trim), max_trim);
                bool sn;
                double snapped_s = find_snap (orig_start_sec + trim, selected_clip, out sn);
                if (sn) { trim = (snapped_s - orig_start_sec).clamp (double.max (-orig_start_sec, min_trim), max_trim); snap_line_sec = orig_start_sec + trim; }
                selected_clip.start_sec = orig_start_sec + trim;
                selected_clip.duration_sec = orig_dur_sec - trim;
                if (!selected_clip.is_image) selected_clip.in_point_sec = orig_in_sec + trim * selected_clip.speed;
            } else if (drag_mode == 4 && selected_clip != null) {
                double max_d = selected_clip.is_image ? 300.0 : ((selected_clip.source_duration_sec - selected_clip.in_point_sec) / selected_clip.speed);
                double cand_end = orig_start_sec + (orig_dur_sec + dt).clamp (0.2, double.max (0.2, max_d));
                bool sn;
                double snapped_e = find_snap (cand_end, selected_clip, out sn);
                if (sn) { cand_end = snapped_e; snap_line_sec = snapped_e; }
                selected_clip.duration_sec = (cand_end - orig_start_sec).clamp (0.2, double.max (0.2, max_d));
            }
            if (drag_mode >= 2 && drag_moved && selected_clip != null) clip_geometry_changed (selected_clip);
            queue_draw ();
        });
        drag.drag_end.connect ((ox, oy) => {
            if (drag_mode == 2 && drag_moved && selected_clip != null && selected_clip.track_index == 1) {
                magnetic_reorder_v1 (selected_clip, selected_clip.start_sec);
            }
            snap_line_sec = -1.0;
            insert_line_sec = -1.0;
            if (drag_mode >= 2 && drag_moved) { update_canvas_width (); timeline_modified (); }
            drag_mode = 0;
            drag_moved = false;
            queue_draw ();
        });
        add_controller (drag);
    }

    private void magnetic_reorder_v1 (TimelineClip dragged, double drop_sec) {
        var others = new Gee.ArrayList<TimelineClip> ();
        foreach (var c in project.clips) if (c != dragged && c.track_index == 1) others.add (c);
        others.sort ((a, b) => {
            double sa = orig_s_map.has_key (a) ? orig_s_map[a] : a.start_sec;
            double sb = orig_s_map.has_key (b) ? orig_s_map[b] : b.start_sec;
            return (sa < sb) ? -1 : (sa > sb ? 1 : 0);
        });

        // 1. Compact remaining clips on V1 and preserve only untouched transitions
        var kept_ov = new Gee.HashMap<TimelineClip, double?> ();
        double cur = 0.0;
        for (int i = 0; i < others.size; i++) {
            var c = others[i];
            double ov = 0.0;
            if (i > 0) {
                double pe = orig_e_map.has_key (others[i - 1]) ? orig_e_map[others[i - 1]] : others[i - 1].end_sec ();
                double cs = orig_s_map.has_key (c) ? orig_s_map[c] : c.start_sec;
                if (pe > cs + 0.05 && pe < cs + c.duration_sec * 0.8) {
                    ov = pe - cs;
                    kept_ov[c] = ov;
                } else {
                    others[i - 1].transition_type = "crossfade";
                    c.transition_type = "crossfade";
                }
            }
            c.start_sec = double.max (0.0, cur - ov);
            cur = c.end_sec ();
        }

        // 2. Find insertion index and optional left-side transition overlap
        int ins_idx = others.size;
        double left_ov = 0.0;
        for (int i = 0; i < others.size; i++) {
            var target = others[i];
            double ov_zone = double.min (2.5, double.min (target.duration_sec * 0.45, dragged.duration_sec * 0.45));
            if (drop_sec >= target.end_sec () - ov_zone && drop_sec < target.end_sec () - 0.15) {
                ins_idx = i + 1;
                left_ov = (target.end_sec () - drop_sec).clamp (0.2, ov_zone);
                break;
            }
            if (drop_sec < target.start_sec + target.duration_sec * 0.5) {
                ins_idx = i;
                break;
            }
        }

        // 3. Insert dragged clip: allow transition only with left neighbor, clean cut on right
        dragged.track_index = 1;
        dragged.transition_type = "crossfade";
        if (ins_idx > 0) {
            others[ins_idx - 1].transition_type = "crossfade";
            if (left_ov >= 0.2) kept_ov[dragged] = left_ov;
        }
        if (ins_idx < others.size) {
            others[ins_idx].transition_type = "crossfade";
            kept_ov.unset (others[ins_idx]);
        }
        others.insert (ins_idx, dragged);

        double t = 0.0;
        for (int i = 0; i < others.size; i++) {
            var c = others[i];
            double ov = (i > 0 && kept_ov.has_key (c)) ? kept_ov[c] : 0.0;
            c.start_sec = double.max (0.0, t - ov);
            t = c.end_sec ();
        }
    }

    public void update_canvas_width () {
        int w = (int) ((project.total_duration () + 10.0) * px_per_sec);
        set_size_request (int.max (700, w), (int) (RULER_H + 3 * TRACK_H + 12));
    }

    private TimelineClip? hit_test_clip (double x, double y, out int edge) {
        edge = 0;
        if (x < 0 || y < RULER_H) return null;
        int tr = (int) ((y - RULER_H) / TRACK_H);
        if (tr < 0 || tr > 2) return null;
        for (int i = project.clips.size - 1; i >= 0; i--) {
            var c = project.clips[i];
            if (c.track_index != tr) continue;
            double x1 = c.start_sec * px_per_sec;
            double x2 = x1 + c.duration_sec * px_per_sec;
            if (x >= x1 && x <= x2) {
                if (x <= x1 + 8.0) edge = 1;
                else if (x >= x2 - 8.0) edge = 2;
                return c;
            }
        }
        return null;
    }

    private void on_draw (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        cr.set_source_rgb (0.11, 0.11, 0.13);
        cr.rectangle (0, 0, w, h); cr.fill ();
        cr.set_source_rgb (0.17, 0.17, 0.20);
        cr.rectangle (0, 0, w, RULER_H); cr.fill ();

        for (int t = 0; t < 3; t++) {
            double ty = RULER_H + t * TRACK_H;
            cr.set_source_rgb (t % 2 == 0 ? 0.135 : 0.15, t % 2 == 0 ? 0.135 : 0.15, t % 2 == 0 ? 0.16 : 0.175);
            cr.rectangle (0, ty, w, TRACK_H - 2); cr.fill ();
        }

        double step = (px_per_sec >= 60) ? 1.0 : ((px_per_sec >= 25) ? 5.0 : ((px_per_sec >= 10) ? 15.0 : 30.0));
        cr.set_source_rgb (0.72, 0.72, 0.77); cr.set_font_size (10);
        for (double sec = 0.0; sec * px_per_sec < w; sec += step) {
            double rx = sec * px_per_sec;
            cr.move_to (rx, RULER_H - 6); cr.line_to (rx, RULER_H); cr.stroke ();
            cr.move_to (rx + 3, 15); cr.show_text ("%02d:%02d".printf ((int) sec / 60, (int) sec % 60));
        }

        foreach (var c in project.clips) {
            double cx = c.start_sec * px_per_sec + 1.0;
            double cw = double.max (6.0, c.duration_sec * px_per_sec - 2.0);
            double cy = RULER_H + c.track_index * TRACK_H + 4;
            double ch = TRACK_H - 10;
            if (c.track_index == 2) cr.set_source_rgba (0.16, 0.55, 0.42, 0.88);
            else if (c.is_image) cr.set_source_rgba (0.52, 0.34, 0.66, 0.88);
            else cr.set_source_rgba (0.20, 0.44, 0.74, 0.88);
            cr.rectangle (cx, cy, cw, ch); cr.fill ();
            cr.set_source_rgba (0.05, 0.05, 0.08, 0.85); cr.set_line_width (1.0);
            cr.rectangle (cx, cy, cw, ch); cr.stroke ();

            cr.save (); cr.rectangle (cx + 2, cy + 2, double.max (0, cw - 4), ch - 4); cr.clip ();
            double tx = cx + 6;
            bool has_thumb = false;
            if (c.track_index != 2 && cw > 38) {
                var surf = get_clip_thumb (c);
                if (surf != null) {
                    double ox = cx + 2 + (68.0 - surf.get_width ()) * 0.5;
                    double oy = cy + 2 + (44.0 - surf.get_height ()) * 0.5;
                    cr.set_source_rgba (0, 0, 0, 0.55);
                    cr.rectangle (cx + 2, cy + 2, 68, 44); cr.fill ();
                    Gdk.cairo_set_source_pixbuf (cr, surf, ox, oy); cr.paint ();
                    tx = cx + 74;
                    has_thumb = true;
                }
            }
            if (has_thumb) {
                cr.set_source_rgba (0, 0, 0, 0.78);
                cr.rectangle (cx + 3, cy + ch - 15, 34, 13); cr.fill ();
                cr.set_source_rgb (1, 1, 1); cr.set_font_size (9.0);
                cr.move_to (cx + 5, cy + ch - 5); cr.show_text ("%.1fs".printf (c.duration_sec));
                cr.set_font_size (10.5);
                string lbl = (c.speed != 1.0) ? @"$(c.title) ($(c.speed)x)" : c.title;
                cr.move_to (tx, cy + 16); cr.show_text (lbl);
            } else {
                cr.set_source_rgb (1, 1, 1); cr.set_font_size (10.5);
                string lbl = (c.speed != 1.0) ? @"$(c.title) ($(c.speed)x)" : c.title;
                cr.move_to (tx, cy + 16); cr.show_text (lbl);
                cr.set_source_rgba (0.90, 0.94, 1.0, 0.92); cr.set_font_size (9.5);
                cr.move_to (tx, cy + 32); cr.show_text ("%.1fs".printf (c.duration_sec));
            }
            cr.restore ();

            bool has_fx = false;
            foreach (var fl in c.filters) if (fl.enabled) { has_fx = true; break; }
            if (has_fx && cw > 30) {
                cr.set_source_rgba (0.98, 0.78, 0.12, 0.95);
                cr.rectangle (cx + cw - 24, cy + 3, 20, 14); cr.fill ();
                cr.set_source_rgb (0.1, 0.1, 0.1); cr.set_font_size (9);
                cr.move_to (cx + cw - 21, cy + 13); cr.show_text ("FX");
            }

        }

        for (int i = 0; i < project.clips.size; i++) {
            for (int j = i + 1; j < project.clips.size; j++) {
                var a = project.clips[i], b = project.clips[j];
                if (a.track_index != b.track_index) continue;
                if (drag_mode == 2 && drag_moved && selected_clip != null && selected_clip.track_index == 1) {
                    var left_c = (a.start_sec <= b.start_sec) ? a : b;
                    if (left_c == selected_clip) continue;
                }
                double ov_s = double.max (a.start_sec, b.start_sec);
                double ov_e = double.min (a.end_sec (), b.end_sec ());
                if (ov_e > ov_s + 0.05) {
                    double x1 = ov_s * px_per_sec, x2 = ov_e * px_per_sec;
                    double cy = RULER_H + a.track_index * TRACK_H + 4, ch = TRACK_H - 10;
                    cr.set_source_rgba (0.58, 0.34, 0.92, 0.55);
                    cr.rectangle (x1, cy, x2 - x1, ch); cr.fill ();
                    cr.set_source_rgba (0.96, 0.82, 0.25, 0.95); cr.set_line_width (1.6);
                    cr.move_to (x1, cy); cr.line_to (x2, cy + ch);
                    cr.move_to (x1, cy + ch); cr.line_to (x2, cy); cr.stroke ();
                    double ow = x2 - x1;
                    if (ow >= 34.0) {
                        cr.save ();
                        cr.rectangle (x1 + 1, cy + 1, ow - 2, ch - 2);
                        cr.clip ();
                        string tlbl = (ow >= 88.0) ? "%s %.1fs".printf (FilterEngine.transition_label (a.transition_type), ov_e - ov_s) : "%.1fs".printf (ov_e - ov_s);
                        cr.set_source_rgba (0.12, 0.08, 0.22, 0.90);
                        cr.rectangle (x1 + 2, cy + ch - 17, ow - 4, 15); cr.fill ();
                        cr.set_source_rgba (1.0, 0.95, 0.75, 1.0);
                        cr.select_font_face ("Sans", Cairo.FontSlant.NORMAL, Cairo.FontWeight.BOLD);
                        cr.set_font_size (9.5); cr.move_to (x1 + 4, cy + ch - 6); cr.show_text (tlbl);
                        cr.restore ();
                    }
                }
            }
        }

        foreach (var sc in selected_clips) {
            double sx = sc.start_sec * px_per_sec, sw = double.max (6.0, sc.duration_sec * px_per_sec);
            double sy = RULER_H + sc.track_index * TRACK_H + 4, sh = TRACK_H - 10;
            cr.set_source_rgb (1.0, 0.85, 0.2); cr.set_line_width (1.8);
            cr.rectangle (sx + 1.0, sy + 1.0, sw - 2.0, sh - 2.0); cr.stroke ();
        }
        if (insert_line_sec >= 0.0) {
            double ix = insert_line_sec * px_per_sec;
            cr.set_source_rgba (0.20, 0.92, 0.45, 0.95); cr.set_line_width (2.5);
            cr.move_to (ix, RULER_H + TRACK_H); cr.line_to (ix, RULER_H + 2 * TRACK_H); cr.stroke ();
        }
        if (snap_line_sec >= 0.0) {
            double sx = snap_line_sec * px_per_sec;
            cr.set_source_rgba (1.0, 0.85, 0.1, 0.9); cr.set_line_width (1.5);
            cr.move_to (sx, 0); cr.line_to (sx, h); cr.stroke ();
        }

        double px = playhead_sec * px_per_sec;
        cr.set_source_rgb (0.95, 0.22, 0.22); cr.set_line_width (2.0);
        cr.move_to (px, 0); cr.line_to (px, h); cr.stroke ();
        cr.move_to (px - 6, 0); cr.line_to (px + 6, 0); cr.line_to (px, 10); cr.close_path (); cr.fill ();
    }
}
