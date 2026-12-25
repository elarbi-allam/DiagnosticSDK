import XCTest
@testable import DiagnosticSDK

final class ReplayMatchEngineTests: XCTestCase {

    private let pathOnlyRules = ReplayMatchingRules(comparedSections: [], ignoredFields: [])
    private let queryRules = ReplayMatchingRules(comparedSections: [.query], ignoredFields: [])
    private let sequentialPathOnlyRules = ReplayMatchingRules(comparedSections: [], ignoredFields: [], servesMatchesInSequence: true)

    func testPathOnlyRulesServeRecordingWhateverTheQuery() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed?page=1&ts=100")

        let match = findMatch(for: liveRequest("https://api.example.com/feed?page=9"), recordings: [recorded], rules: pathOnlyRules)

        XCTAssertEqual(match?.id, recorded.id)
    }

    func testDifferentMethodNeverMatches() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed", method: "POST")

        XCTAssertNil(findMatch(for: liveRequest("https://api.example.com/feed"), recordings: [recorded], rules: pathOnlyRules))
    }

    func testDifferingQueryParameterBlocksUntilItIsIgnored() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed?page=1&ts=100")
        let live = liveRequest("https://api.example.com/feed?page=1&ts=200")

        XCTAssertNil(findMatch(for: live, recordings: [recorded], rules: queryRules))

        var rules = queryRules
        rules.ignoredFields.insert(ReplayIgnoredField(section: .query, fieldPattern: "ts", scope: .everywhere))
        XCTAssertEqual(findMatch(for: live, recordings: [recorded], rules: rules)?.id, recorded.id)
    }

    func testEndpointScopedRuleOnlyAppliesToItsEndpoint() {
        let feed = makeRecordedInteraction(url: "https://api.example.com/feed?ts=1")
        let orders = makeRecordedInteraction(url: "https://api.example.com/orders?ts=1")
        var rules = queryRules
        rules.ignoredFields.insert(ReplayIgnoredField(
            section: .query,
            fieldPattern: "ts",
            scope: .endpoint(ReplayEndpoint(method: "GET", path: "/feed"))
        ))

        XCTAssertEqual(findMatch(for: liveRequest("https://api.example.com/feed?ts=2"), recordings: [feed, orders], rules: rules)?.id, feed.id)
        XCTAssertNil(findMatch(for: liveRequest("https://api.example.com/orders?ts=2"), recordings: [feed, orders], rules: rules))
    }

    func testJSONBodyIsComparedFieldByFieldAndIgnoredByPattern() {
        let recorded = makeRecordedInteraction(
            url: "https://api.example.com/cart",
            method: "POST",
            requestBody: #"{"items":[{"id":1,"addedAt":"10:00"},{"id":2,"addedAt":"10:01"}]}"#
        )
        let live = liveRequest(
            "https://api.example.com/cart",
            method: "POST",
            body: #"{"items":[{"addedAt":"11:00","id":1},{"addedAt":"11:05","id":2}]}"#
        )
        var rules = ReplayMatchingRules(comparedSections: [.body], ignoredFields: [])

        let differences = comparisons(for: live, recordings: [recorded], rules: rules).first?.sections
            .first { $0.section == .body }?
            .blockingDifferences
            .map(\.fieldKey)
        XCTAssertEqual(differences, ["items[0].addedAt", "items[1].addedAt"])

        rules.ignoredFields.insert(ReplayIgnoredField(section: .body, fieldPattern: "items[].addedAt", scope: .everywhere))
        XCTAssertEqual(findMatch(for: live, recordings: [recorded], rules: rules)?.id, recorded.id)
    }

    func testHeadersAreComparedCaseInsensitivelyAndDefaultRulesIgnoreAuthorization() {
        let recorded = makeRecordedInteraction(
            url: "https://api.example.com/me",
            requestHeaders: ["Authorization": "Bearer old", "X-Locale": "fr"]
        )
        let rules = ReplayMatchingRules.default

        let sameLocale = liveRequest("https://api.example.com/me", headers: ["authorization": "Bearer new", "x-locale": "fr"])
        let otherLocale = liveRequest("https://api.example.com/me", headers: ["authorization": "Bearer new", "x-locale": "en"])

        XCTAssertEqual(findMatch(for: sameLocale, recordings: [recorded], rules: rules)?.id, recorded.id)
        XCTAssertNil(findMatch(for: otherLocale, recordings: [recorded], rules: rules))
    }

    func testUnobservableRecordedBodyNeverBlocksMatching() {
        let recorded = makeRecordedInteraction(
            url: "https://api.example.com/upload",
            method: "POST",
            requestBodyOmission: .notObservableForTaskType
        )
        let live = liveRequest("https://api.example.com/upload", method: "POST", body: #"{"name":"photo"}"#)
        let rules = ReplayMatchingRules(comparedSections: [.body], ignoredFields: [])

        XCTAssertEqual(findMatch(for: live, recordings: [recorded], rules: rules)?.id, recorded.id)
    }

    func testRepeatedRequestsAlwaysGetTheFirstMatchingRecordingByDefault() {
        let first = makeRecordedInteraction(url: "https://api.example.com/feed", startedAt: Date(timeIntervalSince1970: 1))
        let second = makeRecordedInteraction(url: "https://api.example.com/feed", startedAt: Date(timeIntervalSince1970: 2))
        let live = liveRequest("https://api.example.com/feed")

        XCTAssertEqual(findMatch(for: live, recordings: [second, first], rules: pathOnlyRules, servedCounts: [:])?.id, first.id)
        XCTAssertEqual(findMatch(for: live, recordings: [second, first], rules: pathOnlyRules, servedCounts: [first.id: 3])?.id, first.id)
    }

    func testSequentialServingGivesEachCallTheNextRecordingThenStaysOnTheLast() {
        let first = makeRecordedInteraction(url: "https://api.example.com/feed", startedAt: Date(timeIntervalSince1970: 1))
        let second = makeRecordedInteraction(url: "https://api.example.com/feed", startedAt: Date(timeIntervalSince1970: 2))
        let live = liveRequest("https://api.example.com/feed")

        XCTAssertEqual(findMatch(for: live, recordings: [second, first], rules: sequentialPathOnlyRules, servedCounts: [:])?.id, first.id)
        XCTAssertEqual(findMatch(for: live, recordings: [second, first], rules: sequentialPathOnlyRules, servedCounts: [first.id: 1])?.id, second.id)
        XCTAssertEqual(
            findMatch(for: live, recordings: [second, first], rules: sequentialPathOnlyRules, servedCounts: [first.id: 1, second.id: 1])?.id,
            second.id
        )
    }

    func testDisabledRecordingsAreNeitherServedNorCompared() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed")
        let state = makeState(recordings: [recorded], rules: pathOnlyRules, disabledInteractionIDs: [recorded.id])
        let live = ReplayRequestDescription(liveRequest: liveRequest("https://api.example.com/feed"))!

        XCTAssertNil(ReplayMatchEngine().findMatch(for: live, in: state, servedCountsByInteractionID: [:]))
        XCTAssertTrue(ReplayMatchEngine().comparisons(for: live, in: state).isEmpty)
    }

    func testComparisonsListClosestRecordingFirst() {
        let far = makeRecordedInteraction(url: "https://api.example.com/feed?page=2&sort=new", startedAt: Date(timeIntervalSince1970: 1))
        let close = makeRecordedInteraction(url: "https://api.example.com/feed?page=1&sort=new", startedAt: Date(timeIntervalSince1970: 2))

        let result = comparisons(for: liveRequest("https://api.example.com/feed?page=1&sort=old"), recordings: [far, close], rules: queryRules)

        XCTAssertEqual(result.map(\.recordedInteraction.id), [close.id, far.id])
        XCTAssertEqual(result.map(\.blockingDifferenceCount), [1, 2])
    }

    func testComparisonCountsResolvedDifferencesOnceIgnored() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed?page=2&sort=new")
        var rules = queryRules
        rules.ignoredFields.insert(ReplayIgnoredField(section: .query, fieldPattern: "page", scope: .everywhere))

        let comparison = comparisons(for: liveRequest("https://api.example.com/feed?page=1&sort=old"), recordings: [recorded], rules: rules).first

        XCTAssertEqual(comparison?.comparedDifferenceCount, 2)
        XCTAssertEqual(comparison?.resolvedDifferenceCount, 1)
        XCTAssertEqual(comparison?.blockingDifferences.map(\.fieldKey), ["sort"])
    }

    func testAlmostReplayedRequestsFollowTheDisplayedOrder() {
        let diagnosis = ReplayLiveSessionDiagnosis(
            sourcesByLiveInteractionID: ["first": .missed, "second": .replayed, "third": .missed],
            latestMissedLiveInteractionIDByRecordedID: [:],
            replayedRecordingDatesByLiveInteractionID: [:]
        )

        XCTAssertEqual(diagnosis.liveInteractionIDs(of: .missed, orderedAs: ["third", "second", "first", "unknown"]), ["third", "first"])
    }

    func testDiagnosisClassifiesEveryLiveRequest() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed?ts=1")
        var rules = queryRules
        let state = makeState(recordings: [recorded], rules: rules)
        let replayed = makeRecordedInteraction(url: "https://api.example.com/feed?ts=1")
        let missed = makeRecordedInteraction(url: "https://api.example.com/feed?ts=2")
        let network = makeRecordedInteraction(url: "https://api.example.com/ads")
        let liveRequests = [
            ReplayLiveRequest(interaction: replayed, replayedRecordingID: recorded.id),
            ReplayLiveRequest(interaction: missed, replayedRecordingID: nil),
            ReplayLiveRequest(interaction: network, replayedRecordingID: nil)
        ]
        let diagnoser = ReplayLiveSessionDiagnoser(matchEngine: ReplayMatchEngine())

        let diagnosis = diagnoser.diagnose(liveRequests, in: state)

        XCTAssertEqual(diagnosis.sourcesByLiveInteractionID[replayed.id], .replayed)
        XCTAssertEqual(diagnosis.sourcesByLiveInteractionID[missed.id], .missed)
        XCTAssertEqual(diagnosis.sourcesByLiveInteractionID[network.id], .network)
        XCTAssertEqual(diagnosis.latestMissedLiveInteractionIDByRecordedID[recorded.id], missed.id)
        XCTAssertEqual(diagnosis.replayedRecordingDatesByLiveInteractionID, [replayed.id: recorded.startedAt])

        rules.ignoredFields.insert(ReplayIgnoredField(section: .query, fieldPattern: "ts", scope: .everywhere))
        let resolvedDiagnosis = diagnoser.diagnose(liveRequests, in: makeState(recordings: [recorded], rules: rules))
        XCTAssertEqual(resolvedDiagnosis.sourcesByLiveInteractionID[missed.id], .resolved)
    }

    func testCatalogNamesRecordingsAfterTheirPathAndGroupsThemByEndpoint() {
        let firstSave = makeRecordedInteraction(url: "https://api.example.com/profile/save?v=1", method: "POST", startedAt: Date(timeIntervalSince1970: 1))
        let profile = makeRecordedInteraction(url: "https://api.example.com/users/42", startedAt: Date(timeIntervalSince1970: 2))
        let secondSave = makeRecordedInteraction(url: "https://api.example.com/profile/save?v=2", method: "POST", startedAt: Date(timeIntervalSince1970: 3))

        let entries = ReplayRecordingCatalog.entries(of: [secondSave, profile, firstSave], rules: pathOnlyRules)

        XCTAssertEqual(entries.map(\.displayName), ["save 1", "save 2", "users"])
        XCTAssertEqual(entries.map(\.groupIndex), [0, 0, 1])
        XCTAssertEqual(entries.map(\.interaction.id), [firstSave.id, secondSave.id, profile.id])
    }

    func testCatalogBuiltFromEngineDescriptionsIsIdenticalToFreshlyDescribedCatalog() {
        let recordings = [
            makeRecordedInteraction(url: "https://api.example.com/cart?ts=1", method: "POST", requestBody: #"{"items":[{"id":1}],"nonce":"a"}"#, startedAt: Date(timeIntervalSince1970: 1)),
            makeRecordedInteraction(url: "https://api.example.com/cart?ts=1", method: "POST", requestBody: #"{"items":[{"id":1}],"nonce":"b"}"#, startedAt: Date(timeIntervalSince1970: 2)),
            makeRecordedInteraction(url: "https://api.example.com/upload", method: "POST", requestBodyOmission: .sizeLimitExceeded, startedAt: Date(timeIntervalSince1970: 3)),
            makeRecordedInteraction(url: "https://api.example.com/users/42?page=1", startedAt: Date(timeIntervalSince1970: 4)),
            makeRecordedInteraction(url: "https://api.example.com/users/43?page=1", startedAt: Date(timeIntervalSince1970: 5)),
            makeRecordedInteraction(url: "http://[invalid", startedAt: Date(timeIntervalSince1970: 6))
        ]
        var rules = ReplayMatchingRules(comparedSections: [.query, .body], ignoredFields: [])
        rules.ignoredFields.insert(ReplayIgnoredField(section: .body, fieldPattern: "nonce", scope: .everywhere))
        let state = makeState(recordings: recordings.reversed(), rules: rules)
        let recordedDescriptionsByInteractionID = ReplayMatchEngine().recordedDescriptionsByInteractionID(in: state.activeTrace!)

        let freshEntries = ReplayRecordingCatalog.entries(of: recordings, rules: rules)
        let engineEntries = ReplayRecordingCatalog.entries(of: recordings, rules: rules, describedBy: { recordedDescriptionsByInteractionID[$0.id] })

        XCTAssertEqual(engineEntries.map(\.interaction.id), freshEntries.map(\.interaction.id))
        XCTAssertEqual(engineEntries.map(\.endpoint), freshEntries.map(\.endpoint))
        XCTAssertEqual(engineEntries.map(\.displayName), freshEntries.map(\.displayName))
        XCTAssertEqual(engineEntries.map(\.displayPath), freshEntries.map(\.displayPath))
        XCTAssertEqual(engineEntries.map(\.groupIndex), freshEntries.map(\.groupIndex))
        XCTAssertEqual(engineEntries.map(\.isEquivalentToPreviousEntry), freshEntries.map(\.isEquivalentToPreviousEntry))
        XCTAssertEqual(engineEntries.map(\.isEquivalentToPreviousEntry), [false, true, false, false, false, false])
    }

    func testRecordGroupsFollowConsecutiveGroupIndexes() {
        let records = [
            makeRecordItem(groupIndex: 0, path: "/cart"),
            makeRecordItem(groupIndex: 0, path: "/cart"),
            makeRecordItem(groupIndex: 1, path: "/users"),
            makeRecordItem(groupIndex: 2, path: "/orders"),
            makeRecordItem(groupIndex: 2, path: "/orders"),
            makeRecordItem(groupIndex: 2, path: "/orders")
        ]

        let groups = ReplayRecordGroup.consecutiveGroups(of: records)

        XCTAssertEqual(groups.map(\.id), [0, 1, 2])
        XCTAssertEqual(groups.map(\.endpoint.path), ["/cart", "/users", "/orders"])
        XCTAssertEqual(groups.map { $0.records.map(\.id) }, [[records[0].id, records[1].id], [records[2].id], records[3...].map(\.id)])
        XCTAssertEqual(ReplayRecordGroup.consecutiveGroups(of: [records[0], records[4]]).map(\.id), [0, 2])
        XCTAssertTrue(ReplayRecordGroup.consecutiveGroups(of: []).isEmpty)
    }

    func testCatalogQualifiesNamesSharedByDifferentEndpoints() {
        let transferSave = makeRecordedInteraction(url: "https://api.example.com/transfer/save", method: "POST", startedAt: Date(timeIntervalSince1970: 1))
        let beneficiarySave = makeRecordedInteraction(url: "https://api.example.com/beneficiary/save", method: "POST", startedAt: Date(timeIntervalSince1970: 2))
        let secondBeneficiarySave = makeRecordedInteraction(url: "https://api.example.com/beneficiary/save", method: "POST", startedAt: Date(timeIntervalSince1970: 3))
        let profile = makeRecordedInteraction(url: "https://api.example.com/profile", startedAt: Date(timeIntervalSince1970: 4))

        let entries = ReplayRecordingCatalog.entries(of: [transferSave, beneficiarySave, secondBeneficiarySave, profile], rules: pathOnlyRules)

        XCTAssertEqual(entries.map(\.displayName), ["transfer › save", "beneficiary › save 1", "beneficiary › save 2", "profile"])
    }

    func testCatalogShowsTheParentPathBecauseTheNameAlreadyCarriesTheLastSegment() {
        XCTAssertEqual(ReplayRecordingCatalog.displayPath(of: ReplayEndpoint(method: "POST", path: "/app/contrats/save")), "/app/contrats/")
        XCTAssertEqual(ReplayRecordingCatalog.displayPath(of: ReplayEndpoint(method: "POST", path: "/app/showParams/177330132")), "/app/showParams/177330132")
        XCTAssertEqual(ReplayRecordingCatalog.displayPath(of: ReplayEndpoint(method: "GET", path: "/profile")), "/")
    }

    func testManualFieldPatternIsNormalizedLikeRecordedFields() {
        XCTAssertEqual(ReplayFieldCatalog.manualFieldPattern(from: "  nonce ", in: .query), "nonce")
        XCTAssertEqual(ReplayFieldCatalog.manualFieldPattern(from: "X-Debug", in: .headers), "x-debug")
        XCTAssertEqual(ReplayFieldCatalog.manualFieldPattern(from: "items[2].sku", in: .body), "items[].sku")
        XCTAssertNil(ReplayFieldCatalog.manualFieldPattern(from: "   ", in: .query))
        XCTAssertNil(ReplayFieldCatalog.manualFieldPattern(from: "two words", in: .query))
    }

    func testManuallyIgnoredFieldStopsBlockingTheMatch() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed?page=1")
        var rules = ReplayMatchingRules(comparedSections: [.query], ignoredFields: [])
        let live = ReplayRequestDescription(liveRequest: URLRequest(url: URL(string: "https://api.example.com/feed?page=1&nonce=42")!))!
        let recordedDescription = ReplayRequestDescription(recordedRequest: recorded.request)!
        XCTAssertFalse(ReplayRequestComparator.matches(live: live, recorded: recordedDescription, rules: rules))

        let manualFieldPattern = ReplayFieldCatalog.manualFieldPattern(from: "nonce", in: .query)!
        rules.ignoredFields.insert(ReplayIgnoredField(section: .query, fieldPattern: manualFieldPattern, scope: .everywhere))

        XCTAssertTrue(ReplayRequestComparator.matches(live: live, recorded: recordedDescription, rules: rules))
    }

    func testEndpointRuleSummaryShowsGeneralThenSpecificState() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed?page=1&ts=9&_dc=1")
        let endpoint = ReplayEndpoint(method: "GET", path: "/feed")
        var rules = ReplayMatchingRules(comparedSections: [.query], ignoredFields: [])
        rules.ignoredFields.insert(ReplayIgnoredField(section: .query, fieldPattern: "_dc", scope: .everywhere))
        rules.ignoredFields.insert(ReplayIgnoredField(section: .query, fieldPattern: "ts", scope: .endpoint(endpoint)))
        rules.ignoredFields.insert(ReplayIgnoredField(section: .query, fieldPattern: "nonce", scope: .endpoint(endpoint)))
        rules.ignoredFields.insert(ReplayIgnoredField(section: .query, fieldPattern: "page", scope: .endpoint(ReplayEndpoint(method: "GET", path: "/other"))))

        let sections = ReplayEndpointRuleSummary.sections(
            at: endpoint,
            recordedDescription: ReplayRequestDescription(recordedRequest: recorded.request),
            rules: rules
        )
        let querySection = sections.first { $0.section == .query }

        XCTAssertEqual(querySection?.availability, .compared)
        XCTAssertEqual(querySection?.fieldRules.map(\.fieldPattern), ["_dc", "nonce", "page", "ts"])
        XCTAssertEqual(querySection?.fieldRules.map(\.state), [.ignoredEverywhere, .ignoredAtEndpoint, .compared, .ignoredAtEndpoint])
        XCTAssertNil(querySection?.fieldRules.first { $0.fieldPattern == "nonce" }?.sampleValue)
        XCTAssertEqual(sections.first { $0.section == .headers }?.availability, .notCompared)
    }

    func testEndpointRuleGroupsCountOnlyEndpointScopedRules() {
        let feed = ReplayEndpoint(method: "GET", path: "/feed")
        var rules = ReplayMatchingRules(comparedSections: [.query], ignoredFields: [])
        rules.ignoredFields.insert(ReplayIgnoredField(section: .query, fieldPattern: "_dc", scope: .everywhere))
        rules.ignoredFields.insert(ReplayIgnoredField(section: .query, fieldPattern: "ts", scope: .endpoint(feed)))
        rules.ignoredFields.insert(ReplayIgnoredField(section: .body, fieldPattern: "nonce", scope: .endpoint(feed)))

        XCTAssertEqual(ReplayEndpointRuleSummary.groups(of: rules), [ReplayEndpointRuleGroup(endpoint: feed, ignoredFieldCount: 2, hasCustomBase: false)])
    }

    func testRecordedPathOffersEverySegmentAsComparisonStart() {
        let recordedPath = ReplayRecordedPath(recordedURL: "http://localhost:8080/api/v2/users/42?x=1", basePath: "/api/v2")

        XCTAssertEqual(recordedPath?.serverURL, "http://localhost:8080")
        XCTAssertEqual(recordedPath?.segments, ["api", "v2", "users", "42"])
        XCTAssertEqual(recordedPath?.comparedSegmentStartIndex, 2)
        XCTAssertEqual(recordedPath?.route, "/users/42")
        XCTAssertEqual(recordedPath?.basePath(comparingFromSegmentAt: 0), "")
        XCTAssertEqual(recordedPath?.basePath(comparingFromSegmentAt: 3), "/api/v2/users")
        XCTAssertEqual(ReplayRecordedPath(recordedURL: "https://x.org/a/b", basePath: "/other")?.comparedSegmentStartIndex, 0)
    }

    func testBaseURLGrowsAndShrinksOneSegmentAtATime() {
        let recordedPath = ReplayRecordedPath(recordedURL: "https://api.example.com/api/v2/users", basePath: "/api")

        XCTAssertEqual(recordedPath?.baseURL, "https://api.example.com/api")
        XCTAssertEqual(recordedPath?.segmentAddableToBase, "v2")
        XCTAssertEqual(recordedPath?.segmentRemovableFromBase, "api")
        XCTAssertNil(ReplayRecordedPath(recordedURL: "https://api.example.com/api/v2/users", basePath: "/api/v2")?.segmentAddableToBase)
        XCTAssertNil(ReplayRecordedPath(recordedURL: "https://api.example.com/api/v2/users")?.segmentRemovableFromBase)
    }

    func testSessionProgressCountsEachServedRecordingOnce() {
        let progress = ReplaySessionProgress(replayableRecordingIDs: ["a", "b", "c", "d"], servedCountsByInteractionID: ["a": 3, "c": 1, "unknown": 2])

        XCTAssertEqual(progress.servedRecordingCount, 2)
        XCTAssertEqual(progress.replayableRecordingCount, 4)
        XCTAssertEqual(progress.fractionServed, 0.5)
        XCTAssertEqual(ReplaySessionProgress.empty.fractionServed, 0)
    }

    func testCustomBaseLetsTheRecordingAnswerRequestsEndingWithItsRoute() {
        let recorded = makeRecordedInteraction(url: "https://httpbin.org/anything/profile")
        let recordedEndpoint = ReplayEndpoint(method: "GET", path: "/anything/profile")
        var rules = ReplayMatchingRules(comparedSections: [.query], ignoredFields: [])
        func match(_ url: String) -> NetworkInteraction? {
            ReplayMatchEngine().findMatch(
                for: ReplayRequestDescription(liveRequest: URLRequest(url: URL(string: url)!))!,
                in: self.makeState(recordings: [recorded], rules: rules),
                servedCountsByInteractionID: [:]
            )
        }

        XCTAssertNil(match("https://staging.example.com/v2/profile"))
        XCTAssertNotNil(match("https://staging.example.com/anything/profile"))

        rules.setBasePath("/anything", of: recordedEndpoint)

        XCTAssertNotNil(match("https://staging.example.com/v2/profile"))
        XCTAssertNotNil(match("https://httpbin.org/anything/profile"))
        XCTAssertNil(match("https://httpbin.org/v2/myprofile"))
        XCTAssertEqual(ReplayEndpointRuleSummary.groups(of: rules), [ReplayEndpointRuleGroup(endpoint: recordedEndpoint, ignoredFieldCount: 0, hasCustomBase: true)])

        rules.setBasePath("", of: recordedEndpoint)

        XCTAssertNil(match("https://staging.example.com/v2/profile"))
        XCTAssertTrue(rules.endpointBases.isEmpty)
    }

    func testParallelIdenticalRequestsAreServedDistinctRecordingsInSequence() {
        let first = makeRecordedInteraction(url: "https://api.example.com/feed?page=1", startedAt: Date(timeIntervalSince1970: 1))
        let second = makeRecordedInteraction(url: "https://api.example.com/feed?page=1", startedAt: Date(timeIntervalSince1970: 2))
        var rules = queryRules
        rules.servesMatchesInSequence = true
        let state = makeState(recordings: [first, second], rules: rules)
        let engine = ReplayMatchEngine()
        let journal = ReplayServeJournal()
        let liveDescription = ReplayRequestDescription(liveRequest: URLRequest(url: URL(string: "https://api.example.com/feed?page=1")!))!

        DispatchQueue.concurrentPerform(iterations: 2) { _ in
            _ = journal.recordServing { servedCounts in
                engine.findMatch(for: liveDescription, in: state, servedCountsByInteractionID: servedCounts)
            }
        }

        XCTAssertEqual(Set(journal.servedCountsByInteractionID.keys), [first.id, second.id])
    }

    func testDiscardedCandidatesAreRebuiltForTheNextMatch() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed")
        let state = makeState(recordings: [recorded], rules: pathOnlyRules)
        let engine = ReplayMatchEngine()
        let liveDescription = ReplayRequestDescription(liveRequest: liveRequest("https://api.example.com/feed"))!
        XCTAssertEqual(engine.findMatch(for: liveDescription, in: state, servedCountsByInteractionID: [:])?.id, recorded.id)

        engine.discardPreparedCandidates()

        XCTAssertEqual(engine.findMatch(for: liveDescription, in: state, servedCountsByInteractionID: [:])?.id, recorded.id)
    }

    func testDiagnosisIsRecomputedWhenRulesChange() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed?page=1")
        let live = makeRecordedInteraction(url: "https://api.example.com/feed?page=2")
        let diagnoser = ReplayLiveSessionDiagnoser(matchEngine: ReplayMatchEngine())
        let liveRequests = [ReplayLiveRequest(interaction: live, replayedRecordingID: nil)]
        var rules = queryRules

        XCTAssertEqual(diagnoser.diagnose(liveRequests, in: makeState(recordings: [recorded], rules: rules)).sourcesByLiveInteractionID[live.id], .missed)
        XCTAssertEqual(diagnoser.diagnose(liveRequests, in: makeState(recordings: [recorded], rules: rules)).sourcesByLiveInteractionID[live.id], .missed)

        rules.ignoredFields.insert(ReplayIgnoredField(section: .query, fieldPattern: "page", scope: .everywhere))

        XCTAssertEqual(diagnoser.diagnose(liveRequests, in: makeState(recordings: [recorded], rules: rules)).sourcesByLiveInteractionID[live.id], .resolved)
    }

    func testInvalidEndpointBaseNeverAcceptsRequests() throws {
        let endpoint = ReplayEndpoint(method: "GET", path: "/anything/profile")
        var rules = ReplayMatchingRules(comparedSections: [], ignoredFields: [])

        rules.setBasePath("/anything/profile", of: endpoint)
        rules.setBasePath("/any", of: endpoint)
        XCTAssertTrue(rules.endpointBases.isEmpty)

        let tamperedRules = #"{"comparedSections":[],"ignoredFields":[],"endpointBases":[{"endpoint":{"method":"GET","path":"/anything/profile"},"basePath":"/anything/profile"}]}"#
        XCTAssertTrue(try JSONDecoder().decode(ReplayMatchingRules.self, from: Data(tamperedRules.utf8)).endpointBases.isEmpty)
        XCTAssertFalse(ReplayEndpointBase(endpoint: endpoint, basePath: "/anything/profile").accepts(ReplayEndpoint(method: "GET", path: "/x")))
    }

    func testRulesSavedBeforeBaseURLsStillDecode() throws {
        let legacyRules = #"{"comparedSections":["query"],"ignoredFields":[{"section":"query","fieldPattern":"ts","scope":{"everywhere":{}}}]}"#

        let rules = try JSONDecoder().decode(ReplayMatchingRules.self, from: Data(legacyRules.utf8))

        XCTAssertEqual(rules.comparedSections, [.query])
        XCTAssertEqual(rules.ignoredFields.count, 1)
        XCTAssertTrue(rules.endpointBases.isEmpty)
        XCTAssertFalse(rules.servesMatchesInSequence)
    }

    func testMissedFilterIncludesServedRecordingsThatWereLaterMissed() {
        let servedThenMissed = ReplayRecordState.served(count: 1, latestMissedLiveInteractionID: "live")
        let servedOnly = ReplayRecordState.served(count: 1, latestMissedLiveInteractionID: nil)

        XCTAssertTrue(ReplayRecordFilter.missed.includes(servedThenMissed))
        XCTAssertTrue(ReplayRecordFilter.served.includes(servedThenMissed))
        XCTAssertFalse(ReplayRecordFilter.missed.includes(servedOnly))
        XCTAssertEqual(servedThenMissed.latestMissedLiveInteractionID, "live")
    }

    func testCatalogKeepsRecordingsThatMatchAlikeNextToEachOtherWithStableNames() {
        let pageOne = makeRecordedInteraction(url: "https://api.example.com/feed?page=1&ts=1", startedAt: Date(timeIntervalSince1970: 1))
        let pageTwo = makeRecordedInteraction(url: "https://api.example.com/feed?page=2&ts=2", startedAt: Date(timeIntervalSince1970: 2))
        let pageOneAgain = makeRecordedInteraction(url: "https://api.example.com/feed?page=1&ts=3", startedAt: Date(timeIntervalSince1970: 3))
        var rules = queryRules
        rules.ignoredFields.insert(ReplayIgnoredField(section: .query, fieldPattern: "ts", scope: .everywhere))

        let entries = ReplayRecordingCatalog.entries(of: [pageOne, pageTwo, pageOneAgain], rules: rules)

        XCTAssertEqual(entries.map(\.displayName), ["feed 1", "feed 3", "feed 2"])
        XCTAssertEqual(entries.map(\.isEquivalentToPreviousEntry), [false, true, false])
    }

    func testCatalogSkipsIdentifierSegmentsWhenNamingRecordings() {
        XCTAssertEqual(ReplayRecordingCatalog.displayBaseName(of: ReplayEndpoint(method: "GET", path: "/orders/9F2C1B7E-3A41-4C6E-9D61-2B0A8E3C7D55"), host: nil), "orders")
        XCTAssertEqual(ReplayRecordingCatalog.displayBaseName(of: ReplayEndpoint(method: "GET", path: "/"), host: "api.example.com"), "api.example.com")
    }

    func testRecordingAvailabilityExplainsWhyARecordingCannotBeReplayedAndServesHeaderlessResponses() {
        var failed = makeRecordedInteraction(url: "https://api.example.com/token", method: "POST")
        failed.response = ResponseDetails(status: 0, headers: nil, bodyBase64: nil, bodySizeBytes: 0, errorDescription: "The request timed out.")
        var headerless = makeRecordedInteraction(url: "https://api.example.com/accounts", method: "POST")
        headerless.response = ResponseDetails(status: 200, headers: [:], bodyBase64: "{}", bodySizeBytes: 2, errorDescription: nil, bodyEncoding: .text)
        var pending = makeRecordedInteraction(url: "https://api.example.com/accounts")
        pending.response = nil

        XCTAssertEqual(ReplayRecordingAvailability(of: makeRecordedInteraction(url: "https://api.example.com/feed")), .replayable)
        XCTAssertEqual(ReplayRecordingAvailability(of: failed), .noResponse)
        XCTAssertEqual(ReplayRecordingAvailability(of: headerless), .replayable)
        XCTAssertEqual(ReplayRecordingAvailability(of: pending), .noResponse)
    }

    func testDiagnosisPointsToRecordingsThatExistButCannotBeReplayed() {
        var failedToken = makeRecordedInteraction(url: "https://api.example.com/token", method: "POST")
        failedToken.response = ResponseDetails(status: 0, headers: nil, bodyBase64: nil, bodySizeBytes: 0, errorDescription: "Offline")
        let liveToken = makeRecordedInteraction(url: "https://api.example.com/token", method: "POST")
        let state = makeState(recordings: [failedToken], rules: pathOnlyRules)
        let diagnoser = ReplayLiveSessionDiagnoser(matchEngine: ReplayMatchEngine())

        let diagnosis = diagnoser.diagnose([ReplayLiveRequest(interaction: liveToken, replayedRecordingID: nil)], in: state)

        XCTAssertEqual(diagnosis.sourcesByLiveInteractionID[liveToken.id], .unavailableRecording)
        XCTAssertEqual(diagnoser.unavailableRecordings(for: liveToken, in: state).map(\.availability), [.noResponse])
    }

    func testCatalogToleratesRecordingsSharingTheSameIdentifier() {
        let first = makeRecordedInteraction(url: "https://api.example.com/feed", startedAt: Date(timeIntervalSince1970: 1))
        var duplicate = NetworkInteraction(id: first.id, request: first.request, startedAt: Date(timeIntervalSince1970: 2))
        duplicate.response = first.response

        let entries = ReplayRecordingCatalog.entries(of: [first, duplicate], rules: pathOnlyRules)

        XCTAssertEqual(entries.map(\.displayName), ["feed 1", "feed 1"])
    }

    func testDefaultRulesCompareHeadersButIgnoreTheOnesThatChangeOnEveryLaunch() {
        let recorded = makeRecordedInteraction(
            url: "https://api.example.com/accounts?page=1",
            requestHeaders: [
                "Authorization": "Bearer old", "Cookie": "session=a1", "User-Agent": "App/1.0",
                "Accept-Language": "fr", "Date": "Mon", "X-Request-ID": "r1", "X-App-Version": "1.0"
            ]
        )
        let sameVersion = liveRequest(
            "https://api.example.com/accounts?page=1",
            headers: [
                "Authorization": "Bearer new", "Cookie": "session=b2", "User-Agent": "App/1.1",
                "Accept-Language": "en", "Date": "Tue", "X-Request-ID": "r2", "X-App-Version": "1.0"
            ]
        )
        let otherVersion = liveRequest("https://api.example.com/accounts?page=1", headers: ["X-App-Version": "2.0"])

        XCTAssertTrue(ReplayMatchingRules.default.isCompared(.headers))
        XCTAssertEqual(findMatch(for: sameVersion, recordings: [recorded], rules: .default)?.id, recorded.id)
        XCTAssertNil(findMatch(for: otherVersion, recordings: [recorded], rules: .default))
    }

    func testDefaultRulesIgnoreNoQueryOrBodyField() {
        XCTAssertTrue(ReplayMatchingRules.default.ignoredFields(in: .query).isEmpty)
        XCTAssertTrue(ReplayMatchingRules.default.ignoredFields(in: .body).isEmpty)
    }

    func testDiagnosisTreatsADifferentPathAsNetworkTraffic() {
        let recordedProfile = makeRecordedInteraction(url: "https://api.example.com/v1/users/42")
        let liveProfile = makeRecordedInteraction(url: "https://api.example.com/v2/users/42")
        let state = makeState(recordings: [recordedProfile], rules: pathOnlyRules)
        let diagnoser = ReplayLiveSessionDiagnoser(matchEngine: ReplayMatchEngine())

        let diagnosis = diagnoser.diagnose([ReplayLiveRequest(interaction: liveProfile, replayedRecordingID: nil)], in: state)

        XCTAssertEqual(diagnosis.sourcesByLiveInteractionID[liveProfile.id], .network)
    }

    func testDiagnosisIsEmptyWhileReplayIsInactive() {
        let interaction = makeRecordedInteraction(url: "https://api.example.com/feed")

        let diagnosis = ReplayLiveSessionDiagnoser().diagnose(
            [ReplayLiveRequest(interaction: interaction, replayedRecordingID: nil)],
            in: .inactive
        )

        XCTAssertEqual(diagnosis, .empty)
    }

    func testRecordingWithTheSameBodyFingerprintIsServedWhenBodiesCannotBeCompared() {
        let passport = Data("passport-scan".utf8)
        let invoice = Data("invoice-scan".utf8)
        let passportUpload = makeRecordedInteraction(
            url: "https://api.example.com/documents",
            method: "POST",
            requestBodyOmission: .binaryContent,
            requestBodyFingerprint: RequestBodyFingerprint.make(of: passport, contentType: "application/octet-stream")
        )
        let invoiceUpload = makeRecordedInteraction(
            url: "https://api.example.com/documents",
            method: "POST",
            requestBodyOmission: .binaryContent,
            requestBodyFingerprint: RequestBodyFingerprint.make(of: invoice, contentType: "application/octet-stream")
        )

        let match = findMatch(
            for: binaryLiveRequest("https://api.example.com/documents", body: invoice),
            recordings: [passportUpload, invoiceUpload],
            rules: bodyRules
        )

        XCTAssertEqual(match?.id, invoiceUpload.id)
    }

    func testFieldComparedRecordingIsPreferredOverOneWhoseBodyCannotBeVerified() {
        let evictedRecording = makeRecordedInteraction(
            url: "https://api.example.com/graphql",
            method: "POST",
            requestBodyOmission: .memoryBudget
        )
        let comparedRecording = makeRecordedInteraction(
            url: "https://api.example.com/graphql",
            method: "POST",
            requestBody: #"{"operationName":"Orders"}"#
        )

        let match = findMatch(
            for: liveRequest("https://api.example.com/graphql", method: "POST", body: #"{"operationName":"Orders"}"#),
            recordings: [evictedRecording, comparedRecording],
            rules: bodyRules
        )

        XCTAssertEqual(match?.id, comparedRecording.id)
    }

    func testRecordingOrderStillDecidesWhenNoFingerprintConfirmsTheBody() {
        let firstUpload = makeRecordedInteraction(
            url: "https://api.example.com/documents",
            method: "POST",
            requestBodyOmission: .binaryContent,
            requestBodyFingerprint: RequestBodyFingerprint.make(of: Data("first".utf8), contentType: nil)
        )
        let secondUpload = makeRecordedInteraction(
            url: "https://api.example.com/documents",
            method: "POST",
            requestBodyOmission: .binaryContent
        )

        let match = findMatch(
            for: binaryLiveRequest("https://api.example.com/documents", body: Data("unrecorded".utf8)),
            recordings: [firstUpload, secondUpload],
            rules: bodyRules
        )

        XCTAssertEqual(match?.id, firstUpload.id)
    }

    func testSequenceServesOnlyRecordingsWithTheSameBodyFingerprint() {
        let body = Data("same-scan".utf8)
        let fingerprint = RequestBodyFingerprint.make(of: body, contentType: "application/octet-stream")
        let otherUpload = makeRecordedInteraction(
            url: "https://api.example.com/documents",
            method: "POST",
            requestBodyOmission: .binaryContent,
            requestBodyFingerprint: RequestBodyFingerprint.make(of: Data("other".utf8), contentType: nil)
        )
        let firstSameUpload = makeRecordedInteraction(
            url: "https://api.example.com/documents",
            method: "POST",
            requestBodyOmission: .binaryContent,
            requestBodyFingerprint: fingerprint
        )
        let secondSameUpload = makeRecordedInteraction(
            url: "https://api.example.com/documents",
            method: "POST",
            requestBodyOmission: .binaryContent,
            requestBodyFingerprint: fingerprint
        )
        var rules = bodyRules
        rules.servesMatchesInSequence = true

        let match = findMatch(
            for: binaryLiveRequest("https://api.example.com/documents", body: body),
            recordings: [otherUpload, firstSameUpload, secondSameUpload],
            rules: rules,
            servedCounts: [firstSameUpload.id: 1]
        )

        XCTAssertEqual(match?.id, secondSameUpload.id)
    }

    func testMultipartFingerprintIgnoresTheRandomBoundary() {
        func multipartBody(boundary: String) -> Data {
            Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"type\"\r\n\r\ninvoice\r\n--\(boundary)--\r\n".utf8)
        }

        let firstFingerprint = RequestBodyFingerprint.make(
            of: multipartBody(boundary: "Boundary-A1"),
            contentType: "multipart/form-data; boundary=Boundary-A1"
        )
        let secondFingerprint = RequestBodyFingerprint.make(
            of: multipartBody(boundary: "Boundary-B2"),
            contentType: "multipart/form-data; boundary=Boundary-B2"
        )

        XCTAssertEqual(firstFingerprint, secondFingerprint)
    }

    func testCaptureRecordsAFingerprintOnlyForBodiesThatCannotBeComparedFieldByField() {
        var binaryUpload = URLRequest(url: URL(string: "https://api.example.com/documents")!)
        binaryUpload.httpMethod = "POST"
        binaryUpload.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        binaryUpload.httpBody = Data("scan".utf8)
        let jsonRequest = liveRequest("https://api.example.com/cart", method: "POST", body: #"{"id":1}"#)

        let binaryModel = NetworkEventBuilder.makeRequestModel(from: binaryUpload, screenName: nil, screenVisitId: nil)
        let jsonModel = NetworkEventBuilder.makeRequestModel(from: jsonRequest, screenName: nil, screenVisitId: nil)

        XCTAssertEqual(binaryModel.bodyFingerprint, RequestBodyFingerprint.make(of: Data("scan".utf8), contentType: "application/octet-stream"))
        XCTAssertNil(jsonModel.bodyFingerprint)
    }

    private var bodyRules: ReplayMatchingRules {
        ReplayMatchingRules(comparedSections: [.body], ignoredFields: [])
    }

    private func binaryLiveRequest(_ url: String, body: Data) -> URLRequest {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return request
    }

    private func findMatch(
        for request: URLRequest,
        recordings: [NetworkInteraction],
        rules: ReplayMatchingRules,
        servedCounts: [String: Int] = [:]
    ) -> NetworkInteraction? {
        ReplayMatchEngine().findMatch(
            for: ReplayRequestDescription(liveRequest: request)!,
            in: makeState(recordings: recordings, rules: rules),
            servedCountsByInteractionID: servedCounts
        )
    }

    private func comparisons(
        for request: URLRequest,
        recordings: [NetworkInteraction],
        rules: ReplayMatchingRules
    ) -> [ReplayCandidateComparison] {
        ReplayMatchEngine().comparisons(
            for: ReplayRequestDescription(liveRequest: request)!,
            in: makeState(recordings: recordings, rules: rules)
        )
    }

    private func makeState(
        recordings: [NetworkInteraction],
        rules: ReplayMatchingRules,
        disabledInteractionIDs: Set<String> = []
    ) -> ReplayNetworkingState {
        var trace = SessionTrace()
        let screen = ScreenNode(name: "Home")
        screen.networkInteractions = recordings
        trace.screens = [screen]
        return ReplayNetworkingState(
            isReplayActive: true,
            activeTrace: trace,
            disabledInteractionIDs: disabledInteractionIDs,
            matchingRules: rules
        )
    }

    private func liveRequest(
        _ url: String,
        method: String = "GET",
        headers: [String: String] = [:],
        body: String? = nil
    ) -> URLRequest {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = method
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(body.utf8)
        }
        return request
    }

    private func makeRecordItem(groupIndex: Int, path: String) -> ReplayRecordItem {
        let interaction = makeRecordedInteraction(url: "https://api.example.com" + path)
        return ReplayRecordItem(
            id: interaction.id,
            displayName: path,
            endpoint: ReplayEndpoint(method: "GET", path: path),
            groupIndex: groupIndex,
            isEquivalentToPreviousRecord: false,
            state: .waiting,
            isEnabled: true,
            isResponseModified: false,
            recordedAt: interaction.startedAt,
            recordedResponseStatus: interaction.response?.status
        )
    }

    private func makeRecordedInteraction(
        url: String,
        method: String = "GET",
        requestHeaders: [String: String] = [:],
        requestBody: String? = nil,
        requestBodyOmission: CapturedBodyOmission? = nil,
        requestBodyFingerprint: String? = nil,
        startedAt: Date = Date()
    ) -> NetworkInteraction {
        var headers = requestHeaders
        if requestBody != nil {
            headers["Content-Type"] = "application/json"
        }
        var interaction = NetworkInteraction(
            request: RequestDetails(
                url: url,
                method: method,
                headers: headers,
                bodyBase64: requestBody,
                bodySizeBytes: requestBody?.utf8.count ?? (requestBodyOmission == nil ? 0 : 512),
                bodyEncoding: requestBody == nil ? nil : .text,
                bodyOmission: requestBodyOmission,
                bodyFingerprint: requestBodyFingerprint
            ),
            startedAt: startedAt
        )
        interaction.response = ResponseDetails(
            status: 200,
            headers: ["Content-Type": "application/json"],
            bodyBase64: "{}",
            bodySizeBytes: 2,
            errorDescription: nil,
            bodyEncoding: .text
        )
        return interaction
    }
}
