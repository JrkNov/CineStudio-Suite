[CCode (cname = "backtrace", cheader_filename = "execinfo.h")]
extern int c_backtrace (void** buffer, int size);
[CCode (cname = "backtrace_symbols_fd", cheader_filename = "execinfo.h")]
extern void c_backtrace_symbols_fd (void** buffer, int size, int fd);

public class CrashHandler : Object {
    private static string log_path = "";

    public static void install () {
        string dir = Path.build_filename (Environment.get_user_cache_dir (), "cinestudio");
        DirUtils.create_with_parents (dir, 0755);
        log_path = Path.build_filename (dir, "crash.log");
        Posix.signal (Posix.Signal.SEGV, on_crash);
        Posix.signal (Posix.Signal.ABRT, on_crash);
    }

    private static void on_crash (int sig) {
        void* array[40];
        int size = c_backtrace (array, 40);
        int fd = Posix.open (log_path, Posix.O_WRONLY | Posix.O_CREAT | Posix.O_TRUNC, 0644);
        if (fd >= 0) {
            string hdr = @"=== CINESTUDIO CRASH (signal $(sig)) ===\n";
            Posix.write (fd, hdr, hdr.length);
            c_backtrace_symbols_fd (array, size, fd);
            Posix.close (fd);
        }
        c_backtrace_symbols_fd (array, size, 2);
        Posix._exit (128 + sig);
    }
}
