package local.jiege.settings;

/** Leica M9 colour engine from the camera firmware 1.216 (native style "m9"; looks/leica_m9.bin). */
final class LeicaStyle extends MasterStyle {
    private static final String WB_KEY = "master_m9_wb";
    private static final String[] NAMES = {"跟随画面", "锁定日光", "M9 自动"};
    private static final Choice WB = new Choice(
        "白平衡",
        WB_KEY,
        new String[] {"frame", "daylight", "auto"},
        NAMES,
        new String[] {"沿用相机的自动白平衡", "M9 日光预设：不随光源变化，暖光下保留暖调",
            "M9 固件自动白平衡，预览与成片均按画面测算"},
        ALWAYS);
    private static final Choice COLOUR = new Choice(
        "色彩",
        "master_m9_colour",
        new String[] {"colour", "mono"},
        new String[] {"彩色", "黑白"},
        new String[] {"原机彩色", "原机黑白：相机 RGB 直接取亮度，配专用的五档影调"},
        ALWAYS);
    private static final Choice ENHANCE = new Choice(
        "增强",
        "master_m9_enhance",
        new String[] {"off", "soft", "range"},
        new String[] {"关闭", "软肩限幅", "动态范围扩展"},
        new String[] {"原机：高光到顶直接截断", "只把快到顶的高光平滑收住，中间调与暗部不变",
            "普通屏与原机一致，HDR 屏上补回截掉的高光；取景仍为原机"},
        ALWAYS);
    // The camera's menu steps, low .. high, stored -2 .. 2 (0 = the middle). B&W has no saturation steps.
    private static final Param CONTRAST =
        new Param("contrast", "master_m9_contrast", "对比度", "", 1, -2, 2, 0, "原机五档：低、中低、中、中高、高", 1);
    private static final Param[] PARAMS = {
        CONTRAST,
        new Param("saturation", "master_m9_saturation", "色彩饱和度", "", 1, -2, 2, 0, "原机五档：低、中低、中、中高、高", 1),
    };
    private static final Param[] MONO_PARAMS = {CONTRAST};

    LeicaStyle() {
        super(8, "M9", "徕卡 M9 机内色彩与影调（固件 1.216）");
    }

    @Override public Choice[] choices() {
        return new Choice[] {WB, COLOUR, ENHANCE};
    }

    @Override public java.util.Map<String, Float> settings(IntLookup selections) {
        String id = WB.id(selections);
        java.util.Map<String, Float> out = new java.util.HashMap<>();
        out.put("wb", id.equals("daylight") ? 1f : id.equals("auto") ? 2f : 0f);
        out.put("mono", COLOUR.id(selections).equals("mono") ? 1f : 0f);
        int enhance = ENHANCE.indexOf(selections);
        if (enhance > 0) out.put("enhance", (float) enhance);
        return out;
    }

    @Override public Param[] allParams() {
        return PARAMS;
    }

    @Override public Param[] params(IntLookup selections) {
        return COLOUR.id(selections).equals("mono") ? MONO_PARAMS : PARAMS;
    }

    @Override public String lookId(IntLookup selections) {
        return "leica_m9";
    }
}
