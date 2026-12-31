import Foundation

struct HTMLSessionReportRenderer: SessionReportRendering {

    private enum DetailTab: String, CaseIterable {
        case summary
        case request
        case response
        case timing

        var title: String { rawValue.capitalized }
    }

    private static let longBodyLineThreshold = 18
    private static let longBodyCharacterThreshold = 1_800
    private static let longHeaderValueThreshold = 120
    private static let slowDurationMs = 1_000
    private static let verySlowDurationMs = 3_000

    let fileExtension = "html"
    var sdkVersion = DiagnosticSDKVersion.current

    func renderDocumentStart(_ summary: SessionReportSummary) -> String {
        let hostChips = summary.hosts.map { host in
            "<button type=\"button\" class=\"chip\" data-filter=\"host:\(escaped(host.name))\" aria-pressed=\"false\">\(escaped(host.name))<span class=\"chip-count\">\(host.requestCount)</span></button>"
        }.joined()
        let screenLinks = summary.screens.map { screen in
            "<a class=\"chip\" href=\"#screen-\(screen.number)\"><span class=\"chip-number\">\(screen.number)</span>\(escaped(screen.shortName))<span class=\"chip-count\">\(screen.requestCount)</span></a>"
        }.joined()
        let screenNavigation = summary.screens.count > 1
            ? "<nav class=\"screen-nav\" aria-label=\"Screens\"><div class=\"chip-row\">\(screenLinks)</div></nav>"
            : ""
        return """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <meta name="color-scheme" content="light dark">
        <title>Network Session Report</title>
        <script>document.documentElement.classList.add('js')</script>
        <style>\(Self.styleSheet)</style>
        </head>
        <body>
        <div class="page" id="top">
        <header class="report-header">
        <p class="eyebrow">Network session report</p>
        <h1>\(escaped(summary.startedAtText))</h1>
        <p class="overview">
        \(overviewMarkup(value: summary.requestCount, label: SessionReportCountFormatting.noun("request", count: summary.requestCount)))
        \(overviewMarkup(value: summary.failedRequestCount, label: "failed", isAlert: summary.failedRequestCount > 0))
        \(overviewMarkup(value: summary.screens.count, label: SessionReportCountFormatting.noun("screen", count: summary.screens.count)))
        \(overviewMarkup(value: summary.hosts.count, label: SessionReportCountFormatting.noun("host", count: summary.hosts.count)))
        </p>
        \(detailsMarkup(of: summary.details))
        </header>
        <div class="toolbar js-only">
        <input id="search" type="search" placeholder="Search path, host, method, status…" autocomplete="off" autocapitalize="off" spellcheck="false">
        <div class="chip-row" role="group" aria-label="Filters">
        <button type="button" class="chip" data-filter="all" aria-pressed="true">All<span class="chip-count">\(summary.requestCount)</span></button>
        <button type="button" class="chip chip-alert" data-filter="failures" aria-pressed="false">Failures<span class="chip-count">\(summary.failedRequestCount)</span></button>
        \(hostChips)
        <span class="visible-count" id="visible-count">\(SessionReportCountFormatting.text(count: summary.requestCount, noun: "request"))</span>
        </div>
        </div>
        \(screenNavigation)
        <main>

        """
    }

    func renderScreenStart(_ screen: SessionReportScreenHeader) -> String {
        let moduleName = screen.name == screen.shortName
            ? ""
            : "<span class=\"screen-module\">\(escaped(screen.name))</span>"
        return """
        <section class="screen" id="screen-\(screen.number)">
        <header class="screen-header">
        <span class="screen-number">\(screen.number)</span>
        <h2>\(escaped(screen.shortName))</h2>
        <span class="screen-meta">\(escaped(screen.enteredAtText)) · \(escaped(screen.requestCountText))</span>
        \(moduleName)
        </header>
        <div class="entry-list">

        """
    }

    func renderEntry(_ entry: SessionReportEntry) -> String {
        let searchText = "\(entry.method) \(entry.url) \(entry.status.label)".lowercased()
        let tabs = availableTabs(of: entry)
        let tabButtons = tabs.map { tab in
            "<button type=\"button\" class=\"tab\" role=\"tab\" data-action=\"select-tab\" data-tab=\"\(tab.rawValue)\" aria-selected=\"\(tab == .summary)\">\(tab.title)</button>"
        }.joined()
        let panels = tabs.map { tab in
            "<section class=\"panel\(tab == .summary ? " is-active" : "")\" data-panel=\"\(tab.rawValue)\" role=\"tabpanel\"><h3 class=\"panel-title\">\(tab.title)</h3>\(panelContent(of: tab, for: entry))</section>"
        }.joined(separator: "\n")
        return """
        <details class="entry" id="request-\(entry.number)" data-search="\(escaped(searchText))" data-host="\(escaped(entry.host))" data-failure="\(entry.status.isFailure)" data-url="\(escaped(entry.url))" data-base-url="\(escaped(entry.urlParts?.baseURL ?? entry.url))" data-curl="\(escaped(entry.curlCommand))">
        <summary>
        <div class="row-main"><span class="method method-\(methodClass(of: entry.method))">\(escaped(entry.method))</span><span class="row-path">\(escaped(entry.urlParts?.path ?? entry.pathAndQuery))</span></div>
        <div class="row-meta"><span class="status status-\(statusClass(of: entry.status))">\(escaped(entry.status.label))</span><span class="duration \(durationClass(of: entry.durationMs))">\(escaped(entry.durationText))</span>\(queryCountMarkup(entry))<span>\(escaped(entry.host))</span><span class="row-number">#\(entry.number)</span></div>
        </summary>
        <div class="entry-content">
        <div class="tabs js-only" role="tablist">\(tabButtons)</div>
        \(panels)
        </div>
        </details>

        """
    }

    func renderScreenEnd() -> String {
        "</div>\n</section>\n"
    }

    func renderDocumentEnd() -> String {
        """
        </main>
        <p class="footer">Generated by DiagnosticSDK \(escaped(sdkVersion))</p>
        </div>
        <a class="to-top js-only" id="to-top" href="#top" aria-label="Back to top">↑</a>
        <div class="toast" id="toast" role="status">Copied</div>
        <script>\(Self.script)</script>
        </body>
        </html>

        """
    }

