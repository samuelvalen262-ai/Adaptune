import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.util.List;

/**
 * Resolver: mencetak nama paket aplikasi yang sedang di depan, lewat Binder sistem (refleksi, tanpa android.jar).
 * Dijalankan: app_process -Djava.class.path=/data/adb/adaptune/resolver.jar /system/bin Resolver
 * Keluar 0 + nama paket di stdout bila berhasil; keluar 2 + rincian di stderr bila semua cara gagal.
 * Mode watch: Resolver watch <berkas_keluaran> <pid_daemon>
 * BELUM DIUJI di perangkat. Nama method Binder berbeda antar versi Android; tiap cara dicoba dan kegagalannya dicatat.
 */
public class Resolver {
    private static Object cachedAtm;

    public static void main(String[] args) {
        if (args.length >= 3 && args[0].equals("watch")) {
            watch(args[1], args[2]);
            return;
        }
        StringBuilder why = new StringBuilder();
        String pkg = null;
        try { pkg = viaTaskManager(why); } catch (Throwable t) { why.append("atm: ").append(t).append('\n'); }
        if (pkg == null) {
            try { pkg = viaActivityManager(why); } catch (Throwable t) { why.append("am: ").append(t).append('\n'); }
        }
        if (pkg != null) {
            System.out.println(pkg);
            System.exit(0);
        }
        System.err.println("ERR\n" + why);
        System.exit(2);
    }

    /** Mode watch: cetak perubahan aplikasi di depan ke berkas out dan kirim SIGUSR2 ke proses daemon (pid). Berhenti bila daemon mati. */
    private static void watch(String out, String pid) {
        String last = "";
        StringBuilder why = new StringBuilder();
        while (new java.io.File("/proc/" + pid).exists()) {
            String p = null;
            try { p = viaTaskManager(why); } catch (Throwable t) { cachedAtm = null; }
            if (p == null) { try { p = viaActivityManager(why); } catch (Throwable t) { /* coba lagi siklus berikut */ } }
            if (why.length() > 2000) why.setLength(0);
            if (p != null && !p.equals(last)) {
                last = p;
                try {
                    java.io.File tmp = new java.io.File(out + ".tmp");
                    java.io.FileOutputStream fo = new java.io.FileOutputStream(tmp);
                    fo.write((p + "\n").getBytes("UTF-8"));
                    fo.close();
                    tmp.renameTo(new java.io.File(out));
                    signal(pid);
                } catch (Throwable t) { /* abaikan, coba lagi */ }
            }
            try { Thread.sleep(1500); } catch (InterruptedException e) { return; }
        }
    }

    private static void signal(String pid) throws Throwable {
        try {
            Class.forName("android.os.Process").getMethod("sendSignal", int.class, int.class)
                .invoke(null, Integer.parseInt(pid), 12);
        } catch (Throwable t) {
            Runtime.getRuntime().exec(new String[] {"kill", "-USR2", pid}).waitFor();
        }
    }

    private static Object binderProxy(String service, String stubClass) throws Throwable {
        Class<?> sm = Class.forName("android.os.ServiceManager");
        Object binder = sm.getMethod("getService", String.class).invoke(null, service);
        if (binder == null) throw new IllegalStateException("service " + service + " tidak ada");
        Class<?> stub = Class.forName(stubClass);
        return stub.getMethod("asInterface", Class.forName("android.os.IBinder")).invoke(null, binder);
    }

    private static String fromInfo(Object info) throws Throwable {
        if (info == null) return null;
        Object top = null;
        try {
            Field f = info.getClass().getField("topActivity");
            top = f.get(info);
        } catch (NoSuchFieldException e) {
            Method m = info.getClass().getMethod("getTopActivity");
            top = m.invoke(info);
        }
        if (top == null) return null;
        return (String) top.getClass().getMethod("getPackageName").invoke(top);
    }

    private static Object callWithDefaults(Object target, Method m) throws Throwable {
        Class<?>[] pt = m.getParameterTypes();
        Object[] a = new Object[pt.length];
        boolean firstInt = true;
        for (int i = 0; i < pt.length; i++) {
            if (pt[i] == int.class) { a[i] = firstInt ? Integer.valueOf(1) : Integer.valueOf(0); firstInt = false; }
            else if (pt[i] == boolean.class) a[i] = Boolean.FALSE;
            else if (pt[i] == long.class) a[i] = Long.valueOf(0L);
            else return null;
        }
        return m.invoke(target, a);
    }

    private static String viaTaskManager(StringBuilder why) throws Throwable {
        if (cachedAtm == null) cachedAtm = binderProxy("activity_task", "android.app.IActivityTaskManager$Stub");
        Object atm = cachedAtm;
        String[] focused = {"getFocusedRootTaskInfo", "getFocusedStackInfo"};
        for (String name : focused) {
            try {
                Object info = atm.getClass().getMethod(name).invoke(atm);
                String p = fromInfo(info);
                if (p != null) return p;
            } catch (NoSuchMethodException e) {
                why.append("tidak ada ").append(name).append('\n');
            }
        }
        for (Method m : atm.getClass().getMethods()) {
            if (!m.getName().equals("getTasks")) continue;
            Object r = callWithDefaults(atm, m);
            if (r instanceof List && !((List<?>) r).isEmpty()) {
                String p = fromInfo(((List<?>) r).get(0));
                if (p != null) return p;
            }
        }
        why.append("atm: tidak ada hasil\n");
        return null;
    }

    private static String viaActivityManager(StringBuilder why) throws Throwable {
        Object am = binderProxy("activity", "android.app.IActivityManager$Stub");
        for (Method m : am.getClass().getMethods()) {
            if (!m.getName().equals("getTasks")) continue;
            Object r = callWithDefaults(am, m);
            if (r instanceof List && !((List<?>) r).isEmpty()) {
                String p = fromInfo(((List<?>) r).get(0));
                if (p != null) return p;
            }
        }
        why.append("am: tidak ada hasil\n");
        return null;
    }
}
