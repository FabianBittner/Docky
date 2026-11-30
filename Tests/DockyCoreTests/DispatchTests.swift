import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let repo = DispatchRepo("octo/app")!
private let sha = "abc1234def"
private let testToken = "github_pat_TESTONLY0000000000000000"

private func json(_ value: Any) -> Data { try! JSONSerialization.data(withJSONObject: value) }

private func issueJSON(_ number: Int, updated: String = "2026-11-01T10:00:00Z", isPull: Bool = false) -> [String: Any] {
    var issue: [String: Any] = [
        "number": number, "title": "Issue \(number)", "updated_at": updated,
        "html_url": "https://github.com/octo/app/issues/\(number)",
    ]
    if isPull { issue["pull_request"] = ["url": "x"] }
    return issue
}

private func pullJSON(
    _ number: Int, body: String? = nil, branch: String = "feature", from head: String? = "octo/app",
    draft: Bool = false, sha commit: String = sha
) -> [String: Any] {
    [
        "number": number, "html_url": "https://github.com/octo/app/pull/\(number)", "draft": draft,
        "body": body ?? NSNull(),
        "head": [
            "ref": branch, "sha": commit,
            "repo": head.map { ["full_name": $0] as Any } ?? NSNull(),
        ] as [String: Any],
    ]
}

private func runJSON(
    workflow: Int = 1, number: Int = 1, attempt: Int = 1, event: String = "pull_request",
    status: String = "completed", conclusion: String? = "success"
) -> [String: Any] {
    [
        "workflow_id": workflow, "run_number": number, "run_attempt": attempt, "event": event,
        "status": status, "conclusion": conclusion ?? NSNull(),
    ]
}

private func ok(_ value: Any, etag: String? = nil, _ headers: [String: String] = [:]) -> GitHubResponse {
    var headers = headers
    if let etag { headers["ETag"] = etag }
    return GitHubResponse(status: 200, headers: headers, body: json(value))
}

private var noStatus: [String: Any] { ["state": "pending", "total_count": 0] }

/// Ein Ersatz für GitHub: antwortet je Pfad und merkt sich die Anfragen.
private final class FakeGitHub: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [URLRequest] = []
    private let answer: @Sendable (String, URLRequest) throws -> GitHubResponse

    init(_ answer: @escaping @Sendable (String, URLRequest) throws -> GitHubResponse) {
        self.answer = answer
    }

    var requests: [URLRequest] { lock.withLock { log } }
    var paths: [String] { requests.map { $0.url!.path() } }

    var send: DispatchFetcher.Send {
        { request in
            self.lock.withLock { self.log.append(request) }
            return try self.answer(request.url!.path(), request)
        }
    }

    func fetcher(mayContinue: @escaping @Sendable () async -> Bool = { true }) -> DispatchFetcher {
        DispatchFetcher(token: testToken, send: send, now: { now }, mayContinue: mayContinue)
    }
}

/// Ein Repo mit Issue 1 (mit PR 10) und Issue 2 (ohne PR, belegt). Jede Antwort hat ein ETag;
/// wer es mitschickt, bekommt `304`.
private func standardGitHub() -> FakeGitHub {
    FakeGitHub { path, request in
        if request.value(forHTTPHeaderField: "If-None-Match") != nil {
            return GitHubResponse(status: 304)
        }
        switch path {
        case "/repos/octo/app/issues": return ok([issueJSON(1), issueJSON(2), issueJSON(10, isPull: true)], etag: "i")
        case "/repos/octo/app/pulls": return ok([pullJSON(10, body: "Closes #1")], etag: "p")
        case "/repos/octo/app/actions/runs":
            return ok(["total_count": 1, "workflow_runs": [runJSON(conclusion: "failure")]], etag: "r")
        case "/repos/octo/app/commits/\(sha)/status": return ok(noStatus, etag: "s")
        case "/repos/octo/app/issues/2/comments":
            return ok([["body": "🤖 …\n<!-- my-ai-manager:claim=a#1 via=manual -->"]])
        default: return GitHubResponse(status: 404)
        }
    }
}

/// Ersatz für den Schlüsselbund.
private final class MemoryTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var token: String?

    func read(allowsInteraction: Bool) -> TokenRead {
        lock.withLock { token.map(TokenRead.token) ?? .missing }
    }

    func save(_ token: String) throws { lock.withLock { self.token = token } }
    func delete() throws { lock.withLock { token = nil } }
}

private func checked(_ number: Int, draft: Bool = false, ci: DispatchCI) -> DispatchCheckedPull {
    DispatchCheckedPull(pull: DispatchPull(number: number, url: "", isDraft: draft), ci: ci)
}

