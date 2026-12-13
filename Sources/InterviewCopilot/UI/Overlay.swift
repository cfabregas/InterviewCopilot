import AppKit
import SwiftUI

/// 悬浮窗的外观和行为设置
@MainActor
final class OverlaySettings: ObservableObject {
    weak var panel: NSPanel?

    // 外观和行为都记在偏好设置里，下次启动沿用
    private static let defaults = UserDefaults.standard
    private static func saved<T>(_ key: String, _ fallback: T) -> T { defaults.object(forKey: "overlay.\(key)") as? T ?? fallback }
    private func save(_ key: String, _ value: Any) { Self.defaults.set(value, forKey: "overlay.\(key)") }

    @Published var showSource: Bool = saved("showSource", true) { didSet { save("showSource", showSource) } }
    @Published var fontSize: Double = saved("fontSize", 20.0) { didSet { save("fontSize", fontSize) } }
    @Published var opacity: Double = saved("opacity", 0.25) { didSet { save("opacity", opacity) } }
    @Published var maxLines: Int = saved("maxLines", 4) { didSet { save("maxLines", maxLines) } }

    @Published var clickThrough: Bool = saved("clickThrough", true) {
        didSet {
            (panel as? OverlayPanel)?.setClickThrough(clickThrough)
            save("clickThrough", clickThrough)
        }
    }
    @Published var hideFromSharing: Bool = saved("hideFromSharing", true) {
        didSet {
            panel?.sharingType = hideFromSharing ? .none : .readOnly
            save("hideFromSharing", hideFromSharing)
        }
    }
    @Published var visible = true {
        didSet { refresh() }
    }
    /// 只有面试进行中才显示悬浮窗；⌃⌥H 可以在进行中临时隐藏
    var sessionActive = false {
        didSet { refresh() }
    }

    private func refresh() {
        if visible && sessionActive { panel?.orderFrontRegardless() } else { panel?.orderOut(nil) }
    }
}

/// 字幕悬浮窗：不抢焦点，浮在所有窗口和全屏应用之上，默认不出现在截屏和屏幕共享里。
final class OverlayPanel: NSPanel {
    init(content: some View) {
        // 默认铺满主屏幕(不盖菜单栏和程序坞)：答案是一列可以滚动的卡片，需要大的地方
        let screen = NSScreen.screens[0].visibleFrame
        let rect = screen
        super.init(contentRect: rect,
                   styleMask: [.nonactivatingPanel, .borderless, .resizable],
                   backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        sharingType = .none   // 启动后由 AppDelegate 按保存的设置再设一次
        minSize = NSSize(width: 360, height: 90)
        maxSize = NSSize(width: 10000, height: 10000)
        let hosting = DraggableHostingView(rootView: content)
        // 不让字幕内容反过来撑大窗口：否则字幕一多窗口会被撑到几千点高，文字跑到屏幕外
        hosting.sizingOptions = []
        contentView = hosting
        // 换了新的保存名字：以前保存的小窗口位置不再沿用，第一次打开就是铺满屏幕
        setFrameAutosaveName("SubtitleOverlayFull")
        // 上次保存的位置如果异常(不在屏幕内)，回到默认位置
        if !screen.contains(frame) {
            setFrame(rect, display: false)
        }
    }

    /// 鼠标穿透时不接收任何鼠标事件，也去掉可调整大小：否则鼠标移到边缘仍会出现调整大小的光标，却拖不动
    func setClickThrough(_ on: Bool) {
        ignoresMouseEvents = on
        if on { styleMask.remove(.resizable) } else { styleMask.insert(.resizable) }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// 答案卡：像一张提词卡。左边一条提词黄的竖线，先是问题，再是中文要点，最后是可以照着说的回答
struct AnswerCardView: View {
    let card: AnswerCard
    let fontSize: Double

    private let cue = Color(red: 0.95, green: 0.74, blue: 0.33)

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 1.5).fill(cue).frame(width: 3)
            VStack(alignment: .leading, spacing: 7) {
                Text(card.question)
                    .font(.system(size: fontSize * 0.6))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(2)
                if card.text.isEmpty, card.error == nil {
                    Text(L("正在准备回答…"))
                        .font(.system(size: fontSize * 0.75))
                        .foregroundStyle(.white.opacity(0.6))
                }
                if !card.points.isEmpty {
                    Text(card.points)
                        .font(.system(size: fontSize * 0.85, weight: .semibold))
                        .foregroundStyle(cue)
                        .lineSpacing(3)
                }
                if !card.script.isEmpty {
                    Text(card.script)
                        .font(.system(size: fontSize * 0.75))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineSpacing(3)
                }
                if let error = card.error {
                    Text(L("答案生成失败：") + error)
                        .font(.system(size: fontSize * 0.6))
                        .foregroundStyle(Color(red: 1, green: 0.5, blue: 0.45))
                        .lineLimit(3)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 12).padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.08)))
    }
}

/// 悬浮窗右上角"结束面试"按钮占的区域(含边距)，拖动窗口时要让开
enum OverlayLayout {
    static let endButtonWidth: CGFloat = 170
    static let endButtonHeight: CGFloat = 56
}

