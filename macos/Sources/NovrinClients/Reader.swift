import AppKit
import ClientsCore
import PDFKit
import SwiftUI

/// A PDF, a picture or a plain text of a customer, in a window of its own. A PDF has a search.
@MainActor @Observable final class Reader: NSObject, NSWindowDelegate, PDFViewDelegate {
    enum State: Equatable { case opening, open, picture, text, gone(String) }
    let file: String, title: String
    private(set) var picture: CGImage?
    private(set) var text = ""
    private(set) var state = State.opening
    private(set) var hits: [PDFSelection] = []
    private(set) var at = 0
    private(set) var isSearching = false
    /// An address in the PDF, waiting for a yes.
    var link: URL?
    var query = ""
    @ObservationIgnored let view = Sheet()
    @ObservationIgnored private(set) var window: NSWindow!
    @ObservationIgnored var onClose: () -> Void = {}
    @ObservationIgnored private var found: [any NSObjectProtocol] = []
    private var searched = ""
    /// Only between the start and the end of the present search: the end of an old one may still be on its way.
    @ObservationIgnored private var isListening = false
    @ObservationIgnored private var starting: Task<Void, Never>?
    static let most = 500
    private struct Box: @unchecked Sendable { var pdf: PDFDocument?, picture: CGImage?, text: String? }

