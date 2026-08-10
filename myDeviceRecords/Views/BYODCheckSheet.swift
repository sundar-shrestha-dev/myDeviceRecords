//
//  BYODCheckSheet.swift
//  myDeviceRecords
//
//  Runs T-Mobile's public BYOD check for one IMEI.
//
//  Why this hosts a web view instead of calling their API
//  ------------------------------------------------------
//  `POST /self-service-shop/v1/byod-check` needs no account — but it does need
//  a proof-of-possession token in `x-authorization`, and that token cannot be
//  carried around:
//
//    * omit it and the endpoint answers "Required PoP token is missing";
//    * its `ehts` claim covers the request *body*, so a signature is good for
//      exactly one IMEI;
//    * it expires 120 seconds after it is minted;
//    * it is signed by a WebCrypto key their page generates and never exports.
//
//  So there is nothing to store and nothing we could sign ourselves. What there
//  is, is their page — which already holds the key and already knows how to ask.
//  This loads it, fills in the IMEI, presses their button, and reads the answer
//  their own JavaScript receives.
//
//  The interception is deliberately independent of the automation. If T-Mobile
//  renames a field tomorrow the fill will fail, the page is revealed instead of
//  an error, and typing the IMEI in by hand still produces a captured result.
//  Scraping someone else's markup fails eventually; this fails softly.
//

import SwiftUI
import WebKit

// MARK: - Sheet

