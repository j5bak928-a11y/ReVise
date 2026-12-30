// ViceHook 0.37.0 and 0.38.0: the strength of gravity, and what a menu needs to change ViceHook's own keys.
// Included at the end of vicehook_dll.cpp, after vh_0340_parity.inc.
//
// Gravity follows ViceHook's src/gravity.cpp (MIT). SET_GRAVITY_LEVEL does nothing on 1.0.2.1; the game's physics has a function
// that takes the gravity as a vector. It also gives every car its share, which then counts twice, so the cars get the share of
// normal gravity back right after. A car slot that is taken and has no model yet would fault in there: then the next tick tries again.

namespace {

constexpr float kGravityNormal = 9.8f;
constexpr float kGravityLowest = 1.6f;
constexpr uint32_t kGravityMaxCars = 0x20000u; // the pool's index mask + 1
constexpr uint32_t kGravityCarShare = 0x448u;  // where a car keeps its share
constexpr int kGravityMaxFaults = 3;
constexpr int kGravityMaxSearches = 3;

// The reset function and the set function right behind it, as they are on 1.0.2.1 (game+0x59B2620 and +0x59B2640).
constexpr size_t kGravitySetAt = 0x20u;
constexpr const char* kGravityCode =
    "48 83 EC 38 C5 F8 28 05 ? ? ? ? 48 8D 4C 24 20 C5 F8 29 01 E8 06 00 00 00 90 48 83 C4 38 C3 "
    "C5 F8 28 01 C5 E8 57 D2 C4 E2 79 18 25 ? ? ? ? C5 F8 59 C8 C4 E3 71 0C CA 08 C5 F3 7C C9 C5 F3 7C C9 C5 F8 52 D1 C5 "
    "E8 59 DA C5 E0 59 D9 C4 E2 61 AA E4 C5 FA 10 1D ? ? ? ? C4 E2 69 98 E2 C5 E2 C2 D9 02 C5 DA 59 D1 C5 D8 59 C0 C5 E0 "
    "54 D2 C4 E2 79 18 1D ? ? ? ? C5 FA 11 15 ? ? ? ? C5 E0 C2 C9 01 C5 F0 54 C0 C5 F8 29 05 ? ? ? ? E9 07 00 00 "
    "00 CC CC CC CC CC CC CC 48 83 EC 28 C5 FA 10 05 ? ? ? ? E8 0F 00 00 00 E8 ? ? ? ? 90 48 83 C4 28 E9 ? ? ? ? "
    "C5 FA 59 0D ? ? ? ? C5 E8 57 D2 C5 FA C2 C2 00 C4 E2 79 18 15 ? ? ? ? C4 E3 71 4A C2 00 E9 ? ? ? ?";
// What the set function ends in: it gives each car in the physics pool its share.
constexpr const char* kGravityCarsCode =
    "56 57 48 83 EC 38 C5 F8 29 74 24 20 48 8B 35 ? ? ? ? C5 FA 11 05 ? ? ? ? 8B 46 0C 85 C0 74 31 31 FF 4C 8B 46 28 "
    "89 FA 48 8B 0E 81 E2 FF FF 01 00 45 8B 04 90 C4 62 38 F2 46 30 41 0F 95 C0 48 85 C9 41 0F 94 C1 45 08 C1 74 13 FF C7 39 "
    "C7 72 D1 C5 F8 28 74 24 20 48 83 C4 38 5F 5E C3 C5 FA 59 0D ? ? ? ? 0F AF 56 08 C5 F8 28 F0 48 01 D1 E8 ? ? ? ? "
    "8B 46 0C C5 F8 28 C6 EB CC";
// The share of one car, by the kind of its model: its first 82 bytes.
constexpr const char* kGravityCarCode =
    "56 57 48 83 EC 48 C5 F8 29 7C 24 30 C5 F8 29 74 24 20 48 8B 41 08 C5 FA 10 3D ? ? ? ? 48 89 CE C5 F9 6F F1 48 83 E0 "
    "F0 0F B6 88 FA 00 00 00 83 F9 07 0F 84 FF 00 00 00 83 F9 02 0F 84 15 01 00 00 8B 88 9C 00 00 00 E8 ? ? ? ? 8B 48 30 "
    "85 C9";

struct GravityCode {
    const uint8_t* reset = nullptr;
    const uint8_t* set = nullptr;
    const uint8_t* cars = nullptr;
    const float* strength = nullptr;
    const uint8_t* const* car_pool = nullptr;
};

struct GravityState {
    std::mutex mutex;
    GravityCode code{};
    std::atomic<bool> found{false};
    int searches = 0;
    HMODULE holder = nullptr; // the plugin whose strength is in, null when it is the game's own
    float want = kGravityNormal;
    std::atomic<bool> pending{false}; // `want` is not in yet
    int faults = 0;
};

GravityState& gravity_state()
{
    static GravityState state;
    return state;
}

// Where the rel32 at `at` leads.
const uint8_t* gravity_rel32(const uint8_t* at) noexcept
{
    int32_t rel = 0;
    return memRead(at, &rel, sizeof(rel)) ? at + sizeof(rel) + rel : nullptr;
}

// The bytes at `at` are those of `text` (hex pairs, ? for any).
bool gravity_code_is(const uint8_t* at, std::string_view text) noexcept
{
    std::array<uint8_t, 256> bytes{};
    const size_t most = std::min(bytes.size(), (text.size() + 1u) / 2u);
    if (!at || !memRead(at, bytes.data(), most))
        return false;
    size_t index = 0;
    for (size_t p = 0; p < text.size(); ++p) {
        if (text[p] == ' ')
            continue;
        if (index == most)
            return false;
        if (text[p] != '?') {
            unsigned value = 0;
            if (std::from_chars(text.data() + p, text.data() + p + 2, value, 16).ec != std::errc{} || bytes[index] != value)
                return false;
            ++p;
        }
        ++index;
    }
    return true;
}

// Looks for the game's gravity code once. False when it is not the code this was written for.
bool gravity_find_locked(GravityState& state) noexcept
{
    if (state.found.load(std::memory_order_acquire))
        return true;
    if (!is_live_game_session() || state.searches >= kGravityMaxSearches)
        return false;
    ++state.searches;
    try {
        int count = 0;
        const auto* reset = static_cast<const uint8_t*>(patternFind(kGravityCode, &count));
        if (!reset || count != 1)
            return false;
        GravityCode code{};
        code.reset = reset;
        code.set = reset + kGravitySetAt;
        code.strength = reinterpret_cast<const float*>(gravity_rel32(code.set + 0x5F));
        code.cars = gravity_rel32(code.set + 0xC1);
        if (!code.strength || !gravity_code_is(code.cars, kGravityCarsCode))
            return false;
        code.car_pool = reinterpret_cast<const uint8_t* const*>(gravity_rel32(code.cars + 0xF));
        if (!code.car_pool || !gravity_code_is(gravity_rel32(code.cars + 0x74), kGravityCarCode))
            return false;
        state.code = code;
        state.found.store(true, std::memory_order_release);
        return true;
    } catch (...) {
        return false;
    }
}

bool gravity_ready() noexcept
{
    auto& state = gravity_state();
    if (state.found.load(std::memory_order_acquire))
        return true;
    std::scoped_lock lock(state.mutex);
    return gravity_find_locked(state);
}

// Every car the game's function will visit has a model. The walk is the game's own: a slot is taken when it has all bits of the mask.
bool gravity_cars_ready(const GravityCode& code) noexcept
{
    bool ready = false;
    const bool clean = vise::compat::vh_platform::guarded_call([&] {
        const uint8_t* pool = *code.car_pool;
        if (!pool)
            return;
        const auto* cars = *reinterpret_cast<const uint8_t* const*>(pool);
        const uint32_t size = *reinterpret_cast<const uint32_t*>(pool + 0x8);
        const uint32_t cap = *reinterpret_cast<const uint32_t*>(pool + 0xC);
        const auto* slots = *reinterpret_cast<const uint32_t* const*>(pool + 0x28);
        const uint32_t mask = *reinterpret_cast<const uint32_t*>(pool + 0x30);
        if (cap > kGravityMaxCars || (cap != 0u && size <= kGravityCarShare))
            return;
        for (uint32_t i = 0; cars && i < cap; ++i) {
            if ((~slots[i] & mask) == 0u &&
                (*reinterpret_cast<const uint64_t*>(cars + static_cast<uint64_t>(i) * size + 8u) & ~uint64_t{0xF}) == 0u)
                return;
        }
        ready = true;
    });
    return clean && ready;
}

bool gravity_call_game(const GravityCode& code, float strength) noexcept
{
    return vise::compat::vh_platform::guarded_call([&] {
        if (strength == kGravityNormal) {
            reinterpret_cast<void(VISE_GAME_CALL*)()>(reinterpret_cast<uintptr_t>(code.reset))();
            return;
        }
        alignas(16) const float down[4] = {0.0f, 0.0f, -strength, 0.0f};
        reinterpret_cast<void(VISE_GAME_CALL*)(const float*)>(reinterpret_cast<uintptr_t>(code.set))(down);
        reinterpret_cast<void(VISE_GAME_CALL*)(float)>(reinterpret_cast<uintptr_t>(code.cars))(1.0f);
    });
}

float gravity_now(const GravityCode& code) noexcept
{
    float strength = 0.0f;
    return memRead(code.strength, &strength, sizeof(strength)) && std::isfinite(strength) ? strength : 0.0f;
}

void gravity_try_locked(GravityState& state) noexcept
{
    if (!gravity_cars_ready(state.code))
        return;
    if (gravity_call_game(state.code, state.want)) {
        state.pending.store(false, std::memory_order_release);
    } else if (++state.faults >= kGravityMaxFaults) {
        state.pending.store(false, std::memory_order_release);
        log_to_host(VISE_LOG_ERROR, "[ViceHook] gravity: the game's function faulted, the new strength is given up");
    }
}

bool gravity_want_locked(GravityState& state, HMODULE holder, float strength) noexcept
{
    state.holder = holder;
    state.want = strength;
    state.faults = 0;
    state.pending.store(true, std::memory_order_release);
    gravity_try_locked(state);
    return state.pending.load(std::memory_order_relaxed) || std::fabs(gravity_now(state.code) - strength) < 0.01f;
}

void vh0380_tick() noexcept
{
    auto& state = gravity_state();
    if (!state.pending.load(std::memory_order_acquire))
        return;
    std::scoped_lock lock(state.mutex);
    if (state.pending.load(std::memory_order_relaxed))
        gravity_try_locked(state);
}

// Normal gravity again when the plugin that changed it goes; null for all of them.
void vh0380_cleanup(HMODULE owner) noexcept
{
    auto& state = gravity_state();
    std::scoped_lock lock(state.mutex);
    if (!state.holder || (owner && owner != state.holder))
        return;
    state.holder = nullptr;
    state.want = kGravityNormal;
    state.faults = 0;
    state.pending.store(true, std::memory_order_release);
    // The last clean-up has no tick after it. Any other thread leaves the call to the next tick.
    if (runtime().script_thread_id.load(std::memory_order_acquire) == GetCurrentThreadId())
        gravity_try_locked(state);
}

int vh0380_feature(const char* name) noexcept
{
    if (!std::strcmp(name, "gravitySet") || !std::strcmp(name, "gravityReset") || !std::strcmp(name, "gravityGet"))
        return gravity_ready() ? 1 : 0;
    if (!std::strcmp(name, "getHookKeyName") || !std::strcmp(name, "getHookKeyDefault") ||
        !std::strcmp(name, "resetHookKeys") || !std::strcmp(name, "passHookKeys"))
        return 1;
    return -2;
}

// ViceHook's own names for keys, the same on every keyboard.
std::string hook_key_text(int vk)
{
    static constexpr std::pair<int, const char*> names[] = {
        {VK_INSERT, "Insert"}, {VK_OEM_3, "`"}, {VK_HOME, "Home"}, {VK_END, "End"}, {VK_PRIOR, "Page Up"},
        {VK_NEXT, "Page Down"}, {VK_DELETE, "Delete"}, {0x13, "Pause"}, {VK_SCROLL, "Scroll Lock"},
        {0x6A, "Num *"}, {0x6F, "Num /"}, {0x6D, "Num -"}, {0x6B, "Num +"}, {0x6E, "Num ."},
        {0xBA, ";"}, {0xDE, "'"}, {0xBC, ","}, {0xBE, "."}, {0xBF, "/"}, {0xDB, "["},
        {0xDD, "]"}, {0xBB, "="}, {0xBD, "-"}, {0xDC, "\\"}, {0x20, "Space"}, {0x09, "Tab"},
    };
    if (vk <= 0)
        return "none";
    if (vk >= 0x70 && vk <= 0x87)
        return "F" + std::to_string(vk - 0x70 + 1);
    if ((vk >= 'A' && vk <= 'Z') || (vk >= '0' && vk <= '9'))
        return std::string(1u, static_cast<char>(vk));
    if (vk >= 0x60 && vk <= 0x69)
        return "Num " + std::to_string(vk - 0x60);
    for (const auto& [key, text] : names) {
        if (key == vk)
            return text;
    }
    char hex[8];
    std::snprintf(hex, sizeof(hex), "0x%02X", vk & 0xFF);
    return hex;
}

} // namespace

