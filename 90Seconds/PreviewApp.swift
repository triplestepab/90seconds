import AppKit
import AudioToolbox
import CoreAudio
import CoreGraphics
import IOKit.hidsystem
import OSLog
import SwiftUI

private let volumeLog = Logger(subsystem: "local.ninetyseconds.preview", category: "Volume")

@main
struct PreviewApp: App {
    @NSApplicationDelegateAdaptor(PreviewDelegate.self) private var delegate

    var body: some Scene {
        Window("90 seconds", id: "preview") {
            PreviewView(preview: delegate.preview)
        }
        .defaultSize(width: 500, height: 330)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About 90 seconds") {
                    let website = "https://triplestep.se/"
                    let credits = NSMutableAttributedString(string: "Designed by Tomas Nilsson\n")
                    credits.append(NSAttributedString(string: website, attributes: [.link: website]))
                    NSApp.orderFrontStandardAboutPanel(options: [.version: "", .credits: credits])
                }
            }
            DiagnosticsCommands()
        }

        Window("Diagnostics", id: "diagnostics") {
            DiagnosticsView(preview: delegate.preview)
        }
        .defaultSize(width: 540, height: 320)
    }
}

private struct DiagnosticsCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Button("Enable Debugging Window") { openWindow(id: "diagnostics") }
        }
    }
}

private struct DiagnosticsView: View {
    @ObservedObject var preview: Preview

    private var logText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
        let header = "90 Seconds version \(version) (build \(build))"
        return preview.diagnostics.isEmpty ? header : "\(header)\n\n\(preview.diagnostics)"
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 12) {
            ScrollView {
                Text(verbatim: logText)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button("Copy Log", action: copyLog)
        }
        .padding()
        .onAppear { preview.setDiagnosticsOpen(true) }
        .onDisappear { preview.setDiagnosticsOpen(false) }
    }

    private func copyLog() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(logText, forType: .string)
    }
}

@MainActor
final class PreviewDelegate: NSObject, NSApplicationDelegate {
    let preview = Preview()

    func applicationDidFinishLaunching(_ notification: Notification) {
        preview.observeAudioOutput()
        preview.observeNowPlaying()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        preview.refreshMediaKeyAccess()
        preview.observeNowPlaying()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        preview.stop()
        preview.stopObservingAudioOutput()
        preview.stopObservingNowPlaying()
    }
}

struct PreviewView: View {
    @ObservedObject var preview: Preview
    @Environment(\.colorScheme) private var colorScheme

    private var statusMessage: String? {
        if let status = preview.status { return status }
        if !preview.isAutoAdvanceEnabled { return "Automatic track changes stopped." }
        if !preview.isRunning && preview.nowPlayingTrack == nil { return "Waiting for playback." }
        return nil
    }

