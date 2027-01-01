public class ClipFilter : Object {
    public string filter_type { get; set; default = ""; }
    public bool enabled { get; set; default = true; }
    public bool animated { get; set; default = false; }
    public double val1 { get; set; default = 0.0; }
    public double val2 { get; set; default = 0.0; }
    public double val3 { get; set; default = 0.0; }
    public double val4 { get; set; default = 0.0; }
    public double end_val1 { get; set; default = 0.0; }
    public double end_val2 { get; set; default = 0.0; }
    public double end_val3 { get; set; default = 0.0; }
    public double end_val4 { get; set; default = 0.0; }
    public string text_val { get; set; default = ""; }

    public string display_name () {
        if (filter_type == "transform") return "Size, Position & Rotate";
        if (filter_type == "fade") return "Video Fade In / Out";
        if (filter_type == "audio_fade") return "Audio Fade In / Out & Gain";
        if (filter_type == "color") return "Color & Light";
        if (filter_type == "text") return "Text / Title Overlay";
        return filter_type;
    }

    public ClipFilter clone_filter () {
        return new ClipFilter () {
            filter_type = filter_type, enabled = enabled, animated = animated,
            val1 = val1, val2 = val2, val3 = val3, val4 = val4,
            end_val1 = end_val1, end_val2 = end_val2, end_val3 = end_val3, end_val4 = end_val4,
            text_val = text_val
        };
    }
}

public class TimelineClip : Object {
    public string file_path { get; set; default = ""; }
    public string title { get; set; default = ""; }
    public bool is_image { get; set; default = false; }
    public int orig_w { get; set; default = 0; }
    public int orig_h { get; set; default = 0; }
    public int track_index { get; set; default = 1; }
    public double start_sec { get; set; default = 0.0; }
    public double in_point_sec { get; set; default = 0.0; }
    public double duration_sec { get; set; default = 5.0; }
    public double source_duration_sec { get; set; default = 5.0; }
    public double speed { get; set; default = 1.0; }
    public double volume { get; set; default = 1.0; }
    public string transition_type { get; set; default = "crossfade"; }
    public Gee.ArrayList<ClipFilter> filters = new Gee.ArrayList<ClipFilter> ();

    public double end_sec () { return start_sec + duration_sec; }
}
public class TimelineProject : Object {
    public string project_path { get; set; default = ""; }
    public bool is_dirty { get; set; default = false; }
    public int width { get; set; default = 1920; }
    public int height { get; set; default = 1080; }
    public double fps { get; set; default = 30.0; }
    public Gee.ArrayList<TimelineClip> clips = new Gee.ArrayList<TimelineClip> ();
    private Gee.ArrayList<string> undo_stack = new Gee.ArrayList<string> ();
    private Gee.ArrayList<string> redo_stack = new Gee.ArrayList<string> ();

    public string serialize_state (bool pretty = false) {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("width"); b.add_int_value (width);
        b.set_member_name ("height"); b.add_int_value (height);
        b.set_member_name ("fps"); b.add_double_value (fps);
        b.set_member_name ("clips"); b.begin_array ();
        foreach (var c in clips) {
            b.begin_object ();
            b.set_member_name ("file_path"); b.add_string_value (c.file_path);
            b.set_member_name ("title"); b.add_string_value (c.title);
            b.set_member_name ("is_image"); b.add_boolean_value (c.is_image);
            b.set_member_name ("orig_w"); b.add_int_value (c.orig_w);
            b.set_member_name ("orig_h"); b.add_int_value (c.orig_h);
            b.set_member_name ("track_index"); b.add_int_value (c.track_index);
            b.set_member_name ("start_sec"); b.add_double_value (c.start_sec);
            b.set_member_name ("in_point_sec"); b.add_double_value (c.in_point_sec);
            b.set_member_name ("duration_sec"); b.add_double_value (c.duration_sec);
            b.set_member_name ("source_duration_sec"); b.add_double_value (c.source_duration_sec);
            b.set_member_name ("speed"); b.add_double_value (c.speed);
            b.set_member_name ("volume"); b.add_double_value (c.volume);
            b.set_member_name ("transition_type"); b.add_string_value (c.transition_type);
            b.set_member_name ("filters"); b.begin_array ();
            foreach (var f in c.filters) {
                b.begin_object ();
                b.set_member_name ("filter_type"); b.add_string_value (f.filter_type);
                b.set_member_name ("enabled"); b.add_boolean_value (f.enabled);
                b.set_member_name ("animated"); b.add_boolean_value (f.animated);
                b.set_member_name ("val1"); b.add_double_value (f.val1);
                b.set_member_name ("val2"); b.add_double_value (f.val2);
                b.set_member_name ("val3"); b.add_double_value (f.val3);
                b.set_member_name ("val4"); b.add_double_value (f.val4);
                b.set_member_name ("end_val1"); b.add_double_value (f.end_val1);
                b.set_member_name ("end_val2"); b.add_double_value (f.end_val2);
                b.set_member_name ("end_val3"); b.add_double_value (f.end_val3);
                b.set_member_name ("end_val4"); b.add_double_value (f.end_val4);
                b.set_member_name ("text_val"); b.add_string_value (f.text_val);
                b.end_object ();
            }
            b.end_array (); b.end_object ();
        }
        b.end_array (); b.end_object ();
        var gen = new Json.Generator () { pretty = pretty, root = b.get_root () };
        return gen.to_data (null);
    }

