package com.adaptune.overlay;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.PixelFormat;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.WindowManager;
import android.widget.TextView;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileReader;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Tampilan mengambang AdapTune. Aplikasi ini HANYA menggambar: semua data dibaca modul (root) lewat
 * lib/realtime_monitor.sh dan ditulis tiap detik ke berkas overlay.txt di folder aplikasi ini.
 * Pilihan item, posisi, ukuran, transparansi dan bahasa datang dari menu Monitor di WebUI (baris CFG di berkas itu).
 * Rumus FPS, CPU, dan lainnya sama dengan menu Monitor sehingga angkanya konsisten.
 */
public class OverlayService extends Service {
    private static final int NOTIF_ID = 7101;
    private static final String CHANNEL = "adaptune_overlay";

    private WindowManager wm;
    private TextView tv;
    private GradientDrawable bg;
    private WindowManager.LayoutParams lp;
    private Handler handler;
    private boolean added = false;
    private boolean ticking = false;

    // keadaan untuk menghitung selisih antar pembacaan
    private long[] prevC = null;      // total, idle CPU
    private double prevT = -1;        // uptime pembacaan sebelumnya
    private double[] prevN = null;    // byte jaringan sebelumnya
    private long lastMaxTs = 0;       // cap waktu frame terakhir yang sudah dihitung
    private double fps = -1;
    private double frameMs = -1;
    private long prevH = -1;          // jumlah frame gfxinfo sebelumnya (cadangan bila SurfaceFlinger tidak tersedia)
    private String lastPos = "";
    private String lastSize = "";

