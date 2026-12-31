public class VideoDatabase : Object {
    private static VideoDatabase? instance = null;
    private Sqlite.Database db;
    private Mutex db_mutex = Mutex ();

    public static VideoDatabase get_default () {
        if (instance == null) instance = new VideoDatabase ();
        return instance;
    }

    private VideoDatabase () {
        string dir = Path.build_filename (Environment.get_user_data_dir (), "cinestudio");
        DirUtils.create_with_parents (dir, 0755);
        Sqlite.Database.open (Path.build_filename (dir, "library.db"), out db);
        db.exec ("PRAGMA journal_mode=WAL;");
        db.exec ("PRAGMA synchronous=NORMAL;");
        db.exec ("CREATE TABLE IF NOT EXISTS videos (id INTEGER PRIMARY KEY AUTOINCREMENT, file_path TEXT UNIQUE, folder_path TEXT, file_name TEXT, file_size INTEGER DEFAULT 0, duration_sec REAL DEFAULT 0, width INTEGER DEFAULT 0, height INTEGER DEFAULT 0, fps REAL DEFAULT 0, codec TEXT DEFAULT '', has_audio INTEGER DEFAULT 1, is_image INTEGER DEFAULT 0, recorded_at TEXT DEFAULT '', has_embedded_date INTEGER DEFAULT 0, rating INTEGER DEFAULT 0, tags TEXT DEFAULT '');");
        db.exec ("ALTER TABLE videos ADD COLUMN file_size INTEGER DEFAULT 0;");
        db.exec ("ALTER TABLE videos ADD COLUMN has_audio INTEGER DEFAULT 1;");
        db.exec ("ALTER TABLE videos ADD COLUMN is_image INTEGER DEFAULT 0;");
        db.exec ("ALTER TABLE videos ADD COLUMN recorded_at TEXT DEFAULT '';");
        db.exec ("ALTER TABLE videos ADD COLUMN has_embedded_date INTEGER DEFAULT 0;");
        db.exec ("CREATE INDEX IF NOT EXISTS idx_videos_folder ON videos(folder_path);");
        db.exec ("CREATE INDEX IF NOT EXISTS idx_videos_rec ON videos(recorded_at);");
    }

    private static string escape_like (string input) {
        return input.replace ("\\", "\\\\").replace ("%", "\\%").replace ("_", "\\_");
    }
    public void upsert_video (VideoItem it) {
        db_mutex.lock ();
        try {
            Sqlite.Statement stmt;
            db.prepare_v2 ("INSERT INTO videos (file_path, folder_path, file_name, file_size, duration_sec, width, height, fps, codec, has_audio, is_image, recorded_at, has_embedded_date) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13) ON CONFLICT(file_path) DO UPDATE SET folder_path=excluded.folder_path, file_name=excluded.file_name, file_size=excluded.file_size, duration_sec=excluded.duration_sec, width=excluded.width, height=excluded.height, fps=excluded.fps, codec=excluded.codec, has_audio=excluded.has_audio, is_image=excluded.is_image, recorded_at=excluded.recorded_at, has_embedded_date=excluded.has_embedded_date;", -1, out stmt);
            stmt.bind_text (1, it.file_path); stmt.bind_text (2, it.folder_path); stmt.bind_text (3, it.file_name);
            stmt.bind_int64 (4, it.file_size); stmt.bind_double (5, it.duration_sec); stmt.bind_int (6, it.width);
            stmt.bind_int (7, it.height); stmt.bind_double (8, it.fps); stmt.bind_text (9, it.codec);
            stmt.bind_int (10, it.has_audio ? 1 : 0); stmt.bind_int (11, it.is_image ? 1 : 0);
            stmt.bind_text (12, it.recorded_at); stmt.bind_int (13, it.has_embedded_date ? 1 : 0);
            stmt.step ();
        } finally { db_mutex.unlock (); }
        load_user_fields (it);
    }

    public void load_user_fields (VideoItem it) {
        db_mutex.lock ();
        try {
            Sqlite.Statement q;
            db.prepare_v2 ("SELECT id, rating, tags, file_size, duration_sec, width, height, fps, codec, has_audio, is_image, recorded_at, has_embedded_date FROM videos WHERE file_path = ?1;", -1, out q);
            q.bind_text (1, it.file_path);
            if (q.step () == Sqlite.ROW) {
                it.id = q.column_int64 (0); it.rating = q.column_int (1); it.tags = q.column_text (2) ?? "";
                if (it.file_size == 0) it.file_size = q.column_int64 (3);
                if (it.duration_sec == 0) it.duration_sec = q.column_double (4);
                if (it.width == 0) it.width = q.column_int (5);
                if (it.height == 0) it.height = q.column_int (6);
                if (it.fps == 0) it.fps = q.column_double (7);
                if (it.codec == "") it.codec = q.column_text (8) ?? "";
                it.has_audio = (q.column_int (9) != 0); it.is_image = (q.column_int (10) != 0);
                if (it.recorded_at == "") it.recorded_at = q.column_text (11) ?? "";
                it.has_embedded_date = (q.column_int (12) != 0);
            }
        } finally { db_mutex.unlock (); }
    }

    public Gee.ArrayList<VideoItem> query_folder (string folder_path, bool include_subfolders, int min_rating, string search, int sort_mode) {
        var res = new Gee.ArrayList<VideoItem> ();
        db_mutex.lock ();
        try {
            string order = "recorded_at ASC, file_name ASC";
            if (sort_mode == 1) order = "recorded_at DESC, file_name DESC";
            else if (sort_mode == 2) order = "file_name COLLATE NOCASE ASC";
            else if (sort_mode == 3) order = "rating DESC, recorded_at DESC, file_name ASC";
            else if (sort_mode == 4) order = "duration_sec DESC, file_name ASC";
            string where = include_subfolders ? "(folder_path = ?1 OR folder_path LIKE ?2 ESCAPE '\\')" : "folder_path = ?1";
            string sql = @"SELECT id, file_path, folder_path, file_name, file_size, duration_sec, width, height, fps, codec, has_audio, is_image, recorded_at, has_embedded_date, rating, tags FROM videos WHERE $(where) AND rating >= ?3";
            if (search != "") sql += " AND (file_name LIKE ?4 ESCAPE '\\' OR tags LIKE ?4 ESCAPE '\\')";
            sql += @" ORDER BY $(order);";
            Sqlite.Statement stmt;
            db.prepare_v2 (sql, -1, out stmt);
            stmt.bind_text (1, folder_path); stmt.bind_text (2, escape_like (folder_path) + "/%"); stmt.bind_int (3, min_rating);
            if (search != "") stmt.bind_text (4, "%" + escape_like (search) + "%");
            while (stmt.step () == Sqlite.ROW) {
                var it = new VideoItem () {
                    id = stmt.column_int64 (0), file_path = stmt.column_text (1) ?? "", folder_path = stmt.column_text (2) ?? "",
                    file_name = stmt.column_text (3) ?? "", file_size = stmt.column_int64 (4), duration_sec = stmt.column_double (5),
                    width = stmt.column_int (6), height = stmt.column_int (7), fps = stmt.column_double (8),
                    codec = stmt.column_text (9) ?? "", has_audio = (stmt.column_int (10) != 0), is_image = (stmt.column_int (11) != 0),
                    recorded_at = stmt.column_text (12) ?? "", has_embedded_date = (stmt.column_int (13) != 0),
                    rating = stmt.column_int (14), tags = stmt.column_text (15) ?? ""
                };
                if (FileUtils.test (it.file_path, FileTest.EXISTS)) res.add (it);
            }
        } finally { db_mutex.unlock (); }
        return res;
    }

    public void update_rating (int64 id, int rating) {
        db_mutex.lock ();
        try {
            Sqlite.Statement stmt;
            db.prepare_v2 ("UPDATE videos SET rating = ?1 WHERE id = ?2;", -1, out stmt);
            stmt.bind_int (1, rating.clamp (0, 5)); stmt.bind_int64 (2, id); stmt.step ();
        } finally { db_mutex.unlock (); }
    }

    public void update_ratings_batch (int64[] ids, int rating) {
        db_mutex.lock ();
        try {
            db.exec ("BEGIN TRANSACTION;");
            int r = rating.clamp (0, 5);
            foreach (int64 id in ids) {
                Sqlite.Statement stmt;
                db.prepare_v2 ("UPDATE videos SET rating = ?1 WHERE id = ?2;", -1, out stmt);
                stmt.bind_int (1, r); stmt.bind_int64 (2, id); stmt.step ();
            }
            db.exec ("COMMIT;");
        } finally { db_mutex.unlock (); }
    }

    public void update_tags (int64 id, string tags) {
        db_mutex.lock ();
        try {
            Sqlite.Statement stmt;
            db.prepare_v2 ("UPDATE videos SET tags = ?1 WHERE id = ?2;", -1, out stmt);
            stmt.bind_text (1, tags.strip ()); stmt.bind_int64 (2, id); stmt.step ();
        } finally { db_mutex.unlock (); }
    }

    public void update_video_path (string old_path, string new_path) {
        db_mutex.lock ();
        try {
            Sqlite.Statement stmt;
            db.prepare_v2 ("UPDATE videos SET file_path = ?1, folder_path = ?2, file_name = ?3 WHERE file_path = ?4;", -1, out stmt);
            stmt.bind_text (1, new_path); stmt.bind_text (2, Path.get_dirname (new_path));
            stmt.bind_text (3, Path.get_basename (new_path)); stmt.bind_text (4, old_path);
            stmt.step ();
        } finally { db_mutex.unlock (); }
    }

    public void update_folder_prefix (string old_prefix, string new_prefix) {
        db_mutex.lock ();
        try {
            Sqlite.Statement q;
            db.prepare_v2 ("SELECT id, file_path, folder_path FROM videos WHERE folder_path = ?1 OR folder_path LIKE ?2 ESCAPE '\\';", -1, out q);
            q.bind_text (1, old_prefix); q.bind_text (2, escape_like (old_prefix) + "/%");
            while (q.step () == Sqlite.ROW) {
                int64 id = q.column_int64 (0);
                string fp = q.column_text (1) ?? "";
                string dp = q.column_text (2) ?? "";
                string nfp = new_prefix + fp.substring (old_prefix.length);
                string ndp = new_prefix + dp.substring (old_prefix.length);
                Sqlite.Statement u;
                db.prepare_v2 ("UPDATE videos SET file_path = ?1, folder_path = ?2 WHERE id = ?3;", -1, out u);
                u.bind_text (1, nfp); u.bind_text (2, ndp); u.bind_int64 (3, id); u.step ();
            }
        } finally { db_mutex.unlock (); }
    }

    public void delete_video_path (string path) {
        db_mutex.lock ();
        try {
            Sqlite.Statement stmt;
            db.prepare_v2 ("DELETE FROM videos WHERE file_path = ?1;", -1, out stmt);
            stmt.bind_text (1, path); stmt.step ();
        } finally { db_mutex.unlock (); }
    }

    public void delete_folder_prefix (string prefix) {
        db_mutex.lock ();
        try {
            Sqlite.Statement stmt;
            db.prepare_v2 ("DELETE FROM videos WHERE folder_path = ?1 OR folder_path LIKE ?2 ESCAPE '\\';", -1, out stmt);
            stmt.bind_text (1, prefix); stmt.bind_text (2, escape_like (prefix) + "/%"); stmt.step ();
        } finally { db_mutex.unlock (); }
    }
}
