import Foundation

/// 阿里云百炼的翻译专用模型 Qwen-MT(qwen-mt-plus / flash / lite)。只做翻译，不会去回答原文里的问题；
/// 支持术语表和领域提示，用阿里云密钥。文档：https://help.aliyun.com/zh/model-studio/machine-translation
struct QwenMTTranslator: TranslationProvider {
    let apiKey: String
    let model: String
    let mode: LanguageMode

    /// 技术面试里常见、通用翻译容易翻错的说法
    static let glossary: [(String, String)] = [
        ("copy trading", "跟单交易"),
        ("state management", "状态管理"),
        ("first-screen load", "首屏加载"),
        ("first screen", "首屏"),
        ("dropping frames", "丢帧"),
        ("drop frames", "丢帧"),
        ("stale data", "过期数据"),
        ("component library", "组件库"),
        ("micro-frontend", "微前端"),
        ("server-side rendering", "服务端渲染"),
        ("code review", "代码评审"),
        ("on-call", "值班"),
        ("product manager", "产品经理"),
        ("stakeholder", "相关方"),
    ]

    func translate(_ text: String) async throws -> String {
        let english = mode.translationPair == .enToZh
        var options: [String: Any] = [
            "source_lang": english ? "English" : "Chinese",
            "target_lang": english ? "Chinese" : "English",
            "domains": "This is spoken dialogue from a live software engineering job interview (frontend engineering). Translate naturally and concisely as spoken language; keep product and technology names such as React, Next.js, TypeScript, WebSocket in English.",
        ]
        options["terms"] = Self.glossary.map { english ? ["source": $0.0, "target": $0.1] : ["source": $0.1, "target": $0.0] }
        let body: [String: Any] = [
            "model": model,
            "messages": [["role": "user", "content": text]],
            "translation_options": options,
        ]
        var request = URLRequest(url: URL(string: "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw AppError("Qwen-MT 返回 HTTP \(status)：\(String(decoding: data.prefix(300), as: UTF8.self))")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = (json["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw AppError("Qwen-MT 返回格式不对")
        }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