    private final Runnable tick = new Runnable() {
        @Override
        public void run() {
            try {
                update();
            } catch (Throwable t) {
                // abaikan satu siklus yang gagal; siklus berikutnya mencoba lagi
            }
            if (ticking) {
                handler.postDelayed(this, 1000);
            }
        }
    };

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        startAsForeground();
        if (!added) {
            addOverlay();
        }
        if (!ticking) {
            ticking = true;
            handler.post(tick);
        }
        return START_STICKY;
    }

    @Override
    public void onCreate() {
        super.onCreate();
        handler = new Handler(Looper.getMainLooper());
        wm = (WindowManager) getSystemService(Context.WINDOW_SERVICE);
    }

    @Override
    public void onDestroy() {
        ticking = false;
        if (handler != null) {
            handler.removeCallbacksAndMessages(null);
        }
        removeOverlay();
        super.onDestroy();
    }

    private void startAsForeground() {
        Notification.Builder nb;
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationManager nm = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
            NotificationChannel ch = new NotificationChannel(CHANNEL, "AdapTune Overlay", NotificationManager.IMPORTANCE_MIN);
            nm.createNotificationChannel(ch);
            nb = new Notification.Builder(this, CHANNEL);
        } else {
            nb = new Notification.Builder(this);
        }
        nb.setContentTitle("AdapTune").setContentText("Tampilan mengambang aktif").setSmallIcon(android.R.drawable.ic_dialog_info);
        startForeground(NOTIF_ID, nb.build());
    }

    private int dp(float v) {
        return (int) TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics());
    }

    private void addOverlay() {
        tv = new TextView(this);
        tv.setTextColor(Color.WHITE);
        tv.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        tv.setPadding(dp(8), dp(5), dp(8), dp(5));
        tv.setShadowLayer(2f, 0f, 1f, Color.BLACK);
        tv.setText("AdapTune…");
        bg = new GradientDrawable();
        bg.setCornerRadius(dp(10));
        bg.setColor(Color.argb(180, 0, 0, 0));
        tv.setBackground(bg);
        int type = Build.VERSION.SDK_INT >= 26 ? WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY : WindowManager.LayoutParams.TYPE_PHONE;
        lp = new WindowManager.LayoutParams(
                WindowManager.LayoutParams.WRAP_CONTENT,
                WindowManager.LayoutParams.WRAP_CONTENT,
                type,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
                        | WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
                        | WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN
                        | WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
                PixelFormat.TRANSLUCENT);
        if (Build.VERSION.SDK_INT >= 28) {
            lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
        }
        lp.gravity = Gravity.TOP | Gravity.START;
        lp.x = dp(8);
        lp.y = dp(28);
        try {
            wm.addView(tv, lp);
            added = true;
        } catch (Throwable t) {
            // izin "tampil di atas aplikasi lain" belum diberikan: layanan berhenti, modul/WebUI menampilkan statusnya
            stopSelf();
        }
    }

    private void removeOverlay() {
        if (added && tv != null) {
            try {
                wm.removeView(tv);
            } catch (Throwable t) {
                // sudah dilepas
            }
        }
        added = false;
    }

    private File dataFile() {
        File dir = getExternalFilesDir(null);
        return dir == null ? null : new File(dir, "overlay.txt");
    }

    private void applyLook(Map<String, String> cfg) {
        String pos = cfg.containsKey("pos") ? cfg.get("pos") : "tl";
        String size = cfg.containsKey("size") ? cfg.get("size") : "m";
        int alpha = 70;
        try {
            alpha = Integer.parseInt(cfg.get("alpha"));
        } catch (Throwable t) {
            alpha = 70;
        }
        if (alpha < 20) alpha = 20;
        if (alpha > 100) alpha = 100;
        bg.setColor(Color.argb(alpha * 255 / 100, 0, 0, 0));
        if (!pos.equals(lastPos)) {
            int g = Gravity.TOP;
            if (pos.startsWith("b")) g = Gravity.BOTTOM;
            g |= pos.endsWith("r") ? Gravity.END : Gravity.START;
            lp.gravity = g;
            lp.x = dp(8);
            lp.y = dp(28);
            lastPos = pos;
            try {
                wm.updateViewLayout(tv, lp);
            } catch (Throwable t) {
                // abaikan
            }
        }
        if (!size.equals(lastSize)) {
            float sp = size.equals("s") ? 11f : size.equals("l") ? 16f : 13f;
            tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
            lastSize = size;
        }
    }

    private static Map<String, String> parseCfg(String line) {
        Map<String, String> m = new HashMap<String, String>();
        String[] parts = line.split(" ");
        for (int i = 1; i < parts.length; i++) {
            int e = parts[i].indexOf('=');
            if (e > 0) {
                m.put(parts[i].substring(0, e), parts[i].substring(e + 1));
            }
        }
        return m;
    }

    private void update() throws Exception {
        File f = dataFile();
        boolean fresh = f != null && f.exists() && (System.currentTimeMillis() - f.lastModified()) < 6000;
        if (!fresh) {
            if (tv != null) {
                tv.setText("AdapTune …");
            }
            return;
        }
        Map<String, String> cfg = new HashMap<String, String>();
        double t = -1;
        long[] cpu = null;
        double gpuBusy = -1;
        double memTotal = 0, memAvail = 0;
        double tempMax = -1;
        double battCap = -1, battCur = Double.NaN, battVol = Double.NaN;
        double[] net = null;
        List<Long> ft = new ArrayList<Long>();
        boolean hasFt = false;
        double fdFps = -1;
        long fhCount = -1;
        BufferedReader r = new BufferedReader(new FileReader(f));
        try {
            String l;
            while ((l = r.readLine()) != null) {
              try {
                String[] a = l.trim().split("\\s+");
                if (a.length == 0) continue;
                String k = a[0];
                if (k.equals("CFG")) {
                    cfg = parseCfg(l.trim());
                } else if (k.equals("T") && a.length > 1) {
                    t = Double.parseDouble(a[1]);
                } else if (k.equals("C") && a.length > 3 && a[1].equals("cpu")) {
                    cpu = new long[]{Long.parseLong(a[2]), Long.parseLong(a[3])};
                } else if (k.equals("G") && a.length > 1 && !a[1].equals("-")) {
                    gpuBusy = Double.parseDouble(a[1]);
                } else if (k.equals("M") && a.length > 2) {
                    memTotal = Double.parseDouble(a[1]);
                    memAvail = Double.parseDouble(a[2]);
                } else if (k.equals("Y") && a.length > 2) {
                    double v = Double.parseDouble(a[a.length - 1]);
                    if (v > tempMax) tempMax = v;
                } else if (k.equals("B") && a.length > 5) {
                    if (!a[1].equals("-")) battCap = Double.parseDouble(a[1]);
                    if (!a[3].equals("-")) battCur = Double.parseDouble(a[3]);
                    if (!a[4].equals("-")) battVol = Double.parseDouble(a[4]);
                    if (!a[5].equals("-")) {
                        double bt = Double.parseDouble(a[5]);
                        if (Math.abs(bt) > 100) bt = bt / 10.0;
                        if (bt > tempMax) tempMax = bt;
                    }
                } else if (k.equals("N") && a.length > 4) {
                    net = new double[]{Double.parseDouble(a[1]), Double.parseDouble(a[2]), Double.parseDouble(a[3]), Double.parseDouble(a[4])};
                } else if (k.equals("FT")) {
                    hasFt = true;
                    for (int i = 1; i < a.length; i++) {
                        ft.add(Long.parseLong(a[i]));
                    }
                } else if (k.equals("FD") && a.length > 1) {
                    fdFps = Double.parseDouble(a[1]);
                } else if (k.equals("FH") && a.length > 1) {
                    fhCount = Long.parseLong(a[1]);
                }
              } catch (Throwable bad) {
                // satu baris rusak tidak boleh menghentikan seluruh pembaruan
              }
            }
        } finally {
            r.close();
        }
        if ("0".equals(cfg.get("on"))) {
            stopSelf();
            return;
        }
        applyLook(cfg);
        double dt = (prevT >= 0 && t > prevT) ? (t - prevT) : -1;

        // CPU
        double cpuPct = -1;
        if (cpu != null && prevC != null) {
            double dTot = cpu[0] - prevC[0];
            double dIdle = cpu[1] - prevC[1];
            if (dTot > 0) {
                cpuPct = Math.max(0, Math.min(100, 100.0 * (1.0 - dIdle / dTot)));
            }
        }
        if (cpu != null) prevC = cpu;

        // FPS dan waktu frame (sumber: SurfaceFlinger)
        if (hasFt && ft.size() >= 2) {
            long mx = ft.get(ft.size() - 1);
            if (lastMaxTs != 0 && mx == lastMaxTs) {
                fps = 0;
            } else {
                int cnt = 0;
                long first = mx;
                for (int i = 0; i < ft.size(); i++) {
                    if (ft.get(i) > mx - 1000000000L) {
                        if (cnt == 0) first = ft.get(i);
                        cnt++;
                    }
                }
                fps = cnt >= 2 ? (cnt - 1) / ((mx - first) / 1e9) : cnt;
                frameMs = (mx - ft.get(ft.size() - 2)) / 1e6;
                lastMaxTs = mx;
            }
        } else {
            // tanpa data SurfaceFlinger: jangan menampilkan angka lama dari aplikasi sebelumnya
            lastMaxTs = 0;
            frameMs = -1;
            if (fdFps >= 0) {
                fps = fdFps;
                frameMs = fdFps > 0 ? 1000.0 / fdFps : -1;
            } else if (fhCount >= 0 && prevH >= 0 && dt > 0 && fhCount >= prevH) {
                fps = (fhCount - prevH) / dt;
            } else {
                fps = -1;
            }
        }
        if (fhCount >= 0) prevH = fhCount;

        // jaringan (Wi-Fi + seluler)
        double down = -1, up = -1;
        if (net != null && prevN != null && dt > 0) {
            down = Math.max(0, ((net[0] + net[2]) - (prevN[0] + prevN[2])) / dt);
            up = Math.max(0, ((net[1] + net[3]) - (prevN[1] + prevN[3])) / dt);
        }
        if (net != null) prevN = net;
        if (t >= 0) prevT = t;

        boolean id = !"en".equals(cfg.get("lang"));
        String items = cfg.containsKey("items") ? cfg.get("items") : "fps,cpu,temp";
        List<String> out = new ArrayList<String>();
        for (String it : items.split(",")) {
            if (it.equals("fps")) {
                out.add("FPS " + (fps < 0 ? "—" : String.valueOf(Math.round(fps))));
            } else if (it.equals("ft")) {
                out.add((id ? "Frame " : "Frame ") + (frameMs < 0 ? "—" : String.format(Locale.US, "%.1f ms", frameMs)));
            } else if (it.equals("cpu")) {
                out.add("CPU " + (cpuPct < 0 ? "—" : Math.round(cpuPct) + "%"));
            } else if (it.equals("gpu")) {
                out.add("GPU " + (gpuBusy < 0 ? "—" : Math.round(gpuBusy) + "%"));
            } else if (it.equals("ram")) {
                out.add("RAM " + (memTotal > 0 ? Math.round(100.0 * (memTotal - memAvail) / memTotal) + "%" : "—"));
            } else if (it.equals("temp")) {
                out.add((id ? "Suhu " : "Temp ") + (tempMax < 0 ? "—" : Math.round(tempMax) + "°C"));
            } else if (it.equals("pow")) {
                String p = "—";
                if (!Double.isNaN(battCur) && !Double.isNaN(battVol)) {
                    double ma = Math.abs(battCur) > 20000 ? Math.abs(battCur) / 1000.0 : Math.abs(battCur);
                    double v = battVol > 100000 ? battVol / 1e6 : battVol / 1000.0;
                    p = String.format(Locale.US, "%.1f W", ma * v / 1000.0);
                }
                out.add((id ? "Daya " : "Power ") + p);
            } else if (it.equals("bat")) {
                out.add((id ? "Baterai " : "Batt ") + (battCap < 0 ? "—" : Math.round(battCap) + "%"));
            } else if (it.equals("net")) {
                out.add("Net " + (down < 0 ? "—" : String.format(Locale.US, "↓%.1f ↑%.2f MB/s", down / 1048576.0, up / 1048576.0)));
            }
        }
        String sep = "line".equals(cfg.get("mode")) ? "  ·  " : "\n";
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < out.size(); i++) {
            if (i > 0) sb.append(sep);
            sb.append(out.get(i));
        }
        tv.setText(sb.toString());
    }
}
