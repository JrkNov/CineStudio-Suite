public class VideoItem : Object {
    public int64 id { get; set; default = 0; }
    public string file_path { get; set; default = ""; }
    public string folder_path { get; set; default = ""; }
    public string file_name { get; set; default = ""; }
    public int64 file_size { get; set; default = 0; }
    public double duration_sec { get; set; default = 0.0; }
    public int width { get; set; default = 0; }
    public int height { get; set; default = 0; }
    public double fps { get; set; default = 0.0; }
    public string codec { get; set; default = ""; }
    public bool has_audio { get; set; default = true; }
    public bool is_image { get; set; default = false; }
    public bool is_audio { get; set; default = false; }
    public string recorded_at { get; set; default = ""; }
    public bool has_embedded_date { get; set; default = false; }
    public int rating { get; set; default = 0; }
    public string tags { get; set; default = ""; }
    public weak VideoCardWidget? card = null;

    public string format_duration () {
        if (is_image) return "IMG";
        if (is_audio) return "AUD";
        int total = (int) Math.round (duration_sec);
        int h = total / 3600, m = (total % 3600) / 60, s = total % 60;
        return (h > 0) ? "%d:%02d:%02d".printf (h, m, s) : "%02d:%02d".printf (m, s);
    }

    public string format_resolution_badge () {
        if (height >= 2100) return "4K";
        if (height >= 1400) return "2.7K";
        if (height >= 1000) return "1080p";
        if (height >= 700) return "720p";
        return (height > 0) ? @"$(height)p" : "";
    }

    public string format_size () {
        if (file_size <= 0) return "";
        double mb = (double) file_size / (1024.0 * 1024.0);
        return (mb >= 1024.0) ? "%.2f GB".printf (mb / 1024.0) : "%.1f MB".printf (mb);
    }
}
