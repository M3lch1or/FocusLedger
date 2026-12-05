import Foundation

public struct SyncMergeResult: Equatable, Sendable {
    public let mergedPayload: SyncDataPayload
    public let mergedMetadata: SyncMetadata
    public let shouldApplyToLocal: Bool
    public let shouldUploadRemote: Bool

    public init(
        mergedPayload: SyncDataPayload,
        mergedMetadata: SyncMetadata,
        shouldApplyToLocal: Bool,
        shouldUploadRemote: Bool
    ) {
        self.mergedPayload = mergedPayload
        self.mergedMetadata = mergedMetadata
        self.shouldApplyToLocal = shouldApplyToLocal
        self.shouldUploadRemote = shouldUploadRemote
    }
}

public enum SyncMergeEngine {
    public static let tombstoneRetentionSeconds: TimeInterval = 90 * 24 * 60 * 60

    /// Updates `state.metadata` and `state.lastKnownPayload` by comparing `currentPayload`
    /// against `state.lastKnownPayload` (or initializing metadata on first observation).
    public static func reconcileLocalChanges(
        currentPayload: SyncDataPayload,
        into state: inout SyncLocalState,
        now: Date = Date()
    ) {
        guard let baseline = state.lastKnownPayload else {
            initializeMetadata(for: currentPayload, into: &state.metadata, now: now)
            state.lastKnownPayload = currentPayload
            return
        }

        reconcileAreas(
            current: currentPayload.areas,
            baseline: baseline.areas,
            metadata: &state.metadata,
            now: now
        )
        reconcileSessions(
            current: currentPayload.sessions,
            baseline: baseline.sessions,
            metadata: &state.metadata,
            now: now
        )
        reconcileColorGroups(
            current: currentPayload.colorGroups,
            baseline: baseline.colorGroups,
            metadata: &state.metadata,
            now: now
        )
        reconcileSettings(
            current: currentPayload.settings,
            baseline: baseline.settings,
            timestamps: &state.metadata.settingsUpdatedAt,
            now: now
        )

        state.lastKnownPayload = currentPayload
    }

    /// Merges local payload + metadata with an optional remote `SyncEnvelope`.
    /// Call `reconcileLocalChanges` before calling `merge`.
    public static func merge(
        localPayload: SyncDataPayload,
        localMetadata: SyncMetadata,
        remoteEnvelope: SyncEnvelope?,
        now: Date = Date()
    ) -> SyncMergeResult {
        guard let remoteEnvelope else {
            var pruned = localMetadata
            pruneOldTombstones(in: &pruned, cutoff: now.addingTimeInterval(-tombstoneRetentionSeconds))
            return SyncMergeResult(
                mergedPayload: localPayload,
                mergedMetadata: pruned,
                shouldApplyToLocal: false,
                shouldUploadRemote: true
            )
        }

        let remotePayload = remoteEnvelope.payload
        let remoteMetadata = remoteEnvelope.metadata

        var mergedMetadata = SyncMetadata()

        let mergedAreas = mergeAreas(
            local: localPayload.areas,
            localMeta: localMetadata,
            remote: remotePayload.areas,
            remoteMeta: remoteMetadata,
            outMeta: &mergedMetadata
        )

        let mergedSessions = mergeSessions(
            local: localPayload.sessions,
            localMeta: localMetadata,
            remote: remotePayload.sessions,
            remoteMeta: remoteMetadata,
            outMeta: &mergedMetadata
        )

        let mergedColorGroups = mergeColorGroups(
            local: localPayload.colorGroups,
            localMeta: localMetadata,
            remote: remotePayload.colorGroups,
            remoteMeta: remoteMetadata,
            outMeta: &mergedMetadata
        )

        var mergedSettingsTimestamps = SyncSettingsTimestamps()
        let mergedSettings = mergeSettings(
            local: localPayload.settings,
            localTimestamps: localMetadata.settingsUpdatedAt,
            remote: remotePayload.settings,
            remoteTimestamps: remoteMetadata.settingsUpdatedAt,
            outTimestamps: &mergedSettingsTimestamps
        )
        mergedMetadata.settingsUpdatedAt = mergedSettingsTimestamps

        pruneOldTombstones(
            in: &mergedMetadata,
            cutoff: now.addingTimeInterval(-tombstoneRetentionSeconds)
        )

        let mergedPayload = SyncDataPayload(
            areas: mergedAreas,
            sessions: mergedSessions,
            colorGroups: mergedColorGroups,
            settings: mergedSettings
        )

        let shouldApplyToLocal = mergedPayload != localPayload
        let shouldUploadRemote = mergedPayload != remotePayload || mergedMetadata != remoteMetadata

        return SyncMergeResult(
            mergedPayload: mergedPayload,
            mergedMetadata: mergedMetadata,
            shouldApplyToLocal: shouldApplyToLocal,
            shouldUploadRemote: shouldUploadRemote
        )
    }

