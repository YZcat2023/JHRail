// Android ML test only. Keep the module loaded: its worker may outlive the panel.
static String jh_ml_test(int mask) {
    static void *module = dlopen("libjh_ml_test.so", RTLD_NOW | RTLD_LOCAL);
    if (!module) {
        const char *error = dlerror();
        return String::utf8(error ? error : "libjh_ml_test.so load failed");
    }
    using Test = void (*)(int, char *, size_t);
    static auto test = reinterpret_cast<Test>(dlsym(module, "jh_ml_run"));
    if (!test) return "jh_ml_run missing";
    char result[1024] = {};
    test(mask, result, sizeof(result));
    return String::utf8(result);
}
