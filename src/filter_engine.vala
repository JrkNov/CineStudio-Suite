public class FilterEngine : Object {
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

    private static ClipFilter? find_filter (TimelineClip tc, string ftype) {
        foreach (var f in tc.filters) if (f.enabled && f.filter_type == ftype) return f;
        return null;
    }

    public static void apply_clip_filters (GES.UriClip ges_clip, TimelineClip tc, int proj_w = 1920, int proj_h = 1080) {
        if (!tc.is_image) set_track_double (ges_clip, GES.TrackType.AUDIO, "volume", tc.volume);
        if (tc.track_index != 2) {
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
        if (f_trans != null) apply_transform (ges_clip, tc, f_trans, proj_w, proj_h);
        else if (tc.is_image && tc.orig_w > 0 && tc.orig_h > 0) {
            double bw, bh;
            compute_base_fit (tc, proj_w, proj_h, out bw, out bh);
            int w0 = (int) Math.round (bw), h0 = (int) Math.round (bh);
            set_track_int (ges_clip, GES.TrackType.VIDEO, "posx", (proj_w - w0) / 2);
            set_track_int (ges_clip, GES.TrackType.VIDEO, "posy", (proj_h - h0) / 2);
            set_track_int (ges_clip, GES.TrackType.VIDEO, "width", w0);
            set_track_int (ges_clip, GES.TrackType.VIDEO, "height", h0);
        }

        var f_text = find_filter (tc, "text");
        if (f_text != null) apply_text_overlay (ges_clip, f_text);
    }
    public static void update_live_properties (GES.UriClip ges_clip, TimelineClip tc, int proj_w = 1920, int proj_h = 1080) {
        if (!tc.is_image) set_track_double (ges_clip, GES.TrackType.AUDIO, "volume", tc.volume);
        var effects = new Gee.ArrayList<GES.Effect> ();
        foreach (var child in ges_clip.get_children (false)) {
            var eff = child as GES.Effect;
            if (eff != null) effects.add (eff);
        }
        int idx = (tc.track_index != 2) ? 2 : 0;

        var f_color = find_filter (tc, "color");
        if (f_color != null && idx < effects.size) {
            bind_color_effect (effects[idx], tc, f_color);
            idx++;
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
            int w1 = (int) Math.round (bw * z1), h1 = (int) Math.round (bh * z1);
            int x1 = (int) Math.round ((proj_w - w1) * 0.5 + f_trans.val2);
            int y1 = (int) Math.round ((proj_h - h1) * 0.5 + f_trans.val3);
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
                int w2 = (int) Math.round (bw * z2), h2 = (int) Math.round (bh * z2);
                int x2 = (int) Math.round ((proj_w - w2) * 0.5 + f_trans.end_val2);
                int y2 = (int) Math.round ((proj_h - h2) * 0.5 + f_trans.end_val3);
                Gst.ClockTime dur = (Gst.ClockTime) (tc.duration_sec * Gst.SECOND);
                bind_track_int_pspec (ges_clip, GES.TrackType.VIDEO, "posx", x1, x2, dur);
                bind_track_int_pspec (ges_clip, GES.TrackType.VIDEO, "posy", y1, y2, dur);
                bind_track_int_pspec (ges_clip, GES.TrackType.VIDEO, "width", w1, w2, dur);
                bind_track_int_pspec (ges_clip, GES.TrackType.VIDEO, "height", h1, h2, dur);
            }
        }

        var f_text = find_filter (tc, "text");
        if (f_text != null && idx < effects.size) {
            int sz = (f_text.val1 >= 12) ? (int) f_text.val1 : 42;
            set_effect_string (effects[idx], "text", f_text.text_val);
            set_effect_string (effects[idx], "font-desc", @"Sans Bold $(sz)");
            idx++;
        }
    }

    private static void apply_color (GES.UriClip ges_clip, TimelineClip tc, ClipFilter f) {
        var eff = new GES.Effect ("videobalance");
        ges_clip.add (eff);
        bind_color_effect (eff, tc, f);
    }

    private static void bind_color_effect (GES.Effect eff, TimelineClip tc, ClipFilter f) {
        double hue1 = (-f.val4 * 0.22 - f.end_val1 * 0.28).clamp (-1.0, 1.0);
        double sat1 = (f.val3 + f.val4 * 0.18).clamp (0.0, 2.0);
        if (!f.animated) {
            set_effect_double (eff, "brightness", f.val1);
            set_effect_double (eff, "contrast", f.val2);
            set_effect_double (eff, "saturation", sat1);
            set_effect_double (eff, "hue", hue1);
            return;
        }
        double hue2 = (-f.end_val4 * 0.22 - f.end_val1 * 0.28).clamp (-1.0, 1.0);
        double sat2 = (f.end_val3 + f.end_val4 * 0.18).clamp (0.0, 2.0);
        Gst.ClockTime dur = (Gst.ClockTime) (tc.duration_sec * Gst.SECOND);
        bind_eff_prop (eff, "brightness", (f.val1 + 1.0) / 2.0, (f.end_val1 + 1.0) / 2.0, dur);
        bind_eff_prop (eff, "contrast", f.val2 / 2.0, f.end_val2 / 2.0, dur);
        bind_eff_prop (eff, "saturation", sat1 / 2.0, sat2 / 2.0, dur);
        bind_eff_prop (eff, "hue", (hue1 + 1.0) / 2.0, (hue2 + 1.0) / 2.0, dur);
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
        int w1 = (int) Math.round (bw * z1), h1 = (int) Math.round (bh * z1);
        int x1 = (int) Math.round ((pw - w1) * 0.5 + f.val2);
        int y1 = (int) Math.round ((ph - h1) * 0.5 + f.val3);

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
        int w2 = (int) Math.round (bw * z2), h2 = (int) Math.round (bh * z2);
        int x2 = (int) Math.round ((pw - w2) * 0.5 + f.end_val2);
        int y2 = (int) Math.round ((ph - h2) * 0.5 + f.end_val3);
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

        foreach (var child in ges_clip.get_children (false)) {
            var track_el = child as GES.TrackElement;
            if (track_el == null) continue;
            if (track_el.get_track_type () == GES.TrackType.VIDEO) {
                var acs = new Gst.Controller.InterpolationControlSource ();
                acs.mode = Gst.Controller.InterpolationMode.LINEAR;
                acs.set (0, fin > 0.05 ? 0.0 : 1.0);
                if (fin > 0.05) acs.set (t_in, 1.0);
                if (fout > 0.05) acs.set (t_out, 1.0);
                acs.set (dur, fout > 0.05 ? 0.0 : 1.0);
                track_el.set_control_source (acs, "alpha", "direct");
            } else if (track_el.get_track_type () == GES.TrackType.AUDIO && !tc.is_image) {
                var vcs = new Gst.Controller.InterpolationControlSource ();
                vcs.mode = Gst.Controller.InterpolationMode.LINEAR;
                double base_v = (tc.volume / 1.5).clamp (0.0, 1.0);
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
                double base_v = ((tc.volume * gain) / 2.0).clamp (0.0, 1.0);
                vcs.set (0, fin > 0.05 ? 0.0 : base_v);
                if (fin > 0.05) vcs.set (t_in, base_v);
                if (fout > 0.05) vcs.set (t_out, base_v);
                vcs.set (dur, fout > 0.05 ? 0.0 : base_v);
                track_el.set_control_source (vcs, "volume", "direct");
            }
        }
    }

    private static void apply_text_overlay (GES.UriClip ges_clip, ClipFilter f) {
        int sz = (f.val1 >= 12) ? (int) f.val1 : 42;
        string ypos = "0.82";
        if ((int) f.val2 == 1) ypos = "0.50";
        else if ((int) f.val2 == 2) ypos = "0.14";
        string safe_txt = f.text_val.replace ("\"", "'");
        string desc = @"textoverlay text=\"$(safe_txt)\" font-desc=\"Sans Bold $(sz)\" valignment=position ypos=$(ypos) halignment=center shaded-background=false line-alignment=center";
        ges_clip.add (new GES.Effect (desc));
    }
}