    // MARK: - First-Run Baseline Initialization

    private static func initializeMetadata(
        for payload: SyncDataPayload,
        into metadata: inout SyncMetadata,
        now: Date
    ) {
        let defaultCardsByID = Dictionary(uniqueKeysWithValues: ColorGroupCard.defaults.map { ($0.id, $0) })
        let hasUserData = !payload.areas.isEmpty
            || !payload.sessions.isEmpty
            || payload.colorGroups != ColorGroupCard.defaults

        for area in payload.areas {
            metadata.areaUpdatedAt[area.id] = area.createdAt
            for project in area.projects {
                metadata.projectUpdatedAt[project.id] = project.createdAt
            }
        }

        for session in payload.sessions {
            metadata.sessionUpdatedAt[session.id] = session.endedAt
        }

        for card in payload.colorGroups {
            if let starter = defaultCardsByID[card.id], starter == card {
                // Keep untouched default starter cards at nil (distantPast) so edits/deletions
                // from another synced device win over fresh defaults on a brand-new Mac.
                continue
            }
            metadata.colorGroupUpdatedAt[card.id] = now
        }

        if hasUserData {
            let presentIDs = Set(payload.colorGroups.map(\.id))
            for starter in ColorGroupCard.defaults where !presentIDs.contains(starter.id) {
                metadata.deletedColorGroups[starter.id] = now
            }
        }

        let defaults = SyncSettingsSnapshot.defaults
        let current = payload.settings
        if current.selectedAreaID != defaults.selectedAreaID { metadata.settingsUpdatedAt.selectedAreaID = now }
        if current.selectedProjectID != defaults.selectedProjectID { metadata.settingsUpdatedAt.selectedProjectID = now }
        if current.focusMinutes != defaults.focusMinutes { metadata.settingsUpdatedAt.focusMinutes = now }
        if current.restMinutes != defaults.restMinutes { metadata.settingsUpdatedAt.restMinutes = now }
        if current.dayStartHour != defaults.dayStartHour { metadata.settingsUpdatedAt.dayStartHour = now }
        if current.focusMinutePresets != defaults.focusMinutePresets { metadata.settingsUpdatedAt.focusMinutePresets = now }
        if current.restMinutePresets != defaults.restMinutePresets { metadata.settingsUpdatedAt.restMinutePresets = now }
        if current.extraFocusMinutePresets != defaults.extraFocusMinutePresets { metadata.settingsUpdatedAt.extraFocusMinutePresets = now }
        if current.themeRawValue != defaults.themeRawValue { metadata.settingsUpdatedAt.themeRawValue = now }
        if current.areasChartGranularity != defaults.areasChartGranularity { metadata.settingsUpdatedAt.areasChartGranularity = now }
        if current.statisticsChartGranularity != defaults.statisticsChartGranularity { metadata.settingsUpdatedAt.statisticsChartGranularity = now }
    }

    // MARK: - Local Diff Reconciliation

