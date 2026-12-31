// Included only in the Android ZeroFG template, before renderer selection.
#include "boot_policy.h"
#include <android/api-level.h>
#include <android/log.h>
#include <cstdio>
#include <ctime>
#include <mutex>
#include <string>

namespace jh_boot {
static Policy policy;
static std::mutex guard;
static std::string path;
static long long started;
static bool paused = false, reset = false;

static void save() {
    if (path.empty()) return;
    const auto tmp = path + ".new";
    FILE *f = fopen(tmp.c_str(), "w");
    if (!f) return;
    const int count = fprintf(f, "%d %d %d %d %d %d %d %lld\n", policy.renderer, policy.scale,
        policy.cap, paused ? Clean : policy.stage, policy.trial, paused ? Clean : policy.uncertain,
        int(getpid()), started);
    if (fclose(f) == 0 && count > 0 && rename(tmp.c_str(), path.c_str()) == 0) return;
    __android_log_print(ANDROID_LOG_WARN, "JHRailBoot", "Could not persist startup profile");
}

// Query only this application's previous PID. Do not infer a crash from
// force-stop, low memory, an app update or a reused PID.
static Exit prior_exit(JNIEnv *env, int pid, long long since) {
    if (android_get_device_api_level() < 30 || pid <= 0) return Unknown;
    auto method = [env](jobject o, const char *name, const char *sig) -> jmethodID {
        if (env->ExceptionCheck() || !o) return nullptr;
        jclass cls = env->GetObjectClass(o);
        return cls ? env->GetMethodID(cls, name, sig) : nullptr;
    };
    jobject a = godot_java->get_activity();
    auto m = method(a, "getSystemService", "(Ljava/lang/String;)Ljava/lang/Object;");
    if (!m) return Unknown;
    jstring key = env->NewStringUTF("activity");
    if (!key) return Unknown;
    jobject am = env->CallObjectMethod(a, m, key);
    m = method(am, "getHistoricalProcessExitReasons", "(Ljava/lang/String;II)Ljava/util/List;");
    if (!m) return Unknown;
    jobject list = env->CallObjectMethod(am, m, nullptr, pid, 1);
    m = method(list, "size", "()I");
    if (!m || env->CallIntMethod(list, m) < 1) return Unknown;
    m = method(list, "get", "(I)Ljava/lang/Object;");
    if (!m) return Unknown;
    jobject info = env->CallObjectMethod(list, m, 0);
    m = method(info, "getTimestamp", "()J");
    if (!m || env->CallLongMethod(info, m) < since) return Unknown;
    m = method(info, "getReason", "()I");
    if (!m) return Unknown;
    const int reason = env->CallIntMethod(info, m);
    if (env->ExceptionCheck() || !reason) return Unknown;
    return classify(reason);
}

static void begin(JNIEnv *env) {
    const auto dir = godot_io_java->get_user_data_dir(String());
    if (!dir.begins_with("/")) return;
    path = dir.path_join("jh_graphics_boot_v1").utf8().get_data();
    if (FILE *f = fopen(path.c_str(), "r")) {
        int pid = 0;
        long long since = 0;
        int count = fscanf(f, "%d %d %d %d %d %d %d %lld", &policy.renderer, &policy.scale,
            &policy.cap, &policy.stage, &policy.trial, &policy.uncertain, &pid, &since);
        fclose(f);
        if (count != 8 || !policy.valid()) policy = {};
        if (policy.stage != Clean) {
            const Exit reason = prior_exit(env, pid, since);
            if (env->ExceptionCheck()) env->ExceptionClear();
            policy.recover(reason);
        }
    }
    started = static_cast<long long>(time(nullptr)) * 1000;
    policy.stage = Driver;
    save();
    __android_log_print(ANDROID_LOG_INFO, "JHRailBoot", "renderer=%d scaling=%d fg_limit=%d",
        policy.renderer, policy.scaling(), policy.limit(4));
    if (policy.renderer == GLES) {
        os_android->set_current_rendering_driver_name("opengl3", OS::RENDERING_SOURCE_FALLBACK);
        os_android->set_current_rendering_method("gl_compatibility", OS::RENDERING_SOURCE_FALLBACK);
    }
}

static void pause(bool value) {
    std::lock_guard<std::mutex> lock(guard);
    if (policy.stage == Clean || paused == value || reset) return;
    paused = value;
    save();
}
}

// Commands shared by the JNI, Vulkan, and CoreBind translation units.
int jh_graphics_boot(int command, int value) {
    using namespace jh_boot;
    std::lock_guard<std::mutex> lock(guard);
    switch (command) {
        case 0: return policy.renderer;
        case 1: return policy.scaling();
        case 2: return policy.limit(value);
        case 3: // first scaled frames
            if (policy.stage == Driver) {
                policy.stage = Scaling;
                policy.trial = value; // 2 if the user already chose bilinear
            }
            break;
        case 4: // attempting a specific FG multiplier
            if (policy.stage == Clean || !value) return 0;
            policy.stage = Interpolation;
            policy.trial = value;
            break;
        case 5: policy.finish(); break;
        case 6: // schedule a fresh probe without changing the running device
            if (!path.empty() && (remove(path.c_str()) == 0 || errno == ENOENT)) reset = true;
            return reset;
        case 7: // explicit setup2 failure, not a normal destroy
            policy.recover(Crashed);
            break;
        case 8: // recoverable resource failure while creating the presenter
            if (!valid_factor(value)) return -1;
            policy.cap = value;
            if (policy.stage == Interpolation) {
                policy.trial = value;
                if (!value) policy.stage = Driver;
            }
            break;
        case 9: // ordinary WSI succeeded after enhanced WSI failed
            if (policy.renderer == Full) policy.renderer = StandardWSI;
            break;
        case 10: policy.renderer = GLES; break;
        default: return -1;
    }
    if (!reset) save();
    return 0;
}
