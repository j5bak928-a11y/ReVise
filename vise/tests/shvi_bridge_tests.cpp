// Unit tests for compat/scripthookvi/src/shvi_bridge.cpp (tests/shvi_bridge.rs).
#include <vise/compat/shvi_bridge.hpp>
#include <vise/entity_pools.hpp>
#include <vise/entry_hook.hpp>
#include <vise/native_registry.hpp>
#include <vise/offline_core.hpp>

#include <atomic>
#include <cstdint>
#include <cstring>
#include <memory>
#include <mutex>
#include <string_view>
#include <vector>

namespace vise::core {

// Minimal test EntryHook implementation (core_platform.cpp provides the real one in vise.dll).
namespace {
struct TestHookCounters {
    int installs = 0;
    int uninstalls = 0;
    int disarms = 0;
    void* last_target = nullptr;
    void* last_detour = nullptr;
    bool refuse_uninstall = false;
};
TestHookCounters g_test_hooks;
} // namespace

bool EntryHook::supported() noexcept { return true; }

EntryHookResult EntryHook::install(void* target, void* detour, std::span<const uint8_t>,
                                   void** out_original, const char** out_reason) noexcept
{
    if (out_reason) *out_reason = nullptr;
    if (!target || !detour || target == detour) {
        if (out_reason) *out_reason = "bad test hook address";
        return EntryHookResult::bad_address;
    }
    ++g_test_hooks.installs;
    g_test_hooks.last_target = target;
    g_test_hooks.last_detour = detour;
    target_ = static_cast<uint8_t*>(target);
    trampoline_ = static_cast<uint8_t*>(target) + 0x10;
    if (out_original)
        *out_original = trampoline_;
    return EntryHookResult::ok;
}

bool EntryHook::uninstall() noexcept
{
    if (!target_)
        return false;
    if (g_test_hooks.refuse_uninstall)
        return false;
    ++g_test_hooks.uninstalls;
    target_ = nullptr;
    trampoline_ = nullptr;
    return true;
}

bool EntryHook::disarm() noexcept
{
    if (!target_)
        return false;
    ++g_test_hooks.disarms;
    target_ = nullptr;
    trampoline_ = nullptr;
    return true;
}

} // namespace vise::core

