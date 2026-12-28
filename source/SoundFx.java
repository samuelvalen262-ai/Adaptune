import java.io.File;
import java.io.FileOutputStream;
import java.io.BufferedReader;
import java.io.FileReader;
import java.lang.reflect.Constructor;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.util.HashMap;
import java.util.Map;

/**
 * SoundFx: mesin efek audio opsional untuk AdapTune (Equalizer, Bass Boost, Virtualizer, Loudness).
 * Memakai android.media.audiofx lewat refleksi (tanpa android.jar saat kompilasi) pada sesi global 0.
 * Hasil nyata (berhasil atau alasan gagal) ditulis ke berkas status. Hasil berbeda antar perangkat:
 * sebagian ROM mengabaikan efek pada sesi global; itulah sebabnya statusnya selalu dilaporkan apa adanya.
 * Pemakaian: app_process -Djava.class.path=soundfx.jar /system/bin SoundFx <cfg> <status> <stopfile>
 */
public class SoundFx {
    static final int[] UI_HZ = {60, 230, 910, 3600, 14000};
    static Object eq, bass, virt, loud;

    static Map<String, String> readCfg(String path) {
        Map<String, String> m = new HashMap<String, String>();
        try {
            BufferedReader r = new BufferedReader(new FileReader(path));
            String l;
            while ((l = r.readLine()) != null) {
                int i = l.indexOf('=');
                if (i > 0) m.put(l.substring(0, i).trim(), l.substring(i + 1).trim());
            }
            r.close();
        } catch (Throwable t) { }
        return m;
    }

    static int num(Map<String, String> m, String k, int d) {
        try { return Integer.parseInt(m.get(k)); } catch (Throwable t) { return d; }
    }

    static String why(Throwable t) {
        Throwable c = t;
        if (t instanceof InvocationTargetException && t.getCause() != null) c = t.getCause();
        String s = c.getClass().getSimpleName() + ":" + String.valueOf(c.getMessage());
        return s.replace('\n', ' ');
    }

    static Object make(String cls, Class<?>[] sig, Object[] args) throws Exception {
        Class<?> k = Class.forName(cls);
        Constructor<?> c = k.getConstructor(sig);
        return c.newInstance(args);
    }

    static void call(Object o, String name, Class<?>[] sig, Object[] args) throws Exception {
        Method m = o.getClass().getMethod(name, sig);
        m.invoke(o, args);
    }

    static double bandGain(int[] ui, double hz) {
        double lh = Math.log(hz);
        if (hz <= UI_HZ[0]) return ui[0];
        if (hz >= UI_HZ[4]) return ui[4];
        for (int i = 0; i < 4; i++) {
            if (hz >= UI_HZ[i] && hz <= UI_HZ[i + 1]) {
                double a = Math.log(UI_HZ[i]), b = Math.log(UI_HZ[i + 1]);
                double f = (lh - a) / (b - a);
                return ui[i] + (ui[i + 1] - ui[i]) * f;
            }
        }
        return 0;
    }

    static String applyEq(Map<String, String> m, boolean on) {
        try {
            if (eq == null) eq = make("android.media.audiofx.Equalizer", new Class<?>[]{int.class, int.class}, new Object[]{Integer.valueOf(0), Integer.valueOf(0)});
            Method gn = eq.getClass().getMethod("getNumberOfBands");
            int n = ((Short) gn.invoke(eq)).intValue();
            Method gr = eq.getClass().getMethod("getBandLevelRange");
            short[] rng = (short[]) gr.invoke(eq);
            Method gc = eq.getClass().getMethod("getCenterFreq", short.class);
            int[] ui = new int[5];
            for (int i = 0; i < 5; i++) ui[i] = num(m, "EQ_B" + (i + 1), 0);
            for (short b = 0; b < n; b++) {
                int hz = ((Integer) gc.invoke(eq, Short.valueOf(b))).intValue() / 1000;
                int lv = (int) Math.round(bandGain(ui, hz));
                if (lv < rng[0]) lv = rng[0];
                if (lv > rng[1]) lv = rng[1];
                call(eq, "setBandLevel", new Class<?>[]{short.class, short.class}, new Object[]{Short.valueOf(b), Short.valueOf((short) lv)});
            }
            call(eq, "setEnabled", new Class<?>[]{boolean.class}, new Object[]{Boolean.valueOf(on)});
            return "eq=ok bands=" + n + " range=" + rng[0] + ".." + rng[1];
        } catch (Throwable t) {
            eq = null;
            return "eq=ERR:" + why(t);
        }
    }

    static String applyStrength(String label, String cls, int val, boolean on, int which) {
        try {
            Object o = which == 0 ? bass : virt;
            if (o == null) {
                o = make(cls, new Class<?>[]{int.class, int.class}, new Object[]{Integer.valueOf(0), Integer.valueOf(0)});
                if (which == 0) bass = o; else virt = o;
            }
            call(o, "setStrength", new Class<?>[]{short.class}, new Object[]{Short.valueOf((short) val)});
            call(o, "setEnabled", new Class<?>[]{boolean.class}, new Object[]{Boolean.valueOf(on && val > 0)});
            return label + "=ok";
        } catch (Throwable t) {
            if (which == 0) bass = null; else virt = null;
            return label + "=ERR:" + why(t);
        }
    }

    static String applyLoud(int mb, boolean on) {
        try {
            if (loud == null) loud = make("android.media.audiofx.LoudnessEnhancer", new Class<?>[]{int.class}, new Object[]{Integer.valueOf(0)});
            call(loud, "setTargetGain", new Class<?>[]{int.class}, new Object[]{Integer.valueOf(mb)});
            call(loud, "setEnabled", new Class<?>[]{boolean.class}, new Object[]{Boolean.valueOf(on && mb > 0)});
            return "loud=ok";
        } catch (Throwable t) {
            loud = null;
            return "loud=ERR:" + why(t);
        }
    }

    static void writeStatus(String path, String s) {
        try {
            FileOutputStream o = new FileOutputStream(path);
            o.write((s + "\n").getBytes());
            o.close();
        } catch (Throwable t) { }
    }

    static void apply(String cfg, String status) {
        Map<String, String> m = readCfg(cfg);
        boolean on = num(m, "EQ_ON", 0) == 1;
        StringBuilder sb = new StringBuilder();
        sb.append(applyEq(m, on)).append('\n');
        sb.append(applyStrength("bass", "android.media.audiofx.BassBoost", num(m, "FX_BASS", 0), on, 0)).append('\n');
        sb.append(applyStrength("virt", "android.media.audiofx.Virtualizer", num(m, "FX_VIRT", 0), on, 1)).append('\n');
        sb.append(applyLoud(num(m, "FX_LOUD", 0), on));
        writeStatus(status, sb.toString());
    }

    public static void main(String[] a) throws Exception {
        String cfg = a.length > 0 ? a[0] : "/data/adb/adaptune/sound.cfg";
        String status = a.length > 1 ? a[1] : "/dev/.adaptune/sfx.status";
        String stop = a.length > 2 ? a[2] : "/data/adb/adaptune/sound.stop";
        long last = -1;
        while (true) {
            if (new File(stop).exists()) break;
            long mod = new File(cfg).lastModified();
            if (mod != last) {
                last = mod;
                apply(cfg, status);
            }
            Thread.sleep(1000);
        }
        writeStatus(status, "stopped");
    }
}