    private func detailsMarkup(of details: SessionDetailsContent) -> String {
        let headline = details.headline.isEmpty ? "" : "<p class=\"session-headline\">\(escaped(details.headline))</p>"
        let groups = details.groups.map { group in
            let rows = group.rows.map { row in
                "<div><dt>\(escaped(row.title))</dt><dd\(classAttribute(row.isMissing ? "is-missing" : nil))>\(escaped(row.value))</dd></div>"
            }.joined()
            return "<section class=\"info-group\"><h2>\(escaped(group.role.rawValue))</h2><dl>\(rows)</dl></section>"
        }.joined()
        return "\(headline)<details class=\"session-info\"><summary>Session details</summary><div class=\"info-groups\">\(groups)</div></details>"
    }

    private func overviewMarkup(value: Int, label: String, isAlert: Bool = false) -> String {
         "<span class=\"overview-item\(isAlert ? " is-alert" : "")\"><strong>\(value)</strong> \(label)</span>"
    }

    private func queryCountMarkup(_ entry: SessionReportEntry) -> String {
        guard let parameterCount = entry.urlParts?.queryParameters.count, parameterCount > 0 else { return "" }
        return "<span>\(SessionReportCountFormatting.text(count: parameterCount, noun: "param"))</span>"
    }

    private func availableTabs(of entry: SessionReportEntry) -> [DetailTab] {
        DetailTab.allCases.filter { $0 != .timing || !entry.timingRows.isEmpty }
    }

    private func panelContent(of tab: DetailTab, for entry: SessionReportEntry) -> String {
        switch tab {
        case .summary: return summaryPanel(entry)
        case .request: return requestPanel(entry.request)
        case .response: return responsePanel(entry.response)
        case .timing: return timingPanel(entry)
        }
    }

    private func summaryPanel(_ entry: SessionReportEntry) -> String {
        let facts = [
            factMarkup(label: "Status", value: entry.status.label, valueClass: "status-text-\(statusClass(of: entry.status))"),
            factMarkup(label: "Duration", value: entry.durationText, valueClass: durationClass(of: entry.durationMs)),
            factMarkup(label: "Response", value: entry.response?.bodyTitle ?? "—"),
            factMarkup(label: "Started", value: entry.startedAtText)
        ].joined()
        let error = entry.errorDescription.map {
            "<div class=\"error-box\"><strong>Error</strong><p>\(escaped($0))</p></div>"
        } ?? ""
        return """
        <dl class="facts">\(facts)</dl>
        \(error)
        \(urlBlock(entry))
        <div class="actions js-only">
        <button type="button" class="action" data-action="copy-url">Copy URL</button>
        <button type="button" class="action" data-action="copy-base-url">Copy base URL</button>
        <button type="button" class="action" data-action="copy-curl">Copy cURL</button>
        </div>
        """
    }

    private func factMarkup(label: String, value: String, valueClass: String? = nil) -> String {
        "<div class=\"fact\"><dt>\(label)</dt><dd\(classAttribute(valueClass))>\(escaped(value))</dd></div>"
    }

    private func classAttribute(_ className: String?) -> String {
        guard let className, !className.isEmpty else { return "" }
        return " class=\"\(className)\""
    }

    private func urlBlock(_ entry: SessionReportEntry) -> String {
        let fullURL = "<p class=\"url-full\">\(escaped(entry.url))</p>"
        guard let parts = entry.urlParts else {
            return "<div class=\"block\"><div class=\"block-header\"><span class=\"block-title\">URL</span></div>\(fullURL)</div>"
        }
        let parameters = parts.queryParameters.isEmpty
            ? ""
            : "<p class=\"group-label\">Query parameters<span class=\"pill\">\(parts.queryParameters.count)</span></p>\(pairsMarkup(parts.queryParameters.map { (name: $0.name, value: $0.value) }))"
        let presentationButtons = [("Parts", "parts"), ("Full", "full")].map { title, presentation in
            "<button type=\"button\" class=\"segment\" data-action=\"present-url\" data-presentation=\"\(presentation)\" aria-pressed=\"\(presentation == "parts")\">\(title)</button>"
        }.joined()
        return """
        <div class="block url-block"><div class="block-header"><span class="block-title">URL</span><div class="segments js-only" role="group" aria-label="URL presentation">\(presentationButtons)</div></div>\(fullURL)<div class="url-parts">\(pairsMarkup([(name: "Base URL", value: parts.baseURL), (name: "Path", value: parts.path)], keyClass: "url-key"))\(parameters)</div></div>
        """
    }

    private func requestPanel(_ message: SessionReportMessage) -> String {
        let blocks = [headersBlock(message.headers), message.hasBody ? bodyBlock(message) : ""]
            .filter { !$0.isEmpty }
        return blocks.isEmpty
            ? "<p class=\"placeholder\">No headers or body.</p>"
            : blocks.joined(separator: "\n")
    }

    private func responsePanel(_ message: SessionReportMessage?) -> String {
        guard let message else { return "<p class=\"placeholder\">No response received.</p>" }
        let body = message.hasBody ? bodyBlock(message) : "<p class=\"placeholder\">No body.</p>"
        return headersBlock(message.headers) + body
    }

    private func timingPanel(_ entry: SessionReportEntry) -> String {
        let rows = entry.timingRows
            .map { "<dt>\(escaped($0.title))</dt><dd>\(escaped($0.value))</dd>" }
            .joined()
        return "<dl class=\"timing\">\(rows)</dl>"
    }

    private func headersBlock(_ headers: [(name: String, value: String)]) -> String {
        guard !headers.isEmpty else { return "" }
        return """
        <details class="block headers"><summary class="block-header"><span class="block-title">Headers</span><span class="pill">\(headers.count)</span><button type="button" class="link js-only" data-action="copy-headers">Copy</button></summary>\(pairsMarkup(headers))</details>
        """
    }