    public void restore_state (string json_str) {
        try {
            var p = new Json.Parser (); p.load_from_data (json_str);
            var obj = p.get_root ().get_object ();
            clips.clear ();
            if (obj.has_member ("clips")) {
                foreach (var el in obj.get_array_member ("clips").get_elements ()) {
                    var co = el.get_object ();
                    var tc = new TimelineClip () {
                        file_path = co.get_string_member ("file_path"), title = co.get_string_member ("title"),
                        is_image = co.get_boolean_member ("is_image"),
                        orig_w = co.has_member ("orig_w") ? (int) co.get_int_member ("orig_w") : 0,
                        orig_h = co.has_member ("orig_h") ? (int) co.get_int_member ("orig_h") : 0, track_index = (int) co.get_int_member ("track_index"),
                        start_sec = co.get_double_member ("start_sec"), in_point_sec = co.get_double_member ("in_point_sec"),
                        duration_sec = co.get_double_member ("duration_sec"), source_duration_sec = co.get_double_member ("source_duration_sec"),
                        speed = co.get_double_member ("speed"), volume = co.get_double_member ("volume"),
                        transition_type = co.has_member ("transition_type") ? co.get_string_member ("transition_type") : "crossfade"
                    };
                    if (co.has_member ("filters")) {
                        foreach (var fel in co.get_array_member ("filters").get_elements ()) {
                            var fo = fel.get_object ();
                            tc.filters.add (new ClipFilter () {
                                filter_type = fo.get_string_member ("filter_type"),
                                enabled = fo.get_boolean_member ("enabled"),
                                animated = fo.has_member ("animated") ? fo.get_boolean_member ("animated") : false,
                                val1 = fo.get_double_member ("val1"), val2 = fo.get_double_member ("val2"),
                                val3 = fo.get_double_member ("val3"), val4 = fo.get_double_member ("val4"),
                                end_val1 = fo.has_member ("end_val1") ? fo.get_double_member ("end_val1") : 0.0,
                                end_val2 = fo.has_member ("end_val2") ? fo.get_double_member ("end_val2") : 0.0,
                                end_val3 = fo.has_member ("end_val3") ? fo.get_double_member ("end_val3") : 0.0,
                                end_val4 = fo.has_member ("end_val4") ? fo.get_double_member ("end_val4") : 0.0,
                                text_val = fo.get_string_member ("text_val")
                            });
                        }
                    }
                    clips.add (tc);
                }
            }
        } catch (Error e) {}
    }

    public void push_undo () {
        is_dirty = true;
        undo_stack.add (serialize_state (false));
        if (undo_stack.size > 40) undo_stack.remove_at (0);
        redo_stack.clear ();
    }

    public bool undo () {
        if (undo_stack.size == 0) return false;
        redo_stack.add (serialize_state (false));
        string prev = undo_stack[undo_stack.size - 1];
        undo_stack.remove_at (undo_stack.size - 1);
        restore_state (prev);
        return true;
    }

    public bool redo () {
        if (redo_stack.size == 0) return false;
        undo_stack.add (serialize_state (false));
        string next = redo_stack[redo_stack.size - 1];
        redo_stack.remove_at (redo_stack.size - 1);
        restore_state (next);
        return true;
    }

    public bool merge_with_next (TimelineClip target) {
        TimelineClip? next_c = null;
        foreach (var c in clips) {
            if (c != target && c.track_index == target.track_index && c.file_path == target.file_path && Math.fabs (c.start_sec - target.end_sec ()) < 0.15) {
                next_c = c; break;
            }
        }
        if (next_c == null) return false;
        push_undo ();
        target.duration_sec = (next_c.end_sec () - target.start_sec);
        clips.remove (next_c);
        return true;
    }

