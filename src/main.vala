public class CineStudioApp : Adw.Application {
    public CineStudioApp () {
        Object (application_id: "io.github.jrknov.CineStudio", flags: ApplicationFlags.DEFAULT_FLAGS);
    }

    protected override void activate () {
        var win = new Adw.ApplicationWindow (this) {
            title = "CineStudio",
            default_width = 1100,
            default_height = 720
        };
        var toolbar = new Adw.ToolbarView ();
        toolbar.add_top_bar (new Adw.HeaderBar ());
        toolbar.set_content (new Adw.StatusPage () {
            title = "CineStudio v0.1.0",
            description = "Video Library & Simple Timeline Editor — Base Skeleton"
        });
        win.set_content (toolbar);
        win.present ();
    }
}

int main (string[] args) {
    Gst.init (ref args);
    GES.init ();
    return new CineStudioApp ().run (args);
}