VH_API BOOL gravitySet(HMODULE module, float strength)
{
    if (!module || !(strength >= kGravityLowest && strength <= kGravityNormal) || !script_context() || !gravity_ready())
        return FALSE;
    auto& state = gravity_state();
    std::scoped_lock lock(state.mutex);
    return gravity_want_locked(state, module, strength) ? TRUE : FALSE;
}

VH_API BOOL gravityReset(HMODULE module)
{
    if (!module || !script_context())
        return FALSE;
    auto& state = gravity_state();
    std::scoped_lock lock(state.mutex);
    return state.holder == module && gravity_want_locked(state, nullptr, kGravityNormal) ? TRUE : FALSE;
}

VH_API float gravityGet(void)
{
    return gravity_ready() ? gravity_now(gravity_state().code) : 0.0f;
}

VH_API int getHookKeyName(int which, char* out, int cap)
{
    try {
        return copy_utf8(which >= 0 && which < VH_KEY_COUNT ? hook_key_text(getHookKey(which)) : std::string{}, out, cap);
    } catch (...) {
        return 0;
    }
}

// The console key is always none here: VISE's console has a key of its own.
VH_API int getHookKeyDefault(int which)
{
    return which == VH_KEY_RELOAD ? VK_SCROLL : which == VH_KEY_CONSOLE ? 0 : -1;
}

VH_API BOOL resetHookKeys(void)
{
    if (!script_context())
        return FALSE;
    auto& rt = runtime();
    std::scoped_lock lock(rt.mutex);
    try {
        const auto ini = rt.self_dir / L"ViceHook.ini";
        for (const wchar_t* key : kHookKeyNames) {
            if (!WritePrivateProfileStringW(L"keys", key, nullptr, ini.c_str()))
                log_to_host(VISE_LOG_WARN, "[ViceHook] ViceHook.ini couldn't be written: the default keys are for this run only");
        }
    } catch (...) {
    }
    rt.hook_keys = {getHookKeyDefault(VH_KEY_CONSOLE), getHookKeyDefault(VH_KEY_RELOAD)};
    return TRUE;
}

VH_API void passHookKeys(int ms)
{
    runtime().hook_keys_passed_until_ms.store(ms > 0 ? GetTickCount64() + static_cast<uint64_t>(std::min(ms, 1000)) : 0u,
                                              std::memory_order_release);
}