namespace {

struct TestPluginState {
    const shvi_api* api = nullptr;
    int load_calls = 0;
    int unload_calls = 0;
    int tick_calls = 0;
    int key_calls = 0;
    uint32_t last_vk = 0u;
    int last_down = 0;
    int hook_rc = -999;
    int dup_hook_rc = -999;
    int unhook_rc = -999;
    void* hook_orig = nullptr;
    int world_count = -999;
    shvi_entity_ref world_refs[4]{};
    uint64_t string_hash_res = 0u;
};

TestPluginState g_plugin;

void test_dummy_target() {}
void test_dummy_detour() {}
void test_dummy_target2() {}

void test_tick_cb(void* user)
{
    auto* st = static_cast<TestPluginState*>(user);
    ++st->tick_calls;
    if (st->api && st->tick_calls == 1) {
        st->world_count = st->api->world_get_all(SHVI_ENTITY_PED, st->world_refs, 4);
    }
}

void test_key_cb(uint32_t vk, int down, void* user)
{
    auto* st = static_cast<TestPluginState*>(user);
    ++st->key_calls;
    st->last_vk = vk;
    st->last_down = down;
}

int test_shvi_load(const shvi_api* api)
{
    g_plugin.api = api;
    ++g_plugin.load_calls;
    if (!shvi_api_compatible(api))
        return SHVI_E_ABI_MISMATCH;

    if (api->tick_register(&g_plugin, &test_tick_cb, &g_plugin) != SHVI_OK)
        return SHVI_E_FAILED;
    if (api->keyboard_register(&test_key_cb, &g_plugin) != SHVI_OK)
        return SHVI_E_FAILED;

    // Synthetic STRING_HASH native works offline.
    api->native_init(shvi_engine_hash("STRING_HASH"));
    api->native_push64(shvi_p2u("adder"));
    const uint64_t* r = api->native_call();
    g_plugin.string_hash_res = r ? r[0] : 0u;

    // Hook install, duplicate rejection, and second hook left for unload cleanup.
    g_plugin.hook_rc = api->game_hook(&g_plugin, reinterpret_cast<void*>(&test_dummy_target),
                                      reinterpret_cast<void*>(&test_dummy_detour), &g_plugin.hook_orig);
    void* dup_orig = nullptr;
    g_plugin.dup_hook_rc = api->game_hook(&g_plugin, reinterpret_cast<void*>(&test_dummy_target),
                                          reinterpret_cast<void*>(&test_dummy_detour), &dup_orig);
    g_plugin.unhook_rc = api->game_unhook(reinterpret_cast<void*>(&test_dummy_target));

    void* orig2 = nullptr;
    (void)api->game_hook(&g_plugin, reinterpret_cast<void*>(&test_dummy_target2),
                         reinterpret_cast<void*>(&test_dummy_detour), &orig2);
    return SHVI_OK;
}

void test_shvi_unload()
{
    ++g_plugin.unload_calls;
}

vise_status_t fake_pool_snapshot(void*, vise::core::NativeCallContext& ctx) noexcept
{
    if (ctx.arg_count < 1u)
        return VISE_ERR_INVALID_ARG;
    ctx.set_return_u64((ctx.arg_u64(0) == 0u) ? 2u : 0u, 0u);
    return VISE_OK;
}

vise_status_t fake_pool_snapshot_at(void*, vise::core::NativeCallContext& ctx) noexcept
{
    if (ctx.arg_count < 2u || ctx.arg_u64(0) != 0u)
        return VISE_ERR_INVALID_ARG;
    if (ctx.arg_u64(1) == 0u) {
        ctx.set_return_u64(0x1111222233334444ull, 0u);
        ctx.set_return_u64(0x5555666677778888ull, 1u);
    } else if (ctx.arg_u64(1) == 1u) {
        ctx.set_return_u64(0xAAAABBBBCCCCDDDDull, 0u);
        ctx.set_return_u64(0x123456789ABCDEF0ull, 1u);
    } else {
        ctx.set_return_u64(0u, 0u);
        ctx.set_return_u64(0u, 1u);
    }
    return VISE_OK;
}

const char* check_lifecycle_world_and_hooks()
{
    g_plugin = {};
    vise::core::g_test_hooks = {};

    vise::core::NativeRegistry registry;
    (void)registry.register_native(vise::core::pool_snapshot_hash, &fake_pool_snapshot, nullptr);
    (void)registry.register_native(vise::core::pool_snapshot_at_hash, &fake_pool_snapshot_at, nullptr);

    auto core = std::make_unique<vise::offline::Core>();
    core->set_native_registry(&registry);

    {
        vise::compat::ShviPluginBridge bridge(*core, "LootGoblin.asi", {}, &test_shvi_load, &test_shvi_unload);
        vise::offline::Core::Plugin session(*core);
        if (bridge.start(session) != VISE_OK)
            return "ShviPluginBridge::start failed";
        if (g_plugin.load_calls != 1)
            return "shvi_plugin_load was not called once";
        if (!g_plugin.api || std::strcmp(g_plugin.api->game_name(), "gta6") != 0)
            return "unexpected game_name";
        if (g_plugin.string_hash_res != (shvi_engine_hash("adder") & 0xFFFFFFFFull))
            return "STRING_HASH mismatch";

        if (g_plugin.hook_rc != SHVI_OK || g_plugin.hook_orig == nullptr)
            return "game_hook failed";
        if (g_plugin.dup_hook_rc != SHVI_E_INVALID_ARG)
            return "duplicate game_hook should be rejected";
        if (g_plugin.unhook_rc != SHVI_OK)
            return "game_unhook failed";
        if (vise::core::g_test_hooks.installs != 2 || vise::core::g_test_hooks.uninstalls != 1)
            return "unexpected hook counters before shutdown";

        (void)core->dispatch(0.016);
        core->dispatch_key(0x74u, 1, 0u);
        if (g_plugin.tick_calls != 1)
            return "tick callback was not dispatched";
        if (g_plugin.world_count != 2)
            return "world_get_all did not return 2 peds";
        if (g_plugin.world_refs[0].lo != 0x1111222233334444ull ||
            g_plugin.world_refs[0].hi != 0x5555666677778888ull ||
            g_plugin.world_refs[1].lo != 0xAAAABBBBCCCCDDDDull ||
            g_plugin.world_refs[1].hi != 0x123456789ABCDEF0ull) {
            return "world_get_all returned wrong entity handles";
        }
        if (g_plugin.key_calls != 1 || g_plugin.last_vk != 0x74u || g_plugin.last_down != 1)
            return "keyboard callback was not dispatched";

        session.stop();
    }

    if (g_plugin.unload_calls != 1)
        return "shvi_plugin_unload was not called on stop";
    if (vise::core::g_test_hooks.uninstalls != 2)
        return "remaining hook was not uninstalled on shutdown";
    return nullptr;
}

const char* check_hook_disarm_fallback_on_shutdown()
{
    g_plugin = {};
    vise::core::g_test_hooks = {};
    vise::core::g_test_hooks.refuse_uninstall = true;

    auto core = std::make_unique<vise::offline::Core>();
    {
        vise::compat::ShviPluginBridge bridge(*core, "DisarmTest.asi", {}, &test_shvi_load, &test_shvi_unload);
        vise::offline::Core::Plugin session(*core);
        if (bridge.start(session) != VISE_OK)
            return "ShviPluginBridge::start failed";
        session.stop();
    }
    if (vise::core::g_test_hooks.disarms < 2)
        return "refused uninstall should fall back to disarm";
    return nullptr;
}

} // namespace

extern "C" const char* vise_shvi_bridge_test(const char* name)
{
    static std::mutex g_test_mutex;
    std::scoped_lock lock(g_test_mutex);
    const std::string_view c(name ? name : "");
    if (c == "lifecycle_world_and_hooks")
        return check_lifecycle_world_and_hooks();
    if (c == "hook_disarm_fallback")
        return check_hook_disarm_fallback_on_shutdown();
    return "unknown test case";
}
