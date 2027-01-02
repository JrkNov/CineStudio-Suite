public class AppConfig : Object {
    private static AppConfig? instance = null;
    private string config_path;

    public string theme { get; set; default = "system"; }
    public string hw_accel { get; set; default = "auto"; }
    public string library_root { get; set; default = ""; }
    public string last_folder { get; set; default = ""; }
    public bool include_subfolders { get; set; default = false; }
    public int sort_mode { get; set; default = 0; }
    public int preview_quality { get; set; default = 0; }
    public bool use_proxies { get; set; default = true; }
    public int left_pane_width { get; set; default = 290; }
    public int right_pane_width { get; set; default = 330; }
    public string[] favorite_folders = {};
    public string[] rename_presets = {
        "{YYYY}-{MM}-{DD}_{HH}-{mm}-{ss}_{TEXT}_{SEQ3}",
        "{TEXT}_{YYYY}-{MM}-{DD}_{HH}-{mm}-{ss}_{SEQ3}",
        "{YYYY}-{MM}-{DD}_{ORIG}"
    };

    public static AppConfig get_default () {
        if (instance == null) instance = new AppConfig ();
        return instance;
    }

    private AppConfig () {
        string dir = Path.build_filename (Environment.get_user_config_dir (), "cinestudio");
        DirUtils.create_with_parents (dir, 0755);
        config_path = Path.build_filename (dir, "settings.json");
        string vid_dir = Environment.get_user_special_dir (UserDirectory.VIDEOS) ?? Environment.get_home_dir ();
        library_root = vid_dir; last_folder = vid_dir;
        load ();
    }
    public void add_favorite_folder (string path) {
        if (path == "" || (path in favorite_folders) || favorite_folders.length >= 15) return;
        string[] next = favorite_folders; next += path; favorite_folders = next;
        save ();
    }

    public void remove_favorite_folder (string path) {
        string[] next = {};
        foreach (string f in favorite_folders) if (f != path) next += f;
        favorite_folders = next;
        save ();
    }

    public void move_favorite_folder (int idx, int delta) {
        int target = idx + delta;
        if (idx < 0 || idx >= favorite_folders.length || target < 0 || target >= favorite_folders.length) return;
        string tmp = favorite_folders[idx]; favorite_folders[idx] = favorite_folders[target]; favorite_folders[target] = tmp;
        save ();
    }

    public void add_rename_preset (string mask) {
        string m = mask.strip ();
        if (m == "" || (m in rename_presets)) return;
        string[] next = rename_presets; next += m; rename_presets = next;
        save ();
    }

    public void remove_rename_preset (int idx) {
        if (rename_presets.length <= 1 || idx < 0 || idx >= rename_presets.length) return;
        string[] next = {};
        for (int i = 0; i < rename_presets.length; i++) if (i != idx) next += rename_presets[i];
        rename_presets = next;
        save ();
    }

    public void load () {
        if (!FileUtils.test (config_path, FileTest.EXISTS)) return;
        try {
            var p = new Json.Parser (); p.load_from_file (config_path);
            var obj = p.get_root ().get_object ();
            if (obj.has_member ("theme")) theme = obj.get_string_member ("theme");
            if (obj.has_member ("hw_accel")) hw_accel = obj.get_string_member ("hw_accel");
            if (obj.has_member ("library_root")) library_root = obj.get_string_member ("library_root");
            if (obj.has_member ("last_folder")) last_folder = obj.get_string_member ("last_folder");
            if (obj.has_member ("include_subfolders")) include_subfolders = obj.get_boolean_member ("include_subfolders");
            if (obj.has_member ("sort_mode")) sort_mode = (int) obj.get_int_member ("sort_mode");
            if (obj.has_member ("preview_quality")) preview_quality = ((int) obj.get_int_member ("preview_quality")).clamp (0, 2);
            if (obj.has_member ("use_proxies")) use_proxies = obj.get_boolean_member ("use_proxies");
            if (obj.has_member ("left_pane_width")) left_pane_width = (int) obj.get_int_member ("left_pane_width");
            if (obj.has_member ("right_pane_width")) right_pane_width = (int) obj.get_int_member ("right_pane_width");
            if (obj.has_member ("rename_presets")) {
                string[] rp = {};
                foreach (var el in obj.get_array_member ("rename_presets").get_elements ()) {
                    string v = el.get_string ().strip ();
                    if (v != "") rp += v;
                }
                if (rp.length > 0) rename_presets = rp;
            }
            if (obj.has_member ("favorite_folders")) {
                string[] loaded = {};
                foreach (var el in obj.get_array_member ("favorite_folders").get_elements ()) {
                    string fp = el.get_string ();
                    if (fp != "" && FileUtils.test (fp, FileTest.IS_DIR)) loaded += fp;
                }
                favorite_folders = loaded;
            }
        } catch (Error e) {}
    }

    public void save () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("theme"); b.add_string_value (theme);
        b.set_member_name ("hw_accel"); b.add_string_value (hw_accel);
        b.set_member_name ("library_root"); b.add_string_value (library_root);
        b.set_member_name ("last_folder"); b.add_string_value (last_folder);
        b.set_member_name ("include_subfolders"); b.add_boolean_value (include_subfolders);
        b.set_member_name ("sort_mode"); b.add_int_value (sort_mode);
        b.set_member_name ("preview_quality"); b.add_int_value (preview_quality);
        b.set_member_name ("use_proxies"); b.add_boolean_value (use_proxies);
        b.set_member_name ("left_pane_width"); b.add_int_value (left_pane_width);
        b.set_member_name ("right_pane_width"); b.add_int_value (right_pane_width);
        b.set_member_name ("rename_presets"); b.begin_array ();
        foreach (string r in rename_presets) b.add_string_value (r);
        b.end_array ();
        b.set_member_name ("favorite_folders"); b.begin_array ();
        foreach (string f in favorite_folders) b.add_string_value (f);
        b.end_array (); b.end_object ();
        var gen = new Json.Generator () { pretty = true, root = b.get_root () };
        try { gen.to_file (config_path); } catch (Error e) {}
    }
}