/// SwiftUI 内容会吃掉鼠标事件，导致无边框窗口拖不动。这里直接把按下鼠标变成拖动窗口。
final class DraggableHostingView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        // 右上角留给"结束面试"按钮：那里的点击交给按钮，其余地方按下就拖动窗口
        let point = event.locationInWindow
        if bounds.width - point.x < OverlayLayout.endButtonWidth && bounds.height - point.y < OverlayLayout.endButtonHeight {
            super.mouseDown(with: event)
            return
        }
        window?.performDrag(with: event)
    }
}

struct SubtitleOverlayView: View {
    @ObservedObject var controller: SessionController
    @ObservedObject var settings: OverlaySettings
    @ObservedObject var answers: AnswerEngine

    var body: some View {
        // 左右两列：左边只放听译的字幕，右边放识别到的问题和答案；关掉实时答案时字幕占满整个宽度
        GeometryReader { geometry in
            HStack(alignment: .top, spacing: 0) {
                subtitles
                    .frame(width: answers.enabled ? geometry.size.width * 0.42 : geometry.size.width)
                if answers.enabled {
                    Rectangle().fill(.white.opacity(0.12)).frame(width: 1).padding(.vertical, 18)
                    answerColumn.frame(maxWidth: .infinity)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            // 关掉鼠标穿透时才出现：可以直接在悬浮窗上结束面试
            if !settings.clickThrough && controller.isRunning {
                Button {
                    Task { await controller.stop() }
                } label: {
                    Label(L("结束面试"), systemImage: "stop.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Capsule().fill(Color(red: 0.86, green: 0.25, blue: 0.22)))
                }
                .buttonStyle(.plain)
                .padding(.top, 12).padding(.trailing, 14)
                .help(L("结束这场面试"))
            }
        }
        .modifier(OverlayBackground(opacity: settings.opacity))
    }

    // MARK: 左列：听译字幕

    private var subtitles: some View {
        VStack(alignment: .leading, spacing: 10) {
            if controller.noSystemAudio && controller.isRunning {
                // 系统声音一直是静音：通常是没有授权，或授权失效了
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "speaker.slash.fill")
                    Text(L("听不到对方的声音。请到 系统设置 → 隐私与安全性 → 屏幕与系统音频录制，打开本应用的系统音频录制权限，然后重新开始。"))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: settings.fontSize * 0.65, weight: .medium))
                .foregroundStyle(Color(red: 1, green: 0.72, blue: 0.4))
            }
            if controller.lines.isEmpty {
                HStack(spacing: 8) {
                    TallyLamp(on: controller.isRunning, size: 8)
                    Text(controller.isRunning ? L("正在听…") : L("未开始"))
                        .font(.system(size: settings.fontSize * 0.75))
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 0)
            } else {
                // 一列滚动的字幕，最新的在底部；越早的越淡，眼睛自然落在最新一句上
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(controller.lines) { line in
                                subtitleLine(line, latest: line.id == controller.lines.last?.id).id(line.id)
                            }
                        }
                    }
                    .defaultScrollAnchor(.bottom)
                    .onChange(of: controller.lines.last?.id) {
                        guard let id = controller.lines.last?.id else { return }
                        proxy.scrollTo(id, anchor: .bottom)
                    }
                }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func subtitleLine(_ line: SubtitleLine, latest: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if !controller.mode.shouldTranslate(line.source) {
                // 不翻译的句子(自动识别里的中文)：原文就是主字幕
                Text(line.source)
                    .font(.system(size: settings.fontSize, weight: latest ? .semibold : .regular))
                    .foregroundStyle(.white.opacity(line.isFinal ? (latest ? 1 : 0.72) : 0.7))
                    .lineSpacing(2)
            } else if settings.showSource {
                Text(line.source)
                    .font(.system(size: settings.fontSize * 0.66))
                    .foregroundStyle(.white.opacity(line.isFinal ? 0.62 : 0.45))
            }
            if !line.translation.isEmpty {
                Text(line.translation)
                    .font(.system(size: settings.fontSize, weight: latest ? .semibold : .regular))
                    .foregroundStyle(.white.opacity(line.translationIsProvisional ? 0.6 : (latest ? 1 : 0.72)))
                    .lineSpacing(2)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 右列：问题和答案

    private var answerColumn: some View {
        Group {
            if answers.cards.isEmpty {
                Text(controller.isRunning ? L("识别到的问题和答案会出现在这里") : "")
                    .font(.system(size: settings.fontSize * 0.7))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                // 所有答案按时间排成一列，新的在下面；有新答案时滚到底，往上滚可以看前面的
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(answers.cards) { card in
                                AnswerCardView(card: card, fontSize: settings.fontSize)
                                    .opacity(card.id == answers.cards.last?.id ? 1 : 0.82)
                                    .id(card.id)
                            }
                        }
                        .padding(.bottom, 4)
                    }
                    .defaultScrollAnchor(.bottom)
                    .onChange(of: answers.cards.last?.id) {
                        guard let id = answers.cards.last?.id else { return }
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .bottom) }
                    }
                }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxHeight: .infinity)
    }
}

/// 悬浮窗的底：深色半透明。不加玻璃，玻璃会把后面的会议画面糊掉
private struct OverlayBackground: ViewModifier {
    let opacity: Double

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        content
            .background(shape.fill(Color(red: 0.06, green: 0.08, blue: 0.11).opacity(opacity)))
            .overlay(shape.strokeBorder(.white.opacity(opacity > 0.05 ? 0.1 : 0)))
            .clipShape(shape)
    }
}