    private func countdownColor(progress: Double) -> Color {
        let green = colorScheme == .dark ? SIMD3(0.45, 0.72, 0.63) : SIMD3(0.20, 0.49, 0.43)
        let red = colorScheme == .dark ? SIMD3(0.92, 0.57, 0.55) : SIMD3(0.76, 0.36, 0.38)
        let components = green + (red - green) * progress
        return Color(.sRGB, red: components.x, green: components.y, blue: components.z, opacity: 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            timerPanel

            durationControls

            Divider()

            transportControls

            if !preview.hasMediaKeyAccess {
                HStack {
                    Text("Media control permission required.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Request Permission", action: preview.requestMediaKeyAccess)
                }
                .font(.callout)
            }

            if let message = statusMessage {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 360)
        .padding(20)
        .background(DurationFieldFocus())
        .task { preview.checkMediaKeyAccessOnLaunch() }
        .alert("Allow media control", isPresented: Binding(
            get: { preview.showsAccessNotice },
            set: { if !$0 { preview.hideAccessNotice() } }
        )) {
            Button("Request Permission", action: preview.requestMediaKeyAccess)
                .keyboardShortcut(.defaultAction)
            Button("Open System Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button("Dismiss", role: .cancel) { preview.dismissAccessNotice() }
        } message: {
            Text(MediaKeyError.accessDenied.localizedDescription)
        }
    }

    private var timerPanel: some View {
        GeometryReader { geometry in
            TimelineView(.animation(minimumInterval: 0.1, paused: !preview.isRunning || preview.phase == .paused)) { _ in
                let seconds = preview.remainingSeconds
                let showsSpinner = preview.phase == .changingTrack
                let digits = String(seconds)
                let numberColor = preview.countdownColorProgress.map {
                    countdownColor(progress: $0)
                } ?? Color.primary
                let clockLabel = "Remaining play time"
                let fontSize = max(1, min(geometry.size.height * 1.45,
                                         geometry.size.width / (CGFloat(digits.count) * 0.62 + 0.28)))
                ZStack {
                    if preview.isPlaying || preview.phase == .paused {
                        Image(systemName: preview.isPlaying ? "play.fill" : "pause.fill")
                            .font(.system(size: min(geometry.size.height, geometry.size.width) * 0.74))
                            .foregroundStyle(.secondary.opacity(0.16))
                            .accessibilityHidden(true)
                    }
                    let numberText = Text(String(digits.dropLast()))
                            .font(.system(size: fontSize, weight: .semibold, design: .monospaced))
                            .foregroundColor(numberColor)
                    let lastDigitText = Text(String(digits.suffix(1)))
                            .font(.system(size: fontSize, weight: .semibold, design: .monospaced))
                            .foregroundColor(numberColor)
                            .kerning(-fontSize * 0.035)
                    let unitText = Text("s")
                            .font(.system(size: max(12, fontSize * 0.14), weight: .medium))
                            .foregroundColor(.secondary)
                    Text("\(numberText)\(lastDigitText)\(unitText)")
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.24 : 0.10), radius: 3, x: 0, y: 2)
                        .fixedSize()
                        .frame(maxWidth: .infinity)
                        .offset(y: -geometry.size.height * 0.04)
                        .lineLimit(1)
                        .minimumScaleFactor(0.1)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(clockLabel)
                        .accessibilityValue("\(seconds) seconds")
                        .opacity(preview.nowPlayingTrack == nil && !showsSpinner ? 1 : 0.35)

                    if showsSpinner {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .controlSize(.large)
                            .scaleEffect(1.2)
                            .accessibilityLabel("Changing track")
                    } else if let track = preview.nowPlayingTrack {
                        VStack(spacing: 6) {
                            Text(track.title)
                                .font(.system(size: max(24, geometry.size.height * 0.34), weight: .bold))
                                .lineLimit(2)
                                .minimumScaleFactor(0.35)
                            if !track.artist.isEmpty {
                                Text(track.artist)
                                    .font(.system(size: max(16, geometry.size.height * 0.18), weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.5)
                            }
                        }
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Now playing: \(track.title)\(track.artist.isEmpty ? "" : " by \(track.artist)")")
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .onChange(of: seconds) { _, remaining in
                    preview.recordClockTick(remaining)
                }
            }
            .id(preview.phase)
        }
        .frame(minHeight: 120)
        .padding(8)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(.primary.opacity(colorScheme == .dark ? 0.08 : 0.04), lineWidth: 1)
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.16 : 0.05), radius: 8, x: 0, y: 3)
    }

    private var durationControls: some View {
        durationSlider("Play duration", seconds: $preview.playSeconds, minimum: 1)
            .frame(height: 50)
            .help("Duration changes apply to the next round.")
    }

    private var transportControls: some View {
        HStack(spacing: 8) {
            transportButton("Reset timer", icon: "arrow.counterclockwise", action: preview.reset)
                .disabled(!preview.canResetTimer)
            transportButton("Previous Track", icon: "backward.end.fill", action: preview.previousTrack)
                .disabled(!preview.canChangeTrack)
            transportButton(preview.isSystemPlaying ? "Pause playback" : "Play", icon: preview.isSystemPlaying ? "pause.fill" : "play.fill", action: preview.toggleSystemPlayback)
                .keyboardShortcut(.defaultAction)
            transportButton("Next Track", icon: "forward.end.fill", action: preview.nextTrack)
                .disabled(!preview.canChangeTrack)
            Button {
                if preview.isAutoAdvanceEnabled { preview.stop() }
                else { preview.start() }
            } label: {
                Label(preview.isAutoAdvanceEnabled ? "Stop timer" : "Resume timer", systemImage: preview.isAutoAdvanceEnabled ? "stop.fill" : "timer")
                    .font(.system(size: 12, weight: .medium))
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(height: 36)
            }
            .buttonStyle(.bordered)
            .help("Stop or resume automatic track changes without stopping playback.")
        }
        .frame(maxWidth: .infinity)
    }

    private func transportButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .labelStyle(.iconOnly)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 28, height: 36)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(title)
        .help(title)
    }

    private func durationSlider(_ label: String, seconds: Binding<Int>, minimum: Int) -> some View {
        let maximum = Preview.maximumDurationSeconds
        let position = Binding<Double>(
            get: { log1p(Double(seconds.wrappedValue - minimum)) },
            set: { seconds.wrappedValue = minimum + Int(expm1($0).rounded()) }
        )

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(label)
                    .lineLimit(1)
                Spacer(minLength: 2)
                HStack(spacing: 4) {
                    TextField(label, value: Binding(
                        get: { seconds.wrappedValue },
                        set: { seconds.wrappedValue = min(maximum, max(minimum, $0)) }
                    ), format: .number.grouping(.never))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 58)
                    .monospacedDigit()
                    .accessibilityLabel("\(label) in seconds")
                    .help("Enter an exact duration in seconds.")
                    Text("s")
                        .fixedSize()
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.secondary)
                .padding(.trailing, 8)
            }
            Slider(value: position, in: 0...log1p(Double(maximum - minimum))) {
                Text(label)
            }
            .labelsHidden()
            .accessibilityValue("\(seconds.wrappedValue) seconds")
        }
    }
}

