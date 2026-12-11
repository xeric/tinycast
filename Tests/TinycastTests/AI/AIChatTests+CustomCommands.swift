import Foundation
import Testing

@testable import Tinycast

extension AIChatTests {
    @Test func aCustomAICommandSendsItsPrivatePromptButShowsOnlyTheModelOutput() async throws {
        let scratch = try ChatScratch()
        let chat = AIChatState(history: scratch.store)
        let provider = ScriptedProvider(rounds: [[.text("你好"), .finished]])
        let conversationID = chat.session.id
        #expect(chat.sendOutputOnly("private translation prompt", using: provider))
        await Self.settled(chat)
        let request = try #require(provider.requests.first)
        #expect(provider.requests.count == 1)
        #expect(request.messages.map(\.text) == ["private translation prompt"])
        #expect(request.messages.map(\.role) == [.user])
        #expect(request.conversationID == conversationID)
        #expect(chat.session.messages.map(\.role) == [.assistant])
        #expect(chat.session.messages.map(\.text) == ["你好"])
        #expect(chat.session.messages.first?.state == .complete)
        #expect(scratch.store.conversations.isEmpty)
        #expect(scratch.reopened().session(id: conversationID) == nil)
    }

    @Test func aChatAfterACustomAICommandStartsWithoutItsHiddenPromptOrOutput() async throws {
        let scratch = try ChatScratch()
        let chat = AIChatState(history: scratch.store)
        #expect(
            chat.sendOutputOnly(
                "private translation prompt", using: ScriptedProvider(rounds: [[.text("你好"), .finished]])))
        await Self.settled(chat)
        let commandID = chat.session.id
        let provider = ScriptedProvider(rounds: [[.text("followed up"), .finished]])
        #expect(chat.send("question", using: provider))
        await Self.settled(chat)
        let request = try #require(provider.requests.first)
        #expect(request.messages.map(\.text) == ["question"])
        #expect(request.conversationID == chat.session.id)
        #expect(request.conversationID != commandID)
        #expect(chat.session.messages.map(\.role) == [.user, .assistant])
        #expect(chat.session.messages.map(\.text) == ["question", "followed up"])
        #expect(scratch.store.conversations.map(\.id) == [chat.session.id])
        #expect(scratch.reopened().session(id: commandID) == nil)
        #expect(
            scratch.reopened().session(id: chat.session.id)?.messages.map(\.text)
                == ["question", "followed up"])
    }

    @Test func aCustomAICommandKeepsItsChosenModelWithoutChangingTheGlobalDefaultOrHistory() async throws {
        let scratch = try ChatScratch()
        let defaults = try ScratchDefaults("ai-command-model")
        let settings = AISettingsStore(defaults: defaults.defaults)
        let connection = AIConnection(name: "Chat", models: ["chat-model"])
        settings.save(connection)
        let defaultModel = AIModelSelection.api(connection: connection.id, model: "chat-model", effort: nil)
        settings.select(defaultModel)
        let storedDefault = defaults.defaults.data(forKey: AppSettingsKey.aiDefaultModel.rawValue)
        let pinned = AIModelSelection.api(connection: UUID(), model: "command-model", effort: "high")
        let command = try settings.addCustomCommand(CustomAICommand(name: "Translate", prompt: "Hello", model: pinned))
        let chat = AIChatState(history: scratch.store)
        #expect(
            chat.sendOutputOnly(
                command.renderedPrompt(arguments: [:]),
                using: ScriptedProvider(rounds: [[.text("你好"), .finished]]), model: command.model))
        await Self.settled(chat)
        #expect(chat.session.model == pinned)
        #expect(settings.defaultModel == defaultModel)
        #expect(defaults.defaults.data(forKey: AppSettingsKey.aiDefaultModel.rawValue) == storedDefault)
        #expect(AISettingsStore(defaults: defaults.defaults).defaultModel == defaultModel)
        #expect(scratch.store.conversations.isEmpty)
        #expect(scratch.reopened().session(id: chat.session.id) == nil)
    }

    @Test func aDefaultModelCustomAICommandHasNoPinnedSelectionAfterPersistence() throws {
        let defaults = try ScratchDefaults("ai-command-model")
        let settings = AISettingsStore(defaults: defaults.defaults)
        let saved = try settings.addCustomCommand(CustomAICommand(name: "Translate", prompt: "Hello"))
        #expect(saved.model == nil)
        #expect(AISettingsStore(defaults: defaults.defaults).customCommand(id: saved.id)?.model == nil)
    }
}