    private static func reconcileAreas(
        current: [FocusArea],
        baseline: [FocusArea],
        metadata: inout SyncMetadata,
        now: Date
    ) {
        let baseAreasByID = Dictionary(uniqueKeysWithValues: baseline.map { ($0.id, $0) })
        let currentAreaIDs = Set(current.map(\.id))

        let baseProjectsByID = Dictionary(
            uniqueKeysWithValues: baseline.flatMap(\.projects).map { ($0.id, $0) }
        )
        let currentProjectsByID = Dictionary(
            uniqueKeysWithValues: current.flatMap(\.projects).map { ($0.id, $0) }
        )

        for area in current {
            if let old = baseAreasByID[area.id] {
                if old.name != area.name || old.colorHex != area.colorHex || old.createdAt != area.createdAt {
                    metadata.areaUpdatedAt[area.id] = now
                    metadata.deletedAreas.removeValue(forKey: area.id)
                } else if metadata.areaUpdatedAt[area.id] == nil {
                    metadata.areaUpdatedAt[area.id] = area.createdAt
                }
            } else {
                metadata.areaUpdatedAt[area.id] = now
                metadata.deletedAreas.removeValue(forKey: area.id)
            }
        }

        for oldArea in baseline where !currentAreaIDs.contains(oldArea.id) {
            metadata.deletedAreas[oldArea.id] = now
            metadata.areaUpdatedAt.removeValue(forKey: oldArea.id)
        }

        for (id, project) in currentProjectsByID {
            if let oldProject = baseProjectsByID[id] {
                if oldProject != project {
                    metadata.projectUpdatedAt[id] = now
                    metadata.deletedProjects.removeValue(forKey: id)
                } else if metadata.projectUpdatedAt[id] == nil {
                    metadata.projectUpdatedAt[id] = project.createdAt
                }
            } else {
                metadata.projectUpdatedAt[id] = now
                metadata.deletedProjects.removeValue(forKey: id)
            }
        }

        for id in baseProjectsByID.keys where currentProjectsByID[id] == nil {
            metadata.deletedProjects[id] = now
            metadata.projectUpdatedAt.removeValue(forKey: id)
        }
    }

    private static func reconcileSessions(
        current: [FocusSession],
        baseline: [FocusSession],
        metadata: inout SyncMetadata,
        now: Date
    ) {
        let baseByID = Dictionary(uniqueKeysWithValues: baseline.map { ($0.id, $0) })
        let currentIDs = Set(current.map(\.id))

        for session in current {
            if let old = baseByID[session.id] {
                if old != session {
                    metadata.sessionUpdatedAt[session.id] = now
                    metadata.deletedSessions.removeValue(forKey: session.id)
                } else if metadata.sessionUpdatedAt[session.id] == nil {
                    metadata.sessionUpdatedAt[session.id] = session.endedAt
                }
            } else {
                metadata.sessionUpdatedAt[session.id] = now
                metadata.deletedSessions.removeValue(forKey: session.id)
            }
        }

        for old in baseline where !currentIDs.contains(old.id) {
            metadata.deletedSessions[old.id] = now
            metadata.sessionUpdatedAt.removeValue(forKey: old.id)
        }
    }

    private static func reconcileColorGroups(
        current: [ColorGroupCard],
        baseline: [ColorGroupCard],
        metadata: inout SyncMetadata,
        now: Date
    ) {
        let baseByID = Dictionary(uniqueKeysWithValues: baseline.map { ($0.id, $0) })
        let currentIDs = Set(current.map(\.id))

        for card in current {
            if let old = baseByID[card.id] {
                if old != card {
                    metadata.colorGroupUpdatedAt[card.id] = now
                    metadata.deletedColorGroups.removeValue(forKey: card.id)
                }
            } else {
                metadata.colorGroupUpdatedAt[card.id] = now
                metadata.deletedColorGroups.removeValue(forKey: card.id)
            }
        }

        for old in baseline where !currentIDs.contains(old.id) {
            metadata.deletedColorGroups[old.id] = now
            metadata.colorGroupUpdatedAt.removeValue(forKey: old.id)
        }
    }

