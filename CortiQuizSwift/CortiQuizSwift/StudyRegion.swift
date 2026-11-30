import Foundation

// MARK: - Study Region

/// A part of the brain to study on its own. Every quizzable item (`baseName`) belongs to
/// exactly one region besides `.all`, and both hemispheres of a pair to the same one.
/// Membership comes from the atlas hierarchy (lobes, diencephalon, midbrain, cerebellum…),
/// with a few items placed by name where the atlas files them oddly (the left claustrum sits
/// in the temporal lobe) or where study guides group them differently from the atlas
/// (hippocampus and amygdala with the deep nuclei; tracts and ventricles together).
nonisolated enum StudyRegion: String, CaseIterable, Identifiable, Sendable {
    case all
    case cortex
    case subcortical
    case diencephalon
    case brainstem
    case cerebellum
    case ventriclesAndWhiteMatter

    var id: Self { self }

    /// Every region except `.all`, in menu order.
    static var anatomical: [StudyRegion] { allCases.filter { $0 != .all } }

    var title: String {
        switch self {
        case .all: return "All regions"
        case .cortex: return "Cerebral cortex"
        case .subcortical: return "Subcortical"
        case .diencephalon: return "Diencephalon"
        case .brainstem: return "Brainstem"
        case .cerebellum: return "Cerebellum"
        case .ventriclesAndWhiteMatter: return "Ventricles and white matter"
        }
    }

    /// SF Symbol shown beside the title in scope menus.
    var symbol: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .cortex: return "brain"
        case .subcortical: return "smallcircle.filled.circle"
        case .diencephalon: return "circle.circle"
        case .brainstem: return "line.3.horizontal.decrease"
        case .cerebellum: return "leaf"
        case .ventriclesAndWhiteMatter: return "drop"
        }
    }

    /// One line on what the region holds.
    var detail: String {
        switch self {
        case .all: return "Every structure in the atlas"
        case .cortex: return "Gyri and sulci of the frontal, parietal, occipital, temporal and limbic lobes and the insula"
        case .subcortical: return "Basal ganglia, claustrum, amygdala and hippocampus"
        case .diencephalon: return "Thalamus, hypothalamus, subthalamus, pituitary and pineal glands"
        case .brainstem: return "Midbrain, pons and medulla oblongata"
        case .cerebellum: return "Hemispheric lobules, vermis, deep nuclei and white matter"
        case .ventriclesAndWhiteMatter: return "Ventricles, commissures, fornix, optic pathway and cerebral white matter"
        }
    }

    /// Whether `structure` is studied in this region. `.all` holds everything.
    func contains(_ structure: BrainStructure) -> Bool {
        self == .all || Self.region(of: structure) == self
    }

    /// The anatomical region `structure` belongs to (never `.all`), or nil for a structure
    /// the rules don't place (none in the bundled atlas; a unit test checks).
    static func region(of structure: BrainStructure) -> StudyRegion? {
        let name = structure.baseName
        if subcorticalNames.contains(name) { return .subcortical }
        if whiteMatterNames.contains(name) || name.contains("ventricle") { return .ventriclesAndWhiteMatter }

        let path = structure.hierarchyPath
        if path.contains("cerebellum") { return .cerebellum }
        if path.contains("midbrain") || path.contains("rhombencephalon") { return .brainstem }
        if path.contains("diencephalon") { return .diencephalon }
        if path.contains(where: { $0.hasPrefix("subcortex of") }) { return .subcortical }
        if path.contains(where: { $0.hasSuffix(" lobe") || $0.hasSuffix("insula") }) { return .cortex }
        return nil
    }

    /// Placed by name: the atlas files the hippocampus and amygdala under the limbic lobe and
    /// the claustrum under a hemisphere (left: the temporal lobe).
    private static let subcorticalNames: Set<String> = ["amygdala", "hippocampus", "claustrum"]

    /// Tracts, commissures and the optic pathway, wherever the atlas files them (the fornix and
    /// cerebral white matter sit in the hemispheres' subcortex, the optic tract and
    /// mammillothalamic tract in the diencephalon). Ventricles match by name.
    private static let whiteMatterNames: Set<String> = [
        "cerebral white matter", "fornix", "corpus callosum", "anterior commissure",
        "septum pellucidum", "cerebral aqueduct", "optic nerve", "optic chiasm", "optic tract",
        "mammillothalamic tract",
    ]
}

// MARK: - Study Scope

/// What a study session draws from: one region, or (quizzes only) every card due for
/// review. Persisted as a string (`storageKey`), shared by Learn and both quizzes:
///
///     @AppStorage(StudyScope.storageKey) private var scope: StudyScope = .region(.all)
nonisolated enum StudyScope: Hashable, Sendable, Identifiable, RawRepresentable {
    case region(StudyRegion)
    /// Cards whose review date has passed, across all regions (`ProgressStore.isDue`).
    case due

    /// UserDefaults key of the shared selection.
    static let storageKey = "studyRegion"

    /// The due scope first, then every region.
    static var quizScopes: [StudyScope] { [StudyScope.due] + StudyRegion.allCases.map { StudyScope.region($0) } }

    init?(rawValue: String) {
        if rawValue == "due" {
            self = .due
        } else if let region = StudyRegion(rawValue: rawValue) {
            self = .region(region)
        } else {
            return nil
        }
    }

    var rawValue: String {
        switch self {
        case .region(let region): return region.rawValue
        case .due: return "due"
        }
    }

    var id: String { rawValue }

    /// The region, or nil for `.due`.
    var region: StudyRegion? {
        if case .region(let region) = self { return region }
        return nil
    }

    var title: String { region?.title ?? "Due now" }
    var symbol: String { region?.symbol ?? "clock.arrow.circlepath" }
    var detail: String { region?.detail ?? "Structures whose review date has come" }

    /// The baseNames of `structures` in this scope, sorted and without duplicates. `.due`
    /// keeps those due at `now`, and may be empty.
    @MainActor
    func baseNames(of structures: some Sequence<BrainStructure>, store: ProgressStore, now: Date = .now) -> [String] {
        switch self {
        case .region(let region):
            return Set(structures.filter { region.contains($0) }.map(\.baseName)).sorted()
        case .due:
            return Set(structures.map(\.baseName)).filter { store.isDue($0, now: now) }.sorted()
        }
    }

    /// `baseNames(of:store:now:)` with the shared store, now.
    @MainActor
    func baseNames(of structures: some Sequence<BrainStructure>) -> [String] {
        baseNames(of: structures, store: ProgressStore.shared, now: .now)
    }
}
