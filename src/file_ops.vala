public class FileOps : Object {
    private static bool is_cut = false;
    private static GenericArray<string> internal_paths = new GenericArray<string> ();

    private static bool path_in_internal (string target) {
        for (int i = 0; i < internal_paths.length; i++) if (internal_paths[i] == target) return true;
        return false;
    }

    public static void copy_to_clipboard (Gdk.Clipboard cb, string[] paths, bool cut) {
        is_cut = cut;
        internal_paths = new GenericArray<string> ();
        File[] files = {};
        foreach (string p in paths) {
            internal_paths.add (p);
            files += File.new_for_path (p);
        }
        var val = Value (typeof (Gdk.FileList));
        val.set_boxed (new Gdk.FileList.from_array (files));
        cb.set_value (val);
    }

    private static string unique_dest_path (string dest_dir, string base_name) {
        string candidate = Path.build_filename (dest_dir, base_name);
        if (!FileUtils.test (candidate, FileTest.EXISTS)) return candidate;
        int dot = base_name.last_index_of_char ('.');
        string stem = (dot > 0) ? base_name.substring (0, dot) : base_name;
        string ext = (dot > 0) ? base_name.substring (dot) : "";
        for (int i = 1; i < 999; i++) {
            string alt = Path.build_filename (dest_dir, @"$(stem)_$(i)$(ext)");
            if (!FileUtils.test (alt, FileTest.EXISTS)) return alt;
        }
        return candidate;
    }

    public static bool transfer_item (string src_path, string dest_dir, bool move) {
        if (!FileUtils.test (src_path, FileTest.EXISTS) || !FileUtils.test (dest_dir, FileTest.IS_DIR)) return false;
        if (move && Path.get_dirname (src_path) == dest_dir) return false;
        if (FileUtils.test (src_path, FileTest.IS_DIR) && (dest_dir == src_path || dest_dir.has_prefix (src_path + "/"))) return false;
        string dst = unique_dest_path (dest_dir, Path.get_basename (src_path));
        if (FileUtils.test (src_path, FileTest.IS_DIR)) return transfer_dir_recursive (src_path, dst, move);
        return transfer_single_file (src_path, dst, move);
    }

    private static bool transfer_single_file (string src_path, string dst_path, bool move) {
        try {
            var sf = File.new_for_path (src_path), df = File.new_for_path (dst_path);
            if (move) {
                sf.move (df, FileCopyFlags.OVERWRITE, null, null);
                VideoDatabase.get_default ().update_video_path (src_path, dst_path);
            } else {
                sf.copy (df, FileCopyFlags.OVERWRITE, null, null);
            }
            return true;
        } catch (Error e) { return false; }
    }

    private static bool transfer_dir_recursive (string src_dir, string dst_dir, bool move) {
        if (move && FileUtils.rename (src_dir, dst_dir) == 0) {
            VideoDatabase.get_default ().update_folder_prefix (src_dir, dst_dir);
            return true;
        }
        if (DirUtils.create_with_parents (dst_dir, 0755) != 0) return false;
        try {
            var dir = Dir.open (src_dir);
            string? name;
            while ((name = dir.read_name ()) != null) {
                string s_child = Path.build_filename (src_dir, name);
                string d_child = Path.build_filename (dst_dir, name);
                if (FileUtils.test (s_child, FileTest.IS_DIR)) transfer_dir_recursive (s_child, d_child, move);
                else transfer_single_file (s_child, d_child, move);
            }
            if (move) DirUtils.remove (src_dir);
            return true;
        } catch (Error e) { return false; }
    }

    public static bool rename_media (string old_path, string new_name, out string new_path) {
        new_path = Path.build_filename (Path.get_dirname (old_path), new_name);
        if (old_path == new_path || FileUtils.test (new_path, FileTest.EXISTS)) return false;
        if (FileUtils.rename (old_path, new_path) != 0) return false;
        VideoDatabase.get_default ().update_video_path (old_path, new_path);
        return true;
    }

    public delegate void BatchDoneCallback (int done_count);
    public delegate void TransferProgressCallback (int done, int total, string label);
    public static TransferProgressCallback? on_transfer_progress = null;

    public static void transfer_batch_async (string[] src_paths, string dest_dir, bool move, owned BatchDoneCallback on_done) {
        var owned_list = new GenericArray<string> ();
        foreach (string p in src_paths) owned_list.add (p);
        string dest_copy = dest_dir;
        new Thread<void> ("file-transfer", () => {
            int ok = 0;
            int tot = owned_list.length;
            Idle.add (() => { if (on_transfer_progress != null) on_transfer_progress (0, tot, move ? "Moving" : "Copying"); return false; });
            for (int i = 0; i < tot; i++) {
                if (transfer_item (owned_list[i], dest_copy, move)) ok++;
                int cur = i + 1;
                Idle.add (() => { if (on_transfer_progress != null) on_transfer_progress (cur, tot, move ? "Moving" : "Copying"); return false; });
            }
            Idle.add (() => { if (on_transfer_progress != null) on_transfer_progress (0, 0, ""); on_done (ok); return false; });
        });
    }

    public static async int paste_from_clipboard (Gdk.Clipboard cb, string target_dir) {
        int done = 0;
        try {
            var val = yield cb.read_value_async (typeof (Gdk.FileList), Priority.DEFAULT, null);
            var fl = (Gdk.FileList) val.get_boxed ();
            if (fl != null) {
                var to_proc = new GenericArray<string> ();
                var move_flags = new GenericArray<bool> ();
                foreach (var f in fl.get_files ()) {
                    string? p = f.get_path ();
                    if (p != null && (FileUtils.test (p, FileTest.IS_DIR) || MediaScanner.is_media_file (p))) {
                        to_proc.add (p);
                        move_flags.add (is_cut && path_in_internal (p));
                    }
                }
                string dest_copy = target_dir;
                SourceFunc resume = paste_from_clipboard.callback;
                new Thread<void> ("paste-worker", () => {
                    int tot = to_proc.length;
                    Idle.add (() => { if (on_transfer_progress != null) on_transfer_progress (0, tot, "Pasting"); return false; });
                    for (int i = 0; i < tot; i++) {
                        if (transfer_item (to_proc[i], dest_copy, move_flags[i])) done++;
                        int cur = i + 1;
                        Idle.add (() => { if (on_transfer_progress != null) on_transfer_progress (cur, tot, "Pasting"); return false; });
                    }
                    Idle.add (() => { if (on_transfer_progress != null) on_transfer_progress (0, 0, ""); return false; });
                    Idle.add ((owned) resume);
                });
                yield;
                if (is_cut && done > 0) { is_cut = false; internal_paths = new GenericArray<string> (); }
            }
        } catch (Error e) {}
        return done;
    }
}
