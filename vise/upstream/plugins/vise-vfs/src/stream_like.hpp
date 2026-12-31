#pragma once

// The stock model whose texture list a new loose model takes (`<file>.like`).
//
// A loose `.zft` / `.zdr` / `.zdd` that replaces a stock asset keeps the stock entry's
// external texture list (archive TOC column 0x97C27D974803FFEC): the title loads those
// textures with the model. A new add-on has no stock entry, so it gets no list, and the
// textures it shares with the game are never loaded for it. A sidecar names a stock
// asset of the same type, the donor; when vise-vfs registers the new model, the model
// gets the donor's list, the way a replacement keeps the stock one. `<file>.needs`
// (stream_needs.hpp) still adds textures on top.
//
// Everything here is portable; the title's calls come in through IStreamBackend.

#include "stream_index.hpp"

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <string>
#include <string_view>
#include <vector>

namespace vise_vfs {

inline constexpr std::size_t kLikeMaxBytes = 4096u;
inline constexpr std::size_t kLikeMaxName = 255u;

struct LikeParse {
    std::string name;     // the donor's asset name, lowercase; empty when given by number
    uint64_t number = 0u; // the donor's 64-bit key, when given by number
    std::string error;    // empty when the file is good
};

// Jenkins one-at-a-time of the lowercase name: the 32-bit key of a streaming asset.
[[nodiscard]] inline uint32_t like_joaat(std::string_view s) noexcept {
    uint32_t h = 0u;
    for (const char c : s) {
        h += static_cast<uint8_t>(c >= 'A' && c <= 'Z' ? c - 'A' + 'a' : c);
        h += h << 10u;
        h ^= h >> 6u;
    }
    h += h << 3u;
    h ^= h >> 11u;
    h += h << 15u;
    return h;
}

// One donor: its asset name (letters, digits, `_`, `-`, `.`; no extension, any case) or
// `0x` and 16 hex digits (its 64-bit key). `#` starts a comment; blank lines and
// spaces around the donor are allowed. Anything else rejects the file.
[[nodiscard]] inline LikeParse parse_like(std::string_view text) {
    LikeParse out;
    if (text.size() > kLikeMaxBytes) {
        out.error = "larger than 4 KiB";
        return out;
    }
    bool found = false;
    std::size_t line_no = 0u;
    while (!text.empty()) {
        ++line_no;
        const auto end = text.find('\n');
        std::string_view line = text.substr(0u, end);
        text = end == std::string_view::npos ? std::string_view{} : text.substr(end + 1u);
        if (const auto hash = line.find('#'); hash != std::string_view::npos) {
            line = line.substr(0u, hash);
        }
        if (line_no == 1u && line.starts_with("\xEF\xBB\xBF")) {
            line.remove_prefix(3u);  // a UTF-8 byte order mark
        }
        while (!line.empty() && (line.front() == ' ' || line.front() == '\t' || line.front() == '\r')) {
            line.remove_prefix(1u);
        }
        while (!line.empty() && (line.back() == ' ' || line.back() == '\t' || line.back() == '\r')) {
            line.remove_suffix(1u);
        }
        if (line.empty()) {
            continue;
        }
        if (found) {
            out = LikeParse{};
            out.error = "line " + std::to_string(line_no) + ": one donor per file";
            return out;
        }
        found = true;
        std::string lower(line);
        for (char& c : lower) {
            if (c >= 'A' && c <= 'Z') {
                c = static_cast<char>(c - 'A' + 'a');
            }
        }
        if (uint64_t n = 0u; parse_entry_number_stem(lower, n)) {
            out.number = n;
            continue;
        }
        const bool name_ok = lower.size() <= kLikeMaxName &&
                             std::all_of(lower.begin(), lower.end(), [](char c) {
                                 return (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' ||
                                        c == '-' || c == '.';
                             });
        if (!name_ok || lower.starts_with("0x")) {
            out.error = "line " + std::to_string(line_no) +
                        " is neither an asset name nor 0x and 16 hex digits";
            return out;
        }
        out.name = std::move(lower);
    }
    if (!found) {
        out.error = "no donor";
    }
    return out;
}

// The stream file a `.like` sidecar belongs to: its path without `.like`.
[[nodiscard]] inline std::string like_target(std::string_view sidecar) {
    const std::string_view suffix = ".like";
    if (sidecar.size() <= suffix.size()) {
        return {};
    }
    const auto tail = sidecar.substr(sidecar.size() - suffix.size());
    for (std::size_t i = 0u; i < suffix.size(); ++i) {
        const char c = tail[i] >= 'A' && tail[i] <= 'Z' ? static_cast<char>(tail[i] - 'A' + 'a') : tail[i];
        if (c != suffix[i]) {
            return {};
        }
    }
    return std::string(sidecar.substr(0u, sidecar.size() - suffix.size()));
}

// Reads the `.like` sidecars of a scan. `entries` are StreamIndex::snapshot_entries()
// (sorted by path). A sidecar is used only when its stream file is one of them and is a
// .zft, .zdr or .zdd; every other case gets one line in `messages`.
[[nodiscard]] inline std::vector<TextureDonor> load_like(const std::vector<std::string>& sidecars,
                                                         const std::vector<StreamEntry>& entries,
                                                         std::vector<std::string>& messages) {
    std::vector<TextureDonor> donors;
    for (const auto& sidecar : sidecars) {
        const std::string target = like_target(sidecar);
        const auto it = std::lower_bound(entries.begin(), entries.end(), target,
                                         [](const StreamEntry& e, const std::string& p) {
                                             return e.local_utf8_path < p;
                                         });
        if (target.empty() || it == entries.end() || it->local_utf8_path != target) {
            messages.push_back(sidecar + ": no stream file " + target + " is used; ignored");
            continue;
        }
        if (it->ext != "zft" && it->ext != "zdr" && it->ext != "zdd") {
            messages.push_back(sidecar + ": only .zft, .zdr and .zdd files take a texture list; ignored");
            continue;
        }
        std::ifstream in(std::filesystem::path(std::u8string(
                             reinterpret_cast<const char8_t*>(sidecar.data()), sidecar.size())),
                         std::ios::binary);
        std::string text;
        if (in) {
            text.resize(kLikeMaxBytes + 1u);
            in.read(text.data(), static_cast<std::streamsize>(text.size()));
            text.resize(static_cast<std::size_t>(in.gcount()));
        }
        if (!in && !in.eof()) {
            messages.push_back(sidecar + ": cannot be read; ignored");
            continue;
        }
        const LikeParse parsed = parse_like(text);
        if (!parsed.error.empty()) {
            messages.push_back(sidecar + ": " + parsed.error + "; ignored");
            continue;
        }
        TextureDonor donor;
        donor.stream_path = target;
        if (parsed.name.empty()) {
            donor.hash64 = parsed.number;
            donor.label = "0x" + std::string(16u, '0');
            static constexpr char kHex[] = "0123456789abcdef";
            for (std::size_t i = 0u; i < 16u; ++i) {
                donor.label[2u + i] = kHex[(parsed.number >> (60u - 4u * i)) & 0xFu];
            }
        } else {
            donor.hash32 = like_joaat(parsed.name);
            donor.hash64 = stem_hash64(parsed.name);
            donor.label = parsed.name;
        }
        donors.push_back(std::move(donor));
    }
    return donors;
}

}  // namespace vise_vfs
