import Foundation

/// 实时翻译线路：系统离线翻译总是先上屏(约 0.1 秒)，再用云端译文替换(术语更准)。
/// 本地翻译用不了时，直接用云端那一路。
enum TranslationLine: String, CaseIterable, Identifiable {
    case qwenMT     // 阿里云翻译专用模型 qwen-mt-flash
    case llm        // 当前大模型线路的快档
    case local      // 只用系统离线翻译

    static let defaultsKey = "translationLine"
    static let qwenMTModel = "qwen-mt-flash"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .qwenMT: return L("本地先上屏，Qwen-MT 替换(用阿里云密钥)")
        case .llm: return L("本地先上屏，大模型快档替换")
        case .local: return L("只用本地离线翻译")
        }
    }

    /// 准备情况里显示的短名字
    var shortTitle: String {
        switch self {
        case .qwenMT: return L("本地 + Qwen-MT(%@)", Self.qwenMTModel)
        case .llm: return L("本地 + 大模型(%@)", LLMModels.name(LLMLine.saved, .fast))
        case .local: return L("只用本地离线翻译")
        }
    }

    /// 云端那一路要用的密钥；只用本地时不需要
    var keyAccount: String? {
        switch self {
        case .qwenMT: return LLMLine.qwen.keyAccount
        case .llm: return LLMLine.saved.keyAccount
        case .local: return nil
        }
    }

    var isReady: Bool { keyAccount.map(KeyStore.has) ?? true }

    static var saved: TranslationLine {
        TranslationLine(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .qwenMT
    }

    /// 云端翻译；只用本地或没填密钥时返回 nil
    func makeCloud(mode: LanguageMode) -> TranslationProvider? {
        switch self {
        case .qwenMT:
            return KeyStore.get(LLMLine.qwen.keyAccount).map { QwenMTTranslator(apiKey: $0, model: Self.qwenMTModel, mode: mode) }
        case .llm:
            return LLMTranslator.make(mode: mode)
        case .local:
            return nil
        }
    }
}