private func entry(_ number: Int, _ state: DispatchState = .todo, pull: String? = nil, updated: String = "") -> DispatchEntry {
    DispatchEntry(
        repo: "octo/app", number: number, title: "T", state: state,
        issueURL: "https://github.com/octo/app/issues/\(number)", pullURL: pull, updatedAt: updated
    )
}

struct DispatchModelTests {
    @Test(arguments: [
        "", "octo", "octo/", "/app", "octo/app/x", "oc to/app", "-octo/app", "octo/..", "octo/.",
        "octo/a?b", "https://github.com/octo/app", "octo/a#b", "octo/ä",
    ])
    func invalidReposAreRejected(text: String) {
        #expect(DispatchRepo(text) == nil)
    }

    @Test func reposAreTrimmedAndCompareWithoutCase() throws {
        #expect(DispatchRepo("  Octo/My.App_1-x \n")?.fullName == "Octo/My.App_1-x")
        #expect(DispatchRepo("OCTO/APP") == repo)
        var options = DispatchOptions(repos: [repo, DispatchRepo("Octo/App")!])
        #expect(options.repos == [repo])
        let added = options.add(repo)
        #expect(!added)
        options.remove(DispatchRepo("OCTO/app")!)
        #expect(options.repos.isEmpty)
    }

    @Test func numberOfReposIsLimited() {
        let many = (0..<20).map { DispatchRepo("octo/r\($0)")! }
        #expect(DispatchOptions(repos: many).repos.count == DispatchOptions.maxRepos)
    }