private struct DurationFieldFocus: NSViewRepresentable {
    func makeNSView(context: Context) -> FocusView { FocusView() }
    func updateNSView(_ nsView: FocusView, context: Context) {}

    static func dismantleNSView(_ nsView: FocusView, coordinator: ()) {
        nsView.stopMonitoring()
    }

    final class FocusView: NSView {
        private var mouseMonitor: Any?
        private var resignObserver: NSObjectProtocol?

        override var acceptsFirstResponder: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard let window else { return }
            window.initialFirstResponder = self
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                window.makeFirstResponder(self)
            }
            mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, let window = self.window, event.window === window else { return }
                    if !self.hitsTextField(event, in: window) {
                        window.makeFirstResponder(self)
                    }
                }
                return event
            }
            resignObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.window?.makeFirstResponder(self)
                }
            }
        }

        private func hitsTextField(_ event: NSEvent, in window: NSWindow) -> Bool {
            guard let content = window.contentView else { return false }
            let point = content.convert(event.locationInWindow, from: nil)
            var view = content.hitTest(point)
            while let candidate = view {
                if let field = candidate as? NSTextField, field.isEditable { return true }
                if let editor = candidate as? NSTextView, editor.isFieldEditor { return true }
                view = candidate.superview
            }
            return false
        }

        func stopMonitoring() {
            if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
            if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
            mouseMonitor = nil
            resignObserver = nil
        }
    }
}

struct NowPlayingTrack: Decodable, Equatable, Sendable {
    let title: String
    let artist: String

    static func decode(_ line: String) -> NowPlayingTrack? {
        guard let track = try? JSONDecoder().decode(Self.self, from: Data(line.utf8)) else { return nil }
        let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        return Self(title: title, artist: track.artist.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

struct NowPlayingSnapshot: Decodable, Equatable, Sendable {
    let title: String
    let artist: String
    let identifier: String
    let playing: Bool
    let playerPID: Int

    var track: NowPlayingTrack? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        return NowPlayingTrack(title: title, artist: artist.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var trackIdentity: String? {
        guard let track else { return nil }
        let identity = identifier.isEmpty ? "\(track.title)\u{0}\(track.artist)" : identifier
        return "\(playerPID):\(identity)"
    }
}

private enum MediaKey {
    case playPause
    case previousTrack
    case nextTrack

    static func requestAccessIfNeeded() throws {
        if !CGPreflightPostEventAccess() {
            _ = CGRequestPostEventAccess()
        }
        guard CGPreflightPostEventAccess() else {
            throw MediaKeyError.accessDenied
        }
    }

    func post() throws {
        guard CGPreflightPostEventAccess() else {
            throw MediaKeyError.accessDenied
        }

        let code: Int32
        switch self {
        case .playPause: code = NX_KEYTYPE_PLAY
        case .previousTrack: code = NX_KEYTYPE_REWIND
        case .nextTrack: code = NX_KEYTYPE_FAST
        }
        guard let down = event(code: Int(code), state: Int(NX_KEYDOWN)),
              let up = event(code: Int(code), state: Int(NX_KEYUP)) else {
            throw MediaKeyError.eventCreationFailed
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func event(code: Int, state: Int) -> CGEvent? {
        NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state)),
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS),
            data1: (code << 16) | (state << 8),
            data2: -1
        )?.cgEvent
    }
}

private enum MediaKeyError: LocalizedError {
    case accessDenied
    case eventCreationFailed

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            let section: String
            if #available(macOS 27, *) {
                section = "Device Control and Data Access"
            } else {
                section = "Accessibility"
            }
            return "Allow this copy of 90 seconds in System Settings → Privacy & Security → \(section). Quit and reopen the app to resume automatic track changes."
        case .eventCreationFailed:
            return "Could not create the media key event."
        }
    }
}

@MainActor
final class Preview: ObservableObject {
    @Published private(set) var diagnostics = ""
    private var diagnosticsOpen = false

    enum Phase: Hashable {
        case idle, playing, changingTrack, paused
    }

    static let maximumDurationSeconds = 3_600

    @Published var playSeconds: Int {
        didSet { defaults.set(playSeconds, forKey: "playSeconds") }
    }
    @Published private(set) var status: String?
    @Published private(set) var nowPlayingTrack: NowPlayingTrack?
    @Published private(set) var playerIsPlaying: Bool?
    @Published private(set) var isAutoAdvanceEnabled = true
    @Published private(set) var hasMediaKeyAccess = false
    @Published private(set) var showsAccessNotice = false
    @Published private(set) var hasActiveAudioOutput = false
    @Published private(set) var phase: Phase = .idle
    @Published private var phaseStart: ContinuousClock.Instant?

