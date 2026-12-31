import Foundation

/// Pure deduplication and paging coordinator for artwork search results with an optional popular preview strip.
struct SearchResultDeduplicator: Sendable {
    static let defaultMaxPreviewCount = 12
    static let defaultMaxAutoAdvancePages = 5

    struct Snapshot: Equatable, Sendable {
        static let empty = Snapshot(popularPreview: [], results: [], nextURL: nil)

        let popularPreview: [Artwork]
        let results: [Artwork]
        let nextURL: URL?

        var hasPopularPreview: Bool { !popularPreview.isEmpty }
        var isCompletelyEmpty: Bool { popularPreview.isEmpty && results.isEmpty && nextURL == nil }
        var allResultsInPreview: Bool { !popularPreview.isEmpty && results.isEmpty && nextURL == nil }
        var canLoadMore: Bool { nextURL != nil }
    }

    struct InitialLoadOutcome: Equatable, Sendable {
        let snapshot: Snapshot
        let pagingErrorMessage: String?
    }

    let maxPreviewCount: Int

    init(maxPreviewCount: Int = Self.defaultMaxPreviewCount) {
        self.maxPreviewCount = max(0, maxPreviewCount)
    }

    /// Combines an optional popular preview strip and the first search page without repeating artwork IDs.
    /// - Preserves original ordering in both `popularPreview` and `results`.
    /// - Caps `popularPreview` to `maxPreviewCount` before deduplicating `results` so truncated preview
    ///   items can still appear in `results` instead of disappearing.
    func makeInitialSnapshot(
        rawPreview: [Artwork],
        firstPage: FeedPage,
        showPopularPreview: Bool,
        matchesFilter: (Artwork) -> Bool = { _ in true }
    ) -> Snapshot {
        let preview: [Artwork]
        if showPopularPreview {
            preview = Array(deduplicated(rawPreview, matchesFilter: matchesFilter).prefix(maxPreviewCount))
        } else {
            preview = []
        }

        var seenIDs = Set(preview.map(\.id))
        let body = firstPage.works.filter { work in
            matchesFilter(work) && seenIDs.insert(work.id).inserted
        }

        return Snapshot(
            popularPreview: preview,
            results: body,
            nextURL: firstPage.nextURL
        )
    }

    /// Appends a subsequent search page while preventing duplicates against both
    /// `popularPreview` and already-loaded `results`, preserving page order.
    func appendingPage(
        _ page: FeedPage,
        to snapshot: Snapshot,
        matchesFilter: (Artwork) -> Bool = { _ in true }
    ) -> (snapshot: Snapshot, addedCount: Int) {
        var seenIDs = Set(snapshot.popularPreview.map(\.id))
        for work in snapshot.results {
            seenIDs.insert(work.id)
        }

        let additions = page.works.filter { work in
            matchesFilter(work) && seenIDs.insert(work.id).inserted
        }

        let updated = Snapshot(
            popularPreview: snapshot.popularPreview,
            results: snapshot.results + additions,
            nextURL: page.nextURL
        )
        return (updated, additions.count)
    }

    /// Resolves the initial search snapshot and automatically fetches follow-up pages if the first
    /// page becomes empty after deduplication/filtering while `nextURL` is still available.
    func resolveInitialSnapshot(
        rawPreview: [Artwork],
        firstPage: FeedPage,
        showPopularPreview: Bool,
        maxAutoAdvancePages: Int = Self.defaultMaxAutoAdvancePages,
        isolation: isolated (any Actor)? = #isolation,
        matchesFilter: (Artwork) -> Bool = { _ in true },
        fetchNextPage: (URL) async throws -> FeedPage
    ) async throws -> InitialLoadOutcome {
        var current = makeInitialSnapshot(
            rawPreview: rawPreview,
            firstPage: firstPage,
            showPopularPreview: showPopularPreview,
            matchesFilter: matchesFilter
        )

        var extraFetched = 0
        let limit = max(0, maxAutoAdvancePages)
        while current.results.isEmpty, let url = current.nextURL, extraFetched < limit {
            try Task.checkCancellation()
            do {
                let page = try await fetchNextPage(url)
                let (updated, _) = appendingPage(page, to: current, matchesFilter: matchesFilter)
                if updated.nextURL == url {
                    current = Snapshot(
                        popularPreview: updated.popularPreview,
                        results: updated.results,
                        nextURL: nil
                    )
                    break
                }
                current = updated
                extraFetched += 1
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if current.hasPopularPreview {
                    return InitialLoadOutcome(
                        snapshot: current,
                        pagingErrorMessage: error.localizedDescription
                    )
                }
                throw error
            }
        }

        return InitialLoadOutcome(snapshot: current, pagingErrorMessage: nil)
    }

    /// Loads subsequent pages until at least one new deduplicated artwork is appended,
    /// `nextURL` is exhausted, or `maxExtraPages` is reached.
    func loadNextNonEmptyPage(
        from snapshot: Snapshot,
        maxExtraPages: Int = Self.defaultMaxAutoAdvancePages,
        isolation: isolated (any Actor)? = #isolation,
        matchesFilter: (Artwork) -> Bool = { _ in true },
        fetchNextPage: (URL) async throws -> FeedPage
    ) async throws -> (snapshot: Snapshot, addedCount: Int) {
        var current = snapshot
        var totalAdded = 0
        var pagesFetched = 0
        let limit = max(1, maxExtraPages)

        while totalAdded == 0, let url = current.nextURL, pagesFetched < limit {
            try Task.checkCancellation()
            let page = try await fetchNextPage(url)
            let (updated, added) = appendingPage(page, to: current, matchesFilter: matchesFilter)
            totalAdded += added
            pagesFetched += 1
            if updated.nextURL == url {
                current = Snapshot(
                    popularPreview: updated.popularPreview,
                    results: updated.results,
                    nextURL: nil
                )
                break
            }
            current = updated
        }

        return (current, totalAdded)
    }

    private func deduplicated(_ works: [Artwork], matchesFilter: (Artwork) -> Bool) -> [Artwork] {
        var seen: Set<Int> = []
        return works.filter { work in
            matchesFilter(work) && seen.insert(work.id).inserted
        }
    }
}