    @Test func optionsDecodeTolerantly() throws {
        let data = Data(#"{"style": "huge", "repos": ["octo/app", 5, "nonsense", "OCTO/APP", "a/b"]}"#.utf8)
        let options = try JSONDecoder().decode(DispatchOptions.self, from: data)
        #expect(options.style == .wide)
        #expect(options.repos.map(\.fullName) == ["octo/app", "a/b"])
        #expect(try JSONDecoder().decode(DispatchOptions.self, from: Data("{}".utf8)) == DispatchOptions())
    }

    @Test(arguments: DispatchStyle.allCases)
    func widgetRoundTrip(style: DispatchStyle) throws {
        let widget = DockWidget.dispatch(DispatchOptions(style: style, repos: [repo]))
        let item = DockItem(kind: .widget(widget))
        let data = try JSONEncoder().encode(item)
        #expect(try JSONDecoder().decode(DockItem.self, from: data) == item)
        #expect(String(decoding: data, as: UTF8.self).contains(#""widget":"dispatch""#))
        #expect(widget.widthFactor == style.widthFactor)
        #expect(!widget.needsSetup)
        #expect(DockWidget.dispatch(DispatchOptions()).needsSetup)
    }

    @Test func notInTheLauncher() {
        #expect(!LauncherWidgetContent.dockKinds.contains(.dispatch))
    }

    // MARK: - Stand

    @Test func withoutPullTheClaimDecides() {
        #expect(DispatchState.resolve(pulls: [], isClaimed: false).state == .todo)
        #expect(DispatchState.resolve(pulls: [], isClaimed: true).state == .running)
    }

    @Test(arguments: [DispatchCI.pending, .passing, .none])
    func unfinishedOrMissingCIIsNotRed(ci: DispatchCI) {
        #expect(DispatchState.resolve(pulls: [checked(1, ci: ci)], isClaimed: true).state == .review)
        #expect(DispatchState.resolve(pulls: [checked(1, draft: true, ci: ci)], isClaimed: false).state == .running)
    }

    @Test(arguments: [false, true])
    func failedCIWinsEvenForDrafts(draft: Bool) {
        #expect(DispatchState.resolve(pulls: [checked(1, draft: draft, ci: .failed)], isClaimed: true).state == .ciFailed)
    }

    @Test func theMostUrgentPullDecidesAndAmongEqualsTheNewest() {
        let mixed = [checked(9, draft: true, ci: .passing), checked(5, ci: .passing), checked(3, ci: .failed)]
        let red = DispatchState.resolve(pulls: mixed, isClaimed: false)
        #expect(red.state == .ciFailed)
        #expect(red.pull?.number == 3)
        let review = DispatchState.resolve(pulls: Array(mixed.prefix(2)), isClaimed: false)
        #expect(review.state == .review)
        #expect(review.pull?.number == 5)
        let newest = DispatchState.resolve(pulls: [checked(4, ci: .none), checked(8, ci: .none)], isClaimed: false)
        #expect(newest.pull?.number == 8)
    }

    @Test func entriesAreSortedByUrgencyThenAge() {
        let sorted = DispatchEntry.sorted([
            entry(1, .todo), entry(2, .review, updated: "2026-01-01"), entry(3, .ciFailed),
            entry(4, .review, updated: "2026-02-01"), entry(5, .running),
        ])
        #expect(sorted.map(\.number) == [3, 4, 2, 5, 1])
    }

    // MARK: - Zuordnung

    @Test(arguments: [
        "Closes #7", "fixes: #7", "Resolved #7.", "This FIX #7", "close octo/app#7",
        "Closes https://github.com/Octo/App/issues/7",
    ])
    func closingReferencesAreFound(body: String) {
        #expect(DispatchLinks.closingReferences(body, repo: repo) == [7])
    }

    @Test(arguments: [
        "See #7", "Closes other/app#7", "Closes https://github.com/other/app/issues/7", "prefixes #7",
        "<!-- Closes #7 -->", "`Closes #7`", "```\nCloses #7\n```", "Closes #7a", "",
    ])
    func otherMentionsAreIgnored(body: String) {
        #expect(DispatchLinks.closingReferences(body, repo: repo).isEmpty)
    }

    @Test func branchCountsOnlyFromTheSameRepo() {
        #expect(DispatchLinks.branchIssue("mam/54-widget") == 54)
        #expect(DispatchLinks.branchIssue("mam/54") == nil)
        #expect(DispatchLinks.branchIssue("x/mam/54-a") == nil)
        let own = DispatchPull(number: 1, url: "", branch: "mam/5-a", headRepo: "Octo/App")
        let fork = DispatchPull(number: 2, url: "", branch: "mam/5-a", headRepo: "evil/app")
        let issues = [DispatchIssue(number: 5, title: "", url: "")]
        #expect(DispatchLinks.assign([own, fork], to: issues, repo: repo) == [5: [own]])
    }

    @Test func onePullMayCloseSeveralIssuesAndOneIssueHaveSeveralPulls() {
        let issues = [1, 2].map { DispatchIssue(number: $0, title: "", url: "") }
        let both = DispatchPull(number: 10, url: "", body: "Closes #1, closes #2, closes #99")
        let second = DispatchPull(number: 11, url: "", body: "Fixes #1")
        let result = DispatchLinks.assign([both, second], to: issues, repo: repo)
        #expect(result[1] == [both, second])
        #expect(result[2] == [both])
        #expect(result[99] == nil)
    }

    // MARK: - Antworten

    @Test func pullRequestsAreRemovedFromTheIssueList() throws {
        let issues = try GitHubAPI.issues(from: json([issueJSON(1), issueJSON(2, isPull: true), ["broken": 1]]))
        #expect(issues.map(\.number) == [1])
        #expect(throws: DispatchProblem.invalidResponse) { try GitHubAPI.issues(from: Data("{}".utf8)) }
    }

    @Test func pullsAreParsedAlsoWithoutBodyAndHeadRepo() throws {
        let pulls = try GitHubAPI.pulls(from: json([pullJSON(3, from: nil, draft: true)]))
        #expect(pulls == [DispatchPull(
            number: 3, url: "https://github.com/octo/app/pull/3", isDraft: true, branch: "feature", sha: sha
        )])
    }

    @Test func claimNeedsTheMarker() throws {
        #expect(try GitHubAPI.claim(from: json([["body": "x <!-- my-ai-manager:claim=a -->"]])))
        #expect(try !GitHubAPI.claim(from: json([["body": "Dispatch is working"], ["body": NSNull()]])))
    }

    @Test func workflowRunsCountOnlyTheirNewestAttempt() throws {
        func ci(_ runs: [[String: Any]]) throws -> DispatchCI {
            try GitHubAPI.runs(from: json(["total_count": runs.count, "workflow_runs": runs]))
        }
        #expect(try ci([]) == .none)
        #expect(try ci([runJSON()]) == .passing)
        #expect(try ci([runJSON(status: "in_progress", conclusion: nil)]) == .pending)
        #expect(try ci([runJSON(conclusion: "cancelled")]) == .none)
        #expect(try ci([runJSON(conclusion: "skipped")]) == .none)
        #expect(try ci([runJSON(conclusion: "timed_out")]) == .failed)
        #expect(try ci([runJSON(number: 1, conclusion: "failure"), runJSON(number: 2)]) == .passing)
        #expect(try ci([runJSON(attempt: 1, conclusion: "failure"), runJSON(attempt: 2)]) == .passing)
        #expect(try ci([runJSON(workflow: 1, conclusion: "failure"), runJSON(workflow: 2, number: 9)]) == .failed)
        #expect(try ci([runJSON(event: "push", conclusion: "failure"), runJSON(number: 2)]) == .failed)
    }

    @Test func commitStatus() throws {
        func ci(_ state: String, _ count: Int) throws -> DispatchCI {
            try GitHubAPI.status(from: json(["state": state, "total_count": count]))
        }
        #expect(try ci("pending", 0) == .none)
        #expect(try ci("pending", 1) == .pending)
        #expect(try ci("success", 1) == .passing)
        #expect(try ci("failure", 2) == .failed)
        #expect(DispatchCI.combined(.passing, .failed) == .failed)
        #expect(DispatchCI.combined(.pending, .passing) == .pending)
        #expect(DispatchCI.combined(.none, .passing) == .passing)
        #expect(DispatchCI.combined(.none, .none) == .none)
    }

    // MARK: - Anfragen

    @Test func requestsAreOnlyEverGetToTheAPI() throws {
        let urls = [
            GitHubAPI.issuesURL(repo), GitHubAPI.pullsURL(repo), GitHubAPI.commentsURL(repo, issue: 3),
            GitHubAPI.runsURL(repo, sha: sha), GitHubAPI.statusURL(repo, sha: sha), GitHubAPI.repositoriesURL,
        ]
        for url in urls {
            let request = try #require(GitHubAPI.request(url, token: testToken))
            #expect(request.httpMethod == "GET")
            #expect(request.httpBody == nil)
            #expect(request.url?.scheme == "https")
            #expect(request.url?.host() == "api.github.com")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(testToken)")
            #expect(request.value(forHTTPHeaderField: "If-None-Match") == nil)
            #expect(!url.absoluteString.contains(testToken))
        }
        #expect(GitHubAPI.issuesURL(repo).absoluteString
            == "https://api.github.com/repos/octo/app/issues?labels=ai-mgr&state=open&per_page=100")
        let conditional = GitHubAPI.request(urls[0], token: testToken, etag: #"W/"x""#)
        #expect(conditional?.value(forHTTPHeaderField: "If-None-Match") == #"W/"x""#)
    }

    @Test(arguments: [
        "http://api.github.com/x", "https://github.com/x", "https://api.github.com.evil.com/x",
        "https://evil.com/api.github.com", "https://user@api.github.com/x", "https://api.github.com:8443/x",
    ])
    func foreignAddressesGetNoRequestAndNoRedirect(text: String) throws {
        let url = try #require(URL(string: text))
        #expect(GitHubAPI.request(url, token: testToken) == nil)
        let original = try #require(GitHubAPI.request(GitHubAPI.repositoriesURL, token: testToken))
        #expect(GitHubAPI.redirect(from: original, to: url) == nil)
        #expect(GitHubAPI.nextPage("<\(text)>; rel=\"next\"") == nil)
    }

    @Test func redirectsWithinTheAPIKeepTheRequest() throws {
        let original = try #require(GitHubAPI.request(GitHubAPI.pullsURL(repo), token: testToken, etag: "e"))
        let target = try #require(URL(string: "https://api.github.com/repositories/1/pulls"))
        let redirected = try #require(GitHubAPI.redirect(from: original, to: target))
        #expect(redirected.url == target)
        #expect(redirected.httpMethod == "GET")
        #expect(redirected.allHTTPHeaderFields == original.allHTTPHeaderFields)
    }

    @Test func nextPageComesFromTheLinkHeader() {
        let link = "<https://api.github.com/x?page=1>; rel=\"prev\", <https://api.github.com/x?page=3>; rel=\"next\", <https://api.github.com/x?page=9>; rel=\"last\""
        #expect(GitHubAPI.nextPage(link)?.absoluteString == "https://api.github.com/x?page=3")
        #expect(GitHubAPI.nextPage("<https://api.github.com/x>; rel=\"last\"") == nil)
        #expect(GitHubAPI.nextPage(nil) == nil)
    }

    @Test(arguments: [
        "http://github.com/a", "https://github.com.evil.com/a", "https://evil.com/github.com",
        "https://www.github.com/a", "https://api.github.com/a", "https://x@github.com/a",
        "https://github.com:444/a", "file:///etc/passwd", "javascript:alert(1)", "",
    ])
    func foreignLinksAreNeverOpened(text: String) {
        #expect(GitHubLink.url(text) == nil)
    }

    @Test func linkPrefersThePullAndFallsBackToTheIssue() {
        let pull = "https://github.com/octo/app/pull/2"
        #expect(entry(1, pull: pull).link?.absoluteString == pull)
        #expect(entry(1).link?.absoluteString == "https://github.com/octo/app/issues/1")
        #expect(entry(1, pull: "https://evil.com").link?.absoluteString == "https://github.com/octo/app/issues/1")
    }

    // MARK: - Token

    @Test func onlyFineGrainedTokensAreAccepted() {
        #expect(GitHubToken.normalized("  \(testToken)\n") == testToken)
        #expect(GitHubToken.normalized("ghp_0123456789012345678901234567890123") == nil)
        #expect(GitHubToken.normalized("github_pat_short") == nil)
        #expect(GitHubToken.normalized("github_pat_0000000000 0000000000000") == nil)
    }

    @Test func tokenStateNeverCarriesTheToken() throws {
        let store = MemoryTokenStore()
        #expect(TokenState(store.read(allowsInteraction: false)) == .missing)
        try store.save(testToken)
        #expect(TokenState(store.read(allowsInteraction: false)) == .available)
        try store.delete()
        #expect(TokenState(store.read(allowsInteraction: false)) == .missing)
        #expect(TokenState(.locked) == .locked)
    }

    // MARK: - Geometrie und Klick

    @Test func onlyAFixedNumberOfEntriesIsShown() {
        #expect(DispatchWidgetGeometry.overflow(count: 5, style: .wide) == 2)
        #expect(DispatchWidgetGeometry.overflow(count: 2, style: .wide) == 0)
        #expect(DispatchWidgetGeometry.overflow(count: 5, style: .small) == 4)
        #expect(DispatchWidgetGeometry.frames(style: .wide, count: 9, size: 50).count == 3)
        #expect(DispatchWidgetGeometry.frames(style: .small, count: 0, size: 50).isEmpty)
    }

    @Test(arguments: [24.0, 48, 128], [1, 2, 3, 7])
    func hitAreasLieInsideTheTileAndDoNotOverlap(size: CGFloat, count: Int) {
        for style in DispatchStyle.allCases {
            let frames = DispatchWidgetGeometry.frames(style: style, count: count, size: size)
            let tile = CGRect(x: 0, y: 0, width: style.widthFactor * size, height: size)
            for (index, frame) in frames.enumerated() {
                #expect(tile.insetBy(dx: -0.001, dy: -0.001).contains(frame))
                let center = CGPoint(x: frame.midX, y: frame.midY)
                #expect(DispatchWidgetGeometry.index(at: center, style: style, count: count, size: size) == index)
                for other in frames.dropFirst(index + 1) {
                    let overlap = frame.intersection(other)
                    #expect(overlap.isNull || overlap.height < 0.001)
                }
            }
        }
    }

    @Test func aClickTriggersExactlyOneAction() throws {
        let size: CGFloat = 100
        let entries = [entry(1, pull: "https://github.com/octo/app/pull/2"), entry(3)]
        let board = DispatchDisplay.board(entries, isOutdated: false, problem: nil)
        let frames = DispatchWidgetGeometry.frames(style: .wide, count: 2, size: size)
        func click(_ display: DispatchDisplay, _ point: CGPoint?) -> DispatchClick {
            DispatchClick.action(display, style: .wide, at: point, size: size)
        }
        #expect(click(board, CGPoint(x: frames[0].midX, y: frames[0].midY))
            == .open(try #require(URL(string: "https://github.com/octo/app/pull/2"))))
        #expect(click(board, CGPoint(x: frames[1].midX, y: frames[1].midY))
            == .open(try #require(URL(string: "https://github.com/octo/app/issues/3"))))
        // Neben den Zeilen, etwa auf dem Restzähler, und ohne Stelle geschieht nichts.
        #expect(click(board, CGPoint(x: 390, y: 50)) == .nothing)
        #expect(click(board, CGPoint(x: 100, y: 2)) == .nothing)
        #expect(click(board, nil) == .nothing)
        #expect(click(.notice(.chooseRepos), nil) == .editWidget)
        for notice in [DispatchNotice.missingToken, .keychainLocked, .invalidToken] {
            #expect(click(.notice(notice), nil) == .openSettings)
        }
        for notice in [DispatchNotice.loading, .empty, .problem(.offline)] {
            #expect(click(.notice(notice), nil) == .nothing)
        }
    }

    // MARK: - Anzeige

    private let options = DispatchOptions(repos: [repo])

    private func cache(
        _ entries: [DispatchEntry]?, age: TimeInterval = 0, problem: DispatchProblem? = nil,
        block: DispatchBlock? = nil
    ) -> DispatchCache {
        var value = DispatchRepoCache()
        value.board = entries.map { DispatchBoard(fetched: now - age, entries: $0) }
        value.problem = problem
        return DispatchCache(repos: [repo.key: value], block: block)
    }

    private func display(_ cache: DispatchCache, token: TokenState = .available) -> DispatchDisplay {
        DispatchDisplay.make(options: options, token: token, cache: cache, now: now)
    }

    @Test func missingReposComeBeforeTheToken() {
        #expect(DispatchDisplay.make(options: DispatchOptions(), token: .missing, cache: DispatchCache(), now: now)
            == .notice(.chooseRepos))
    }

    @Test func tokenProblemsComeBeforeData() {
        let data = cache([entry(1)])
        #expect(display(data, token: .unread) == .notice(.loading))
        #expect(display(data, token: .missing) == .notice(.missingToken))
        #expect(display(data, token: .locked) == .notice(.keychainLocked))
        let rejected = cache([entry(1)], block: DispatchBlock(until: now - 1, problem: .unauthorized))
        #expect(display(rejected) == .notice(.invalidToken))
    }

    @Test func loadingEmptyAndProblems() {
        #expect(display(DispatchCache()) == .notice(.loading))
        #expect(display(cache([])) == .notice(.empty))
        #expect(display(cache(nil, problem: .offline)) == .notice(.problem(.offline)))
        #expect(display(cache(nil, block: DispatchBlock(until: now + 60, problem: .rateLimited)))
            == .notice(.problem(.rateLimited)))
    }

    @Test func oldOrFailedDataIsMarked() {
        let entries = [entry(1)]
        #expect(display(cache(entries)) == .board(entries, isOutdated: false, problem: nil))
        #expect(display(cache(entries, age: DispatchDisplay.staleAfter))
            == .board(entries, isOutdated: true, problem: nil))
        #expect(display(cache(entries, problem: .offline))
            == .board(entries, isOutdated: true, problem: .offline))
        let expired = DispatchBlock(until: now - 1, problem: .rateLimited)
        #expect(display(cache(entries, block: expired)) == .board(entries, isOutdated: false, problem: nil))
    }
}

