package local.jiege.hook.gr;

import android.os.Process;
import android.system.Os;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;
import local.jiege.hook.common.Log;
import local.jiege.hook.common.Symbols;

/**
 * Keeps the 36 Ricoh GR adjustment tables (SC16/32, CWCM16/32) present in files/ricoh_gr/lmt.
 *
 * service.sh stages this directory at boot, but clearing the camera's storage wipes files/ while
 * the /odm feature config keeps GR enabled; entering GR then leaves the preview unmapped (grey)
 * and crashes BasicTone_OGL::loadLut on capture. The 36 GR tables are bundled in the module APK
 * (~41 KB compressed) and re-extracted on demand; the unchanged stock LMT entries under the same
 * directory are served from /odm/etc/camera/basictone/lmt by grRemapPath (gr_basictone.cpp).
 */
final class GrLmtFiles {
    static final String DIR = "/data/user/0/com.oplus.camera/files/ricoh_gr/lmt";
    private static final String STOCK_DIR = "/odm/etc/camera/basictone/lmt";
    private static final String ASSET_PREFIX = "assets/gr_adjustment_lmt/";
    private static final String TAG = "RicohGrPort";
    private static final String[] PREFIXES = {"CWCM16Lut", "CWCM32Lut", "SC16Lut", "SC32Lut"};
    private static final long SIZE_16 = 16L * 16 * 16 * 3 * 4;
    private static final long SIZE_32 = 32L * 32 * 32 * 3 * 4;

    private GrLmtFiles() {}

    /** Ensures the GR LMT directory is ready for preview and capture; false when neither staged nor recoverable. */
    static boolean ensure() {
        File dir = new File(DIR);
        if (allTablesPresent(dir)) return stockTablesReachable(dir);
        synchronized (GrLmtFiles.class) {
            if (allTablesPresent(dir)) return stockTablesReachable(dir);
            if (!dir.isDirectory() && !dir.mkdirs()) {
                Log.i(TAG, "GR LMT directory unavailable: " + dir);
                return false;
            }
            int staged = extractMissing(dir);
            if (staged > 0) Log.i(TAG, "GR LMT tables restored (" + staged + " files)");
            return allTablesPresent(dir) && stockTablesReachable(dir);
        }
    }

    private static boolean allTablesPresent(File dir) {
        if (!dir.isDirectory()) return false;
        for (String prefix : PREFIXES) {
            long expected = expectedSize(prefix);
            for (int i = 0; i < 9; i++) {
                File f = new File(dir, prefix + i);
                if (!f.isFile() || f.length() != expected) return false;
            }
        }
        return true;
    }

    private static boolean stockTablesReachable(File dir) {
        return new File(dir, "Photo/Sensor0").isDirectory() || new File(STOCK_DIR, "Photo/Sensor0").isDirectory();
    }

    private static long expectedSize(String prefix) {
        return prefix.contains("16") ? SIZE_16 : SIZE_32;
    }

    private static int extractMissing(File dir) {
        int staged = 0;
        String modulePath = Symbols.modulePath();
        try (ZipFile apk = modulePath != null ? new ZipFile(modulePath) : null) {
            byte[] buffer = new byte[16384];
            String suffix = "." + Process.myPid() + "_" + Os.gettid() + ".tmp";
            for (String prefix : PREFIXES) {
                long expected = expectedSize(prefix);
                for (int i = 0; i < 9; i++) {
                    String name = prefix + i;
                    File target = new File(dir, name);
                    if (target.isFile() && target.length() == expected) continue;
                    if (writeTable(apk, name, expected, target, suffix, buffer)) staged++;
                }
            }
        } catch (Throwable error) {
            Log.e(TAG, "GR LMT restore failed", error);
        }
        return staged;
    }

    private static boolean writeTable(ZipFile apk, String name, long expected, File target, String suffix, byte[] buffer) {
        File tmp = new File(target.getParentFile(), name + suffix);
        try (InputStream in = openBundled(apk, name)) {
            if (in == null) return false;
            long total = 0;
            try (FileOutputStream out = new FileOutputStream(tmp)) {
                for (int n; (n = in.read(buffer)) > 0; ) {
                    out.write(buffer, 0, n);
                    total += n;
                }
            }
            if (total == expected && tmp.renameTo(target)) return true;
            return target.isFile() && target.length() == expected;
        } catch (Throwable error) {
            return false;
        } finally {
            if (tmp.exists()) tmp.delete();
        }
    }

    private static InputStream openBundled(ZipFile apk, String name) throws Exception {
        if (apk != null) {
            ZipEntry entry = apk.getEntry(ASSET_PREFIX + name);
            if (entry != null) return apk.getInputStream(entry);
        }
        ClassLoader loader = GrLmtFiles.class.getClassLoader();
        return loader == null ? null : loader.getResourceAsStream(ASSET_PREFIX + name);
    }
}
