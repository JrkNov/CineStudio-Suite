public class FilterEngine : Object {

    public static string transition_label (string tid) {
        if (tid == "wipe_lr") return "Wipe L->R";
        if (tid == "wipe_rl") return "Wipe R->L";
        if (tid == "wipe_tb") return "Wipe T->B";
        if (tid == "wipe_bt") return "Wipe B->T";
        if (tid == "iris") return "Box Iris";
        if (tid == "clock") return "Clock";
        return "Crossfade";
    }

    public static void configure_transitions (GES.Timeline tl, TimelineProject proj) {
        foreach (var layer in tl.get_layers ()) {
            foreach (var gc in layer.get_clips ()) {
                var tr_clip = gc as GES.TransitionClip;
                if (tr_clip == null) continue;
                string tname = "crossfade";
                double tr_s = (double) tr_clip.start / Gst.SECOND;
                double tr_e = (double) (tr_clip.start + tr_clip.duration) / Gst.SECOND;
                foreach (var mc in proj.clips) {
                    if (mc.track_index == 2) continue;
                    if (tr_s >= mc.start_sec - 0.15 && tr_e <= mc.end_sec () + 0.15) {
                        if (mc.transition_type != "" && mc.transition_type != "crossfade") { tname = mc.transition_type; break; }
                        tname = mc.transition_type;
                    }
                }
                var vtype = GES.VideoStandardTransitionType.CROSSFADE;
                if (tname == "wipe_lr") vtype = GES.VideoStandardTransitionType.BAR_WIPE_LR;
                else if (tname == "wipe_rl") vtype = GES.VideoStandardTransitionType.BARNDOOR_V;
                else if (tname == "wipe_tb") vtype = GES.VideoStandardTransitionType.BAR_WIPE_TB;
                else if (tname == "wipe_bt") vtype = GES.VideoStandardTransitionType.BARNDOOR_H;
                else if (tname == "iris") vtype = GES.VideoStandardTransitionType.BOX_WIPE_TL;
                else if (tname == "clock") vtype = GES.VideoStandardTransitionType.CLOCK_CW12;
                tr_clip.vtype = vtype;
            }
        }
        tl.commit ();
    }

    public static TimelineClip? find_next_on_track (TimelineProject proj, TimelineClip clip) {
        TimelineClip? best = null;
        foreach (var c in proj.clips) {
            if (c != clip && c.track_index == clip.track_index && c.start_sec > clip.start_sec + 0.05) {
                if (best == null || c.start_sec < best.start_sec) best = c;
            }
        }
        return best;
    }

    public static TimelineClip? find_overlapping_partner (TimelineProject proj, TimelineClip clip) {
        foreach (var oc in proj.clips) {
            if (oc != clip && oc.track_index == clip.track_index &&
                double.min (clip.end_sec (), oc.end_sec ()) > double.max (clip.start_sec, oc.start_sec) + 0.05) return oc;
        }
        return null;
    }
    private static string f_str (double v) {
        return "%.4f".printf (v).replace (",", ".");
    }

    private static void set_effect_float (GES.TrackElement te, string prop, float val) {
        var gv = Value (typeof (float)); gv.set_float (val);
        GLib.Object? obj; ParamSpec? pspec;
        if (te.lookup_child (prop, out obj, out pspec) && pspec != null) te.set_child_property_by_pspec (pspec, gv);
    }

    private static void set_effect_double (GES.TrackElement te, string prop, double val) {
        var gv = Value (typeof (double)); gv.set_double (val);
        GLib.Object? obj; ParamSpec? pspec;
        if (te.lookup_child (prop, out obj, out pspec) && pspec != null) te.set_child_property_by_pspec (pspec, gv);
    }

    private static void set_effect_string (GES.TrackElement te, string prop, string val) {
        var gv = Value (typeof (string)); gv.set_string (val);
        GLib.Object? obj; ParamSpec? pspec;
        if (te.lookup_child (prop, out obj, out pspec) && pspec != null) te.set_child_property_by_pspec (pspec, gv);
    }

    private static void set_track_double (GES.UriClip ges_clip, GES.TrackType ttype, string prop, double val) {
        var gv = Value (typeof (double)); gv.set_double (val);
        foreach (var child in ges_clip.get_children (false)) {
            var te = child as GES.TrackElement;
            if (te != null && te.get_track_type () == ttype) {
                GLib.Object? obj; ParamSpec? pspec;
                if (te.lookup_child (prop, out obj, out pspec) && pspec != null) te.set_child_property_by_pspec (pspec, gv);
            }
        }
    }

    private static void set_track_int (GES.UriClip ges_clip, GES.TrackType ttype, string prop, int val) {
        var gv = Value (typeof (int)); gv.set_int (val);
        foreach (var child in ges_clip.get_children (false)) {
            var te = child as GES.TrackElement;
            if (te != null && te.get_track_type () == ttype) {
                GLib.Object? obj; ParamSpec? pspec;
                if (te.lookup_child (prop, out obj, out pspec) && pspec != null) te.set_child_property_by_pspec (pspec, gv);
            }
        }
    }

    private static void compute_base_fit (TimelineClip tc, int pw, int ph, out double base_w, out double base_h) {
        if (tc.orig_w > 0 && tc.orig_h > 0) {
            double src_ar = (double) tc.orig_w / (double) tc.orig_h;
            double dst_ar = (double) pw / (double) ph;
            if (src_ar >= dst_ar) { base_w = (double) pw; base_h = (double) pw / src_ar; }
            else { base_h = (double) ph; base_w = (double) ph * src_ar; }
        } else { base_w = (double) pw; base_h = (double) ph; }
    }

    public static ClipFilter? find_filter (TimelineClip tc, string ftype) {
        foreach (var f in tc.filters) if (f.enabled && f.filter_type == ftype) return f;
        return null;
    }

    public static void apply_clip_filters (GES.UriClip ges_clip, TimelineClip tc, int proj_w = 1920, int proj_h = 1080) {
        if (!tc.is_image) set_track_double (ges_clip, GES.TrackType.AUDIO, "volume", tc.volume);
        if (tc.track_index != 2) {
            set_track_int (ges_clip, GES.TrackType.VIDEO, "scale-method", 2);
            ges_clip.add (new GES.Effect ("videoconvert"));
            var cf = new GES.Effect ("capsfilter");
            ges_clip.add (cf);
            var gv_caps = Value (typeof (Gst.Caps));
            gv_caps.set_boxed (Gst.Caps.from_string ("video/x-raw,format=RGBA"));
            GLib.Object? c_obj; ParamSpec? c_pspec;
            if (cf.lookup_child ("caps", out c_obj, out c_pspec) && c_pspec != null) cf.set_child_property_by_pspec (c_pspec, gv_caps);
        }

        var f_color = find_filter (tc, "color");
        if (f_color != null) apply_color (ges_clip, tc, f_color);

        var f_fade = find_filter (tc, "fade");
        if (f_fade != null) apply_fade (ges_clip, tc, f_fade);
        else if (tc.track_index != 2) set_track_double (ges_clip, GES.TrackType.VIDEO, "alpha", 1.0);

        var f_afade = find_filter (tc, "audio_fade");
        if (f_afade != null) apply_audio_fade (ges_clip, tc, f_afade);

        var f_trans = find_filter (tc, "transform");
        if (f_trans != null && !(tc.is_image && f_trans.animated && ges_clip.get_data<bool> ("baked_kb"))) apply_transform (ges_clip, tc, f_trans, proj_w, proj_h);
        else if (tc.is_image && !ges_clip.get_data<bool> ("baked_kb") && tc.orig_w > 0 && tc.orig_h > 0) {
            double bw, bh;
            compute_base_fit (tc, proj_w, proj_h, out bw, out bh);
            int w0 = (int) Math.round (bw), h0 = (int) Math.round (bh);
            set_track_int (ges_clip, GES.TrackType.VIDEO, "posx", (proj_w - w0) / 2);
            set_track_int (ges_clip, GES.TrackType.VIDEO, "posy", (proj_h - h0) / 2);
            set_track_int (ges_clip, GES.TrackType.VIDEO, "width", w0);
            set_track_int (ges_clip, GES.TrackType.VIDEO, "height", h0);
        }



    }
    public static void update_live_properties (GES.UriClip ges_clip, TimelineClip tc, int proj_w = 1920, int proj_h = 1080) {
        if (!tc.is_image) set_track_double (ges_clip, GES.TrackType.AUDIO, "volume", tc.volume);
        var effects = new Gee.ArrayList<GES.Effect> ();
        foreach (var child in ges_clip.get_children (false)) {
            var eff = child as GES.Effect;
            if (eff != null) effects.add (eff);
        }
        int idx = (tc.track_index != 2) ? 2 : 0;
        if (tc.track_index != 2 && find_filter (tc, "fade") != null) idx++;

        var f_color = find_filter (tc, "color");
        if (f_color != null && idx + 2 < effects.size) {
            bind_color_effects (effects[idx], effects[idx + 2], tc, f_color);
            idx += 4;
        }

        var f_fade = find_filter (tc, "fade");
        if (f_fade != null) apply_fade (ges_clip, tc, f_fade);

        var f_afade = find_filter (tc, "audio_fade");
        if (f_afade != null) apply_audio_fade (ges_clip, tc, f_afade);

        var f_trans = find_filter (tc, "transform");
        if (f_trans != null) {
            double bw, bh;
            compute_base_fit (tc, proj_w, proj_h, out bw, out bh);
            double z1 = (f_trans.val1 >= 0.2) ? f_trans.val1 : 1.0;
            int w1 = (int) (Math.round (bw * z1 * 0.5) * 2), h1 = (int) (Math.round (bh * z1 * 0.5) * 2);
            int x1 = (int) Math.round ((proj_w - w1) * 0.5 + f_trans.val2 * (proj_w / 1920.0));
            int y1 = (int) Math.round ((proj_h - h1) * 0.5 + f_trans.val3 * (proj_h / 1080.0));
            if (Math.fabs (f_trans.val4) > 0.1 || (f_trans.animated && Math.fabs (f_trans.end_val4) > 0.1)) {
                if (idx < effects.size) {
                    double rad = ((f_trans.animated ? f_trans.end_val4 : f_trans.val4) * Math.PI) / 180.0;
                    set_effect_float (effects[idx], "angle", (float) rad);
                    idx++;
                }
            }
            if (!f_trans.animated) {
                set_track_int (ges_clip, GES.TrackType.VIDEO, "posx", x1);
                set_track_int (ges_clip, GES.TrackType.VIDEO, "posy", y1);
                set_track_int (ges_clip, GES.TrackType.VIDEO, "width", w1);
                set_track_int (ges_clip, GES.TrackType.VIDEO, "height", h1);
            } else {
                double z2 = (f_trans.end_val1 >= 0.2) ? f_trans.end_val1 : 1.0;
                int w2 = (int) (Math.round (bw * z2 * 0.5) * 2), h2 = (int) (Math.round (bh * z2 * 0.5) * 2);
                int x2 = (int) Math.round ((proj_w - w2) * 0.5 + f_trans.end_val2 * (proj_w / 1920.0));
                int y2 = (int) Math.round ((proj_h - h2) * 0.5 + f_trans.end_val3 * (proj_h / 1080.0));
                Gst.ClockTime dur = (Gst.ClockTime) (tc.duration_sec * Gst.SECOND);
                bind_track_int_pspec (ges_clip, GES.TrackType.VIDEO, "posx", x1, x2, dur);
                bind_track_int_pspec (ges_clip, GES.TrackType.VIDEO, "posy", y1, y2, dur);
                bind_track_int_pspec (ges_clip, GES.TrackType.VIDEO, "width", w1, w2, dur);
                bind_track_int_pspec (ges_clip, GES.TrackType.VIDEO, "height", h1, h2, dur);
            }
        }

        var f_text = find_filter (tc, "text");
        if (f_text != null && idx < effects.size) {
            double zoom = (f_trans != null && f_trans.val1 >= 0.2) ? f_trans.val1 : 1.0;
            double scale_h = (double) proj_h / 1080.0;
            int sz = int.max (8, (int) Math.round (((f_text.val1 >= 12) ? f_text.val1 : 44.0) * scale_h / zoom));
            double target_y = ((int) f_text.val2 == 1) ? 0.50 : (((int) f_text.val2 == 2) ? 0.14 : 0.82);
            double py = (f_trans != null) ? (f_trans.val3 * scale_h) : 0.0;
            double px = (f_trans != null) ? (f_trans.val2 * ((double) proj_w / 1920.0)) : 0.0;
            double comp_y = (0.5 + (target_y - 0.5 - py / (double) proj_h) / zoom).clamp (0.05, 0.95);
            double comp_x = (0.5 - (px / (double) proj_w) / zoom).clamp (0.05, 0.95);
            set_effect_string (effects[idx], "text", f_text.text_val);
            set_effect_string (effects[idx], "font-desc", @"Sans Bold $(sz)");
            set_effect_double (effects[idx], "ypos", comp_y);
            set_effect_double (effects[idx], "xpos", comp_x);
            idx++;
        }
    }

    private static void apply_color (GES.UriClip ges_clip, TimelineClip tc, ClipFilter f) {
        var eff = new GES.Effect ("videobalance");
        var vc1 = new GES.Effect ("videoconvert");
        var rgb = new GES.Effect ("frei0r-filter-coloradj-rgb");
        var vc2 = new GES.Effect ("videoconvert");
        set_effect_double (rgb, "action", 0.5);
        ges_clip.add (eff);
        ges_clip.add (vc1);
        ges_clip.add (rgb);
        ges_clip.add (vc2);
        bind_color_effects (eff, rgb, tc, f);
    }

    private static void bind_color_effects (GES.Effect eff, GES.Effect rgb, TimelineClip tc, ClipFilter f) {
        double t1 = f.val4.clamp (-0.5, 0.5);
        double m1 = (!f.animated) ? f.end_val1.clamp (-0.5, 0.5) : 0.0;
        double r1 = (0.5 + t1 * 0.45 + m1 * 0.30).clamp (0.0, 1.0);
        double g1 = (0.5 - m1 * 0.45).clamp (0.0, 1.0);
        double b1 = (0.5 - t1 * 0.45 + m1 * 0.30).clamp (0.0, 1.0);
        if (!f.animated) {
            set_effect_double (eff, "brightness", f.val1);
            set_effect_double (eff, "contrast", f.val2);
            set_effect_double (eff, "saturation", f.val3);
            set_effect_double (eff, "hue", 0.0);
            set_effect_double (rgb, "r", r1);
            set_effect_double (rgb, "g", g1);
            set_effect_double (rgb, "b", b1);
            return;
        }
        double t2 = f.end_val4.clamp (-0.5, 0.5);
        Gst.ClockTime dur = (Gst.ClockTime) (tc.duration_sec * Gst.SECOND);
        bind_eff_prop (eff, "brightness", (f.val1 + 1.0) / 2.0, (f.end_val1 + 1.0) / 2.0, dur);
        bind_eff_prop (eff, "contrast", f.val2 / 2.0, f.end_val2 / 2.0, dur);
        bind_eff_prop (eff, "saturation", f.val3 / 2.0, f.end_val3 / 2.0, dur);
        bind_eff_prop (rgb, "r", r1, (0.5 + t2 * 0.45).clamp (0.0, 1.0), dur);
        bind_eff_prop (rgb, "g", 0.5, 0.5, dur);
        bind_eff_prop (rgb, "b", b1, (0.5 - t2 * 0.45).clamp (0.0, 1.0), dur);
    }

    private static void bind_eff_prop (GES.TrackElement te, string prop, double n1, double n2, Gst.ClockTime dur) {
        var cs = new Gst.Controller.InterpolationControlSource ();
        cs.mode = Gst.Controller.InterpolationMode.LINEAR;
        cs.set (0, n1.clamp (0.0, 1.0));
        cs.set (dur, n2.clamp (0.0, 1.0));
        te.set_control_source (cs, prop, "direct");
    }

    private static void apply_transform (GES.UriClip ges_clip, TimelineClip tc, ClipFilter f, int pw, int ph) {
        double bw, bh;
        compute_base_fit (tc, pw, ph, out bw, out bh);
        double z1 = (f.val1 >= 0.2) ? f.val1 : 1.0;
        int w1 = (int) (Math.round (bw * z1 * 0.5) * 2), h1 = (int) (Math.round (bh * z1 * 0.5) * 2);
        int x1 = (int) Math.round ((pw - w1) * 0.5 + f.val2 * (pw / 1920.0));
        int y1 = (int) Math.round ((ph - h1) * 0.5 + f.val3 * (ph / 1080.0));

        if (Math.fabs (f.val4) > 0.1 || (f.animated && Math.fabs (f.end_val4) > 0.1)) {
            double rad = ((f.animated ? f.end_val4 : f.val4) * Math.PI) / 180.0;
            ges_clip.add (new GES.Effect (@"rotate angle=$(f_str (rad))"));
        }

        if (!f.animated) {
            set_track_int (ges_clip, GES.TrackType.VIDEO, "posx", x1);
            set_track_int (ges_clip, GES.TrackType.VIDEO, "posy", y1);
            set_track_int (ges_clip, GES.TrackType.VIDEO, "width", w1);
            set_track_int (ges_clip, GES.TrackType.VIDEO, "height", h1);
            return;
        }

        double z2 = (f.end_val1 >= 0.2) ? f.end_val1 : 1.0;
        int w2 = (int) (Math.round (bw * z2 * 0.5) * 2), h2 = (int) (Math.round (bh * z2 * 0.5) * 2);
        int x2 = (int) Math.round ((pw - w2) * 0.5 + f.end_val2 * (pw / 1920.0));
        int y2 = (int) Math.round ((ph - h2) * 0.5 + f.end_val3 * (ph / 1080.0));
        Gst.ClockTime dur = (Gst.ClockTime) (tc.duration_sec * Gst.SECOND);
        bind_track_int_pspec (ges_clip, GES.TrackType.VIDEO, "posx", x1, x2, dur);
        bind_track_int_pspec (ges_clip, GES.TrackType.VIDEO, "posy", y1, y2, dur);
        bind_track_int_pspec (ges_clip, GES.TrackType.VIDEO, "width", w1, w2, dur);
        bind_track_int_pspec (ges_clip, GES.TrackType.VIDEO, "height", h1, h2, dur);
    }

    private static void bind_track_int_pspec (GES.UriClip ges_clip, GES.TrackType ttype, string prop, int v1, int v2, Gst.ClockTime dur) {
        foreach (var child in ges_clip.get_children (false)) {
            var track_el = child as GES.TrackElement;
            if (track_el == null || track_el.get_track_type () != ttype) continue;
            GLib.Object? obj; ParamSpec? pspec;
            if (!track_el.lookup_child (prop, out obj, out pspec) || pspec == null) continue;
            var ips = pspec as ParamSpecInt;
            double lo = (ips != null) ? (double) ips.minimum : -10000.0;
            double hi = (ips != null) ? (double) ips.maximum : 10000.0;
            if (hi <= lo) { lo = -10000.0; hi = 10000.0; }
            double n1 = (((double) v1 - lo) / (hi - lo)).clamp (0.0, 1.0);
            double n2 = (((double) v2 - lo) / (hi - lo)).clamp (0.0, 1.0);
            var cs = new Gst.Controller.InterpolationControlSource ();
            cs.mode = Gst.Controller.InterpolationMode.LINEAR;
            cs.set (0, n1);
            cs.set (dur, n2);
            track_el.set_control_source (cs, prop, "direct");
        }
    }

    private static void apply_fade (GES.UriClip ges_clip, TimelineClip tc, ClipFilter f) {
        double fin = double.min (f.val1, tc.duration_sec * 0.5);
        double fout = double.min (f.val2, tc.duration_sec * 0.5);
        Gst.ClockTime dur = (Gst.ClockTime) (tc.duration_sec * Gst.SECOND);
        Gst.ClockTime t_in = (Gst.ClockTime) (fin * Gst.SECOND);
        Gst.ClockTime t_out = (Gst.ClockTime) ((tc.duration_sec - fout) * Gst.SECOND);

        if (tc.track_index != 2) {
            var aeff = new GES.Effect ("alpha");
            ges_clip.add (aeff);
            var acs = new Gst.Controller.InterpolationControlSource ();
            acs.mode = Gst.Controller.InterpolationMode.LINEAR;
            acs.set (0, fin > 0.05 ? 0.0 : 1.0);
            if (fin > 0.05) acs.set (t_in, 1.0);
            if (fout > 0.05) acs.set (t_out, 1.0);
            acs.set (dur, fout > 0.05 ? 0.0 : 1.0);
            aeff.set_control_source (acs, "alpha", "direct");
        }
        foreach (var child in ges_clip.get_children (false)) {
            var track_el = child as GES.TrackElement;
            if (track_el == null) continue;
            if (track_el.get_track_type () == GES.TrackType.AUDIO && !tc.is_image) {
                var vcs = new Gst.Controller.InterpolationControlSource ();
                vcs.mode = Gst.Controller.InterpolationMode.LINEAR;
                double base_v = (tc.volume / 10.0).clamp (0.0, 1.0);
                vcs.set (0, fin > 0.05 ? 0.0 : base_v);
                if (fin > 0.05) vcs.set (t_in, base_v);
                if (fout > 0.05) vcs.set (t_out, base_v);
                vcs.set (dur, fout > 0.05 ? 0.0 : base_v);
                track_el.set_control_source (vcs, "volume", "direct");
            }
        }
    }

    private static void apply_audio_fade (GES.UriClip ges_clip, TimelineClip tc, ClipFilter f) {
        if (tc.is_image) return;
        double fin = double.min (f.val1, tc.duration_sec * 0.5);
        double fout = double.min (f.val2, tc.duration_sec * 0.5);
        double gain = (f.val3 > 0.01) ? f.val3 : 1.0;
        Gst.ClockTime dur = (Gst.ClockTime) (tc.duration_sec * Gst.SECOND);
        Gst.ClockTime t_in = (Gst.ClockTime) (fin * Gst.SECOND);
        Gst.ClockTime t_out = (Gst.ClockTime) ((tc.duration_sec - fout) * Gst.SECOND);
        foreach (var child in ges_clip.get_children (false)) {
            var track_el = child as GES.TrackElement;
            if (track_el != null && track_el.get_track_type () == GES.TrackType.AUDIO) {
                var vcs = new Gst.Controller.InterpolationControlSource ();
                vcs.mode = Gst.Controller.InterpolationMode.LINEAR;
                double base_v = ((tc.volume * gain) / 10.0).clamp (0.0, 1.0);
                vcs.set (0, fin > 0.05 ? 0.0 : base_v);
                if (fin > 0.05) vcs.set (t_in, base_v);
                if (fout > 0.05) vcs.set (t_out, base_v);
                vcs.set (dur, fout > 0.05 ? 0.0 : base_v);
                track_el.set_control_source (vcs, "volume", "direct");
            }
        }
    }

    public static string render_title_png (string txt, double font_pt, int vpos, int w, int h) {
        var surf = new Cairo.ImageSurface (Cairo.Format.ARGB32, w, h);
        var cr = new Cairo.Context (surf);
        cr.set_operator (Cairo.Operator.CLEAR);
        cr.paint ();
        cr.set_operator (Cairo.Operator.OVER);

        var layout = Pango.cairo_create_layout (cr);
        int sz = int.max (12, (int) Math.round (font_pt * (h / 1080.0)));
        var fd = Pango.FontDescription.from_string (@"Sans Bold $(sz)");
        layout.set_font_description (fd);
        layout.set_width ((int) (w * 0.86 * Pango.SCALE));
        layout.set_wrap (Pango.WrapMode.WORD_CHAR);
        layout.set_alignment (Pango.Alignment.CENTER);
        layout.set_text (txt, -1);

        int tw, th;
        layout.get_pixel_size (out tw, out th);
        double x = w * 0.07;
        double y = (vpos == 1) ? ((h - th) * 0.5) : ((vpos == 2) ? (h * 0.08) : (h * 0.88 - th));
        y = y.clamp (h * 0.04, h * 0.94 - th);

        cr.set_source_rgba (0.0, 0.0, 0.0, 0.72);
        cr.move_to (x + 2.5, y + 2.5);
        Pango.cairo_show_layout (cr, layout);

        cr.set_source_rgba (1.0, 1.0, 1.0, 1.0);
        cr.move_to (x, y);
        Pango.cairo_show_layout (cr, layout);

        string png = Path.build_filename (Environment.get_tmp_dir (), @"cs_title_$(GLib.Random.next_int ()).png");
        surf.write_to_png (png);
        return png;
    }

    public static void populate_text_layer (GES.Layer top_layer, TimelineProject proj, int proj_w, int proj_h) {
        while (top_layer.get_clips ().length () > 0) { var oc = top_layer.get_clips ().nth_data (0); if (oc != null) top_layer.remove_clip (oc); else break; }
        foreach (var c in proj.clips) {
            if (c.track_index == 2) continue;
            var f = find_filter (c, "text");
            if (f == null || f.text_val.strip () == "") continue;
            string png = render_title_png (f.text_val, f.val1, (int) f.val2, proj_w, proj_h);
            try {
                string uri = Filename.to_uri (png);
                GES.UriClip? tc_img = null;
                try {
                    var asset = new GES.UriClipAsset.request_sync (uri);
                    if (asset != null) tc_img = asset.extract () as GES.UriClip;
                } catch (Error ae) {}
                if (tc_img == null) tc_img = new GES.UriClip (uri);
                if (tc_img != null) {
                    tc_img.set_start ((Gst.ClockTime) (c.start_sec * Gst.SECOND));
                    tc_img.set_duration ((Gst.ClockTime) (c.duration_sec * Gst.SECOND));
                    top_layer.add_clip (tc_img);
                    set_track_int (tc_img, GES.TrackType.VIDEO, "posx", 0);
                    set_track_int (tc_img, GES.TrackType.VIDEO, "posy", 0);
                    set_track_int (tc_img, GES.TrackType.VIDEO, "width", proj_w);
                    set_track_int (tc_img, GES.TrackType.VIDEO, "height", proj_h);
                    var f_fade = find_filter (c, "fade");
                    if (f_fade != null) apply_fade (tc_img, c, f_fade);
                }
            } catch (Error e) {}
        }
    }
}