struct BYODCheckSheet: View {
    let device: Device
    var carrier: Carrier = .tmobile
    /// Called with a record already carrying the accepted changes.
    var onApply: (Device) async -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AuthStore.self) private var auth

    @State private var phase: Phase = .loading
    @State private var showPage: Bool
    @State private var isApplying = false

    enum Phase: Equatable {
        case loading
        case checking
        case done(BYODCheck)
        /// Automation failed. The page is handed over so it can be done by hand.
        case manual(String)
        case failed(String)
    }

    init(device: Device, carrier: Carrier = .tmobile, onApply: @escaping (Device) async -> Void) {
        self.device = device
        self.carrier = carrier
        self.onApply = onApply
        // The two behind bot management can't be driven, so their page is on
        // screen from the start rather than behind a spinner that would never
        // finish.
        _showPage = State(initialValue: !carrier.runsUnattended)
    }

    private var proposals: [BYODProposal] {
        guard case .done(let check) = phase else { return [] }
        return check.proposals(for: device)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    statusCard

                    if case .done(let check) = phase {
                        resultCard(check)
                        if auth.isAdmin { proposalCard }
                    }

                    // Kept in the tree throughout — it is the thing doing the
                    // work — but only given height once there is a reason to
                    // look at it.
                    BYODWebView(
                        carrier: carrier,
                        imei: device.imei,
                        onResult: { phase = .done($0) },
                        onNeedsHand: { reason in
                            if case .done = phase { return }
                            phase = .manual(reason)
                            showPage = true
                        },
                        onFailed: { reason in
                            if case .done = phase { return }
                            phase = .failed(reason)
                        },
                        onStarted: { if case .loading = phase { phase = .checking } }
                    )
                    .frame(height: showPage ? 620 : 0)
                    .clipShape(.rect(cornerRadius: 16, style: .continuous))
                    .opacity(showPage ? 1 : 0)
                    .accessibilityHidden(!showPage)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .ambientBackground()
            .navigationTitle("\(carrier.displayName) BYOD")
            .inlineNavigationTitle()
            .onAppear {
                // One paste away. Their fields have no dependable hook, so
                // the number is offered rather than forced in.
                if !carrier.runsUnattended { Pasteboard.copy(device.imei) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(showPage ? "Hide Page" : "Show Page") {
                        withAnimation(.snappy) { showPage.toggle() }
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    // MARK: Status

    @ViewBuilder
    private var statusCard: some View {
        switch phase {
        case .loading, .checking:
            VStack(spacing: 10) {
                if carrier.runsUnattended { ProgressView() }
                Text(assistedTitle)
                    .font(.subheadline.weight(.semibold))
                Text(carrier.runsUnattended
                     ? "This runs \(carrier.displayName)'s own page, so it takes a few seconds."
                     : "IMEI copied — paste it into their form below and run the check. "
                       + "The answer is picked up automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if !carrier.runsUnattended {
                    Text(device.formattedIMEI)
                        .font(.system(.callout, design: .monospaced).weight(.semibold))
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity)
            .cardSurface(cornerRadius: 22, padding: 24)

        case .done(let check):
            VStack(spacing: 8) {
                Image(systemName: check.isCompatible == false
                      ? "exclamationmark.octagon.fill"
                      : "checkmark.seal.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(check.isCompatible == false ? Color.red : Color.green)
                Text(check.compatibility.isEmpty ? "Checked" : check.compatibility)
                    .font(.headline)
                Text(device.formattedIMEI)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .cardSurface(cornerRadius: 22, padding: 20)

        case .manual(let reason):
            noticeCard(
                symbol: "hand.point.up.left.fill",
                tint: .orange,
                title: "Finish this on the page",
                message: "\(reason) The page is below with the IMEI ready to paste — the result "
                    + "will still be picked up automatically once you run the check."
            )

        case .failed(let reason):
            noticeCard(
                symbol: "wifi.exclamationmark",
                tint: .red,
                title: "Couldn't reach T-Mobile",
                message: reason
            )
        }
    }

    private var assistedTitle: String {
        if !carrier.runsUnattended { return "Complete \(carrier.displayName)'s check" }
        return phase == .loading
            ? "Opening \(carrier.displayName)…"
            : "Checking \(device.formattedIMEI)…"
    }

    private func noticeCard(symbol: String, tint: Color, title: String, message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 28)).foregroundStyle(tint)
            Text(title).font(.headline)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Copy IMEI") { Pasteboard.copy(device.imei) }
                .font(.caption.weight(.semibold))
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .cardSurface(cornerRadius: 22, padding: 20)
    }

    // MARK: Result

    private func resultCard(_ check: BYODCheck) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "What T-Mobile says", symbol: "antenna.radiowaves.left.and.right")
            ForEach(check.facts) { fact in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(fact.label).font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(fact.value)
                        .font(.subheadline.weight(.medium))
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(colour(for: fact.tone))
                }
            }
        }
        .cardSurface(padding: 18)
    }

    private func colour(for tone: BYODFact.Tone) -> Color {
        switch tone {
        case .good: .green
        case .bad: .red
        case .neutral: .primary
        }
    }

    // MARK: Proposals

    @ViewBuilder
    private var proposalCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: proposals.isEmpty
                    ? "The record already agrees with all of this"
                    : proposals.count == 1
                        ? "One thing disagrees with the record"
                        : "\(proposals.count) things disagree with the record",
                subtitle: "Nothing is saved until you tap below",
                symbol: proposals.isEmpty ? "checkmark.circle" : "arrow.triangle.merge"
            )

            ForEach(proposals) { proposal in
                HStack(spacing: 8) {
                    Text(proposal.label).font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(proposal.from)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .strikethrough()
                    Image(systemName: "arrow.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Text(proposal.to).font(.subheadline.weight(.semibold))
                }
            }

            Button {
                apply()
            } label: {
                Label(
                    proposals.isEmpty ? "Save This Check" : "Save Check and Apply",
                    systemImage: "checkmark"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(Theme.brandGradient, in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(isApplying)
            .opacity(isApplying ? 0.5 : 1)
        }
        .cardSurface(padding: 18)
    }

    private func apply() {
        guard case .done(let check) = phase else { return }
        let updated = device.recording(check, proposals: proposals)
        isApplying = true
        Task {
            await onApply(updated)
            isApplying = false
            dismiss()
        }
    }
}

// MARK: - Web view

/// Hosts T-Mobile's BYOD page and reports what it hears back.
private struct BYODWebView {
    let carrier: Carrier
    let imei: String
    let onResult: (BYODCheck) -> Void
    /// Automation couldn't drive the form; the page needs a human.
    let onNeedsHand: (String) -> Void
    let onFailed: (String) -> Void
    let onStarted: () -> Void

    func makeCoordinator() -> BYODCoordinator {
        BYODCoordinator(
            carrier: carrier,
            imei: imei,
            onResult: onResult,
            onNeedsHand: onNeedsHand,
            onFailed: onFailed,
            onStarted: onStarted
        )
    }

    func makeWebView(coordinator: BYODCoordinator) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(coordinator, name: BYODCoordinator.channel)
        controller.addUserScript(
            WKUserScript(
                source: BYODCoordinator.interceptScript(for: carrier),
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller
        // Their check is a same-origin XHR from the page, so nothing here
        // needs relaxing — the default policy is what we want.

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = coordinator
        coordinator.webView = webView
        webView.load(URLRequest(url: carrier.pageURL))
        return webView
    }
}

#if os(iOS)
extension BYODWebView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { makeWebView(coordinator: context.coordinator) }
    func updateUIView(_ webView: WKWebView, context: Context) {}
    static func dismantleUIView(_ webView: WKWebView, coordinator: BYODCoordinator) {
        coordinator.tearDown()
    }
}
#elseif os(macOS)
extension BYODWebView: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView { makeWebView(coordinator: context.coordinator) }
    func updateNSView(_ webView: WKWebView, context: Context) {}
    static func dismantleNSView(_ webView: WKWebView, coordinator: BYODCoordinator) {
        coordinator.tearDown()
    }
}
#endif