    private let defaults: UserDefaults
    private var nowPlayingProcess: Process?
    private var nowPlayingTask: Task<Void, Never>?
    private var snapshotTask: Task<Void, Never>?
    private var lastPlayerSnapshot: NowPlayingSnapshot?
    private var lastTrackIdentity: String?
    private var expectedTrackChangeUntil: ContinuousClock.Instant?
    private var didCheckAccessOnLaunch = false
    private var isRequestingMediaKeyAccess = false
    private var task: Task<Void, Never>?
    private var volumeBeforeFade: OutputVolume?
    private var phaseDuration: Duration = .zero
    private var countdownTotalDuration: Duration = .zero

    private let audioSystem = AudioObjectID(kAudioObjectSystemObject)
    private var audioProcessList = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyProcessObjectList,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private var processOutput = AudioObjectPropertyAddress(
        mSelector: kAudioProcessPropertyIsRunningOutput,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private var observedAudioProcesses: Set<AudioObjectID> = []
    private var observedOutputDevice = AudioObjectID(kAudioObjectUnknown)
    private var isObservingAudioOutput = false
    private lazy var audioOutputListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        MainActor.assumeIsolated {
            self?.refreshAudioOutput()
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedPlay = defaults.object(forKey: "playSeconds") as? Int ?? 90
        playSeconds = min(max(1, savedPlay), Self.maximumDurationSeconds)
        refreshMediaKeyAccess()
    }

    func observeNowPlaying(bundle: Bundle = .main) {
        guard nowPlayingProcess == nil,
              let script = bundle.url(forResource: "NowPlayingBridge", withExtension: "pl"),
              let frameworks = bundle.privateFrameworksURL else { return }
        let library = frameworks.appendingPathComponent("NowPlayingBridge.dylib")
        guard FileManager.default.fileExists(atPath: library.path) else { return }
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script.path, library.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            volumeLog.error("Could not start Now Playing: \(error.localizedDescription, privacy: .public)")
            return
        }
        nowPlayingProcess = process
        nowPlayingTask = Task { [weak self] in
            do {
                for try await line in output.fileHandleForReading.bytes.lines {
                    guard !Task.isCancelled else { break }
                    guard let snapshot = try? JSONDecoder().decode(NowPlayingSnapshot.self, from: Data(line.utf8)) else { continue }
                    self?.receivePlayerSnapshot(snapshot)
                }
            } catch {
                if !Task.isCancelled {
                    volumeLog.error("Now Playing stream failed: \(error.localizedDescription, privacy: .public)")
                }
            }
            try? output.fileHandleForReading.close()
            if self?.nowPlayingProcess === process {
                if process.isRunning { process.terminate() }
                self?.snapshotTask?.cancel()
                self?.nowPlayingTrack = nil
                self?.playerIsPlaying = nil
                self?.lastPlayerSnapshot = nil
                self?.lastTrackIdentity = nil
                self?.nowPlayingProcess = nil
                self?.nowPlayingTask = nil
            }
        }
    }

    func stopObservingNowPlaying() {
        snapshotTask?.cancel()
        snapshotTask = nil
        nowPlayingTask?.cancel()
        nowPlayingTask = nil
        if let process = nowPlayingProcess, process.isRunning { process.terminate() }
        nowPlayingProcess = nil
        nowPlayingTrack = nil
        playerIsPlaying = nil
        lastPlayerSnapshot = nil
        lastTrackIdentity = nil
    }

