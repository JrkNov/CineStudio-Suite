public class ProxyManager : Object {
    private static string? proxy_dir = null;
    private static Gee.HashSet<string>? in_flight = null;
    private static Mutex lock_mx = Mutex ();

    public static string? render_animated_photo_video (TimelineClip tc, ClipFilter f, int pw, int ph, int fps) {
        string key = "%s|%d|%d|%d|%.3f|%.3f|%.1f|%.1f|%.1f|%.1f|%.1f|%.1f".printf (
            tc.file_path, pw, ph, fps, tc.duration_sec, f.val1, f.end_val1, f.val2, f.end_val2, f.val3, f.end_val3, f.val4
        );
        string out_mp4 = Path.build_filename (get_proxy_dir (), "kb_" + Checksum.compute_for_string (ChecksumType.MD5, key) + ".mp4");
        if (FileUtils.test (out_mp4, FileTest.EXISTS)) return out_mp4;

        try {
            var raw = new Gdk.Pixbuf.from_file (tc.file_path).apply_embedded_orientation ();
            int iw = raw.get_width (), ih = raw.get_height ();
            double src_ar = (double) iw / (double) ih;
            double dst_ar = (double) pw / (double) ph;
            double base_w = (src_ar >= dst_ar) ? (double) pw : ((double) ph * src_ar);
            double base_h = (src_ar >= dst_ar) ? ((double) pw / src_ar) : (double) ph;

            int frames = int.max (2, (int) Math.round (tc.duration_sec * fps));
            string tmp_mp4 = out_mp4 + ".tmp.mp4";
            string[] argv = {
                "ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "bgra",
                "-s", @"$(pw)x$(ph)", "-r", @"$(fps)", "-i", "-",
                "-c:v", "libx264", "-preset", "ultrafast", "-crf", "18", "-pix_fmt", "yuv420p", tmp_mp4
            };
            Pid pid; int in_fd;
            Process.spawn_async_with_pipes (null, argv, null, SpawnFlags.SEARCH_PATH | SpawnFlags.DO_NOT_REAP_CHILD, null, out pid, out in_fd, null, null);
            var stream = FileStream.fdopen (in_fd, "wb");

            var frame_surf = new Cairo.ImageSurface (Cairo.Format.ARGB32, pw, ph);
            var cr = new Cairo.Context (frame_surf);
            double sx = (double) pw / 1920.0, sy = (double) ph / 1080.0;
            int stride = frame_surf.get_stride ();

            for (int i = 0; i < frames; i++) {
                double t = (frames > 1) ? ((double) i / (double) (frames - 1)) : 0.0;
                double z = f.val1 + (f.end_val1 - f.val1) * t;
                double px = (f.val2 + (f.end_val2 - f.val2) * t) * sx;
                double py = (f.val3 + (f.end_val3 - f.val3) * t) * sy;
                double rot = ((f.val4 + (f.end_val4 - f.val4) * t) * Math.PI) / 180.0;

                cr.set_source_rgb (0, 0, 0);
                cr.rectangle (0, 0, pw, ph); cr.fill ();
                cr.save ();
                cr.translate (pw * 0.5 + px, ph * 0.5 + py);
                if (Math.fabs (rot) > 0.001) cr.rotate (rot);
                cr.scale ((base_w * z) / (double) iw, (base_h * z) / (double) ih);
                Gdk.cairo_set_source_pixbuf (cr, raw, -iw * 0.5, -ih * 0.5);
                cr.get_source ().set_filter (Cairo.Filter.BILINEAR);
                cr.paint ();
                cr.restore ();
                frame_surf.flush ();
                unowned uint8[] data = frame_surf.get_data ();
                stream.write (data[0 : stride * ph]);
            }
            stream = null;
            int status = 0;
            Posix.waitpid (pid, out status, 0);
            Process.close_pid (pid);
            if (FileUtils.test (tmp_mp4, FileTest.EXISTS)) { FileUtils.rename (tmp_mp4, out_mp4); return out_mp4; }
        } catch (Error e) {}
        return null;
    }

    public static string get_proxy_dir () {
        if (proxy_dir == null) {
            proxy_dir = Path.build_filename (Environment.get_user_cache_dir (), "cinestudio", "proxies");
            DirUtils.create_with_parents (proxy_dir, 0755);
        }
        return proxy_dir;
    }

    public static string get_proxy_path (string orig_path, bool is_image) {
        string hash = Checksum.compute_for_string (ChecksumType.MD5, orig_path);
        return Path.build_filename (get_proxy_dir (), hash + (is_image ? "_proxy.jpg" : "_proxy.mp4"));
    }

    public static string resolve_playback_path (TimelineClip c) {
        if (!AppConfig.get_default ().use_proxies) return c.file_path;
        if (c.track_index == 2 || MediaScanner.is_audio_file (c.file_path)) return c.file_path;
        string px = get_proxy_path (c.file_path, c.is_image);
        if (FileUtils.test (px, FileTest.EXISTS)) return px;
        return c.file_path;
    }

    public static bool needs_proxy (TimelineClip c) {
        if (c.track_index == 2 || MediaScanner.is_audio_file (c.file_path)) return false;
        if (!FileUtils.test (c.file_path, FileTest.EXISTS)) return false;
        if (c.is_image && c.orig_w > 0 && c.orig_w <= 1280 && c.orig_h <= 1280) return false;
        if (!c.is_image && c.orig_w > 0 && c.orig_w <= 640) return false;
        string px = get_proxy_path (c.file_path, c.is_image);
        return !FileUtils.test (px, FileTest.EXISTS);
    }
    public delegate void ProxyDoneCallback (int generated_count);

    public static void generate_missing_async (Gee.ArrayList<TimelineClip> clips, owned ProxyDoneCallback on_done) {
        var todo = new Gee.ArrayList<TimelineClip> ();
        lock_mx.lock ();
        if (in_flight == null) in_flight = new Gee.HashSet<string> ();
        foreach (var c in clips) {
            if (needs_proxy (c) && !in_flight.contains (c.file_path)) {
                in_flight.add (c.file_path);
                todo.add (c);
            }
        }
        lock_mx.unlock ();

        if (todo.size == 0) {
            on_done (0);
            return;
        }

        new Thread<void> ("proxy-gen", () => {
            int done = 0;
            int total = todo.size;
            Idle.add (() => {
                if (TimelineEditorView.on_timeline_progress != null)
                    TimelineEditorView.on_timeline_progress (0, total, "Generating Proxy Media");
                return false;
            });

            foreach (var c in todo) {
                string dst = get_proxy_path (c.file_path, c.is_image);
                string tmp = dst + ".tmp" + (c.is_image ? ".jpg" : ".mp4");
                bool ok = false;
                if (c.is_image) {
                    try {
                        var raw = new Gdk.Pixbuf.from_file (c.file_path).apply_embedded_orientation ();
                        int rw = raw.get_width (), rh = raw.get_height ();
                        double sc = double.min (1280.0 / rw, 720.0 / rh);
                        var scaled = (sc < 1.0) ? raw.scale_simple ((int) (rw * sc), (int) (rh * sc), Gdk.InterpType.BILINEAR) : raw;
                        scaled.save (tmp, "jpeg", "quality", "88");
                        ok = FileUtils.test (tmp, FileTest.EXISTS);
                    } catch (Error e) {}
                } else {
                    try {
                        string[] argv = {
                            "ffmpeg", "-y", "-v", "error", "-i", c.file_path,
                            "-vf", "scale=640:-2",
                            "-c:v", "libx264", "-preset", "ultrafast", "-crf", "24", "-g", "15",
                            "-c:a", "aac", "-b:a", "128k",
                            tmp
                        };
                        int st = 0;
                        Process.spawn_sync (null, argv, null, SpawnFlags.SEARCH_PATH, null, null, null, out st);
                        ok = (st == 0 && FileUtils.test (tmp, FileTest.EXISTS));
                    } catch (Error e) {}
                }
                if (ok) FileUtils.rename (tmp, dst);
                else if (FileUtils.test (tmp, FileTest.EXISTS)) FileUtils.unlink (tmp);

                lock_mx.lock ();
        if (in_flight == null) in_flight = new Gee.HashSet<string> ();
                in_flight.remove (c.file_path);
                lock_mx.unlock ();

                done++;
                int cur = done;
                Idle.add (() => {
                    if (TimelineEditorView.on_timeline_progress != null)
                        TimelineEditorView.on_timeline_progress (cur, total, "Generating Proxy Media");
                    return false;
                });
            }

            Idle.add (() => {
                if (TimelineEditorView.on_timeline_progress != null)
                    TimelineEditorView.on_timeline_progress (0, 0, "");
                on_done (done);
                return false;
            });
        });
    }
}
