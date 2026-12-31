#pragma once

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <utility>
#include <vector>

namespace vise_menu {

// Verified GTA VI 1.0.2.1 inventory constants for weapon attachment items.
inline constexpr uint32_t kWeaponSlotIdNone = 0xA1212100u;           // SLOTID_NONE
inline constexpr uint32_t kWeaponAttachmentAddReason = 0xE5191663u;  // Weapon acquire/equip reason
inline constexpr std::size_t kMaxWeaponAttachments = 16u;
inline constexpr std::size_t kMaxSavedWeaponLoadout = 6u;
// Rate cap protecting the fixed-size CInventory transaction fwPool (0x07ED15E8).
inline constexpr std::size_t kMaxWeaponAttachmentGrantsPerTick = 4u;

struct WeaponAttachment {
    uint32_t item_hash = 0u;
    uint32_t slot_hash = 0u; // 0 or kWeaponSlotIdNone when unspecified

    bool operator==(const WeaponAttachment&) const noexcept = default;
};

struct ObservedInventoryChild {
    uint32_t item_hash = 0u;
    uint32_t slot_hash = 0u;
    bool worn = false;
    bool is_ammo = false;
};

struct SavedWeaponEntry {
    uint32_t weapon_key = 0u;
    std::vector<WeaponAttachment> attachments{};

    bool operator==(const SavedWeaponEntry&) const noexcept = default;
};

[[nodiscard]] inline constexpr uint32_t effective_attachment_slot(uint32_t slot_hash) noexcept {
    return slot_hash != 0u ? slot_hash : kWeaponSlotIdNone;
}

[[nodiscard]] inline constexpr bool is_specific_attachment_slot(uint32_t slot_hash) noexcept {
    return slot_hash != 0u && slot_hash != kWeaponSlotIdNone;
}

// Removes invalid/self hashes, deduplicates by item_hash and specific slot_hash,
// and enforces the per-weapon attachment cap.
[[nodiscard]] inline std::vector<WeaponAttachment> sanitize_weapon_attachments(
    uint32_t weapon_key,
    std::vector<WeaponAttachment> raw) {
    std::vector<WeaponAttachment> out;
    out.reserve(std::min<std::size_t>(raw.size(), kMaxWeaponAttachments));

    for (const WeaponAttachment& att : raw) {
        if (out.size() >= kMaxWeaponAttachments) {
            break;
        }
        if (att.item_hash == 0u || att.item_hash == weapon_key) {
            continue;
        }
        const uint32_t norm_slot = (att.slot_hash == kWeaponSlotIdNone) ? 0u : att.slot_hash;
        bool duplicate = false;
        for (const WeaponAttachment& existing : out) {
            if (existing.item_hash == att.item_hash) {
                duplicate = true;
                break;
            }
            if (is_specific_attachment_slot(norm_slot) && existing.slot_hash == norm_slot) {
                duplicate = true;
                break;
            }
        }
        if (!duplicate) {
            out.push_back(WeaponAttachment{att.item_hash, norm_slot});
        }
    }
    return out;
}

// Combines CInventory child records under a weapon GUID with optional CWeaponObject
// mounted-mod hashes so that:
//  1. Ammo children are always excluded.
//  2. If any child is marked worn OR object_mounted_mods is non-empty, only mounted/worn
//     attachments are kept (preventing unequipped shop purchases from being applied),
//     preserving exact CInventory slot_hash metadata where available.
//  3. Otherwise (e.g. a holstered weapon whose children do not set the worn byte and has
//     no active CWeaponObject), all non-ammo children are retained.
[[nodiscard]] inline std::vector<WeaponAttachment> select_captured_attachments(
    uint32_t weapon_key,
    const std::vector<ObservedInventoryChild>& inv_children,
    const std::vector<uint32_t>& object_mounted_mods) {
    auto in_object_mods = [&](uint32_t hash) noexcept -> bool {
        return std::find(object_mounted_mods.begin(), object_mounted_mods.end(), hash) !=
               object_mounted_mods.end();
    };

    bool any_worn_non_ammo = false;
    for (const ObservedInventoryChild& child : inv_children) {
        if (child.item_hash != 0u && child.item_hash != weapon_key && !child.is_ammo && child.worn) {
            any_worn_non_ammo = true;
            break;
        }
    }

    const bool filter_to_active = any_worn_non_ammo || !object_mounted_mods.empty();
    std::vector<WeaponAttachment> selected;
    selected.reserve(std::min<std::size_t>(
        inv_children.size() + object_mounted_mods.size(), kMaxWeaponAttachments));

    for (const ObservedInventoryChild& child : inv_children) {
        if (child.item_hash == 0u || child.item_hash == weapon_key || child.is_ammo) {
            continue;
        }
        if (!filter_to_active || child.worn || in_object_mods(child.item_hash)) {
            selected.push_back(WeaponAttachment{child.item_hash, child.slot_hash});
        }
    }

    for (uint32_t mod_hash : object_mounted_mods) {
        if (mod_hash == 0u || mod_hash == weapon_key) {
            continue;
        }
        const bool already = std::any_of(selected.begin(), selected.end(),
                                         [&](const WeaponAttachment& a) { return a.item_hash == mod_hash; });
        if (!already) {
            selected.push_back(WeaponAttachment{mod_hash, 0u});
        }
    }

    return sanitize_weapon_attachments(weapon_key, std::move(selected));
}

[[nodiscard]] inline std::size_t count_saved_attachments(
    const std::vector<SavedWeaponEntry>& entries) noexcept {
    std::size_t total = 0u;
    for (const SavedWeaponEntry& e : entries) {
        total += e.attachments.size();
    }
    return total;
}

} // namespace vise_menu