    init(_ a: Attachment, title: String, keeper: Keeper, isQuiet: Bool) {
        (file, self.title) = (a.file, title)
        super.init()
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 900), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        (w.title, w.isReleasedWhenClosed, w.isRestorable, w.minSize, w.delegate) = (title, false, false, NSSize(width: 480, height: 400), self)
        w.contentView = NSHostingView(rootView: ReaderView(r: self))
        window = w
        view.delegate = self
        view.autoScales = true
        view.setAccessibilityLabel(title)
        w.center()
        if isQuiet { (w.alphaValue, w.ignoresMouseEvents) = (0, true); w.orderFrontRegardless() } else { w.makeKeyAndOrderFront(nil) }
        Task {
            do {
                let b = try await apart { () -> Box in
                    // The checksum is looked at again: a file that was changed is not opened
                    guard let d = keeper.get(a.file) else { throw Refusal("This file is not there any more, or was changed outside the app. Add it again from the original.") }
                    switch Attachments.way(a) {
                    case .pdf:
                        guard let p = PDFDocument(data: d) else { throw Refusal("This is not a PDF that the Mac can open. You can still save it.") }
                        return Box(pdf: p)
                    case .picture: return Box(picture: try Attachments.look(d))
                    default: return Box(text: try Attachments.text(d))
                    }
                }
                guard window != nil else { return }
                if let p = b.pdf { view.document = p; listen(p); state = .open } else if let i = b.picture { picture = i; state = .picture } else { text = b.text ?? ""; state = .text }
            } catch { state = .gone(error.localizedDescription) }
        }
    }
    private func listen(_ p: PDFDocument) {
        let c = NotificationCenter.default
        found = [
            c.addObserver(forName: .PDFDocumentDidFindMatch, object: p, queue: .main) { [weak self] n in
                nonisolated(unsafe) let s = n.userInfo?["PDFDocumentFoundSelection"] as? PDFSelection
                MainActor.assumeIsolated { if let s { self?.hit(s) } }
            },
            c.addObserver(forName: .PDFDocumentDidEndFind, object: p, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.ended() } },
        ]
    }
    private func hit(_ s: PDFSelection) {
        guard isListening, hits.count < Self.most else { return }
        s.color = .systemYellow
        hits.append(s)
        if hits.count == 1 { at = 0; show() }
        if hits.count == Self.most { view.document?.cancelFindString(); ended() }
    }
    private func ended() { guard isListening else { return }; (isListening, isSearching) = (false, false); view.highlightedSelections = hits }
    /// Return: search, or on to the next place when the text is the same.
    func find() {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q == searched, !hits.isEmpty { step(1); return }
        guard let d = view.document else { return }
        starting?.cancel()
        isListening = false
        d.cancelFindString()
        (hits, at, searched, view.highlightedSelections) = ([], 0, q, nil)
        guard !q.isEmpty else { isSearching = false; return }
        isSearching = true
        starting = Task {
            repeat { try? await Task.sleep(for: .milliseconds(20)) } while d.isFinding && !Task.isCancelled
            guard !Task.isCancelled, window != nil else { return }
            isListening = true
            d.beginFindString(q, withOptions: [.caseInsensitive, .diacriticInsensitive])
        }
    }
    func step(_ n: Int) { guard !hits.isEmpty else { return }; at = (at + n + hits.count) % hits.count; show() }
    private func show() {
        let h = hits[at]
        // With some room around it, so that it is not at the very edge
        if let p = h.pages.first { view.go(to: h.bounds(for: p).insetBy(dx: -30, dy: -90), on: p) }
        view.setCurrentSelection(h, animate: false)
    }
    var words: String {
        if searched.isEmpty { return "" }
        if hits.isEmpty { return isSearching ? "Searching…" : "Not found. In a scanned paper the app cannot read the text." }
        return "\(at + 1) of \(hits.count)" + (hits.count == Self.most ? " or more" : "")
    }
    func windowWillClose(_ n: Notification) {
        starting?.cancel()
        view.document?.cancelFindString()
        for f in found { NotificationCenter.default.removeObserver(f) }
        (found, view.document) = ([], nil)
        window = nil
        onClose()
    }
    /// Never opened by itself: first the whole address is shown.
    nonisolated func pdfViewWillClick(onLink sender: PDFView, with url: URL) { MainActor.assumeIsolated { link = url } }
    /// Another file that a PDF names is not opened.
    nonisolated func pdfViewOpenPDF(_ sender: PDFView, forRemoteGoToAction action: PDFActionRemoteGoTo) {}

    /// Nothing can be dropped into it.
    final class Sheet: PDFView {
        /// A button in a PDF asks in the same way as a link.
        override func perform(_ a: PDFAction) {
            if let u = (a as? PDFActionURL)?.url { (delegate as? Reader)?.link = u } else if !(a is PDFActionRemoteGoTo) { super.perform(a) }
        }
        override func viewWillMove(toWindow w: NSWindow?) { super.viewWillMove(toWindow: w); unregisterDraggedTypes() }
    }
}
private struct Holder: NSViewRepresentable {
    let view: PDFView
    func makeNSView(context: Context) -> PDFView { view }
    func updateNSView(_ v: PDFView, context: Context) {}
}
/// Long texts are quick in the text view of AppKit.
private struct PlainText: NSViewRepresentable {
    let text: String
    func makeNSView(context: Context) -> NSScrollView {
        let s = NSTextView.scrollableTextView(), t = s.documentView as! NSTextView
        (t.isEditable, t.isRichText, t.textContainerInset, t.font, t.string) = (false, false, NSSize(width: 14, height: 14), .systemFont(ofSize: 13), text)
        t.isAutomaticLinkDetectionEnabled = false
        return s
    }
    func updateNSView(_ s: NSScrollView, context: Context) {}
}
private struct ReaderView: View {
    @Bindable var r: Reader
    @FocusState private var isFocused: Bool
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                TextField("Search in the file", text: $r.query, prompt: Text("Search")).textFieldStyle(.roundedBorder).frame(maxWidth: 260).focused($isFocused).onSubmit { r.find() }.accessibilityLabel("Search in the file")
                Button { r.step(-1) } label: { Image(systemName: "chevron.up") }.disabled(r.hits.isEmpty).accessibilityLabel("Previous").help("Previous")
                Button { r.step(1) } label: { Image(systemName: "chevron.down") }.disabled(r.hits.isEmpty).accessibilityLabel("Next").help("Next")
                Text(verbatim: r.words).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                Button { r.view.zoomOut(nil) } label: { Image(systemName: "minus.magnifyingglass") }.accessibilityLabel("Smaller").help("Smaller")
                Button { r.view.zoomIn(nil) } label: { Image(systemName: "plus.magnifyingglass") }.accessibilityLabel("Larger").help("Larger")
            }
            .padding(10).disabled(r.state != .open).frame(height: r.state == .open || r.state == .opening ? nil : 0).clipped().accessibilityHidden(r.state != .open)
            .background { Button("Search") { isFocused = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true) }
            Divider()
            switch r.state {
            case .opening: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .gone(let why): Text(verbatim: why).multilineTextAlignment(.center).padding(40).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .open: Holder(view: r.view)
            case .picture: if let i = r.picture { Image(decorative: i, scale: 1).resizable().scaledToFit().padding(12).frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityElement().accessibilityLabel(r.title) }
            case .text: PlainText(text: r.text)
            }
        }
        .alert("Open this address?", isPresented: Binding { r.link != nil } set: { if !$0 { r.link = nil } }, presenting: r.link) { u in
            if let a = WebAddress(u.absoluteString) { Button("Open in the Browser") { NSWorkspace.shared.open(a.url) } }
            Button("Cancel", role: .cancel) {}
        } message: { u in Text(verbatim: WebAddress(u.absoluteString) == nil ? "The file names “\(u.absoluteString.prefix(300))”. Only web addresses can be opened." : "The file leads to \(u.absoluteString.prefix(600))") }
    }
}