// MARK: - Coordinator

/// Drives the page and listens for the answer.
final class BYODCoordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    static let channel = "byod"

    private let carrier: Carrier
    private let imei: String
    private let onResult: (BYODCheck) -> Void
    private let onNeedsHand: (String) -> Void
    private let onFailed: (String) -> Void
    private let onStarted: () -> Void

    weak var webView: WKWebView?
    private var hasResult = false
    private var hasDriven = false

    init(
        carrier: Carrier,
        imei: String,
        onResult: @escaping (BYODCheck) -> Void,
        onNeedsHand: @escaping (String) -> Void,
        onFailed: @escaping (String) -> Void,
        onStarted: @escaping () -> Void
    ) {
        self.carrier = carrier
        self.imei = imei
        self.onResult = onResult
        self.onNeedsHand = onNeedsHand
        self.onFailed = onFailed
        self.onStarted = onStarted
    }

    func tearDown() {
        webView?.configuration.userContentController
            .removeScriptMessageHandler(forName: Self.channel)
        webView?.stopLoading()
    }

    // MARK: Navigation

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Their check can be re-run on a page that is already up, and a
        // sub-frame finishing would otherwise drive the form a second time.
        guard !hasDriven, !hasResult else { return }
        hasDriven = true
        onStarted()

        // Only T-Mobile's form is driven. The other two are completed by the
        // person in front of them — the interceptor reads the answer either
        // way, which is the whole reason it is installed separately.
        guard let script = Self.driveScript(for: carrier, imei: imei) else { return }

        webView.evaluateJavaScript(script) { value, error in
            if let error {
                self.onNeedsHand("The page loaded but wouldn't take the IMEI (\(error.localizedDescription)).")
                return
            }
            if let outcome = value as? String, outcome != "driving" {
                self.onNeedsHand("T-Mobile's form has changed, so it couldn't be filled in for you.")
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard !hasResult else { return }
        onFailed(error.localizedDescription)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        guard !hasResult else { return }
        onFailed(error.localizedDescription)
    }

    // MARK: Messages

    func userContentController(
        _ controller: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let body = message.body as? [String: Any] else { return }

        switch body["kind"] as? String {
        case "result":
            guard !hasResult else { return }
            let status = body["status"] as? Int ?? 0
            guard status == 200, let text = body["body"] as? String,
                  let data = text.data(using: .utf8),
                  let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else {
                onFailed("\(carrier.displayName) answered, but not with a result we could read (HTTP \(status)).")
                return
            }
            hasResult = true
            onResult(BYODCheck(carrier: carrier, payload: payload))

        case "needsHand":
            guard !hasResult else { return }
            onNeedsHand(body["message"] as? String ?? "The check didn't start on its own.")

        default:
            break
        }
    }
}

