import Foundation

// MARK: - Anatomy Names

/// Standard neuroanatomical names for the atlas's structures and groups. `AtlasLoader`
/// applies them while parsing, so names, `baseName`s, breadcrumbs, quiz answers and the
/// hierarchy all read as anatomy instead of atlas labels.
///
/// The atlas cuts the cerebellum into coded pieces ("left-VI-m", "left-VI-l", "left-VI-v"):
/// each Larsell lobule's vermis half, medial (paravermal) zone and lateral zones. The
/// pieces of one lobule get the *same* name here, and structures with an identical name are
/// one item: every mode highlights them together (`Collection.itemIDs(of:)`). Hemispheric
/// names keep their "left"/"right" prefix so `baseName` still pairs the sides; vermis
/// lobules are midline, so both halves share one name without a side.
///
/// Atlas names with no entry here are kept as they are.
nonisolated enum AnatomyNames {

    /// Exact atlas structure name (`annotation.name`) → standard name. Structure names are
    /// unique per side, so they key the table; `legacyBaseNames` is derived from it.
    static let structures: [String: String] = {
        var names = AnatomyNames.cerebrumAndBrainstem
        for side in ["left", "right"] {
            for (pieces, name) in AnatomyNames.cerebellarHemisphere {
                for piece in pieces { names["\(side)-\(piece)"] = "\(side) \(name)" }
            }
            for (pieces, name) in AnatomyNames.vermis {
                for piece in pieces { names["\(side)-\(piece)"] = name }
            }
        }
        return names
    }()

    /// Atlas group `@id` → standard name. Keyed by id because group names repeat on both
    /// sides, and the "__0"/"__1" suffixes don't say which side a group is on.
    static let groups: [String: String] = [
        "#left_hemisphere_of_cerebellum": "left cerebellar hemisphere",
        "#right_hemisphere_of_cerebellum": "right cerebellar hemisphere",
        "#neurohypophysis__1": "pituitary gland",
        "#striatum_of_left_cerebral_hemisphere": "left striatum",
        "#striatum_of_right_cerebral_hemisphere": "right striatum",
    ]

    /// Groups folded into another group (`@id` → `@id`): their members join that group and
    /// they leave the hierarchy. The cerebellum's "medial hemispheric zone" and "lateral
    /// hemispheric zone 1/2" are atlas partitions, not anatomy; the right half of the vermis
    /// joins the left so the vermis is one group. One level only: a target is never itself
    /// merged.
    static let mergedGroups: [String: String] = [
        "#medial_hemispheric_zone__0": "#left_hemisphere_of_cerebellum",
        "#lateral_hemispheric_zone_1__1": "#left_hemisphere_of_cerebellum",
        "#lateral_hemispheric_zone_2__1": "#left_hemisphere_of_cerebellum",
        "#medial_hemispheric_zone__1": "#right_hemisphere_of_cerebellum",
        "#lateral_hemispheric_zone_1__0": "#right_hemisphere_of_cerebellum",
        "#lateral_hemispheric_zone_2__0": "#right_hemisphere_of_cerebellum",
        "#vermis__1": "#vermis__0",
    ]

    /// Groups moved under another parent (`@id` → parent `@id`). The atlas files the vermis
    /// under each cerebellar hemisphere; it is the midline between them.
    static let movedGroups: [String: String] = [
        "#vermis__0": "#cerebellum",
    ]

    /// The name a structure or group is shown with.
    static func name(id: String, atlasName: String, isGroup: Bool) -> String {
        (isGroup ? groups[id] : structures[atlasName]) ?? atlasName
    }

    /// Old `baseName` → new `baseName` for every renamed structure whose `baseName`
    /// changed, for migrating progress saved under atlas names. Merged pieces map several
    /// old names to one new name ("IV-v" and "V-v" → "culmen (vermis IV–V)").
    static let legacyBaseNames: [String: String] = {
        var map: [String: String] = [:]
        for (atlasName, standardName) in AnatomyNames.structures {
            let oldBase = BrainStructure.computeBaseName(atlasName)
            let newBase = BrainStructure.computeBaseName(standardName)
            if oldBase != newBase { map[oldBase] = newBase }
        }
        return map
    }()

    // MARK: Tables

    /// Cerebrum, diencephalon and brainstem: atlas wording that differs from the standard
    /// term, or Desikan–Killiany labels the atlas named loosely (model numbers 1000+/2000+
    /// are FreeSurfer's DK cortical labels).
    private static let cerebrumAndBrainstem: [String: String] = [
        "aqueduct": "cerebral aqueduct",
        // The midbrain minus its separately labeled nuclei, colliculi and brachia. Named as
        // a part so it never reads as the whole midbrain (and its own parts).
        "part of midbrain": "midbrain (tegmentum and peduncles)",
        "brachia of left inferior colliculus": "left brachium of inferior colliculus",
        "brachia of right inferior colliculus": "right brachium of inferior colliculus",
        "brachia of left superior colliculus": "left brachium of superior colliculus",
        "brachia of right superior colliculus": "right brachium of superior colliculus",
        "pineal body": "pineal gland",
        "infundibulum of neurohypophysis": "infundibulum (pituitary stalk)",
        "pellucid septum": "septum pellucidum",
        "left fornix of forebrain": "left fornix",
        "right fornix of forebrain": "right fornix",
        "white matter of left cerebral hemisphere": "left cerebral white matter",
        "white matter of right cerebral hemisphere": "right cerebral white matter",
        // DK "bankssts": the cortex lining the sulcus.
        "left superior temporal gyrus (banks of left superior temporal sulcus)": "left banks of superior temporal sulcus",
        "right superior temporal gyrus (banks of right superior temporal sulcus)": "right banks of superior temporal sulcus",
        // DK "entorhinal"; the ambient gyrus is the surface landmark over it.
        "left ambiens gyrus": "left entorhinal cortex",
        "right ambiens gyrus": "right entorhinal cortex",
        // DK "inferiorparietal": the part of the inferior parietal lobule (the atlas group
        // this sits in) behind the supramarginal gyrus.
        "left inferior parietal lobule": "left angular gyrus",
        "right inferior parietal lobule": "right angular gyrus",
        // DK "pericalcarine": the striate cortex; the cuneus and lingual gyrus are visual
        // cortex too.
        "left visual cortex": "left primary visual cortex",
        "right visual cortex": "right primary visual cortex",
        "white matter of left hemisphere of cerebellum": "left cerebellar white matter",
        "white matter of right hemisphere of cerebellum": "right cerebellar white matter",
    ]

    /// Hemispheric pieces (atlas names after "left-"/"right-") → lobule, Larsell numbers in
    /// parentheses. "-m" is the medial zone, "-l"/"-l1"/"-l2" the lateral zones. Hemispheric
    /// III is a sliver, so III–V is one item; VIIIA and VIIIB are the biventral lobule's two
    /// bellies. The atlas has no hemispheric X (flocculus).
    private static let cerebellarHemisphere: [(pieces: [String], name: String)] = [
        (["III-m", "IV-m", "V-m", "V-l"], "anterior lobe of cerebellar hemisphere (III–V)"),
        (["VI-m", "VI-l"], "simple lobule (VI)"),
        (["VIIA crusI-m", "VIIA crusI-l1", "VIIA crusI-l2"], "crus I (VIIA)"),
        (["VIIA crusII-m", "VIIA crusII-l1", "VIIA crusII-l2"], "crus II (VIIA)"),
        (["VIIB-m", "VIIB-l"], "gracile lobule (VIIB)"),
        (["VIIIA-m", "VIIIA-l", "VIIIB-m", "VIIIB-l"], "biventral lobule (VIII)"),
        (["IX-m"], "cerebellar tonsil (IX)"),
        (["Dentate-nucleus"], "dentate nucleus"),
        (["FaGE nuclei"], "fastigial, globose and emboliform nuclei"),
    ]

    /// Vermis halves (atlas names after "left-"/"right-", ending "-v") → lobule. The atlas
    /// cuts I–II as one piece; MRI atlases call it the lingula (strictly Larsell's lingula is
    /// I, and II begins the central lobule). There is no vermis VIIA (folium) piece.
    private static let vermis: [(pieces: [String], name: String)] = [
        (["I II-v"], "lingula (vermis I–II)"),
        (["III-v"], "central lobule (vermis III)"),
        (["IV-v", "V-v"], "culmen (vermis IV–V)"),
        (["VI-v"], "declive (vermis VI)"),
        (["VIIB-v"], "tuber (vermis VIIB)"),
        (["VIIIA-v", "VIIIB-v"], "pyramis (vermis VIII)"),
        (["IX-v"], "uvula (vermis IX)"),
        (["X-v"], "nodulus (vermis X)"),
    ]
}