    private static func reconcileSettings(
        current: SyncSettingsSnapshot,
        baseline: SyncSettingsSnapshot,
        timestamps: inout SyncSettingsTimestamps,
        now: Date
    ) {
        if current.selectedAreaID != baseline.selectedAreaID { timestamps.selectedAreaID = now }
        if current.selectedProjectID != baseline.selectedProjectID { timestamps.selectedProjectID = now }
        if current.focusMinutes != baseline.focusMinutes { timestamps.focusMinutes = now }
        if current.restMinutes != baseline.restMinutes { timestamps.restMinutes = now }
        if current.dayStartHour != baseline.dayStartHour { timestamps.dayStartHour = now }
        if current.focusMinutePresets != baseline.focusMinutePresets { timestamps.focusMinutePresets = now }
        if current.restMinutePresets != baseline.restMinutePresets { timestamps.restMinutePresets = now }
        if current.extraFocusMinutePresets != baseline.extraFocusMinutePresets { timestamps.extraFocusMinutePresets = now }
        if current.themeRawValue != baseline.themeRawValue { timestamps.themeRawValue = now }
        if current.areasChartGranularity != baseline.areasChartGranularity { timestamps.areasChartGranularity = now }
        if current.statisticsChartGranularity != baseline.statisticsChartGranularity { timestamps.statisticsChartGranularity = now }
    }

    // MARK: - Bidirectional Merge Helpers