struct DispatchRefreshTests {
    // MARK: - Zeitplan

    private func state(attempt: TimeInterval?, retry: TimeInterval? = nil, problem: DispatchProblem? = nil) -> DispatchRepoCache {
        var state = DispatchRepoCache()
        state.lastAttempt = attempt.map { now + $0 }
        state.retryAt = retry.map { now + $0 }
        state.problem = problem
        return state
    }

    @Test func minimumIntervalPerRepo() {
        func due(_ age: TimeInterval) -> Bool {
            DispatchSchedule.isDue(state(attempt: -age), block: nil, now: now)
        }
        #expect(DispatchSchedule.isDue(nil, block: nil, now: now))
        #expect(!due(0))
        #expect(!due(DispatchSchedule.minimumInterval - 1))
        #expect(due(DispatchSchedule.minimumInterval))
        // Uhr zurückgestellt.
        #expect(due(-3600))
    }

    @Test func pauseAfterAFailure() {
        let offline = state(attempt: 0, retry: 60, problem: .offline)
        #expect(!DispatchSchedule.isDue(offline, block: nil, now: now + 59))
        #expect(DispatchSchedule.isDue(offline, block: nil, now: now + 60))
        let absurd = state(attempt: 0, retry: 100_000, problem: .offline)
        #expect(DispatchSchedule.isDue(absurd, block: nil, now: now))
    }