// MARK: - Injected JavaScript

extension BYODCoordinator {

    /// Wraps `fetch` and `XMLHttpRequest` before the page's own code runs, so
    /// the BYOD response is seen however it is fetched — and whether the form
    /// was driven by us or filled in by hand.
    static func interceptScript(for carrier: Carrier) -> String { """
    (function () {
      if (window.__drByodHooked) { return; }
      window.__drByodHooked = true;

      var MATCH = '\(carrier.endpointFragment)';
      function send(payload) {
        try { window.webkit.messageHandlers.byod.postMessage(payload); } catch (e) {}
      }

      var nativeFetch = window.fetch;
      if (nativeFetch) {
        window.fetch = function (input, init) {
          var url = (typeof input === 'string') ? input : ((input && input.url) || '');
          var pending = nativeFetch.apply(this, arguments);
          if (url.indexOf(MATCH) !== -1) {
            pending.then(function (response) {
              // Cloned: reading the body here must not consume the one their
              // own code is about to read.
              response.clone().text().then(function (text) {
                send({ kind: 'result', status: response.status, body: text });
              });
            }).catch(function () {});
          }
          return pending;
        };
      }

      var open = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function (method, url) {
        this.__drByodURL = url;
        return open.apply(this, arguments);
      };

      var send_ = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.send = function () {
        var request = this;
        if (request.__drByodURL && String(request.__drByodURL).indexOf(MATCH) !== -1) {
          request.addEventListener('load', function () {
            send({ kind: 'result', status: request.status, body: request.responseText });
          });
        }
        return send_.apply(this, arguments);
      };
    })();
    """ }

    /// Fills the form and presses their button.
    ///
    /// The value is set through the native setter and announced with a real
    /// `input` event, because Alpine binds the field with `x-model` and would
    /// never see a plain assignment. The button then stays disabled until their
    /// own validation accepts the number, which makes waiting for it to enable
    /// a far better readiness signal than a fixed delay: if it enables, the
    /// value landed intact.
    static func driveScript(for carrier: Carrier, imei: String) -> String? {
        guard
            carrier.runsUnattended,
            let inputSelector = carrier.imeiInputSelector,
            let buttonSelector = carrier.submitButtonSelector
        else { return nil }

        let safe = imei.filter(\.isNumber)
        return """
        (function (imei) {
          var input = document.querySelector('\(inputSelector)');
          var button = document.querySelector('\(buttonSelector)');
          if (!input || !button) { return 'missing'; }

          var setter = Object.getOwnPropertyDescriptor(
            window.HTMLInputElement.prototype, 'value'
          ).set;
          setter.call(input, imei);
          input.dispatchEvent(new Event('input', { bubbles: true }));
          input.dispatchEvent(new Event('change', { bubbles: true }));

          var tries = 0;
          function attempt() {
            tries += 1;
            var ready = !button.disabled &&
                        button.getAttribute('aria-disabled') !== 'true';
            if (ready) { button.click(); return; }
            if (tries > 50) {
              try {
                window.webkit.messageHandlers.byod.postMessage({
                  kind: 'needsHand',
                  message: "T-Mobile's page never enabled its Check button."
                });
              } catch (e) {}
              return;
            }
            setTimeout(attempt, 100);
          }
          // Their input handler is debounced by 50ms; give it room before the
          // first look at the button.
          setTimeout(attempt, 200);
          return 'driving';
        })('\(safe)');
        """
    }
}