    private func pairsMarkup(_ pairs: [(name: String, value: String)], keyClass: String? = nil) -> String {
        let rows = pairs.map { pair -> String in
            let key = "<dt\(classAttribute(keyClass))>\(escaped(pair.name))</dt>"
            guard pair.value.count > Self.longHeaderValueThreshold else {
                return "\(key)<dd><span class=\"value\">\(escaped(pair.value))</span></dd>"
            }
            return "\(key)<dd class=\"is-long\"><span class=\"value\">\(escaped(pair.value))</span><button type=\"button\" class=\"link js-only\" data-action=\"toggle-value\">Show all \(pair.value.count) characters</button></dd>"
        }.joined()
        return "<dl class=\"pairs\">\(rows)</dl>"
    }

    private func bodyBlock(_ message: SessionReportMessage) -> String {
        let header = "<div class=\"block-header\"><span class=\"block-title\">Body</span><span class=\"muted\">\(escaped(message.bodyTitle))</span>"
        switch message.body {
        case .placeholder(let text):
            return "<div class=\"block\">\(header)</div><p class=\"placeholder\">\(escaped(text))</p></div>"
        case .json(let text), .text(let text):
            let lineCount = text.reduce(into: 1) { count, character in if character == "\n" { count += 1 } }
            let isLong = lineCount > Self.longBodyLineThreshold || text.count > Self.longBodyCharacterThreshold
            let languageAttribute = message.bodySyntax.map { " data-language=\"\($0.rawValue)\"" } ?? ""
            let expandButton = isLong
                ? "<button type=\"button\" class=\"expand js-only\" data-action=\"toggle-body\" data-label=\"Show full body\">Show full body</button>"
                : ""
            return """
            <div class="block">\(header)<button type="button" class="link js-only" data-action="copy-body">Copy</button></div><pre class="code\(isLong ? " is-long" : "")"\(languageAttribute)>\(escapedTextContent(text))</pre>\(expandButton)</div>
            """
        }
    }

    private func methodClass(of method: String) -> String {
        ["GET", "POST", "PUT", "PATCH", "DELETE"].contains(method) ? method.lowercased() : "other"
    }

    private func statusClass(of status: SessionReportStatus) -> String {
        switch status {
        case .success: return "success"
        case .redirection: return "redirection"
        case .clientError: return "client-error"
        case .serverError, .transportFailure: return "server-error"
        case .noResponse: return "neutral"
        }
    }

    private func durationClass(of durationMs: Int?) -> String {
        guard let durationMs else { return "" }
        if durationMs >= Self.verySlowDurationMs { return "is-very-slow" }
        if durationMs >= Self.slowDurationMs { return "is-slow" }
        return ""
    }