    private func receivePlayerSnapshot(_ snapshot: NowPlayingSnapshot) {
        snapshotTask?.cancel()
        if playerIsPlaying != snapshot.playing || lastPlayerSnapshot == nil {
            applyPlayerSnapshot(snapshot)
            return
        }
        snapshotTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(120)) }
            catch { return }
            self?.applyPlayerSnapshot(snapshot)
        }
    }

    private func applyPlayerSnapshot(_ snapshot: NowPlayingSnapshot) {
        let trackChanged = lastTrackIdentity != nil && snapshot.trackIdentity != nil
            && lastTrackIdentity != snapshot.trackIdentity
        if let identity = snapshot.trackIdentity { lastTrackIdentity = identity }
        if let deadline = expectedTrackChangeUntil, deadline < .now { expectedTrackChangeUntil = nil }
        let wasOurTrackChange = trackChanged && expectedTrackChangeUntil != nil
        if wasOurTrackChange { expectedTrackChangeUntil = nil }
        lastPlayerSnapshot = snapshot
        nowPlayingTrack = snapshot.track
        playerIsPlaying = snapshot.playing

        guard isAutoAdvanceEnabled, hasMediaKeyAccess else { return }
        if snapshot.playerPID == 0 && snapshot.track == nil {
            lastTrackIdentity = nil
            _ = cancelRun()
            return
        }
        if trackChanged && !wasOurTrackChange {
            guard cancelRun() else { return }
            if snapshot.playing { beginRun() }
            else { preparePausedRound() }
            recordDiagnostic("Player changed track externally. Reset the countdown without sending another track command.")
            return
        }
        synchronizePlayerPlayback()
    }

    private func synchronizePlayerPlayback() {
        guard isAutoAdvanceEnabled, hasMediaKeyAccess, let playerIsPlaying else { return }
        if playerIsPlaying {
            if phase == .paused { resumeRun() }
            else if phase == .idle { beginRun() }
        } else if phase == .playing {
            pauseRunForPlayer()
        }
    }

    func refreshMediaKeyAccess() {
        updateMediaKeyAccess(isGranted: CGPreflightPostEventAccess())
        synchronizePlayerPlayback()
    }

    func checkMediaKeyAccessOnLaunch() {
        guard !didCheckAccessOnLaunch else { return }
        didCheckAccessOnLaunch = true
        refreshMediaKeyAccess()
        if !hasMediaKeyAccess && !defaults.bool(forKey: "mediaKeyAccessNoticeDismissed") {
            requestMediaKeyAccess()
        }
    }

    func requestMediaKeyAccess() {
        guard !isRequestingMediaKeyAccess else { return }
        isRequestingMediaKeyAccess = true
        hideAccessNotice()
        do {
            try MediaKey.requestAccessIfNeeded()
            updateMediaKeyAccess(isGranted: true)
        } catch {
            handlePlaybackError(error)
        }
        isRequestingMediaKeyAccess = false
        // An explicit request can show guidance again after a saved dismissal.
        showsAccessNotice = !hasMediaKeyAccess
        synchronizePlayerPlayback()
    }

    private func updateMediaKeyAccess(isGranted: Bool) {
        hasMediaKeyAccess = isGranted
        if isGranted {
            defaults.set(true, forKey: "mediaKeyAccessWasGranted")
            showsAccessNotice = false
        } else {
            if defaults.bool(forKey: "mediaKeyAccessWasGranted") {
                defaults.set(false, forKey: "mediaKeyAccessNoticeDismissed")
                defaults.set(false, forKey: "mediaKeyAccessWasGranted")
            }
            showsAccessNotice = didCheckAccessOnLaunch && !isRequestingMediaKeyAccess
                && !defaults.bool(forKey: "mediaKeyAccessNoticeDismissed")
        }
    }

    func hideAccessNotice() {
        showsAccessNotice = false
    }

    func dismissAccessNotice() {
        defaults.set(true, forKey: "mediaKeyAccessNoticeDismissed")
        hideAccessNotice()
    }

    private func handlePlaybackError(_ error: Error) {
        if let mediaKeyError = error as? MediaKeyError, case .accessDenied = mediaKeyError {
            updateMediaKeyAccess(isGranted: false)
            status = nil
        } else {
            status = error.localizedDescription
        }
    }

    var isRunning: Bool { phase != .idle }
    var isPlaying: Bool { phase == .playing }
    var isSystemPlaying: Bool { playerIsPlaying ?? hasActiveAudioOutput }
    var canResetTimer: Bool { isPlaying || phase == .paused }
    var canChangeTrack: Bool { nowPlayingTrack != nil || isPlaying || hasActiveAudioOutput }

    var remainingSeconds: Int64 {
        let remaining = remainingDuration.components
        // Keep the full starting second visible, then reach zero at the deadline.
        return remaining.seconds + (remaining.attoseconds > 0 ? 1 : 0)
    }

    var countdownColorProgress: Double? {
        let duration = isRunning ? countdownTotalDuration : .seconds(playSeconds)
        guard duration >= .seconds(7) else { return nil }
        let remaining = remainingDuration
        if remaining >= duration * 9 / 10 { return 0 }
        if remaining <= duration / 10 { return 1 }
        return min(1, max(0, (0.9 - remaining / duration) / 0.8))
    }

    private var remainingDuration: Duration {
        if phase == .paused { return phaseDuration }
        guard let phaseStart else { return .seconds(playSeconds) }
        let elapsed = max(.zero, phaseStart.duration(to: .now))
        return max(.zero, phaseDuration - elapsed)
    }

    func observeAudioOutput() {
        guard !isObservingAudioOutput else { return }
        guard #available(macOS 14.2, *) else {
            status = "Audio output detection requires macOS 14.2 or later."
            return
        }
        guard AudioObjectAddPropertyListenerBlock(
            audioSystem, &audioProcessList, .main, audioOutputListener
        ) == noErr else {
            status = "Could not monitor audio output on this Mac."
            return
        }
        isObservingAudioOutput = true
        var defaultOutput = OutputVolume.defaultOutputAddress
        AudioObjectAddPropertyListenerBlock(audioSystem, &defaultOutput, .main, audioOutputListener)
        refreshAudioOutput()
    }

    func stopObservingAudioOutput() {
        guard isObservingAudioOutput else { return }
        isObservingAudioOutput = false
        AudioObjectRemovePropertyListenerBlock(audioSystem, &audioProcessList, .main, audioOutputListener)
        var defaultOutput = OutputVolume.defaultOutputAddress
        AudioObjectRemovePropertyListenerBlock(audioSystem, &defaultOutput, .main, audioOutputListener)
        observeOutputDevice(AudioObjectID(kAudioObjectUnknown))
        for process in observedAudioProcesses {
            AudioObjectRemovePropertyListenerBlock(process, &processOutput, .main, audioOutputListener)
        }
        observedAudioProcesses.removeAll()
    }

    private func observeOutputDevice(_ device: AudioObjectID) {
        guard device != observedOutputDevice else { return }
        for var address in [OutputVolume.muteAddress, OutputVolume.address] {
            if observedOutputDevice != kAudioObjectUnknown {
                AudioObjectRemovePropertyListenerBlock(observedOutputDevice, &address, .main, audioOutputListener)
            }
            if device != kAudioObjectUnknown && AudioObjectHasProperty(device, &address) {
                AudioObjectAddPropertyListenerBlock(device, &address, .main, audioOutputListener)
            }
        }
        observedOutputDevice = device
    }

    private func refreshAudioOutput() {
        guard isObservingAudioOutput else { return }
        let outputDevice = OutputVolume.defaultDevice()
        observeOutputDevice(outputDevice)
        var size: UInt32 = 0
        let objectSize = MemoryLayout<AudioObjectID>.stride
        guard AudioObjectGetPropertyDataSize(audioSystem, &audioProcessList, 0, nil, &size) == noErr else {
            hasActiveAudioOutput = false
            return
        }

        var processes = [AudioObjectID](repeating: 0, count: Int(size) / objectSize)
        if !processes.isEmpty {
            let result = processes.withUnsafeMutableBufferPointer { buffer in
                AudioObjectGetPropertyData(audioSystem, &audioProcessList, 0, nil, &size, buffer.baseAddress!)
            }
            guard result == noErr else {
                hasActiveAudioOutput = false
                return
            }
        }

        let currentProcesses = Set(processes.prefix(Int(size) / objectSize))
        for process in observedAudioProcesses.subtracting(currentProcesses) {
            AudioObjectRemovePropertyListenerBlock(process, &processOutput, .main, audioOutputListener)
            observedAudioProcesses.remove(process)
        }
        for process in currentProcesses.subtracting(observedAudioProcesses) {
            if AudioObjectAddPropertyListenerBlock(process, &processOutput, .main, audioOutputListener) == noErr {
                observedAudioProcesses.insert(process)
            }
        }

        let isActive = outputDevice != kAudioObjectUnknown && !OutputVolume.isSilenced(outputDevice)
            && currentProcesses.contains { process in
                var running: UInt32 = 0
                var runningSize = UInt32(MemoryLayout<UInt32>.size)
                return AudioObjectGetPropertyData(process, &processOutput, 0, nil, &runningSize, &running) == noErr
                    && running != 0
            }
        if hasActiveAudioOutput != isActive {
            hasActiveAudioOutput = isActive
        }
    }

    func start() {
        isAutoAdvanceEnabled = true
        do {
            try MediaKey.requestAccessIfNeeded()
            updateMediaKeyAccess(isGranted: true)
            if playerIsPlaying == nil, hasActiveAudioOutput, task == nil { beginRun() }
            else { synchronizePlayerPlayback() }
        } catch {
            handlePlaybackError(error)
        }
    }

    func toggleSystemPlayback() {
        let shouldPlay = !isSystemPlaying
        do {
            try MediaKey.requestAccessIfNeeded()
            updateMediaKeyAccess(isGranted: true)
            try MediaKey.playPause.post()
            snapshotTask?.cancel()
            playerIsPlaying = shouldPlay
            synchronizePlayerPlayback()
            status = nil
        } catch {
            handlePlaybackError(error)
        }
    }

    func reset() {
        guard canResetTimer else { return }
        let wasPaused = phase == .paused
        guard cancelRun() else { return }
        if wasPaused { preparePausedRound() }
        else { beginRun() }
    }

    func previousTrack() {
        changeTrack(.previousTrack)
    }

    func nextTrack() {
        changeTrack(.nextTrack)
    }

    private func changeTrack(_ key: MediaKey) {
        refreshAudioOutput()
        guard canChangeTrack else { return }
        let restart = isAutoAdvanceEnabled && isSystemPlaying
        do {
            try MediaKey.requestAccessIfNeeded()
            updateMediaKeyAccess(isGranted: true)
            guard cancelRun() else { return }
            expectedTrackChangeUntil = .now.advanced(by: .seconds(3))
            try key.post()
            if restart {
                beginRun()
            } else {
                status = nil
            }
        } catch {
            expectedTrackChangeUntil = nil
            handlePlaybackError(error)
        }
    }

    private func beginRun() {
        let play = Duration.seconds(playSeconds)
        status = nil
        beginPlaying(for: play)
        task = Task {
            await run(play: play)
        }
    }

    func stop() {
        isAutoAdvanceEnabled = false
        _ = cancelRun()
    }

    private func preparePausedRound() {
        phaseDuration = .seconds(playSeconds)
        countdownTotalDuration = phaseDuration
        phaseStart = nil
        phase = .paused
    }

    private func pauseRunForPlayer() {
        task?.cancel()
        task = nil
        preparePausedRound()
        _ = restoreVolume()
        recordDiagnostic("Playback paused. Countdown reset to \(playSeconds)s.")
    }

    private func resumeRun() {
        guard phase == .paused, restoreVolume() else { return }
        let remaining = phaseDuration
        beginPlaying(for: remaining, total: countdownTotalDuration)
        task = Task { await run(play: remaining) }
    }

    private func cancelRun() -> Bool {
        task?.cancel()
        clearRun()
        return restoreVolume()
    }

    private func clearRun() {
        phaseStart = nil
        task = nil
        phase = .idle
    }

    private func run(play initialPlay: Duration) async {
        var play = initialPlay
        defer {
            if !Task.isCancelled {
                clearRun()
            }
        }

        do {
            while true {
                guard let start = phaseStart else { return }
                try await playPhase(from: start, duration: play)

                // Send Next Track at zero, then fade back up before starting the play clock.
                phase = .changingTrack
                expectedTrackChangeUntil = .now.advanced(by: .seconds(3))
                try MediaKey.nextTrack.post()
                recordDiagnostic("Sent Next Track.")
                try await fadeIn()
                guard restoreVolume() else { return }
                // Apply the latest duration when the next round begins.
                play = .seconds(playSeconds)
                beginPlaying(for: play)
                if playerIsPlaying == false {
                    pauseRunForPlayer()
                    return
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            handlePlaybackError(error)
            recordDiagnostic("Playback workflow stopped. \(error.localizedDescription)", isError: true)
            _ = restoreVolume()
        }
    }

    private func beginPlaying(for duration: Duration, total: Duration? = nil) {
        phaseDuration = duration
        countdownTotalDuration = total ?? duration
        phaseStart = .now
        phase = .playing
        recordDiagnostic("Play countdown started at \(duration.components.seconds)s.")
    }

    func recordClockTick(_ remaining: Int64) {
        guard phase == .playing else { return }
        recordDiagnostic("Play time remaining: \(remaining)s.")
    }

    private func playPhase(from start: ContinuousClock.Instant, duration: Duration) async throws {
        // Use the play clock's deadline so the fade fits inside the selected duration.
        let fadeDuration = min(.seconds(2), duration)
        let deadline = start.advanced(by: duration)
        let fadeStart = start.advanced(by: duration - fadeDuration)
        try await Task.sleep(until: fadeStart, clock: .continuous)
        try Task.checkCancellation()
        let output = try OutputVolume()
        volumeBeforeFade = output
        recordDiagnostic("Saved volume: \(output.level.formatted(.percent)) (device \(output.device)).")
        recordDiagnostic("Fading to zero over the last \(fadeDuration.components.seconds) seconds of Play.")
        let steps = Int(fadeDuration / .milliseconds(50))

        for step in 1..<steps {
            let stepDeadline = fadeStart.advanced(by: fadeDuration * step / steps)
            try await Task.sleep(until: stepDeadline, clock: .continuous)
            try Task.checkCancellation()
            let remaining = ContinuousClock.now.duration(to: deadline)
            if remaining <= .zero { break }
            try output.set(output.level * Float32(remaining / fadeDuration))
        }
        try await Task.sleep(until: deadline, clock: .continuous)
        try Task.checkCancellation()
        try output.set(0)
        recordDiagnostic("Play deadline reached. Set volume to 0%.")
    }

    private func restoreVolume() -> Bool {
        guard let output = volumeBeforeFade else { return true }
        recordDiagnostic("Restoring \(output.level.formatted(.percent)) on device \(output.device). Current output device: \(OutputVolume.defaultDevice()).")
        do {
            try output.restore()
        } catch {
            recordDiagnostic("Volume restore failed. \(error.localizedDescription)", isError: true)
            return false
        }
        volumeBeforeFade = nil
        guard diagnosticsOpen else { return true }
        if let readback = output.readLevel() {
            let mute = OutputVolume.readMute(output.device).map { $0 == 0 ? "off" : "on" } ?? "unavailable"
            recordDiagnostic("Restore readback: \(readback.formatted(.percent)); mute: \(mute).")
        } else {
            recordDiagnostic("macOS accepted the restore, but the volume could not be read back.", isError: true)
        }
        return true
    }

    private func fadeIn() async throws {
        guard let output = volumeBeforeFade else { return }
        let start = ContinuousClock.now
        let duration = Duration.milliseconds(500)
        recordDiagnostic("Fading in over half a second.")
        for step in 1..<10 {
            let stepDeadline = start.advanced(by: duration * step / 10)
            try await Task.sleep(until: stepDeadline, clock: .continuous)
            try Task.checkCancellation()
            let elapsed = start.duration(to: .now)
            if elapsed >= duration { break }
            do {
                try output.set(output.level * Float32(elapsed / duration))
            } catch {
                recordDiagnostic("Fade-in write failed. \(error.localizedDescription)", isError: true)
                break
            }
        }
        try await Task.sleep(until: start.advanced(by: duration), clock: .continuous)
        try Task.checkCancellation()
    }

    func setDiagnosticsOpen(_ isOpen: Bool) {
        diagnosticsOpen = isOpen
        if !isOpen { diagnostics = "" }
    }

    private func recordDiagnostic(_ message: @autoclosure () -> String, isError: Bool = false) {
        guard diagnosticsOpen else { return }
        let message = message()
        let timestamp = Date.now.formatted(date: .omitted, time: .standard)
        diagnostics += "\(timestamp)  \(message)\n"
        if isError {
            volumeLog.error("\(message, privacy: .public)")
        } else {
            volumeLog.info("\(message, privacy: .public)")
        }
    }
}

private struct OutputVolume {
    let device: AudioDeviceID
    let level: Float32
    private let volumeAddress: AudioObjectPropertyAddress
    private let savedMute: UInt32?

    static var address: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    static var muteAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    static var defaultOutputAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    static func defaultDevice() -> AudioDeviceID {
        var output = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var defaultOutput = defaultOutputAddress
        let result = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &defaultOutput, 0, nil, &size, &output
        )
        return result == noErr ? output : AudioDeviceID(kAudioObjectUnknown)
    }

    static func isSilenced(_ device: AudioDeviceID) -> Bool {
        (readMute(device) ?? 0) != 0 || readLevel(device) == 0
    }

    static func readMute(_ device: AudioDeviceID) -> UInt32? {
        var mute = muteAddress
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectHasProperty(device, &mute),
              AudioObjectGetPropertyData(device, &mute, 0, nil, &size, &muted) == noErr else {
            return nil
        }
        return muted
    }

    private static func readLevel(_ device: AudioDeviceID, at property: AudioObjectPropertyAddress = Self.address) -> Float32? {
        var address = property
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectHasProperty(device, &address),
              AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr else {
            return nil
        }
        return volume
    }

    func readLevel() -> Float32? {
        Self.readLevel(device, at: volumeAddress)
    }

    init() throws {
        let output = Self.defaultDevice()
        guard output != kAudioObjectUnknown else {
            throw VolumeError("Could not find the current audio output.")
        }

        // Use the device's main volume control when it exposes one.
        var address = Self.address
        address.mSelector = kAudioDevicePropertyVolumeScalar
        if !Self.canSetVolume(output, at: &address) {
            address = Self.address
        }
        guard Self.canSetVolume(output, at: &address) else {
            throw VolumeError("The current audio output has no adjustable system volume.")
        }
        guard let volume = Self.readLevel(output, at: address) else {
            throw VolumeError("Could not read the current output volume.")
        }
        device = output
        level = volume
        volumeAddress = address
        savedMute = Self.readMute(output)
    }

    private static func canSetVolume(_ device: AudioDeviceID, at address: inout AudioObjectPropertyAddress) -> Bool {
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(device, &address)
            && AudioObjectIsPropertySettable(device, &address, &settable) == noErr
            && settable.boolValue
    }

    func set(_ level: Float32) throws {
        try set(level, at: volumeAddress)
    }

    private func set(_ level: Float32, at property: AudioObjectPropertyAddress) throws {
        var address = property
        var volume = level
        let result = AudioObjectSetPropertyData(
            device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &volume
        )
        guard result == noErr else {
            throw VolumeError("Could not set the output volume (Core Audio error \(result)).")
        }
    }

    func restore() throws {
        do {
            try set(level)
            if level > 0, readLevel() == 0 {
                throw VolumeError("The output volume stayed at zero after restoration.")
            }
        } catch {
            var fallback = Self.address
            if fallback.mSelector == volumeAddress.mSelector {
                fallback.mSelector = kAudioDevicePropertyVolumeScalar
            }
            guard Self.canSetVolume(device, at: &fallback) else { throw error }
            try set(level, at: fallback)
            if level > 0, Self.readLevel(device, at: fallback) == 0 {
                throw VolumeError("The output volume stayed at zero after both restore attempts.")
            }
        }
        guard var mute = savedMute, let currentMute = Self.readMute(device), mute != currentMute else { return }
        var address = Self.muteAddress
        let result = AudioObjectSetPropertyData(
            device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &mute
        )
        guard result == noErr else {
            throw VolumeError("Could not restore the output mute state (Core Audio error \(result)).")
        }
    }
}

private struct VolumeError: LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }
}