    public void add_from_library (VideoItem it) {
        int tr = 1;
        if (it.is_audio || MediaScanner.is_audio_file (it.file_name)) tr = 2;
        double max_end = 0.0;
        foreach (var c in clips) if (c.track_index == tr && c.end_sec () > max_end) max_end = c.end_sec ();
        double dur = it.is_image ? 5.0 : (it.duration_sec > 0.1 ? it.duration_sec : 5.0);
        var tc = new TimelineClip () {
            file_path = it.file_path, title = it.file_name, is_image = it.is_image,
            orig_w = it.width, orig_h = it.height,
            track_index = tr, start_sec = max_end, in_point_sec = 0.0,
            duration_sec = dur, source_duration_sec = dur
        };
        clips.add (tc);
    }

    public TimelineClip? split_clip (TimelineClip target, double split_time) {
        if (split_time <= target.start_sec + 0.1 || split_time >= target.end_sec () - 0.1) return null;
        double left_dur = split_time - target.start_sec;
        double right_dur = target.duration_sec - left_dur;
        var right = new TimelineClip () {
            file_path = target.file_path, title = target.title, is_image = target.is_image,
            orig_w = target.orig_w, orig_h = target.orig_h,
            track_index = target.track_index, start_sec = split_time,
            in_point_sec = target.in_point_sec + (left_dur * target.speed),
            duration_sec = right_dur, source_duration_sec = target.source_duration_sec,
            speed = target.speed, volume = target.volume
        };
        foreach (var f in target.filters) {
            right.filters.add (new ClipFilter () {
                filter_type = f.filter_type, enabled = f.enabled, animated = f.animated,
                val1 = f.val1, val2 = f.val2, val3 = f.val3, val4 = f.val4,
                end_val1 = f.end_val1, end_val2 = f.end_val2, end_val3 = f.end_val3, end_val4 = f.end_val4,
                text_val = f.text_val
            });
        }
        target.duration_sec = left_dur;
        clips.add (right);
        return right;
    }

    public double total_duration () {
        double max_e = 10.0;
        foreach (var c in clips) if (c.end_sec () > max_e) max_e = c.end_sec ();
        return max_e;
    }

    public int collect_external_media (string project_file_path) {
        string base_dir = Path.get_dirname (project_file_path);
        string stem = Path.get_basename (project_file_path);
        int dot = stem.last_index_of_char ('.');
        if (dot > 0) stem = stem.substring (0, dot);
        string media_dir = Path.build_filename (base_dir, stem + "_media");
        int copied = 0;
        foreach (var c in clips) {
            if (c.file_path == "" || !FileUtils.test (c.file_path, FileTest.EXISTS)) continue;
            if (!c.file_path.has_prefix (base_dir + "/")) {
                DirUtils.create_with_parents (media_dir, 0755);
                string dst = Path.build_filename (media_dir, Path.get_basename (c.file_path));
                if (!FileUtils.test (dst, FileTest.EXISTS)) {
                    try { File.new_for_path (c.file_path).copy (File.new_for_path (dst), FileCopyFlags.NONE, null, null); } catch (Error e) {}
                }
                if (FileUtils.test (dst, FileTest.EXISTS)) { c.file_path = dst; copied++; }
            }
        }
        return copied;
    }

    public void auto_save_backup () {
        if (!is_dirty || clips.size == 0) return;
        string target = "";
        if (project_path != "") {
            target = project_path + ".autosave";
        } else {
            string cdir = Path.build_filename (Environment.get_user_cache_dir (), "cinestudio");
            DirUtils.create_with_parents (cdir, 0755);
            target = Path.build_filename (cdir, "autosave.cinestudio");
        }
        try { FileUtils.set_contents (target, serialize_state (true)); is_dirty = false; } catch (Error e) {}
    }

    public void save_to_file (string path) {
        project_path = path;
        try { FileUtils.set_contents (path, serialize_state (true)); is_dirty = false; } catch (Error e) {}
    }

    public void load_from_file (string path) {
        if (!FileUtils.test (path, FileTest.EXISTS)) return;
        try {
            string raw;
            if (FileUtils.get_contents (path, out raw)) { project_path = path; restore_state (raw); }
        } catch (Error e) {}
    }
}
