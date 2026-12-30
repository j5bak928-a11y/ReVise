// Unit tests for port/script_fonts.hpp and port/script_assets.hpp (tests/script_fonts.rs).
#define pengvin_vise_host vise_script_fonts_test_host
#include "pengvin_host.hpp"

extern "C" const pengvin_host_api_t* vise_script_fonts_test_host() noexcept { return nullptr; }

#include "script_assets.hpp"
#include "script_fonts.hpp"

#include <cstring>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>

namespace {

struct FakeSurface {
    uint32_t next_id = 1u;
    uint32_t created_w = 0u;
    uint32_t created_h = 0u;
    std::size_t updated_bytes = 0u;
    std::size_t non_zero_alpha = 0u;
    std::size_t destroyed = 0u;
    std::size_t draw_calls = 0u;
    std::size_t total_verts = 0u;
    std::size_t total_indices = 0u;
    uint32_t last_canvas = 0u;
};

uint32_t fake_canvas_create(uintptr_t ctx, uint32_t w, uint32_t h)
{
    auto* s = reinterpret_cast<FakeSurface*>(ctx);
    s->created_w = w;
    s->created_h = h;
    return s->next_id++;
}

int32_t fake_canvas_update(uintptr_t ctx, uint32_t, const uint8_t* rgba, size_t len, uint32_t)
{
    auto* s = reinterpret_cast<FakeSurface*>(ctx);
    s->updated_bytes = len;
    s->non_zero_alpha = 0u;
    for (size_t i = 3u; i < len; i += 4u) {
        if (rgba[i] != 0u)
            ++s->non_zero_alpha;
    }
    return 1;
}

void fake_canvas_destroy(uintptr_t ctx, uint32_t)
{
    auto* s = reinterpret_cast<FakeSurface*>(ctx);
    ++s->destroyed;
}

void fake_draw_mesh(uintptr_t ctx, uint32_t canvas, const pengvin_mesh_vertex_t*, size_t nv,
                    const uint32_t*, size_t ni)
{
    auto* s = reinterpret_cast<FakeSurface*>(ctx);
    ++s->draw_calls;
    s->last_canvas = canvas;
    s->total_verts += nv;
    s->total_indices += ni;
}

pengvin_overlay_t make_overlay(FakeSurface& state)
{
    pengvin_overlay_t o{};
    o.size = sizeof(o);
    o.ctx = reinterpret_cast<uintptr_t>(&state);
    o.width = 1920.0f;
    o.height = 1080.0f;
    o.canvas_create = &fake_canvas_create;
    o.canvas_update = &fake_canvas_update;
    o.canvas_destroy = &fake_canvas_destroy;
    o.draw_mesh = &fake_draw_mesh;
    return o;
}

std::filesystem::path utf8_path(const char* s)
{
    const auto* u = reinterpret_cast<const char8_t*>(s ? s : "");
    return std::filesystem::path(std::u8string(u, std::strlen(s ? s : "")));
}

const char* check_load_and_dedup(const std::filesystem::path& font_path)
{
    vise::port::ScriptFonts fonts;
    if (fonts.load_font({}, 18.0f) != 0u)
        return "empty path should fail";
    if (fonts.load_font(font_path, 4.0f) != 0u)
        return "below min size should fail";
    if (fonts.load_font(font_path, 200.0f) != 0u)
        return "above max size should fail";

    const uint32_t h1 = fonts.load_font(font_path, 20.0f);
    const uint32_t h1_dup = fonts.load_font(font_path, 20.1f); // rounds to 20.0
    const uint32_t h2 = fonts.load_font(font_path, 28.0f);
    if (h1 == 0u || h1_dup != h1)
        return "same path and rounded size should return same handle";
    if (h2 == 0u || h2 == h1)
        return "different size should return a new handle";
    if (fonts.find(h1) != nullptr)
        return "font should not be ready before begin_frame";
    return nullptr;
}

const char* check_rebuild_measure_draw(const std::filesystem::path& font_path)
{
    FakeSurface state{};
    const pengvin_overlay_t surface = make_overlay(state);
    vise::port::ScriptFonts fonts;
    const uint32_t h = fonts.load_font(font_path, 24.0f);
    if (h == 0u)
        return "load_font returned 0";

    fonts.begin_frame(&surface);
    if (state.created_w == 0u || state.created_h == 0u || state.non_zero_alpha == 0u)
        return "font atlas canvas was not uploaded";
    ImFont* f = fonts.find(h);
    if (!f || !f->IsLoaded())
        return "font not loaded after begin_frame";

    // Latin Extended-A + general punctuation + euro must all be baked in the atlas.
    for (ImWchar cp : {static_cast<ImWchar>(0x0141), static_cast<ImWchar>(0x2014),
                       static_cast<ImWchar>(0x2022), static_cast<ImWchar>(0x20AC)}) {
        if (f->FindGlyphNoFallback(cp) == nullptr)
            return "expected extended glyph missing from custom font atlas";
    }

    if (!fonts.push_font(h) || fonts.current() != f)
        return "push_font failed";

    float w = 0.0f, ht = 0.0f;
    vise::port::ScriptFonts::measure(f, "Hello \xE2\x80\x94 \xE2\x82\xAC 100", &w, &ht);
    if (!(w > 40.0f && ht >= 20.0f))
        return "measured text bounds look wrong";

    if (!fonts.draw(&surface, f, 100.0f, 50.0f, "Hello \xE2\x80\x94 \xE2\x82\xAC", 1.0f, 1.0f, 1.0f, 1.0f))
        return "draw returned false";
    if (state.draw_calls != 1u || state.total_verts == 0u || state.total_indices == 0u || state.last_canvas == 0u)
        return "draw did not emit mesh vertices";

    // UiFontHook forwards to the pushed font.
    if (!fonts.ui_font_active() || fonts.ui_font_key() == 0u)
        return "UiFontHook not active after push_font";
    float uw = 0.0f, uh = 0.0f;
    fonts.ui_measure("Hi", &uw, &uh);
    if (!(uw > 0.0f && uh > 0.0f))
        return "ui_measure failed";
    fonts.ui_draw(&surface, 10.0f, 20.0f, "Hi", vise::port::UiColor{1.0f, 1.0f, 1.0f, 1.0f});
    if (state.draw_calls != 2u)
        return "ui_draw did not emit mesh";

    fonts.end_frame();
    if (fonts.current() != nullptr || fonts.ui_font_active())
        return "end_frame did not clear font stack";

    fonts.clear(&surface);
    if (state.destroyed != 1u || fonts.undestroyed_canvases() != 0u)
        return "clear did not destroy font atlas canvas";
    return nullptr;
}

const char* check_asset_resolution(const std::filesystem::path& font_path,
                                   const std::filesystem::path& temp_dir)
{
    const auto scripts = temp_dir / "scripts";
    const auto packages = temp_dir / "packages";
    const auto pkg_assets = packages / "demo" / "assets";
    std::error_code ec;
    std::filesystem::create_directories(scripts / "fonts", ec);
    std::filesystem::create_directories(pkg_assets, ec);
    const auto rel_ttf = scripts / "fonts" / "custom.ttf";
    const auto pkg_otf = pkg_assets / "label.otf";
    const auto outside_ttf = temp_dir / "outside.ttf";
    const auto bad_txt = scripts / "notes.txt";
    std::filesystem::copy_file(font_path, rel_ttf, std::filesystem::copy_options::overwrite_existing, ec);
    std::filesystem::copy_file(font_path, pkg_otf, std::filesystem::copy_options::overwrite_existing, ec);
    std::filesystem::copy_file(font_path, outside_ttf, std::filesystem::copy_options::overwrite_existing, ec);
    {
        std::ofstream f(bad_txt);
        f << "not a font";
    }

    std::filesystem::path out;
    if (!vise::port::resolve_script_asset(scripts, packages, "fonts/custom.ttf", out) ||
        !vise::port::script_font_file_ok(out)) {
        return "scripts-relative .ttf failed to resolve";
    }
    const auto pkg_otf_u8 = pkg_otf.u8string();
    const std::string pkg_otf_str(reinterpret_cast<const char*>(pkg_otf_u8.data()), pkg_otf_u8.size());
    if (!vise::port::resolve_script_asset(scripts, packages, pkg_otf_str, out) ||
        !vise::port::script_font_file_ok(out)) {
        return "package assets .otf failed to resolve";
    }
    if (vise::port::resolve_script_asset(scripts, packages, "notes.txt", out) &&
        vise::port::script_font_file_ok(out)) {
        return "non-font extension should be rejected";
    }
    if (vise::port::resolve_script_asset(scripts, packages, "../outside.ttf", out))
        return "parent traversal should be rejected";
    return nullptr;
}

} // namespace

extern "C" const char* vise_script_fonts_test(const char* name, const char* font_path, const char* temp_dir)
{
    const std::string_view c(name ? name : "");
    const auto font = utf8_path(font_path);
    if (c == "load_and_dedup")
        return check_load_and_dedup(font);
    if (c == "rebuild_measure_draw")
        return check_rebuild_measure_draw(font);
    if (c == "asset_resolution")
        return check_asset_resolution(font, utf8_path(temp_dir));
    return "unknown test case";
}
