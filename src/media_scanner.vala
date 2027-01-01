public class MediaScanner : Object {
    private static string? cache_dir = null;
    private static ThreadPool<ScanJob>? pool = null;
    public static int current_generation = 0;
    private static int total_jobs = 0;
    private static int done_jobs = 0;
    public delegate void ProgressCallback (int done, int total);
    public static ProgressCallback? on_progress = null;

    private class ScanJob {
        public VideoItem item;
        public int gen;
        public bool probe_meta;
        public SourceFunc? on_done;
        public ScanJob (VideoItem it, int g, bool probe, owned SourceFunc? cb) {
            item = it; gen = g; probe_meta = probe; on_done = (owned) cb;
        }
    }

    public static void reset_progress () { total_jobs = 0; done_jobs = 0; if (on_progress != null) on_progress (0, 0); }

    public static void enqueue (VideoItem it, bool probe_meta, owned SourceFunc? on_done = null) {
        ensure_pool ();
        int g = current_generation;
        total_jobs++;
        if (on_progress != null) on_progress (done_jobs, total_jobs);
        try { pool.add (new ScanJob (it, g, probe_meta, (owned) on_done)); } catch (Error e) {}
    }

    private static void ensure_pool () {
        if (pool != null) return;
        try {
            pool = new ThreadPool<ScanJob>.with_owned_data ((job) => {
                if (job.gen != current_generation) return;
                if (job.probe_meta) {
                    probe_metadata (job.item);
                    VideoDatabase.get_default ().upsert_video (job.item);
                }
                ensure_thumbnail (job.item);
                if (job.gen == current_generation) {
                    Idle.add (() => { done_jobs++; if (on_progress != null) on_progress (done_jobs, total_jobs); return false; });
                    if (job.on_done != null) Idle.add ((owned) job.on_done);
                }
            }, 3, false);
        } catch (Error e) {}
    }
    public static string get_cache_dir () {
        if (cache_dir == null) {
            cache_dir = Path.build_filename (Environment.get_user_cache_dir (), "cinestudio", "thumbs");
            DirUtils.create_with_parents (cache_dir, 0755);
        }
        return cache_dir;
    }

    public static bool is_image_file (string name) {
        string low = name.down ();
        string[] exts = { ".jpg", ".jpeg", ".png", ".webp" };
        foreach (string ext in exts) if (low.has_suffix (ext)) return true;
        return false;
    }

    public static bool is_audio_file (string name) {
        string low = name.down ();
        string[] exts = { ".mp3", ".wav", ".flac", ".ogg", ".m4a", ".aac", ".opus", ".wma" };
        foreach (string ext in exts) if (low.has_suffix (ext)) return true;
        return false;
    }

    public static bool is_media_file (string name) {
        if (is_image_file (name) || is_audio_file (name)) return true;
        string low = name.down ();
        string[] exts = { ".mp4", ".mkv", ".mov", ".avi", ".webm", ".mts", ".m2ts", ".m4v", ".mpg", ".mpeg" };
        foreach (string ext in exts) if (low.has_suffix (ext)) return true;
        return false;
    }

    public static string get_thumb_path (string file_path) {
        return Path.build_filename (get_cache_dir (), Checksum.compute_for_string (ChecksumType.MD5, file_path) + ".jpg");
    }

    public static string? ensure_thumbnail (VideoItem it) {
        string out_path = get_thumb_path (it.file_path);
        if (FileUtils.test (out_path, FileTest.EXISTS)) return out_path;
        if (is_image_file (it.file_name)) {
            try {
                var raw_pb = new Gdk.Pixbuf.from_file (it.file_path);
                var rot_pb = raw_pb.apply_embedded_orientation ();
                int rw = rot_pb.get_width (), rh = rot_pb.get_height ();
                double sc = double.min (360.0 / rw, 240.0 / rh);
                var pb = (sc < 1.0) ? rot_pb.scale_simple ((int) (rw * sc), (int) (rh * sc), Gdk.InterpType.BILINEAR) : rot_pb;
                pb.save (out_path, "jpeg", "quality", "85");
                return out_path;
            } catch (Error e) { return null; }
        }
        try {
            string[] argv = { "ffmpegthumbnailer", "-i", it.file_path, "-o", out_path, "-s", "360", "-q", "85" };
            int st = 0;
            Process.spawn_sync (null, argv, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDERR_TO_DEV_NULL, null, null, null, out st);
            if (FileUtils.test (out_path, FileTest.EXISTS)) return out_path;
        } catch (Error e) {}
        return null;
    }

    private static string? probe_ffprobe_date (string path) {
        try {
            string out_s = "";
            string[] argv = { "ffprobe", "-v", "quiet", "-show_entries", "format_tags=creation_time", "-of", "default=noprint_wrappers=1:nokey=1", path };
            Process.spawn_sync (null, argv, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDERR_TO_DEV_NULL, null, out out_s, null, null);
            string t = out_s.strip ();
            if (t.length >= 19) {
                var dt = new DateTime.from_iso8601 (t, new TimeZone.utc ());
                if (dt != null) return dt.to_local ().format ("%Y-%m-%d %H:%M:%S");
                return t.substring (0, 10) + " " + t.substring (11, 8);
            }
        } catch (Error e) {}
        return null;
    }

    private static string? probe_image_exif_date (string path) {
        try {
            string out_s = "";
            string[] argv = { "exiv2", "-g", "Exif.Photo.DateTimeOriginal", "-Pv", path };
            Process.spawn_sync (null, argv, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDERR_TO_DEV_NULL, null, out out_s, null, null);
            string t = out_s.strip ();
            if (t.length >= 19) return t.substring (0, 4) + "-" + t.substring (5, 2) + "-" + t.substring (8, 2) + " " + t.substring (11, 8);
        } catch (Error e) {}
        return null;
    }

    public static void probe_metadata (VideoItem item) {
        try {
            var fi = File.new_for_path (item.file_path).query_info (FileAttribute.STANDARD_SIZE + "," + FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE);
            item.file_size = fi.get_size ();
            var mod = fi.get_modification_date_time ();
            if (mod != null) item.recorded_at = mod.format ("%Y-%m-%d %H:%M:%S");
        } catch (Error e) {}

        if (is_audio_file (item.file_name)) {
            item.is_audio = true; item.has_audio = true; item.codec = "audio";
            try {
                var disc = new Gst.PbUtils.Discoverer (5 * Gst.SECOND);
                var info = disc.discover_uri (Filename.to_uri (item.file_path));
                item.duration_sec = (double) info.get_duration () / (double) Gst.SECOND;
            } catch (Error e) {}
            return;
        }
        if (is_image_file (item.file_name)) {
            item.is_image = true; item.has_audio = false; item.codec = "image";
            try {
                var pbi = new Gdk.Pixbuf.from_file (item.file_path).apply_embedded_orientation ();
                item.width = pbi.get_width (); item.height = pbi.get_height ();
            } catch (Error e) {}
            string? ex = probe_image_exif_date (item.file_path);
            if (ex != null) { item.recorded_at = ex; item.has_embedded_date = true; }
            return;
        }

        try {
            var disc = new Gst.PbUtils.Discoverer (5 * Gst.SECOND);
            var info = disc.discover_uri (Filename.to_uri (item.file_path));
            item.duration_sec = (double) info.get_duration () / (double) Gst.SECOND;
            item.has_audio = (info.get_audio_streams ().length () > 0);
            var tags = info.get_tags ();
            Gst.DateTime? dt = null;
            if (tags != null && tags.get_date_time (Gst.Tags.DATE_TIME, out dt) && dt != null) {
                item.has_embedded_date = true;
                var gdt = dt.to_g_date_time ();
                if (gdt != null) item.recorded_at = gdt.to_local ().format ("%Y-%m-%d %H:%M:%S");
                else item.recorded_at = "%04d-%02d-%02d %02d:%02d:%02d".printf (dt.get_year (), dt.get_month (), dt.get_day (), dt.get_hour (), dt.get_minute (), dt.get_second ());
            } else {
                string? ff_dt = probe_ffprobe_date (item.file_path);
                if (ff_dt != null) { item.recorded_at = ff_dt; item.has_embedded_date = true; }
            }
            foreach (var stream in info.get_video_streams ()) {
                var vs = stream as Gst.PbUtils.DiscovererVideoInfo;
                if (vs != null) {
                    item.width = (int) vs.get_width (); item.height = (int) vs.get_height ();
                    uint num = vs.get_framerate_num (), den = vs.get_framerate_denom ();
                    if (den > 0) item.fps = (double) num / (double) den;
                    var caps = vs.get_caps ();
                    if (caps != null && caps.get_size () > 0) item.codec = caps.get_structure (0).get_name ();
                    string? orient = null;
                    if (tags != null && tags.get_string (Gst.Tags.IMAGE_ORIENTATION, out orient) && orient != null) {
                        if (orient.contains ("90") || orient.contains ("270")) { int tmp = item.width; item.width = item.height; item.height = tmp; }
                    }
                    break;
                }
            }
        } catch (Error e) {}
    }
}
