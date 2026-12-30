local _, ns = ...

-- id = the crate's item ID, words = what its name must contain (fallback when
-- the ID differs), favor = coins (Merchant's Favor) a turn-in pays, bundles =
-- { materialItemID, count }: any ONE bundle fills it.
-- IDs come from Blizzard's ItemSparse table (build 1.60.1.71427, via
-- wago.tools). Bundles and favor were checked against the Waylaid Crate guides
-- on gamesteed.org and metammo.com; Artisan favor is not yet confirmed.
local function Crate(id, words, favor, bundles)
    return { id = id, words = words, favor = favor, bundles = bundles }
end

ns.CRATES = {
    -- Apprentice
    Crate(248685, { "apprentice", "curiosities" }, 5, { { 10940, 20 }, { 10939, 4 }, { 10978, 6 }, { 11084, 2 } }),
    Crate(248682, { "apprentice", "herbs" }, 5, { { 2447, 20 }, { 765, 20 }, { 2449, 10 }, { 785, 10 }, { 2450, 10 } }),
    Crate(248683, { "apprentice", "ore" }, 5, { { 2770, 20 }, { 2771, 20 } }),
    Crate(248684, { "apprentice", "textiles" }, 5, { { 2589, 40 }, { 2318, 20 } }),
    Crate(248702, { "apprentice", "fabrics" }, 10, { { 4231, 2 }, { 2996, 20 } }),
    Crate(248703, { "apprentice", "ingots" }, 10, { { 2840, 20 }, { 3576, 20 }, { 2841, 10 } }),
    Crate(248704, { "apprentice", "parts" }, 10, { { 4359, 16 }, { 4361, 16 }, { 4363, 4 } }),
    -- Journeyman
    Crate(248689, { "journeyman", "curiosities" }, 10, { { 11083, 20 }, { 11082, 4 }, { 11138, 6 }, { 11139, 2 } }),
    Crate(248686, { "journeyman", "herbs" }, 10, { { 3820, 10 }, { 2453, 10 }, { 3355, 10 }, { 3369, 10 }, { 3356, 10 } }),
    Crate(248687, { "journeyman", "ore" }, 10, { { 2772, 20 }, { 2775, 10 } }),
    Crate(248688, { "journeyman", "textiles" }, 10, { { 2592, 20 }, { 4306, 40 }, { 2319, 20 } }),
    Crate(248705, { "journeyman", "fabrics" }, 20, { { 2997, 6 }, { 4305, 10 }, { 4233, 2 } }),
    Crate(248706, { "journeyman", "ingots" }, 20, { { 2842, 10 }, { 3575, 20 } }),
    Crate(248707, { "journeyman", "parts" }, 20, { { 4371, 8 }, { 4375, 7 }, { 4382, 4 }, { 10558, 45 } }),
    -- Expert
    Crate(248694, { "expert", "curiosities" }, 15, { { 11137, 20 }, { 11135, 4 }, { 11177, 6 }, { 11178, 2 } }),
    Crate(248690, { "expert", "earthly" }, 15, { { 3357, 20 }, { 3818, 10 }, { 3821, 10 }, { 3358, 10 } }),
    Crate(248691, { "expert", "flowering" }, 15, { { 3819, 10 }, { 4625, 10 }, { 8831, 20 }, { 8836, 10 } }),
    Crate(248692, { "expert", "ore" }, 15, { { 2776, 10 }, { 3858, 20 } }),
    Crate(248693, { "expert", "textiles" }, 15, { { 4338, 40 }, { 4234, 20 } }),
    Crate(248708, { "expert", "fabrics" }, 30, { { 4339, 8 }, { 4236, 2 } }),
    Crate(248709, { "expert", "ingots" }, 30, { { 3860, 20 }, { 3859, 15 }, { 3577, 10 } }),
    Crate(248710, { "expert", "parts" }, 30, { { 4387, 8 }, { 10559, 5 }, { 10560, 12 }, { 10561, 5 } }),
    -- Artisan
    Crate(248699, { "artisan", "curiosities" }, 20, { { 11176, 20 }, { 11175, 4 }, { 14343, 6 }, { 14344, 2 } }),
    Crate(248695, { "artisan", "earthly" }, 20, { { 13464, 10 }, { 8838, 20 }, { 8839, 10 }, { 8845, 10 }, { 8846, 10 } }),
    Crate(248696, { "artisan", "flowering" }, 20, { { 13465, 20 }, { 13466, 20 }, { 13467, 20 }, { 13463, 20 } }),
    Crate(248697, { "artisan", "ore" }, 20, { { 7911, 10 }, { 10620, 20 }, { 11370, 20 } }),
    Crate(248698, { "artisan", "textiles" }, 20, { { 14047, 40 }, { 4304, 20 }, { 8170, 20 } }),
    Crate(248711, { "artisan", "fabrics" }, 40, { { 14048, 8 }, { 8172, 2 } }),
    Crate(248712, { "artisan", "ingots" }, 40, { { 11371, 2 }, { 6037, 10 }, { 12359, 20 } }),
    Crate(248713, { "artisan", "parts" }, 40, { { 15994, 5 }, { 18631, 5 }, { 16000, 2 } }),
}