    private static func mergeAreas(
        local: [FocusArea],
        localMeta: SyncMetadata,
        remote: [FocusArea],
        remoteMeta: SyncMetadata,
        outMeta: inout SyncMetadata
    ) -> [FocusArea] {
        let localByID = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
        let remoteByID = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        let allAreaIDs = Set(localByID.keys)
            .union(remoteByID.keys)
            .union(localMeta.deletedAreas.keys)
            .union(remoteMeta.deletedAreas.keys)

        var mergedAreas: [FocusArea] = []
        var mergedDeletedProjects = mergeTombstones(localMeta.deletedProjects, remoteMeta.deletedProjects)

        for areaID in allAreaIDs {
            let localArea = localByID[areaID]
            let remoteArea = remoteByID[areaID]
            let localUpdated = localArea.map { localMeta.areaUpdatedAt[areaID] ?? $0.createdAt }
            let remoteUpdated = remoteArea.map { remoteMeta.areaUpdatedAt[areaID] ?? $0.createdAt }
            let deletedAt = maxDate(localMeta.deletedAreas[areaID], remoteMeta.deletedAreas[areaID])

            // Also consider project modifications within the area so editing a project
            // keeps the area alive if an older deletion occurred elsewhere.
            let latestProjectActivity = maxDate(
                localArea?.projects.compactMap { localMeta.projectUpdatedAt[$0.id] ?? $0.createdAt }.max(),
                remoteArea?.projects.compactMap { remoteMeta.projectUpdatedAt[$0.id] ?? $0.createdAt }.max()
            )
            let areaEffectiveUpdated = maxDate(maxDate(localUpdated, remoteUpdated), latestProjectActivity)

            if let deletedAt, areaEffectiveUpdated == nil || deletedAt >= areaEffectiveUpdated! {
                outMeta.deletedAreas[areaID] = deletedAt
                continue
            }

            let chosenHeader: FocusArea
            let chosenAreaTimestamp: Date
            switch (localArea, remoteArea) {
            case let (l?, r?):
                let lTime = localUpdated ?? l.createdAt
                let rTime = remoteUpdated ?? r.createdAt
                if rTime > lTime {
                    chosenHeader = r
                    chosenAreaTimestamp = rTime
                } else {
                    chosenHeader = l
                    chosenAreaTimestamp = lTime
                }
            case let (l?, nil):
                chosenHeader = l
                chosenAreaTimestamp = localUpdated ?? l.createdAt
            case let (nil, r?):
                chosenHeader = r
                chosenAreaTimestamp = remoteUpdated ?? r.createdAt
            case (nil, nil):
                continue
            }

            let mergedProjects = mergeProjects(
                local: localArea?.projects ?? [],
                localMeta: localMeta,
                remote: remoteArea?.projects ?? [],
                remoteMeta: remoteMeta,
                mergedDeletedProjects: &mergedDeletedProjects,
                outMeta: &outMeta
            )

            var resultArea = chosenHeader
            resultArea.projects = mergedProjects
            mergedAreas.append(resultArea)
            outMeta.areaUpdatedAt[areaID] = chosenAreaTimestamp
        }

        outMeta.deletedProjects = mergedDeletedProjects

        let localOrder = Dictionary(uniqueKeysWithValues: local.enumerated().map { ($1.id, $0) })
        let remoteOrder = Dictionary(uniqueKeysWithValues: remote.enumerated().map { ($1.id, $0) })
        mergedAreas.sort { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            let lRank = localOrder[lhs.id] ?? remoteOrder[lhs.id] ?? Int.max
            let rRank = localOrder[rhs.id] ?? remoteOrder[rhs.id] ?? Int.max
            if lRank != rRank { return lRank < rRank }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        return mergedAreas
    }

    private static func mergeProjects(
        local: [FocusProject],
        localMeta: SyncMetadata,
        remote: [FocusProject],
        remoteMeta: SyncMetadata,
        mergedDeletedProjects: inout [UUID: Date],
        outMeta: inout SyncMetadata
    ) -> [FocusProject] {
        let localByID = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
        let remoteByID = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        let allIDs = Set(localByID.keys).union(remoteByID.keys)

        var merged: [FocusProject] = []
        for id in allIDs {
            let l = localByID[id]
            let r = remoteByID[id]
            let lTime = l.map { localMeta.projectUpdatedAt[id] ?? $0.createdAt }
            let rTime = r.map { remoteMeta.projectUpdatedAt[id] ?? $0.createdAt }
            let deletedAt = mergedDeletedProjects[id]
            let latestUpdate = maxDate(lTime, rTime)

            if let deletedAt, latestUpdate == nil || deletedAt >= latestUpdate! {
                continue
            }
            if deletedAt != nil {
                mergedDeletedProjects.removeValue(forKey: id)
            }

            switch (l, r) {
            case let (l?, r?):
                let lt = lTime ?? l.createdAt
                let rt = rTime ?? r.createdAt
                if rt > lt {
                    merged.append(r)
                    outMeta.projectUpdatedAt[id] = rt
                } else {
                    merged.append(l)
                    outMeta.projectUpdatedAt[id] = lt
                }
            case let (l?, nil):
                merged.append(l)
                outMeta.projectUpdatedAt[id] = lTime ?? l.createdAt
            case let (nil, r?):
                merged.append(r)
                outMeta.projectUpdatedAt[id] = rTime ?? r.createdAt
            case (nil, nil):
                break
            }
        }

        let localOrder = Dictionary(uniqueKeysWithValues: local.enumerated().map { ($1.id, $0) })
        let remoteOrder = Dictionary(uniqueKeysWithValues: remote.enumerated().map { ($1.id, $0) })
        merged.sort { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            let lRank = localOrder[lhs.id] ?? remoteOrder[lhs.id] ?? Int.max
            let rRank = localOrder[rhs.id] ?? remoteOrder[rhs.id] ?? Int.max
            if lRank != rRank { return lRank < rRank }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        return merged
    }

    private static func mergeSessions(
        local: [FocusSession],
        localMeta: SyncMetadata,
        remote: [FocusSession],
        remoteMeta: SyncMetadata,
        outMeta: inout SyncMetadata
    ) -> [FocusSession] {
        let localByID = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
        let remoteByID = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        let allIDs = Set(localByID.keys)
            .union(remoteByID.keys)
            .union(localMeta.deletedSessions.keys)
            .union(remoteMeta.deletedSessions.keys)

        var merged: [FocusSession] = []
        for id in allIDs {
            let l = localByID[id]
            let r = remoteByID[id]
            let lTime = l.map { localMeta.sessionUpdatedAt[id] ?? $0.endedAt }
            let rTime = r.map { remoteMeta.sessionUpdatedAt[id] ?? $0.endedAt }
            let deletedAt = maxDate(localMeta.deletedSessions[id], remoteMeta.deletedSessions[id])
            let latestUpdate = maxDate(lTime, rTime)

            if let deletedAt, latestUpdate == nil || deletedAt >= latestUpdate! {
                outMeta.deletedSessions[id] = deletedAt
                continue
            }

            switch (l, r) {
            case let (l?, r?):
                let lt = lTime ?? l.endedAt
                let rt = rTime ?? r.endedAt
                if rt > lt {
                    merged.append(r)
                    outMeta.sessionUpdatedAt[id] = rt
                } else {
                    merged.append(l)
                    outMeta.sessionUpdatedAt[id] = lt
                }
            case let (l?, nil):
                merged.append(l)
                outMeta.sessionUpdatedAt[id] = lTime ?? l.endedAt
            case let (nil, r?):
                merged.append(r)
                outMeta.sessionUpdatedAt[id] = rTime ?? r.endedAt
            case (nil, nil):
                break
            }
        }

        merged.sort { lhs, rhs in
            if lhs.startedAt != rhs.startedAt { return lhs.startedAt < rhs.startedAt }
            if lhs.endedAt != rhs.endedAt { return lhs.endedAt < rhs.endedAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        return merged
    }

    private static func mergeColorGroups(
        local: [ColorGroupCard],
        localMeta: SyncMetadata,
        remote: [ColorGroupCard],
        remoteMeta: SyncMetadata,
        outMeta: inout SyncMetadata
    ) -> [ColorGroupCard] {
        let localByID = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
        let remoteByID = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        let allIDs = Set(localByID.keys)
            .union(remoteByID.keys)
            .union(localMeta.deletedColorGroups.keys)
            .union(remoteMeta.deletedColorGroups.keys)

        var merged: [ColorGroupCard] = []
        for id in allIDs {
            let l = localByID[id]
            let r = remoteByID[id]
            let lTime = l != nil ? (localMeta.colorGroupUpdatedAt[id] ?? .distantPast) : nil
            let rTime = r != nil ? (remoteMeta.colorGroupUpdatedAt[id] ?? .distantPast) : nil
            let deletedAt = maxDate(localMeta.deletedColorGroups[id], remoteMeta.deletedColorGroups[id])
            let latestUpdate = maxDate(lTime, rTime)

            if let deletedAt, latestUpdate == nil || deletedAt >= latestUpdate! {
                outMeta.deletedColorGroups[id] = deletedAt
                continue
            }

            switch (l, r) {
            case let (l?, r?):
                let lt = lTime ?? .distantPast
                let rt = rTime ?? .distantPast
                if rt > lt {
                    merged.append(r)
                    if rt > .distantPast { outMeta.colorGroupUpdatedAt[id] = rt }
                } else {
                    merged.append(l)
                    if lt > .distantPast { outMeta.colorGroupUpdatedAt[id] = lt }
                }
            case let (l?, nil):
                merged.append(l)
                if let lTime, lTime > .distantPast { outMeta.colorGroupUpdatedAt[id] = lTime }
            case let (nil, r?):
                merged.append(r)
                if let rTime, rTime > .distantPast { outMeta.colorGroupUpdatedAt[id] = rTime }
            case (nil, nil):
                break
            }
        }

        let localOrder = Dictionary(uniqueKeysWithValues: local.enumerated().map { ($1.id, $0) })
        let remoteOrder = Dictionary(uniqueKeysWithValues: remote.enumerated().map { ($1.id, $0) })
        merged.sort { lhs, rhs in
            let lRank = localOrder[lhs.id] ?? Int.max
            let rRank = localOrder[rhs.id] ?? Int.max
            if lRank != rRank { return lRank < rRank }
            let rlRank = remoteOrder[lhs.id] ?? Int.max
            let rrRank = remoteOrder[rhs.id] ?? Int.max
            if rlRank != rrRank { return rlRank < rrRank }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        return merged
    }

    private static func mergeSettings(
        local: SyncSettingsSnapshot,
        localTimestamps: SyncSettingsTimestamps,
        remote: SyncSettingsSnapshot,
        remoteTimestamps: SyncSettingsTimestamps,
        outTimestamps: inout SyncSettingsTimestamps
    ) -> SyncSettingsSnapshot {
        let selectedArea = pickSetting(local.selectedAreaID, localTimestamps.selectedAreaID, remote.selectedAreaID, remoteTimestamps.selectedAreaID)
        outTimestamps.selectedAreaID = selectedArea.timestamp

        let selectedProject = pickSetting(local.selectedProjectID, localTimestamps.selectedProjectID, remote.selectedProjectID, remoteTimestamps.selectedProjectID)
        outTimestamps.selectedProjectID = selectedProject.timestamp

        let focusMinutes = pickSetting(local.focusMinutes, localTimestamps.focusMinutes, remote.focusMinutes, remoteTimestamps.focusMinutes)
        outTimestamps.focusMinutes = focusMinutes.timestamp

        let restMinutes = pickSetting(local.restMinutes, localTimestamps.restMinutes, remote.restMinutes, remoteTimestamps.restMinutes)
        outTimestamps.restMinutes = restMinutes.timestamp

        let dayStartHour = pickSetting(local.dayStartHour, localTimestamps.dayStartHour, remote.dayStartHour, remoteTimestamps.dayStartHour)
        outTimestamps.dayStartHour = dayStartHour.timestamp

        let focusPresets = pickSetting(local.focusMinutePresets, localTimestamps.focusMinutePresets, remote.focusMinutePresets, remoteTimestamps.focusMinutePresets)
        outTimestamps.focusMinutePresets = focusPresets.timestamp

        let restPresets = pickSetting(local.restMinutePresets, localTimestamps.restMinutePresets, remote.restMinutePresets, remoteTimestamps.restMinutePresets)
        outTimestamps.restMinutePresets = restPresets.timestamp

        let extraPresets = pickSetting(local.extraFocusMinutePresets, localTimestamps.extraFocusMinutePresets, remote.extraFocusMinutePresets, remoteTimestamps.extraFocusMinutePresets)
        outTimestamps.extraFocusMinutePresets = extraPresets.timestamp

        let theme = pickSetting(local.themeRawValue, localTimestamps.themeRawValue, remote.themeRawValue, remoteTimestamps.themeRawValue)
        outTimestamps.themeRawValue = theme.timestamp

        let areasGranularity = pickSetting(local.areasChartGranularity, localTimestamps.areasChartGranularity, remote.areasChartGranularity, remoteTimestamps.areasChartGranularity)
        outTimestamps.areasChartGranularity = areasGranularity.timestamp

        let statsGranularity = pickSetting(local.statisticsChartGranularity, localTimestamps.statisticsChartGranularity, remote.statisticsChartGranularity, remoteTimestamps.statisticsChartGranularity)
        outTimestamps.statisticsChartGranularity = statsGranularity.timestamp

        return SyncSettingsSnapshot(
            selectedAreaID: selectedArea.value,
            selectedProjectID: selectedProject.value,
            focusMinutes: focusMinutes.value,
            restMinutes: restMinutes.value,
            dayStartHour: dayStartHour.value,
            focusMinutePresets: focusPresets.value,
            restMinutePresets: restPresets.value,
            extraFocusMinutePresets: extraPresets.value,
            themeRawValue: theme.value,
            areasChartGranularity: areasGranularity.value,
            statisticsChartGranularity: statsGranularity.value
        )
    }

    private static func pickSetting<T>(
        _ localValue: T,
        _ localTimestamp: Date?,
        _ remoteValue: T,
        _ remoteTimestamp: Date?
    ) -> (value: T, timestamp: Date?) {
        switch (localTimestamp, remoteTimestamp) {
        case let (l?, r?):
            return r > l ? (remoteValue, r) : (localValue, l)
        case let (l?, nil):
            return (localValue, l)
        case let (nil, r?):
            return (remoteValue, r)
        case (nil, nil):
            return (localValue, nil)
        }
    }

    private static func mergeTombstones(_ lhs: [UUID: Date], _ rhs: [UUID: Date]) -> [UUID: Date] {
        var result = lhs
        for (id, date) in rhs {
            if let existing = result[id] {
                if date > existing { result[id] = date }
            } else {
                result[id] = date
            }
        }
        return result
    }

    private static func maxDate(_ lhs: Date?, _ rhs: Date?) -> Date? {
        switch (lhs, rhs) {
        case let (l?, r?): return max(l, r)
        case let (l?, nil): return l
        case let (nil, r?): return r
        case (nil, nil): return nil
        }
    }

    private static func pruneOldTombstones(in metadata: inout SyncMetadata, cutoff: Date) {
        metadata.deletedAreas = metadata.deletedAreas.filter { $0.value >= cutoff }
        metadata.deletedProjects = metadata.deletedProjects.filter { $0.value >= cutoff }
        metadata.deletedSessions = metadata.deletedSessions.filter { $0.value >= cutoff }
        metadata.deletedColorGroups = metadata.deletedColorGroups.filter { $0.value >= cutoff }
    }
}
