public class VideoPlayerView : Gtk.Box {
    private Gtk.Stack media_stack;
    private Gtk.Picture video_pic;
    private Gtk.Picture image_pic;
    private Gst.Element? playbin = null;
    private Gtk.Button play_btn;
    private Gtk.Button mute_btn;
    private Gtk.Scale seek_scale;
    private Gtk.Scale vol_scale;
    private Gtk.DropDown speed_dd;
    private Gtk.Label time_label;
    private Gtk.Label title_label;
    private Gtk.Box top_bar;
    private Gtk.Box bottom_bar;
    public bool is_fullscreen { get; set; default = false; }
    private uint hide_timer_id = 0;
    private double last_mx = -1;
    private double last_my = -1;
    private VideoItem[] playlist = {};
    private int current_idx = -1;
    private double rate = 1.0;
    private double volume = 1.0;
    private bool muted = false;
    public signal void toggle_fullscreen ();
    public signal void return_to_library ();
    public signal void send_item_to_timeline (VideoItem it);
    public signal void current_item_changed (VideoItem it);

    public VideoPlayerView () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        add_css_class ("black-stage");
        top_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8) { margin_start = 12, margin_end = 12, margin_top = 8, margin_bottom = 8 };
        title_label = new Gtk.Label ("No media loaded") { xalign = 0.0f, hexpand = true, ellipsize = Pango.EllipsizeMode.MIDDLE };
        top_bar.append (title_label);
        var to_tl = new Gtk.Button.with_label ("Send to Timeline");
        to_tl.clicked.connect (() => { if (current_idx >= 0 && current_idx < playlist.length) send_item_to_timeline (playlist[current_idx]); });
        top_bar.append (to_tl);
        var fs_btn = new Gtk.Button.from_icon_name ("view-fullscreen-symbolic") { tooltip_text = "Fullscreen (F11)" };
        fs_btn.clicked.connect (() => toggle_fullscreen ());
        top_bar.append (fs_btn);
        append (top_bar);
        media_stack = new Gtk.Stack () { hexpand = true, vexpand = true };
        video_pic = new Gtk.Picture () { hexpand = true, vexpand = true, content_fit = Gtk.ContentFit.CONTAIN };
        image_pic = new Gtk.Picture () { hexpand = true, vexpand = true, content_fit = Gtk.ContentFit.CONTAIN };
        media_stack.add_named (video_pic, "video");
        media_stack.add_named (image_pic, "image");
        var dbl = new Gtk.GestureClick () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        dbl.pressed.connect ((n, x, y) => { if (n == 2) { stop (); return_to_library (); } });
        media_stack.add_controller (dbl);
        append (media_stack);
        append (build_controls ());
        var motion = new Gtk.EventControllerMotion () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        motion.motion.connect ((x, y) => {
            if (Math.fabs (x - last_mx) > 3.0 || Math.fabs (y - last_my) > 3.0) { last_mx = x; last_my = y; notify_activity (); }
        });
        add_controller (motion);
        Timeout.add (200, update_position);
    }
    public void set_fullscreen_mode (bool fs) {
        is_fullscreen = fs;
        if (!fs) {
            if (hide_timer_id != 0) { Source.remove (hide_timer_id); hide_timer_id = 0; }
            set_bars_visible (true);
        } else notify_activity ();
    }

    private void set_bars_visible (bool vis) { top_bar.visible = vis; bottom_bar.visible = vis; }

    public void notify_activity () {
        set_bars_visible (true);
        if (hide_timer_id != 0) { Source.remove (hide_timer_id); hide_timer_id = 0; }
        if (is_fullscreen) {
            hide_timer_id = Timeout.add (2500, () => {
                if (is_fullscreen) set_bars_visible (false);
                hide_timer_id = 0;
                return false;
            });
        }
    }

    private Gtk.Widget build_controls () {
        bottom_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) { margin_start = 12, margin_end = 12, margin_top = 8, margin_bottom = 10 };
        var prev_btn = new Gtk.Button.from_icon_name ("media-skip-backward-symbolic") { tooltip_text = "Previous Item (PageUp)" };
        prev_btn.clicked.connect (play_prev);
        play_btn = new Gtk.Button.from_icon_name ("media-playback-start-symbolic") { tooltip_text = "Play/Pause (Space / K)" };
        play_btn.clicked.connect (toggle_play);
        var next_btn = new Gtk.Button.from_icon_name ("media-skip-forward-symbolic") { tooltip_text = "Next Item (PageDown)" };
        next_btn.clicked.connect (play_next);
        bottom_bar.append (prev_btn); bottom_bar.append (play_btn); bottom_bar.append (next_btn);
        seek_scale = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 100, 0.5) { hexpand = true, draw_value = false, can_focus = false };
        seek_scale.change_value.connect ((st, val) => {
            if (playbin != null) playbin.seek (rate, Gst.Format.TIME, Gst.SeekFlags.FLUSH | Gst.SeekFlags.KEY_UNIT, Gst.SeekType.SET, (int64) (val * Gst.SECOND), Gst.SeekType.NONE, -1);
            return false;
        });
        bottom_bar.append (seek_scale);
        time_label = new Gtk.Label ("00:00 / 00:00");
        bottom_bar.append (time_label);
        mute_btn = new Gtk.Button.from_icon_name ("audio-volume-high-symbolic") { tooltip_text = "Mute / Unmute (M)", can_focus = false };
        mute_btn.clicked.connect (toggle_mute);
        bottom_bar.append (mute_btn);
        vol_scale = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0.0, 1.0, 0.05) { width_request = 90, draw_value = false, tooltip_text = "Volume", can_focus = false };
        vol_scale.set_value (1.0);
        vol_scale.value_changed.connect (() => {
            volume = vol_scale.get_value ();
            if (volume > 0.0 && muted) { muted = false; mute_btn.icon_name = "audio-volume-high-symbolic"; }
            apply_audio_state ();
        });
        bottom_bar.append (vol_scale);
        speed_dd = new Gtk.DropDown.from_strings ({ "0.25x", "0.5x", "1.0x", "1.5x", "2.0x" }) { selected = 2, tooltip_text = "Speed (J / L)", can_focus = false };
        speed_dd.notify["selected"].connect (() => { double[] r = { 0.25, 0.5, 1.0, 1.5, 2.0 }; set_rate (r[speed_dd.selected]); });
        bottom_bar.append (speed_dd);
        return bottom_bar;
    }

    private void apply_audio_state () {
        if (playbin == null) return;
        playbin.set ("mute", muted);
        playbin.set ("volume", muted ? 0.0 : volume);
    }

    public void set_playlist (VideoItem[] items, int start_index) {
        playlist = items;
        if (playlist.length == 0) { stop (); title_label.label = "No media in current folder"; return; }
        play_index (start_index.clamp (0, playlist.length - 1));
    }

    public bool has_loaded_media () { return playbin != null || media_stack.visible_child_name == "image"; }

    private void play_index (int idx) {
        if (idx < 0 || idx >= playlist.length) return;
        current_idx = idx;
        var it = playlist[idx];
        current_item_changed (it);
        string title = @"[$(idx + 1)/$(playlist.length)] $(it.file_name)";
        if (it.is_image) load_image (it.file_path, title);
        else load_file (it.file_path, title);
    }

    public void play_prev () { if (playlist.length > 0) play_index ((current_idx - 1 + playlist.length) % playlist.length); }
    public void play_next () { if (playlist.length > 0) play_index ((current_idx + 1) % playlist.length); }
    public void step_speed (int delta) { speed_dd.selected = ((int) speed_dd.selected + delta).clamp (0, 4); }

    public void seek_relative (double sec) {
        if (playbin == null) return;
        int64 pos = 0, dur = 0;
        if (playbin.query_position (Gst.Format.TIME, out pos) && playbin.query_duration (Gst.Format.TIME, out dur)) {
            int64 target = (pos + (int64) (sec * Gst.SECOND)).clamp (0, dur);
            playbin.seek (rate, Gst.Format.TIME, Gst.SeekFlags.FLUSH | Gst.SeekFlags.KEY_UNIT, Gst.SeekType.SET, target, Gst.SeekType.NONE, -1);
        }
    }

    public void toggle_mute () {
        muted = !muted;
        mute_btn.icon_name = muted ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic";
        apply_audio_state ();
    }

    public void load_image (string path, string? display_title = null) {
        stop ();
        title_label.label = display_title ?? Path.get_basename (path);
        media_stack.visible_child_name = "image";
        play_btn.sensitive = false; seek_scale.sensitive = false;
        time_label.label = "IMAGE";
        try {
            var pb = new Gdk.Pixbuf.from_file (path).apply_embedded_orientation ();
            image_pic.set_paintable (Gdk.Texture.for_pixbuf (pb));
        } catch (Error e) {}
    }

    public void load_file (string path, string? display_title = null) {
        stop ();
        title_label.label = display_title ?? Path.get_basename (path);
        media_stack.visible_child_name = "video";
        play_btn.sensitive = true; seek_scale.sensitive = true;
        playbin = Gst.ElementFactory.make ("playbin", "player");
        var sink = Gst.ElementFactory.make ("gtk4paintablesink", "sink");
        if (playbin != null && sink != null) {
            Gdk.Paintable paintable;
            sink.get ("paintable", out paintable);
            video_pic.set_paintable (paintable);
            playbin.set ("video-sink", sink);
            try { playbin.set ("uri", Filename.to_uri (path)); } catch (Error e) {}
            playbin.set_state (Gst.State.PLAYING);
            apply_audio_state ();
            Timeout.add (120, () => { apply_audio_state (); return false; });
            play_btn.icon_name = "media-playback-pause-symbolic";
        }
    }

    public void toggle_play () {
        if (playbin == null) return;
        Gst.State st, pend;
        playbin.get_state (out st, out pend, 0);
        if (st == Gst.State.PLAYING) { playbin.set_state (Gst.State.PAUSED); play_btn.icon_name = "media-playback-start-symbolic"; }
        else { playbin.set_state (Gst.State.PLAYING); apply_audio_state (); play_btn.icon_name = "media-playback-pause-symbolic"; }
    }

    public void set_rate (double new_rate) {
        rate = new_rate;
        if (playbin == null) return;
        int64 pos = 0;
        playbin.query_position (Gst.Format.TIME, out pos);
        playbin.seek (rate, Gst.Format.TIME, Gst.SeekFlags.FLUSH | Gst.SeekFlags.ACCURATE, Gst.SeekType.SET, pos, Gst.SeekType.NONE, -1);
    }

    public void stop () {
        if (playbin != null) { playbin.set_state (Gst.State.NULL); playbin = null; }
        video_pic.set_paintable (null);
        image_pic.set_paintable (null);
        play_btn.icon_name = "media-playback-start-symbolic";
    }

    private bool update_position () {
        if (playbin != null) {
            int64 pos = 0, dur = 0;
            if (playbin.query_position (Gst.Format.TIME, out pos) && playbin.query_duration (Gst.Format.TIME, out dur) && dur > 0) {
                double p = (double) pos / Gst.SECOND, d = (double) dur / Gst.SECOND;
                seek_scale.set_range (0, d); seek_scale.set_value (p);
                time_label.label = "%02d:%02d / %02d:%02d".printf ((int) p / 60, (int) p % 60, (int) d / 60, (int) d % 60);
            }
        }
        return true;
    }
}
