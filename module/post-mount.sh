#!/system/bin/sh
# Verify metamodule /odm injection (NoMount / Hybrid Mount / OverlayFS) without redundant bind mounts,
# and fall back to mount --bind only when no metamodule mounted /odm.
MODDIR=${0%/*}
LOG=$MODDIR/bind.log
set -u

NM_BIN=/data/adb/modules/nomount/bin/nm
for CANDIDATE in /data/adb/modules/nomount/bin/nm /data/adb/ksu/bin/nm /data/adb/ap/bin/nm; do
    if [ -x "$CANDIDATE" ]; then
        NM_BIN=$CANDIDATE
        break
    fi
done

ODM_ROOT=$MODDIR/odm
if [ ! -d "$ODM_ROOT" ] || [ -L "$ODM_ROOT" ]; then
    ODM_ROOT=$MODDIR/system/odm
fi

log() {
    echo "$1" >> "$LOG"
}

if [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ] || [ -f "$MODDIR/skip_mount" ]; then
    log "post-mount skipped (disabled or skip_mount)"
    exit 0
fi

# Hybrid Mount / OverlayFS metamodules register each mount they create in KernelSU's umount list,
# and KernelSU unmounts the list for every app whose profile does not turn that off; the profile is
# set only in the manager and KernelSU drops it when the app is reset. Camera and gallery both need
# these /odm files, so any module mountpoint under /odm is removed from the list. Under VFS
# redirectors (NoMount) there are no /odm module entries in mountinfo, so this is a no-op.
remove_odm_umounts() {
    KSUD=/data/adb/ksud
    [ -x "$KSUD" ] || KSUD=/data/adb/ksu/bin/ksud
    [ -x "$KSUD" ] || return 0
    for MNT in $(awk '
        $5 == "/odm" || index($5, "/odm/") == 1 {
            for (i = 7; i <= NF; i++) {
                if ($i == "-") {
                    if ($(i + 1) == "overlay" || $(i + 1) == "tmpfs" || $(i + 2) == "KSU" || $(i + 2) == "APatch" || $(i + 2) == "magisk" || index($4, "/adb/modules/") > 0 || index($(i + 2), "/loop") > 0) {
                        print $5
                    }
                    break
                }
            }
        }
    ' /proc/self/mountinfo | sort -u); do
        "$KSUD" umount remove "$MNT" > /dev/null 2>&1 || true
    done
}

is_nomount_active() {
    [ ! -f "$MODDIR/skip_mount" ] || return 1
    [ -x "$NM_BIN" ] || return 1
    [ ! -f /data/adb/modules/nomount/disable ] || return 1
    [ ! -f /data/adb/modules/nomount/remove ] || return 1
    [ ! -f /data/adb/nomount/disable ] || return 1
    if [ -L /data/adb/metamodule ] || [ -e /data/adb/metamodule ]; then
        [ "$(readlink -f /data/adb/metamodule 2>/dev/null)" = "/data/adb/modules/nomount" ] || return 1
    fi
    "$NM_BIN" version >/dev/null 2>&1
}

bind_library() {
    NAME=$1
    LABEL=${2:-u:object_r:same_process_hal_file:s0}
    SOURCE="$ODM_ROOT/lib64/$NAME"
    TARGET="/odm/lib64/$NAME"
    if [ ! -f "$SOURCE" ] || [ ! -f "$TARGET" ]; then
        log "lib bind skip $TARGET"
        return 0
    fi
    chown root:root "$SOURCE"
    chmod 0644 "$SOURCE"
    chcon "$LABEL" "$SOURCE" 2>>"$LOG" || true
    if mount --bind "$SOURCE" "$TARGET" >> "$LOG" 2>&1; then
        log "lib bind ok $TARGET"
    else
        log "lib bind FAIL $TARGET"
    fi
}

bind_file() {
    SOURCE="$1"
    TARGET="$2"
    if [ ! -f "$SOURCE" ] || [ ! -f "$TARGET" ]; then
        log "file bind skip $TARGET"
        return 0
    fi
    chown root:root "$SOURCE"
    chmod 0644 "$SOURCE"
    chcon u:object_r:vendor_configs_file:s0 "$SOURCE" 2>>"$LOG" || true
    if mount --bind "$SOURCE" "$TARGET" >> "$LOG" 2>&1; then
        log "file bind ok $TARGET"
    else
        log "file bind FAIL $TARGET"
    fi
}

label_tree() {
    DIR=$1
    chown -R root:root "$DIR"
    find "$DIR" -type d -exec chmod 0755 {} +
    find "$DIR" -type f -exec chmod 0644 {} +
    find "$DIR" -exec chcon u:object_r:vendor_configs_file:s0 {} + 2>>"$LOG" || true
}

bind_merged_dir() {
    LIVE=$1
    EXTRA=$2
    DEST=$3
    TARGET=$4
    log "merge $TARGET from $LIVE"
    if [ ! -d "$LIVE" ]; then
        log "missing live $LIVE"
        return 0
    fi
    rm -rf "$DEST"
    mkdir -p "$DEST"
    cp -a "$LIVE"/. "$DEST"/
    if [ -d "$EXTRA" ]; then
        cp -a "$EXTRA"/. "$DEST"/
    fi
    label_tree "$DEST"
    log "live_count=$(ls "$LIVE" | wc -l) merged_count=$(ls "$DEST" | wc -l)"
    if mount --bind "$DEST" "$TARGET" >> "$LOG" 2>&1; then
        log "dir bind ok $TARGET"
    else
        log "dir bind FAIL $TARGET"
    fi
}

HWCFG=/odm/etc/camera/CameraHWConfiguration.config
HWOUT=$ODM_ROOT/etc/camera/CameraHWConfiguration.config
UILAYER=/odm/lib64/camera.oemlayer.uilayer.so
UIOUT=$ODM_ROOT/lib64/camera.oemlayer.uilayer.so

# Safety net if dynamic boot-staged files were written after nm module load.
if is_nomount_active; then
    if [ -f "$HWOUT" ] && ! cmp -s "$HWOUT" "$HWCFG"; then
        "$NM_BIN" rule add "$HWCFG" "$HWOUT" >> "$LOG" 2>&1 || true
    fi
    if [ -f "$MODDIR/merged/og_ready" ] && [ -f "$UIOUT" ] && ! cmp -s "$UIOUT" "$UILAYER"; then
        "$NM_BIN" rule add "$UILAYER" "$UIOUT" >> "$LOG" 2>&1 || true
    fi
fi

ETC_MOUNTED=0
LIB_MOUNTED=0
if [ -s /odm/etc/camera/meishe_lut/polaroid_sdr.mslut ] &&
   [ -s /odm/etc/camera/basictone/setting_Retro/SimTool_Master.ini ] &&
   cmp -s "$ODM_ROOT/etc/camera/config/camera_unit_feature_config.protobuf" /odm/etc/camera/config/camera_unit_feature_config.protobuf; then
    ETC_MOUNTED=1
fi
if [ -s /odm/lib64/libBasicTonePhotoX10.so ] &&
   cmp -s "$ODM_ROOT/lib64/libAlgoInterface.so" /odm/lib64/libAlgoInterface.so &&
   cmp -s "$ODM_ROOT/lib64/libmsnativefilter.so" /odm/lib64/libmsnativefilter.so; then
    LIB_MOUNTED=1
fi

if [ "$ETC_MOUNTED" = "1" ] && [ "$LIB_MOUNTED" = "1" ]; then
    # If an install-time image metamodule (e.g. EROFS image) missed boot-generated files, bind only those.
    if [ -f "$HWOUT" ] && ! cmp -s "$HWOUT" "$HWCFG"; then
        bind_file "$HWOUT" "$HWCFG"
    fi
    if [ -f "$MODDIR/merged/og_ready" ] && [ -f "$UIOUT" ] && ! cmp -s "$UIOUT" "$UILAYER"; then
        bind_library camera.oemlayer.uilayer.so u:object_r:vendor_file:s0
    fi
    # Only bind over an overlay if its backing filesystem failed to preserve the SP-HAL SELinux xattr.
    if ! ls -Z /odm/lib64/libBasicTonePhotoX9.so 2>/dev/null | grep -q ':same_process_hal_file:' ||
       ! ls -Z /odm/lib64/libAlgoInterface.so 2>/dev/null | grep -q ':same_process_hal_file:'; then
        for NAME in libAlgoInterface.so libmsnativefilter.so libBasicTonePhotoX9.so libBasicTonePhotoX10.so libBasicTonePhoto.so; do
            bind_library "$NAME" u:object_r:same_process_hal_file:s0
        done
    fi
    if [ -f "$MODDIR/merged/og_ready" ] && [ -f "$UIOUT" ] &&
       ! ls -Z "$UILAYER" 2>/dev/null | grep -q ':vendor_file:'; then
        bind_library camera.oemlayer.uilayer.so u:object_r:vendor_file:s0
    fi
    remove_odm_umounts
    log "polaroid=$(ls -l /odm/etc/camera/meishe_lut/polaroid_sdr.mslut 2>&1)"
    log "host_film=$(ls -l /odm/etc/camera/meishe_lut/fuji-nc.bin 2>&1)"
    log "retro_ini=$(ls -l /odm/etc/camera/basictone/setting_Retro/SimTool_Master.ini 2>&1)"
    log "host_setting=$(ls -d /odm/etc/camera/basictone/setting 2>&1)"
    log "lib_x10=$(ls -l /odm/lib64/libBasicTonePhotoX10.so 2>&1)"
    log "lib_algo=$(ls -l /odm/lib64/libAlgoInterface.so 2>&1)"
    log "post-mount metamodule ok"
    exit 0
fi

# Fallback when no metamodule mounted /odm/etc or /odm/lib64.
if [ "$ETC_MOUNTED" != "1" ]; then
    for NAME in camera_unit_config camera_unit_feature_config.protobuf oplus_camera_config oplus_camera_algo_switch_config oplus_camera_aps_config oplus_camera_preview_decision_config.json; do
        bind_file "$ODM_ROOT/etc/camera/config/$NAME" "/odm/etc/camera/config/$NAME"
    done
    bind_file "$ODM_ROOT/etc/audio/audio_policy_volumes.xml" /odm/etc/audio/audio_policy_volumes.xml
    bind_merged_dir /odm/etc/camera/meishe_lut "$ODM_ROOT/etc/camera/meishe_lut" "$MODDIR/merged/meishe_lut" /odm/etc/camera/meishe_lut
    bind_merged_dir /odm/etc/camera/basictone "$ODM_ROOT/etc/camera/basictone" "$MODDIR/merged/basictone" /odm/etc/camera/basictone
    for LENS in main wide tele; do
        NAME="com.qti.tuned.lighthouse${LENS}.bin"
        SOURCE="$ODM_ROOT/lib64/camera/$NAME"
        TARGET="/odm/lib64/camera/$NAME"
        if [ ! -f "$SOURCE" ] || [ ! -f "$TARGET" ]; then
            log "isp bind skip $TARGET"
            continue
        fi
        chown root:root "$SOURCE"
        chmod 0644 "$SOURCE"
        chcon u:object_r:vendor_file:s0 "$SOURCE" 2>>"$LOG" || true
        if mount --bind "$SOURCE" "$TARGET" >>"$LOG" 2>&1; then
            log "isp bind ok $TARGET"
        else
            log "isp bind FAIL $TARGET"
        fi
    done
    for NAME in gamma_preview_sdr_conf.json gamma_quick_sdr_conf.json gamma_preview_hdr_conf.json; do
        bind_file "$ODM_ROOT/etc/camera/$NAME" "/odm/etc/camera/$NAME"
    done
    if [ -f "$HWOUT" ]; then
        bind_file "$HWOUT" "$HWCFG"
    fi
fi

if [ "$LIB_MOUNTED" != "1" ]; then
    for NAME in libAlgoInterface.so libmsnativefilter.so libBasicTonePhotoX9.so libBasicTonePhotoX10.so libBasicTonePhoto.so; do
        bind_library "$NAME" u:object_r:same_process_hal_file:s0
    done
    if [ -f "$MODDIR/merged/og_ready" ] && [ -f "$UIOUT" ]; then
        bind_library camera.oemlayer.uilayer.so u:object_r:vendor_file:s0
    fi
fi

remove_odm_umounts
log "post-mount fallback end"