    @Test func aBlockStopsEveryRepoAndTheLongestWaitingGoesFirst() {
        let other = DispatchRepo("octo/other")!
        let cache = DispatchCache(repos: [repo.key: state(attempt: -500)])
        #expect(DispatchSchedule.due([repo, other, repo], cache: cache, now: now) == [other, repo])
        var blocked = cache
        blocked.block = DispatchBlock(until: now + 10, problem: .rateLimited)
        #expect(DispatchSchedule.due([repo, other], cache: blocked, now: now).isEmpty)
        #expect(DispatchSchedule.due([repo, other], cache: blocked, now: now + 10).count == 2)
    }

    @Test func rateLimitsBecomeBlocks() {
        func block(_ status: Int, _ headers: [String: String] = [:], body: String = "") -> DispatchBlock? {
            DispatchSchedule.block(
                after: GitHubResponse(status: status, headers: headers, body: Data(body.utf8)), now: now
            )
        }
        let reset = String(Int(now.timeIntervalSince1970) + 900)
        #expect(block(200, ["X-RateLimit-Remaining": "12", "X-RateLimit-Reset": reset]) == nil)
        #expect(block(200, ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": reset])
            == DispatchBlock(until: now + 900, problem: .rateLimited))
        #expect(block(403, ["x-ratelimit-remaining": "0", "x-ratelimit-reset": reset])?.until == now + 900)
        #expect(block(403, ["Retry-After": "30"])?.until == now + 30)
        #expect(block(429, ["Retry-After": "120"])?.until == now + 120)
        #expect(block(429, ["Retry-After": "999999"])?.until == now + DispatchSchedule.maxDelay)
        #expect(block(429)?.until == now + DispatchSchedule.secondaryDelay)
        #expect(block(403, body: "You have exceeded a secondary rate limit.")?.problem == .rateLimited)
        #expect(block(403, body: "Resource not accessible by personal access token") == nil)
        #expect(block(404) == nil)
        #expect(block(401) == DispatchBlock(until: now + DispatchSchedule.unauthorizedDelay, problem: .unauthorized))
    }

    // MARK: - Abrufkette

    @Test func aCompleteRefresh() async {
        let github = standardGitHub()
        let result = await github.fetcher().refresh(repo, cache: DispatchRepoCache())
        #expect(result.block == nil)
        #expect(result.repo.problem == nil)
        #expect(result.repo.lastAttempt == now)
        #expect(result.repo.board?.fetched == now)
        #expect(result.repo.board?.entries.map(\.state) == [.ciFailed, .running])
        #expect(result.repo.board?.entries.first?.pullNumber == 10)
        #expect(github.paths == [
            "/repos/octo/app/issues", "/repos/octo/app/pulls", "/repos/octo/app/actions/runs",
            "/repos/octo/app/commits/\(sha)/status", "/repos/octo/app/issues/2/comments",
        ])
        #expect(github.requests.allSatisfy { $0.httpMethod == "GET" })
        #expect(github.requests[2].url?.query()?.contains("head_sha=\(sha)") == true)
    }

    @Test func notModifiedReusesTheStoredAnswers() async throws {
        let github = standardGitHub()
        let first = await github.fetcher().refresh(repo, cache: DispatchRepoCache())
        // Wie nach einem Neustart: aus der Datei gelesen.
        let stored = try JSONDecoder().decode(DispatchRepoCache.self, from: JSONEncoder().encode(first.repo))
        let second = await github.fetcher().refresh(repo, cache: stored)
        #expect(second.repo.board == first.repo.board)
        #expect(second.repo.problem == nil)
        let repeated = github.requests.dropFirst(5)
        // Die Kommentare eines unveränderten Issues werden nicht erneut gelesen.
        #expect(repeated.count == 4)
        #expect(repeated.map { $0.value(forHTTPHeaderField: "If-None-Match") } == ["i", "p", "r", "s"])
        #expect(!String(decoding: try JSONEncoder().encode(second.repo), as: UTF8.self).contains(testToken))
    }

    @Test func commentsAreReadAgainAfterAChange() async {
        var cache = DispatchRepoCache()
        cache.claims["2"] = DispatchClaim(updatedAt: "older", isClaimed: false)
        cache.claims["77"] = DispatchClaim(updatedAt: "older", isClaimed: true)
        let github = standardGitHub()
        let result = await github.fetcher().refresh(repo, cache: cache)
        #expect(github.paths.contains("/repos/octo/app/issues/2/comments"))
        #expect(!github.paths.contains("/repos/octo/app/issues/1/comments"))
        #expect(result.repo.claims.keys.sorted() == ["2"])
        #expect(result.repo.claims["2"]?.isClaimed == true)
    }

    @Test func commentLookupsAreLimitedPerRefresh() async {
        let github = FakeGitHub { path, _ in
            if path.hasSuffix("/issues") { return ok((1...30).map { issueJSON($0) }) }
            return ok([Any]())
        }
        let result = await github.fetcher().refresh(repo, cache: DispatchRepoCache())
        #expect(github.paths.filter { $0.hasSuffix("/comments") }.count == DispatchFetcher.commentLimit)
        #expect(result.repo.board?.entries.count == 30)
    }

    @Test func noIssuesNeedNoFurtherRequests() async {
        let github = FakeGitHub { _, _ in ok([Any]()) }
        let result = await github.fetcher().refresh(repo, cache: DispatchRepoCache())
        #expect(github.paths == ["/repos/octo/app/issues"])
        #expect(result.repo.board?.entries == [])
    }

    @Test func paginationFollowsTheLinkUpToALimit() async {
        let github = FakeGitHub { path, request in
            guard path.hasSuffix("/issues") else { return ok([Any]()) }
            // Die erste Adresse nennt keine Seite; jede Antwort verweist auf eine weitere.
            let query = request.url!.query()!
            let page = query.hasPrefix("page=") ? Int(query.dropFirst(5))! : 1
            let link = "<https://api.github.com/repos/octo/app/issues?page=\(page + 1)>; rel=\"next\""
            return ok([issueJSON(page)], ["Link": link])
        }
        let result = await github.fetcher().refresh(repo, cache: DispatchRepoCache())
        #expect(github.paths.filter { $0.hasSuffix("/issues") }.count == GitHubAPI.maxPages)
        #expect(result.repo.board?.entries.count == GitHubAPI.maxPages)
    }

    @Test func notModifiedPagesRememberTheNextPage() async {
        let next = "https://api.github.com/repos/octo/app/issues?page=2"
        let github = FakeGitHub { path, request in
            if request.value(forHTTPHeaderField: "If-None-Match") != nil { return GitHubResponse(status: 304) }
            if path.hasSuffix("/pulls") || path.hasSuffix("/comments") { return ok([Any]()) }
            return request.url!.query() == "page=2"
                ? ok([issueJSON(2)], etag: "two")
                : ok([issueJSON(1)], etag: "one", ["Link": "<\(next)>; rel=\"next\""])
        }
        let first = await github.fetcher().refresh(repo, cache: DispatchRepoCache())
        let second = await github.fetcher().refresh(repo, cache: first.repo)
        #expect(second.repo.board?.entries.map(\.number).sorted() == [1, 2])
    }

    @Test(arguments: [
        (403, DispatchProblem.forbidden, DispatchSchedule.deniedDelay),
        (404, .notFound, DispatchSchedule.deniedDelay),
        (410, .notFound, DispatchSchedule.deniedDelay),
        (502, .unavailable, DispatchSchedule.unavailableDelay),
        (301, .invalidResponse, DispatchSchedule.unavailableDelay),
    ])
    func failuresPauseTheRepoAndKeepTheBoard(status: Int, problem: DispatchProblem, delay: TimeInterval) async {
        var cache = DispatchRepoCache()
        cache.board = DispatchBoard(fetched: now - 500, entries: [entry(1)])
        let github = FakeGitHub { _, _ in GitHubResponse(status: status) }
        let result = await github.fetcher().refresh(repo, cache: cache)
        #expect(result.repo.problem == problem)
        #expect(result.repo.retryAt == now + delay)
        #expect(result.repo.lastAttempt == now)
        #expect(result.repo.board == cache.board)
        #expect(result.block == nil)
    }

    @Test func networkErrorsPauseShortly() async {
        let github = FakeGitHub { _, _ in throw URLError(.notConnectedToInternet) }
        let result = await github.fetcher().refresh(repo, cache: DispatchRepoCache())
        #expect(result.repo.problem == .offline)
        #expect(result.repo.retryAt == now + DispatchSchedule.offlineDelay)
    }

    @Test(arguments: [401, 429])
    func blocksEndTheChainWithoutBlamingTheRepo(status: Int) async {
        let github = FakeGitHub { _, _ in GitHubResponse(status: status, headers: ["Retry-After": "40"]) }
        let result = await github.fetcher().refresh(repo, cache: DispatchRepoCache())
        #expect(github.requests.count == 1)
        #expect(result.block?.problem == (status == 401 ? .unauthorized : .rateLimited))
        #expect(result.repo == DispatchRepoCache())
    }

    @Test func nothingIsSentAfterTheLastAllowedRequest() async {
        let github = FakeGitHub { _, _ in ok([issueJSON(1)], ["X-RateLimit-Remaining": "0"]) }
        let result = await github.fetcher().refresh(repo, cache: DispatchRepoCache())
        #expect(github.requests.count == 1)
        #expect(result.block?.problem == .rateLimited)
        #expect(result.repo.board == nil)
    }

    @Test(arguments: [0, 1, 3])
    func stoppingEndsTheChainBeforeTheNextRequest(allowed: Int) async {
        let github = standardGitHub()
        let counter = Counter()
        let result = await github.fetcher(mayContinue: { await counter.next() <= allowed })
            .refresh(repo, cache: DispatchRepoCache())
        #expect(github.requests.count == allowed)
        #expect(result.repo.board == nil)
        #expect(result.repo.lastAttempt == nil)
        #expect(result.repo.problem == nil)
        // Gelesenes bleibt für den nächsten Takt erhalten.
        #expect(result.repo.pages.count == allowed)
    }

    @Test func aCancelledRequestIsNoFailure() async {
        let github = FakeGitHub { _, _ in throw URLError(.cancelled) }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await github.fetcher().refresh(repo, cache: DispatchRepoCache())
        }
        let result = await task.value
        #expect(result.repo == DispatchRepoCache())
    }

    @Test func repositoriesTheTokenCanSee() async {
        let github = FakeGitHub { _, _ in ok([["full_name": "octo/app"], ["full_name": "bad name"]]) }
        let result = await github.fetcher().repositories()
        #expect(result.repos == .success([repo]))
        #expect(github.paths == ["/user/repos"])
        let denied = await FakeGitHub { _, _ in GitHubResponse(status: 401) }.fetcher().repositories()
        #expect(denied.repos == .failure(.unauthorized))
        #expect(denied.block?.problem == .unauthorized)
    }
}

private actor Counter {
    private var value = 0
    func next() -> Int {
        value += 1
        return value
    }
}