    private func escapedTextContent(_ text: String) -> String {
        var escapedText = ""
        escapedText.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": escapedText += "&amp;"
            case "<": escapedText += "&lt;"
            case ">": escapedText += "&gt;"
            default: escapedText.unicodeScalars.append(scalar)
            }
        }
        return escapedText
    }

    private func escaped(_ text: String) -> String {
        var escapedText = ""
        escapedText.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": escapedText += "&amp;"
            case "<": escapedText += "&lt;"
            case ">": escapedText += "&gt;"
            case "\"": escapedText += "&quot;"
            case "'": escapedText += "&#39;"
            default: escapedText.unicodeScalars.append(scalar)
            }
        }
        return escapedText
    }

    private static let styleSheet = """
    :root{--bg:#f2f2f7;--surface:#fff;--surface-alt:#f2f3f6;--text:#14171c;--muted:#6b7280;--border:#e3e5ea;--separator:rgba(60,60,67,.14);--accent:#007aff;--accent-soft:#e5f0ff;--code-bg:#f6f7f9;--json-key:#1f5fae;--json-string:#0d7a3e;--json-number:#b45309;--json-literal:#7c3aed;--json-punctuation:#7a8291;--guide-0:rgba(0,122,255,.45);--guide-1:rgba(52,199,89,.45);--guide-2:rgba(255,149,0,.45);--guide-3:rgba(175,82,222,.45);--guide-4:rgba(255,45,85,.45);--guide-5:rgba(48,176,199,.45);--success:#13753a;--success-bg:#dcf5e5;--redirection:#1d4ed8;--redirection-bg:#dde8fd;--client-error:#9a5b00;--client-error-bg:#fdf0c9;--server-error:#c01f2f;--server-error-bg:#fde2e2;--neutral:#4b5563;--neutral-bg:#eceef2;--radius:12px;--mono:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;--sans:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}
    @media (prefers-color-scheme:dark){:root{--bg:#000;--surface:#1c1c1e;--surface-alt:#2c2c2e;--text:#f2f2f7;--muted:#98989f;--border:#38383a;--separator:rgba(84,84,88,.6);--accent:#0a84ff;--accent-soft:#0b2a4d;--code-bg:#151517;--json-key:#7cb4ff;--json-string:#7ee2a8;--json-number:#f5b971;--json-literal:#c4a7ff;--json-punctuation:#8b93a0;--guide-0:rgba(10,132,255,.5);--guide-1:rgba(48,209,88,.5);--guide-2:rgba(255,159,10,.5);--guide-3:rgba(191,90,242,.5);--guide-4:rgba(255,55,95,.5);--guide-5:rgba(64,200,224,.5);--success:#4ade80;--success-bg:#12301d;--redirection:#93c5fd;--redirection-bg:#172a46;--client-error:#fbbf24;--client-error-bg:#3a2c0a;--server-error:#f87171;--server-error-bg:#3b1517;--neutral:#c7cbd1;--neutral-bg:#2c2c2e}}
    *{box-sizing:border-box}
    html{-webkit-text-size-adjust:100%;scroll-padding-top:110px}
    html:not(.js) .js-only{display:none!important}
    body{margin:0;background:var(--bg);color:var(--text);font:15px/1.45 var(--sans);-webkit-font-smoothing:antialiased}
    button{font-family:var(--sans)}
    .page{max-width:920px;margin:0 auto;padding:max(14px,env(safe-area-inset-top)) max(12px,env(safe-area-inset-right)) 88px max(12px,env(safe-area-inset-left))}
    .report-header{padding:4px 4px 0}
    .eyebrow{margin:0;font-size:11px;font-weight:700;letter-spacing:.08em;text-transform:uppercase;color:var(--accent)}
    h1{margin:2px 0 0;font-size:20px;line-height:1.25}
    .overview{display:flex;flex-wrap:wrap;gap:4px 14px;margin:6px 0 0;font-size:14px;color:var(--muted)}
    .overview strong{color:var(--text);font-weight:700}
    .overview-item.is-alert,.overview-item.is-alert strong{color:var(--server-error)}
    .session-info{margin-top:6px;font-size:13px;color:var(--muted)}
    .session-info>summary{cursor:pointer;color:var(--accent);font-weight:600;list-style:none}
    .session-info>summary::-webkit-details-marker{display:none}
    .session-info>summary::after{content:" ▾"}
    .session-info[open]>summary::after{content:" ▴"}
    .session-headline{margin:6px 0 0;font-size:13px;color:var(--muted);overflow-wrap:anywhere}
    .info-groups{columns:2 260px;column-gap:10px;margin-top:10px}
    .info-group{break-inside:avoid;margin:0 0 10px;padding:10px 12px;border-radius:var(--radius);background:var(--surface)}
    .info-group h2{margin:0 0 4px;font-size:11px;font-weight:700;letter-spacing:.04em;text-transform:uppercase;color:var(--muted)}
    .info-group dl{margin:0}
    .info-group dl>div{display:flex;justify-content:space-between;gap:14px;padding:5px 0}
    .info-group dl>div+div{border-top:.5px solid var(--separator)}
    .info-group dt{flex:none;color:var(--muted)}
    .info-group dd{margin:0;min-width:0;font-weight:600;color:var(--text);text-align:right;overflow-wrap:anywhere}
    .info-group dd.is-missing{font-weight:400;color:var(--muted)}
    .toolbar{position:sticky;top:0;z-index:5;margin:10px -12px 0;padding:8px 12px 6px;background:color-mix(in srgb,var(--bg) 85%,transparent);-webkit-backdrop-filter:saturate(180%) blur(16px);backdrop-filter:saturate(180%) blur(16px);border-bottom:.5px solid var(--separator)}
    #search{width:100%;height:36px;padding:0 12px;border-radius:10px;border:none;background:var(--neutral-bg);color:var(--text);font:15px var(--sans);-webkit-appearance:none;appearance:none}
    #search:focus{outline:2px solid var(--accent);outline-offset:-1px}
    .chip-row{display:flex;align-items:center;gap:6px;overflow-x:auto;padding:6px 1px 2px;scrollbar-width:none;-webkit-overflow-scrolling:touch}
    .chip-row::-webkit-scrollbar{display:none}
    .chip{flex:0 0 auto;display:inline-flex;align-items:center;gap:5px;height:30px;padding:0 11px;border-radius:15px;border:.5px solid var(--border);background:var(--surface);color:var(--text);font:500 13px var(--sans);text-decoration:none;white-space:nowrap;cursor:pointer}
    .chip[aria-pressed=true]{background:var(--accent);border-color:var(--accent);color:#fff}
    .chip[aria-pressed=true] .chip-count{background:rgba(255,255,255,.25);color:#fff}
    .chip-alert[aria-pressed=true]{background:var(--server-error);border-color:var(--server-error)}
    .chip-count{min-width:18px;padding:0 6px;border-radius:9px;background:var(--surface-alt);color:var(--muted);font-size:11px;font-weight:600;text-align:center}
    .chip-number{display:inline-flex;align-items:center;justify-content:center;width:18px;height:18px;border-radius:9px;background:var(--accent-soft);color:var(--accent);font-size:10px;font-weight:700}
    .visible-count{flex:0 0 auto;padding:0 4px;font-size:12px;color:var(--muted);white-space:nowrap}
    .screen-nav{margin-top:8px}
    .screen{margin-top:20px}
    .screen[hidden],.entry[hidden]{display:none}
    .screen-header{display:flex;flex-wrap:wrap;align-items:baseline;gap:2px 8px;margin:0 4px 6px}
    .screen-number{align-self:center;display:inline-flex;align-items:center;justify-content:center;width:22px;height:22px;border-radius:11px;background:var(--accent);color:#fff;font-weight:700;font-size:12px}
    .screen-header h2{margin:0;font-size:17px;line-height:1.25;word-break:break-word}
    .screen-meta{font-size:12px;color:var(--muted)}
    .screen-module{flex-basis:100%;font:11px var(--mono);color:var(--muted);word-break:break-all}
    .entry-list{background:var(--surface);border-radius:var(--radius);overflow:hidden}
    .entry+.entry{border-top:.5px solid var(--separator)}
    .entry>summary{list-style:none;cursor:pointer;padding:10px 14px;-webkit-tap-highlight-color:transparent}
    .entry>summary::-webkit-details-marker{display:none}
    .entry>summary:active,.entry[open]>summary{background:var(--surface-alt)}
    .row-main{display:flex;align-items:baseline;gap:8px;min-width:0}
    .method{flex:0 0 auto;font:700 12px var(--mono);color:var(--neutral)}
    .method-get{color:var(--redirection)}
    .method-post{color:var(--success)}
    .method-put,.method-patch{color:var(--client-error)}
    .method-delete{color:var(--server-error)}
    .row-path{min-width:0;font:600 14px/1.35 var(--mono);overflow-wrap:anywhere;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}
    .row-meta{display:flex;flex-wrap:wrap;align-items:center;gap:2px 10px;margin-top:4px;font-size:12px;color:var(--muted)}
    .row-number{margin-left:auto}
    .status{display:inline-flex;align-items:center;height:20px;padding:0 7px;border-radius:6px;font:700 11px var(--mono);background:var(--neutral-bg);color:var(--neutral);white-space:nowrap}
    .status-success{background:var(--success-bg);color:var(--success)}
    .status-redirection{background:var(--redirection-bg);color:var(--redirection)}
    .status-client-error{background:var(--client-error-bg);color:var(--client-error)}
    .status-server-error{background:var(--server-error-bg);color:var(--server-error)}
    .status-text-success{color:var(--success)}
    .status-text-redirection{color:var(--redirection)}
    .status-text-client-error{color:var(--client-error)}
    .status-text-server-error{color:var(--server-error)}
    .duration{font-weight:600}
    .is-slow{color:var(--client-error)}
    .is-very-slow{color:var(--server-error)}
    .entry-content{padding:10px 14px 14px;border-top:.5px solid var(--separator)}
    .tabs{display:flex;padding:2px;border-radius:9px;background:var(--neutral-bg)}
    .tab{flex:1 1 0;min-width:0;height:30px;padding:0 4px;border:none;border-radius:7px;background:none;color:var(--text);font-size:13px;font-weight:500;cursor:pointer;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
    .tab[aria-selected=true]{background:var(--surface);font-weight:600;box-shadow:0 1px 3px rgba(0,0,0,.12)}
    .js .panel:not(.is-active){display:none}
    .js .panel-title{display:none}
    .panel-title{margin:16px 0 4px;font-size:12px;font-weight:700;letter-spacing:.06em;text-transform:uppercase;color:var(--muted)}
    .panel{padding-top:4px}
    .facts{display:grid;grid-template-columns:1fr 1fr;gap:8px;margin:8px 0 0}
    .fact{padding:8px 10px;border-radius:10px;background:var(--surface-alt);min-width:0}
    .fact dt{font-size:11px;font-weight:600;letter-spacing:.04em;text-transform:uppercase;color:var(--muted)}
    .fact dd{margin:1px 0 0;font-size:14px;font-weight:600;overflow-wrap:anywhere}
    .block{margin-top:14px}
    .block-header{display:flex;align-items:center;gap:8px;min-height:30px;margin-bottom:6px}
    details.block>summary{list-style:none;cursor:pointer;-webkit-tap-highlight-color:transparent}
    details.block>summary::-webkit-details-marker{display:none}
    details.block>summary .block-title::before{content:"";display:inline-block;width:5px;height:5px;margin:0 8px 2px 1px;border-right:1.5px solid var(--muted);border-bottom:1.5px solid var(--muted);transform:rotate(-45deg);transition:transform .15s}
    details.block[open]>summary .block-title::before{transform:rotate(45deg)}
    details.block:not([open])>summary{margin-bottom:0}
    .block-title{font-size:13px;font-weight:700;letter-spacing:.04em;text-transform:uppercase;color:var(--muted)}
    .block-header .link,.block-header .segments{margin-left:auto}
    .muted{color:var(--muted);font-size:12px}
    .pill{display:inline-block;margin-left:6px;padding:0 7px;border-radius:9px;background:var(--surface-alt);color:var(--muted);font-size:11px;font-weight:600;letter-spacing:0;text-transform:none}
    .block-header .pill{margin-left:0}
    .url-full{margin:0;padding:10px 12px;border-radius:10px;background:var(--code-bg);font:12.5px/1.5 var(--mono);overflow-wrap:anywhere;-webkit-user-select:text;user-select:text}
    .js .url-block .url-full{display:none}
    .js.shows-full-url .url-block .url-full{display:block}
    .js.shows-full-url .url-block .url-parts{display:none}
    .url-parts{border-radius:10px;background:var(--code-bg);overflow:hidden}
    html:not(.js) .url-parts{margin-top:8px}
    .group-label{margin:0;padding:8px 12px 0;font-size:11px;font-weight:700;letter-spacing:.04em;text-transform:uppercase;color:var(--muted)}
    .group-label .pill{background:var(--surface)}
    .pairs{display:grid;grid-template-columns:fit-content(45%) minmax(0,1fr);gap:5px 12px;margin:0;padding:8px 12px;border-radius:10px;background:var(--code-bg);font:12.5px/1.45 var(--mono)}
    .url-parts .pairs{padding-bottom:4px}
    .pairs dt{color:var(--json-key);font-weight:600;overflow-wrap:anywhere}
    .pairs dt.url-key{color:var(--muted);font:600 11px/1.9 var(--sans);letter-spacing:.04em;text-transform:uppercase}
    .pairs dd{margin:0;color:var(--json-string);overflow-wrap:anywhere;-webkit-user-select:text;user-select:text}
    .js .pairs dd.is-long:not(.is-expanded) .value{display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}
    .link{border:none;background:none;padding:4px 0;color:var(--accent);font:600 13px var(--sans);cursor:pointer}
    .pairs .link{display:block}
    .segments{display:inline-flex;padding:2px;border-radius:8px;background:var(--neutral-bg)}
    .segment{height:26px;padding:0 10px;border:none;border-radius:6px;background:none;color:var(--muted);font-size:12px;font-weight:600;cursor:pointer}
    .segment[aria-pressed=true]{background:var(--surface);color:var(--text);box-shadow:0 1px 2px rgba(0,0,0,.12)}
    .actions{display:flex;flex-wrap:wrap;gap:6px 16px;margin-top:10px}
    .action{border:none;background:none;padding:6px 0;color:var(--accent);font-size:14px;font-weight:600;cursor:pointer}
    .error-box{margin-top:10px;padding:10px 12px;border-radius:10px;background:var(--server-error-bg);color:var(--server-error)}
    .error-box p{margin:2px 0 0;font:12.5px/1.45 var(--mono);overflow-wrap:anywhere}
    .code{margin:0;padding:10px 12px;border-radius:10px;background:var(--code-bg);font:12.5px/1.5 var(--mono);white-space:pre-wrap;overflow-wrap:anywhere;tab-size:2;-webkit-user-select:text;user-select:text}
    .js .code.is-long:not(.is-expanded){max-height:20em;overflow:hidden;-webkit-mask-image:linear-gradient(180deg,#000 75%,transparent);mask-image:linear-gradient(180deg,#000 75%,transparent)}
    .expand{display:block;width:100%;min-height:40px;border:none;background:none;color:var(--accent);font-size:14px;font-weight:600;cursor:pointer}
    .placeholder{margin:12px 0 0;color:var(--muted);font-style:italic;font-size:14px}
    .timing{display:grid;grid-template-columns:1fr auto;gap:0;margin:8px 0 0;padding:2px 12px;border-radius:10px;background:var(--code-bg);font-size:14px}
    .timing dt,.timing dd{margin:0;padding:8px 0;border-bottom:.5px solid var(--separator)}
    .timing dd{text-align:right;font:600 13px var(--mono)}
    .timing dt:nth-last-of-type(1),.timing dd:last-child{border-bottom:none}
    .json-key{color:var(--json-key)}
    .json-string{color:var(--json-string)}
    .json-number{color:var(--json-number)}
    .json-literal{color:var(--json-literal)}
    .json-punctuation{color:var(--json-punctuation)}
    .block [hidden]{display:none!important}
    .body-bar{display:flex;align-items:center;gap:14px;margin-bottom:6px}
    .body-bar .segments{margin-right:auto}
    .json-tree{padding:6px 8px 8px;border-radius:10px;background:var(--code-bg);font:12.5px/1.5 var(--mono)}
    .tree-row{display:block;width:100%;margin:0;padding:2px 4px 2px 20px;border:none;border-radius:6px;background:none;color:inherit;font:inherit;text-align:left;text-indent:-16px;overflow-wrap:anywhere}
    button.tree-row{cursor:pointer;-webkit-tap-highlight-color:transparent}
    button.tree-row:active{background:var(--surface-alt)}
    .tree-chevron{display:inline-block;width:16px;text-indent:0}
    button.tree-row .tree-chevron::before{content:"";display:inline-block;width:5px;height:5px;margin-left:2px;border-right:1.5px solid var(--muted);border-bottom:1.5px solid var(--muted);transform:rotate(-45deg);transition:transform .15s;vertical-align:2px}
    .tree-node.is-expanded>.tree-row .tree-chevron::before{transform:rotate(45deg)}
    .tree-children{margin-left:8px;padding-left:6px;border-left:2px solid var(--guide-0)}
    .guide-1{border-left-color:var(--guide-1)}
    .guide-2{border-left-color:var(--guide-2)}
    .guide-3{border-left-color:var(--guide-3)}
    .guide-4{border-left-color:var(--guide-4)}
    .guide-5{border-left-color:var(--guide-5)}
    .tree-node.has-long-value:not(.is-value-expanded)>.tree-row{display:-webkit-box;-webkit-line-clamp:4;-webkit-box-orient:vertical;overflow:hidden}
    .tree-node>.link{margin-left:20px;padding:2px 0}
    .markup-comment{color:var(--muted);font-style:italic}
    .footer{margin:28px 0 0;text-align:center;font-size:12px;color:var(--muted)}
    .to-top{position:fixed;right:max(16px,env(safe-area-inset-right));bottom:max(16px,env(safe-area-inset-bottom));width:44px;height:44px;border-radius:22px;display:flex;align-items:center;justify-content:center;background:var(--surface);color:var(--accent);font-size:20px;text-decoration:none;box-shadow:0 4px 14px rgba(0,0,0,.18);opacity:0;pointer-events:none;transition:opacity .2s}
    .to-top.is-visible{opacity:1;pointer-events:auto}
    .toast{position:fixed;left:50%;bottom:max(24px,env(safe-area-inset-bottom));transform:translate(-50%,20px);padding:8px 16px;border-radius:18px;background:var(--text);color:var(--bg);font-weight:600;font-size:14px;opacity:0;pointer-events:none;transition:opacity .2s,transform .2s}
    .toast.is-visible{opacity:1;transform:translate(-50%,0)}
    @media (min-width:760px){.page{padding:24px 24px 88px}h1{font-size:24px}.toolbar{margin:12px 0 0;border:.5px solid var(--separator);border-radius:var(--radius);top:10px}.chip-row{flex-wrap:wrap;overflow:visible}.facts{grid-template-columns:repeat(4,1fr)}.entry-content{padding:12px 18px 18px}.entry>summary{padding:10px 18px}.tabs{max-width:460px}}
    @media (hover:hover){.chip:hover{border-color:var(--accent)}.entry>summary:hover{background:var(--surface-alt)}}
    """

    private static let script = """
    (function(){var entries=Array.prototype.slice.call(document.querySelectorAll('.entry'));var screens=Array.prototype.slice.call(document.querySelectorAll('.screen'));var search=document.getElementById('search');var chips=Array.prototype.slice.call(document.querySelectorAll('[data-filter]'));var visibleCount=document.getElementById('visible-count');var toastElement=document.getElementById('toast');var toTop=document.getElementById('to-top');var activeFilter='all';var toastTimer;function isVisible(entry,query){if(activeFilter==='failures'&&entry.dataset.failure!=='true'){return false;}if(activeFilter.indexOf('host:')===0&&entry.dataset.host!==activeFilter.slice(5)){return false;}return !query||entry.dataset.search.indexOf(query)>=0;}function applyFilters(){var query=search.value.trim().toLowerCase();var shown=0;entries.forEach(function(entry){var visible=isVisible(entry,query);entry.hidden=!visible;if(visible){shown+=1;}});screens.forEach(function(screen){screen.hidden=!screen.querySelector('.entry:not([hidden])');});visibleCount.textContent=shown===entries.length?entries.length+(entries.length===1?' request':' requests'):shown+' of '+entries.length+' requests';}function showToast(){toastElement.classList.add('is-visible');clearTimeout(toastTimer);toastTimer=setTimeout(function(){toastElement.classList.remove('is-visible');},1400);}function copyWithSelection(text){var field=document.createElement('textarea');field.value=text;field.setAttribute('readonly','');field.style.position='fixed';field.style.top='0';field.style.opacity='0';document.body.appendChild(field);field.select();field.setSelectionRange(0,text.length);try{document.execCommand('copy');showToast();}catch(error){}document.body.removeChild(field);}function copy(text){if(navigator.clipboard&&window.isSecureContext){navigator.clipboard.writeText(text).then(showToast,function(){copyWithSelection(text);});}else{copyWithSelection(text);}}search.addEventListener('input',applyFilters);chips.forEach(function(chip){chip.addEventListener('click',function(){activeFilter=chip.dataset.filter;chips.forEach(function(other){other.setAttribute('aria-pressed',String(other===chip));});applyFilters();});});document.addEventListener('click',function(event){var button=event.target.closest('button[data-action]');if(!button){return;}if(button.closest('summary')){event.preventDefault();}var entry=button.closest('.entry');var block=button.closest('.block');switch(button.dataset.action){case 'copy-url':copy(entry.dataset.url);break;case 'copy-base-url':copy(entry.dataset.baseUrl);break;case 'copy-headers':copy(headerText(block));break;case 'select-tab':selectTab(entry,button.dataset.tab);break;case 'present-url':presentURL(button.dataset.presentation);break;case 'copy-curl':copy(entry.dataset.curl);break;case 'copy-body':copy(block.querySelector('.code').textContent);break;case 'toggle-body':var expanded=block.querySelector('.code').classList.toggle('is-expanded');button.textContent=expanded?'Show less':button.dataset.label;break;case 'present-body':presentBody(block,button.dataset.presentation);break;case 'expand-tree':var treeRoot=block.querySelector('.json-tree').firstChild;if(treeRoot.treeValue){expandTreeNode(treeRoot);}break;case 'collapse-tree':collapseTree(block.querySelector('.json-tree'));break;case 'toggle-tree-node':var toggledNode=button.parentNode;setTreeNodeExpanded(toggledNode,!toggledNode.classList.contains('is-expanded'));break;case 'toggle-tree-value':var treeValueExpanded=button.parentNode.classList.toggle('is-value-expanded');button.textContent=treeValueExpanded?'Show less':'Show more';break;case 'toggle-value':var value=button.closest('dd');var valueExpanded=value.classList.toggle('is-expanded');button.dataset.label=button.dataset.label||button.textContent;button.textContent=valueExpanded?'Show less':button.dataset.label;break;}});function selectTab(entry,selectedTab){Array.prototype.forEach.call(entry.querySelectorAll('.tab'),function(tab){tab.setAttribute('aria-selected',String(tab.dataset.tab===selectedTab));});Array.prototype.forEach.call(entry.querySelectorAll('.panel'),function(panel){panel.classList.toggle('is-active',panel.dataset.panel===selectedTab);});}function presentURL(presentation){document.documentElement.classList.toggle('shows-full-url',presentation==='full');Array.prototype.forEach.call(document.querySelectorAll('[data-action=present-url]'),function(button){button.setAttribute('aria-pressed',String(button.dataset.presentation===presentation));});}function headerText(block){return Array.prototype.map.call(block.querySelectorAll('.pairs dt'),function(name){return name.textContent+': '+name.nextElementSibling.querySelector('.value').textContent;}).join('\\n');}var maximumHighlightedLength=300000;function escapeMarkup(text){return text.replace(/[&<>]/g,function(character){return character==='&'?'&amp;':character==='<'?'&lt;':'&gt;';});}function highlightJSON(code){if(code.dataset.highlighted||code.textContent.length>maximumHighlightedLength){return;}code.innerHTML=escapeMarkup(code.textContent).replace(/("(?:\\\\.|[^"\\\\])*")(\\s*:)?|\\b(true|false|null)\\b|-?\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?/g,function(match,string,colon,literal){if(string){return colon?'<span class="json-key">'+string+'</span><span class="json-punctuation">'+colon+'</span>':'<span class="json-string">'+string+'</span>';}if(literal){return '<span class="json-literal">'+match+'</span>';}return '<span class="json-number">'+match+'</span>';});code.dataset.highlighted='true';}var maximumTreeLength=2000000;var fullyExpandedNodeLimit=300;var initiallyExpandedDepth=2;var longTreeValueLength=240;var depthGuideCount=6;function parseJSONTree(text){var index=0;var scalarPattern=/-?\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?|true|false|null/y;function skipWhitespace(){while(index<text.length&&' \\t\\n\\r'.indexOf(text[index])>=0){index+=1;}}function readString(){if(text[index]!=='"'){throw new SyntaxError('string');}var start=index;index+=1;while(index<text.length){var character=text[index];index+=character==='\\\\'?2:1;if(character==='"'){return text.slice(start,index);}}throw new SyntaxError('string');}function readContainer(isObject){var closing=isObject?'}':']';var members=[];index+=1;skipWhitespace();if(text[index]===closing){index+=1;return {isObject:isObject,members:members};}for(;;){skipWhitespace();var key=null;if(isObject){key=readString();skipWhitespace();if(text[index]!==':'){throw new SyntaxError('colon');}index+=1;}members.push({key:key,value:readValue()});skipWhitespace();var separator=text[index];index+=1;if(separator===closing){return {isObject:isObject,members:members};}if(separator!==','){throw new SyntaxError('separator');}}}function readValue(){skipWhitespace();var character=text[index];if(character==='{'||character==='['){return readContainer(character==='{');}if(character==='"'){return {token:readString(),kind:'string'};}scalarPattern.lastIndex=index;var match=scalarPattern.exec(text);if(!match){throw new SyntaxError('value');}index+=match[0].length;return {token:match[0],kind:/^[-\\d]/.test(match[0])?'number':'literal'};}var root=readValue();skipWhitespace();if(index!==text.length){throw new SyntaxError('trailing');}return root;}function treeNodeCount(value,limit){var count=1;if(value.members){for(var memberIndex=0;memberIndex<value.members.length&&count<=limit;memberIndex+=1){count+=treeNodeCount(value.members[memberIndex].value,limit-count);}}return count;}function element(tagName,className,text){var created=document.createElement(tagName);if(className){created.className=className;}if(text!==undefined){created.textContent=text;}return created;}function appendToken(parent,text,kind){parent.appendChild(element('span','json-'+kind,text));}function treeNode(value,label,depth,expandedDepth){var node=element('div','tree-node');var isExpandable=!!(value.members&&value.members.length);var row=element(isExpandable?'button':'div','tree-row');row.appendChild(element('span','tree-chevron'));if(label.key!==undefined){appendToken(row,label.key,'key');appendToken(row,': ','punctuation');}else if(label.index!==undefined){appendToken(row,'['+label.index+'] ','punctuation');}else if(value.members){appendToken(row,'root ','punctuation');}if(value.members){var count=value.members.length;appendToken(row,value.isObject?(count?'{'+count+'}':'{}'):(count?'['+count+']':'[]'),'punctuation');node.appendChild(row);}else{appendToken(row,value.token,value.kind);node.appendChild(row);if(value.token.length>longTreeValueLength){node.classList.add('has-long-value');var toggle=element('button','link','Show more');toggle.type='button';toggle.dataset.action='toggle-tree-value';node.appendChild(toggle);}}if(isExpandable){row.type='button';row.dataset.action='toggle-tree-node';node.treeValue=value;node.treeDepth=depth;node.treeExpandedDepth=expandedDepth;setTreeNodeExpanded(node,depth<expandedDepth);}return node;}function setTreeNodeExpanded(node,isExpanded){if(isExpanded&&!node.treeChildren){var children=element('div','tree-children guide-'+(node.treeDepth%depthGuideCount));node.treeValue.members.forEach(function(member,memberIndex){children.appendChild(treeNode(member.value,node.treeValue.isObject?{key:member.key}:{index:memberIndex},node.treeDepth+1,node.treeExpandedDepth));});node.appendChild(children);node.treeChildren=children;}if(node.treeChildren){node.treeChildren.hidden=!isExpanded;}node.classList.toggle('is-expanded',isExpanded);node.firstChild.setAttribute('aria-expanded',String(isExpanded));}function expandTreeNode(node){setTreeNodeExpanded(node,true);Array.prototype.forEach.call(node.treeChildren.children,function(child){if(child.treeValue){expandTreeNode(child);}});}function collapseTree(tree){Array.prototype.forEach.call(tree.querySelectorAll('.tree-node.is-expanded'),function(node){setTreeNodeExpanded(node,false);});var root=tree.firstChild;if(root&&root.treeValue){setTreeNodeExpanded(root,true);}}function presentBody(block,presentation){var isTree=presentation==='tree';block.querySelector('.json-tree').hidden=!isTree;block.querySelector('.code').hidden=isTree;var expandButton=block.querySelector('.expand');if(expandButton){expandButton.hidden=isTree;}Array.prototype.forEach.call(block.querySelectorAll('[data-presentation]'),function(button){button.setAttribute('aria-pressed',String(button.dataset.presentation===presentation));});Array.prototype.forEach.call(block.querySelectorAll('.tree-action'),function(button){button.hidden=!isTree;});if(!isTree){highlightJSON(block.querySelector('.code'));}}function presentationButton(title,presentation){var button=element('button','segment',title);button.type='button';button.dataset.action='present-body';button.dataset.presentation=presentation;return button;}function treeActionButton(title,action){var button=element('button','link tree-action',title);button.type='button';button.dataset.action=action;return button;}function buildJSONTree(code){if(code.dataset.tree){return;}code.dataset.tree='built';var text=code.textContent;if(text.length>maximumTreeLength){highlightJSON(code);return;}var root;try{root=parseJSONTree(text);}catch(error){highlightJSON(code);return;}var expandedDepth=treeNodeCount(root,fullyExpandedNodeLimit)<=fullyExpandedNodeLimit?Infinity:initiallyExpandedDepth+1;var tree=element('div','json-tree');tree.appendChild(treeNode(root,{},0,expandedDepth));var bar=element('div','body-bar');var segments=element('div','segments');segments.setAttribute('role','group');segments.setAttribute('aria-label','Body presentation');segments.appendChild(presentationButton('Tree','tree'));segments.appendChild(presentationButton('Text','text'));bar.appendChild(segments);bar.appendChild(treeActionButton('Expand all','expand-tree'));bar.appendChild(treeActionButton('Collapse all','collapse-tree'));code.parentNode.insertBefore(bar,code);code.parentNode.insertBefore(tree,code);presentBody(code.closest('.block'),'tree');}function highlightMarkup(code){if(code.dataset.highlighted||code.textContent.length>maximumHighlightedLength){return;}var text=code.textContent;var tagPattern=/<!--[\\s\\S]*?-->|<!\\[CDATA\\[[\\s\\S]*?\\]\\]>|<[?!]?\\/?[\\w:.-]+(?:\\s+[\\w:.-]+(?:\\s*=\\s*(?:"[^"]*"|'[^']*'))?)*\\s*[?\\/]?>/g;var html='';var lastIndex=0;var match;while((match=tagPattern.exec(text))){html+=escapeMarkup(text.slice(lastIndex,match.index));html+=markupTag(match[0]);lastIndex=tagPattern.lastIndex;}code.innerHTML=html+escapeMarkup(text.slice(lastIndex));code.dataset.highlighted='true';}function markupTag(tag){if(tag.indexOf('<!--')===0||tag.indexOf('<![CDATA[')===0){return '<span class="markup-comment">'+escapeMarkup(tag)+'</span>';}var nameMatch=/^(<[?!]?\\/?)([\\w:.-]+)/.exec(tag);var rest=tag.slice(nameMatch[0].length);var closingMatch=/\\s*[?\\/]?>$/.exec(rest);var attributes=rest.slice(0,closingMatch.index).replace(/([\\w:.-]+)(\\s*=\\s*)("[^"]*"|'[^']*')|[\\s\\S]/g,function(part,name,equals,value){return name?'<span class="json-literal">'+escapeMarkup(name)+'</span><span class="json-punctuation">'+escapeMarkup(equals)+'</span><span class="json-string">'+escapeMarkup(value)+'</span>':escapeMarkup(part);});return '<span class="json-punctuation">'+escapeMarkup(nameMatch[1])+'</span><span class="json-key">'+escapeMarkup(nameMatch[2])+'</span>'+attributes+'<span class="json-punctuation">'+escapeMarkup(closingMatch[0])+'</span>';}function highlightFormFields(code){if(code.dataset.highlighted||code.textContent.length>maximumHighlightedLength){return;}code.innerHTML=code.textContent.split('\\n').map(function(line){var separatorIndex=line.indexOf(' = ');if(separatorIndex<0){return escapeMarkup(line);}return '<span class="json-key">'+escapeMarkup(line.slice(0,separatorIndex))+'</span><span class="json-punctuation"> = </span><span class="json-string">'+escapeMarkup(line.slice(separatorIndex+3))+'</span>';}).join('\\n');code.dataset.highlighted='true';}var bodyPresenters={'json':buildJSONTree,'markup':highlightMarkup,'form-fields':highlightFormFields};entries.forEach(function(entry){entry.addEventListener('toggle',function(){if(entry.open){Array.prototype.forEach.call(entry.querySelectorAll('.code[data-language]'),function(code){var presentBodyCode=bodyPresenters[code.dataset.language];if(presentBodyCode){presentBodyCode(code);}});}});});window.addEventListener('scroll',function(){toTop.classList.toggle('is-visible',window.scrollY>700);},{passive:true});})();
    """
}
