import Testing
import TrueSightCore

@testable import TrueSightUI

struct BrandIconTests {
    @Test func resolvesMetaModels() {
        #expect(BrandKind.resolve(modelName: "meta/muse-ember-1.1", provider: .openrouter) == .meta)
        #expect(BrandKind.resolve(modelName: "meta-llama/llama-3.3-70b", provider: .openrouter) == .meta)
    }

    @Test func resolvesDeepSeekModels() {
        #expect(BrandKind.resolve(modelName: "deepseek-flash", provider: .openrouter) == .deepseek)
        #expect(BrandKind.resolve(modelName: "deepseek-reasoner", provider: .deepseek) == .deepseek)
    }

    @Test func resolvesClaudeModels() {
        #expect(BrandKind.resolve(modelName: "claude-sonnet-4-6", provider: .anthropic) == .claude)
        #expect(BrandKind.resolve(modelName: "Claude Sonnet 4.6", provider: .openrouter) == .claude)
    }

    @Test func resolvesGeminiModels() {
        #expect(BrandKind.resolve(modelName: "gemini-4-neon-medium", provider: .google) == .gemini)
        #expect(BrandKind.resolve(modelName: "google/gemini-2.5-pro", provider: .openrouter) == .gemini)
    }

    @Test func resolvesOpenAIModels() {
        #expect(BrandKind.resolve(modelName: "gpt-5-codex", provider: .openai) == .openai)
        #expect(BrandKind.resolve(modelName: "o3", provider: .openai) == .openai)
        #expect(BrandKind.resolve(modelName: "o1-preview", provider: .openrouter) == .openai)
        #expect(BrandKind.resolve(modelName: "o4-mini", provider: .openrouter) == .openai)
        #expect(BrandKind.resolve(modelName: "codex-mini", provider: .openrouter) == .openai)
    }

    @Test func fallsBackToProviderAndHarness() {
        #expect(BrandKind.resolve(modelName: "", provider: .openrouter) == .openrouter)
        #expect(BrandKind.resolve(modelName: "custom-route", provider: .openrouter) == .openrouter)
        #expect(
            BrandKind.resolve(modelName: "custom-model", provider: .other, harness: .antigravity) == .antigravity
        )
        #expect(BrandKind.resolve(modelName: "custom-model", provider: .other, harness: .piAgent) == .other)
        #expect(BrandKind.resolve(modelName: "", provider: .anthropic) == .claude)
        #expect(BrandKind.resolve(modelName: "", provider: .deepseek) == .deepseek)
        #expect(BrandKind.resolve(modelName: "", provider: .google) == .gemini)
        #expect(BrandKind.resolve(modelName: "", provider: .openai) == .openai)
    }
}
