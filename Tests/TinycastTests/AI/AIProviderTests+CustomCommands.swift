import Foundation
import Testing

@testable import Tinycast

extension AIProviderTests {
    @MainActor
    @Test func aCustomAICommandIsTrimmedAndKeepsItsIdentityModelAndArgumentsAfterReload() throws {
        let scratch = try ScratchDefaults("ai-custom-commands")
        let store = AISettingsStore(defaults: scratch.defaults)
        let id = UUID()
        let model = AIModelSelection.api(connection: UUID(), model: "command-model", effort: "high")
        let prompt = "Translate {argument name=\"Text\"} to {argument name=\"Language\" default=\"Chinese\"}."
        let saved = try store.addCustomCommand(
            CustomAICommand(id: id, name: "  Translate  ", prompt: " \n" + prompt + "\n ", model: model))
        #expect(saved.name == "Translate")
        #expect(saved.prompt == prompt)
        #expect(saved.entryID == "ai-command:\(id.uuidString.lowercased())")
        #expect(CustomAICommand.id(fromEntryID: saved.entryID) == id)

        let reopened = AISettingsStore(defaults: scratch.defaults)
        let command = try #require(reopened.customCommand(id: id))
        let argument = try #require(command.arguments.first)
        #expect(command == saved)
        #expect(command.model == model)
        #expect(
            command.renderedPrompt(arguments: [argument.id: "hello"])
                == "Translate \"\"\"hello\"\"\" to \"\"\"Chinese\"\"\".")
    }

    @MainActor
    @Test func customAICommandCRUDNotifiesItsConsumerAndNeverChangesTheDefaultModel() throws {
        let scratch = try ScratchDefaults("ai-custom-commands")
        let store = AISettingsStore(defaults: scratch.defaults)
        let connection = AIConnection(name: "Default", models: ["chat-model"])
        store.save(connection)
        let defaultModel = AIModelSelection.api(connection: connection.id, model: "chat-model", effort: nil)
        store.select(defaultModel)
        let storedDefault = scratch.defaults.data(forKey: AppSettingsKey.aiDefaultModel.rawValue)
        let pinned = AIModelSelection.api(connection: UUID(), model: "command-model", effort: "high")
        var notifications: [[CustomAICommand]] = []
        store.onCustomCommandsChange = { notifications.append($0) }

        let saved = try store.addCustomCommand(CustomAICommand(name: "Translate", prompt: "Hello", model: pinned))
        #expect(notifications == [[saved]])
        var edited = saved
        edited.name = "Translate Updated"
        edited.prompt = "Goodbye"
        try store.updateCustomCommand(edited)
        #expect(notifications == [[saved], [edited]])
        #expect(AISettingsStore(defaults: scratch.defaults).customCommands == [edited])
        try store.updateCustomCommand(edited)
        #expect(notifications == [[saved], [edited]], "an unchanged edit sends no notification")
        #expect(store.removeCustomCommand(id: saved.id) == edited)
        #expect(notifications == [[saved], [edited], []])
        #expect(store.removeCustomCommand(id: saved.id) == nil)
        #expect(notifications == [[saved], [edited], []], "an absent deletion sends no notification")
        #expect(store.defaultModel == defaultModel)
        #expect(scratch.defaults.data(forKey: AppSettingsKey.aiDefaultModel.rawValue) == storedDefault)
        #expect(AISettingsStore(defaults: scratch.defaults).customCommands.isEmpty)
    }

    @MainActor
    @Test func aSettingsRoleCommandCreationReachesTheMainConsumerOnlyOnReload() throws {
        let scratch = try ScratchDefaults("ai-custom-commands")
        let main = AISettingsStore(defaults: scratch.defaults)
        let settings = AISettingsStore(defaults: scratch.defaults)
        var visible: [CustomAICommand] = []
        var notifications = 0
        main.onCustomCommandsChange = {
            visible = $0
            notifications += 1
        }
        let saved = try settings.addCustomCommand(CustomAICommand(name: "Translate", prompt: "Hello"))
        #expect(main.customCommands.isEmpty)
        #expect(visible.isEmpty)
        #expect(notifications == 0)
        main.reload()
        #expect(main.customCommands == [saved])
        #expect(visible == [saved])
        #expect(notifications == 1)
        main.reload()
        #expect(visible == [saved])
        #expect(notifications == 1, "an equal reload does not notify again")
    }

    @MainActor
    @Test func aSettingsRoleCommandEditReloadsThePinnedRouteIntoTheLauncherConsumer() throws {
        let scratch = try ScratchDefaults("ai-custom-commands")
        let main = AISettingsStore(defaults: scratch.defaults)
        let saved = try main.addCustomCommand(CustomAICommand(name: "Translate", prompt: "Hello"))
        let settings = AISettingsStore(defaults: scratch.defaults)
        let pinned = AIModelSelection.api(connection: UUID(), model: "command-model", effort: "high")
        let edited = CustomAICommand(id: saved.id, name: "Translate Updated", prompt: "Goodbye", model: pinned)
        var visible: [CustomAICommand] = [saved]
        var notifications = 0
        main.onCustomCommandsChange = {
            visible = $0
            notifications += 1
        }
        try settings.updateCustomCommand(edited)
        #expect(main.customCommand(id: saved.id) == saved)
        #expect(visible == [saved])
        main.reload()
        #expect(main.customCommand(id: saved.id) == edited)
        #expect(visible == [edited])
        #expect(visible.first?.model == pinned)
        #expect(notifications == 1)
        main.reload()
        #expect(visible == [edited])
        #expect(notifications == 1)
    }

    @MainActor
    @Test func aSettingsRoleCommandDeletionRemovesTheMainConsumersCommandAndPersists() throws {
        let scratch = try ScratchDefaults("ai-custom-commands")
        let main = AISettingsStore(defaults: scratch.defaults)
        let saved = try main.addCustomCommand(CustomAICommand(name: "Translate", prompt: "Hello"))
        let settings = AISettingsStore(defaults: scratch.defaults)
        var visible = [saved]
        var notifications = 0
        main.onCustomCommandsChange = {
            visible = $0
            notifications += 1
        }
        #expect(settings.removeCustomCommand(id: saved.id) == saved)
        #expect(main.customCommands == [saved])
        #expect(visible == [saved])
        main.reload()
        #expect(main.customCommands.isEmpty)
        #expect(visible.isEmpty)
        #expect(notifications == 1)
        #expect(AISettingsStore(defaults: scratch.defaults).customCommands.isEmpty)
        main.reload()
        #expect(notifications == 1)
    }

    @MainActor
    @Test(arguments: [
        (" \n", "Hello", "Enter a name for the AI command."),
        ("Translate", " \n", "Enter a prompt for the AI command."),
        ("Translate\0", "Hello", "Names and prompts cannot contain null characters."),
        ("Translate", "Hello\0", "Names and prompts cannot contain null characters.")
    ])
    func invalidCustomAICommandsAreRejectedWithoutPersistingOrNotifying(
        _ name: String, _ prompt: String, _ message: String
    ) throws {
        let scratch = try ScratchDefaults("ai-custom-commands")
        let store = AISettingsStore(defaults: scratch.defaults)
        var notifications = 0
        store.onCustomCommandsChange = { _ in notifications += 1 }
        #expect(throws: { error in
            (error as? CustomAICommandValidationError)?.errorDescription == message
        }) {
            try store.addCustomCommand(CustomAICommand(name: name, prompt: prompt))
        }
        #expect(store.customCommands.isEmpty)
        #expect(scratch.defaults.data(forKey: AppSettingsKey.aiCustomCommands.rawValue) == nil)
        #expect(notifications == 0)
    }

    @MainActor
    @Test(arguments: ["{argument name=Text}", "{argument} {argument} {argument} {argument}"])
    func aMalformedCustomAICommandTemplateIsRefusedAtPersistence(_ prompt: String) throws {
        let scratch = try ScratchDefaults("ai-custom-commands")
        let store = AISettingsStore(defaults: scratch.defaults)
        let issue = try #require(AICommandTemplate(prompt).issue)
        #expect(throws: { error in
            guard let validation = error as? CustomAICommandValidationError,
                case .invalidArguments(let message) = validation
            else { return false }
            return message == issue.localizedDescription
        }) {
            try store.addCustomCommand(CustomAICommand(name: "Translate", prompt: prompt))
        }
        #expect(store.customCommands.isEmpty)
        #expect(scratch.defaults.data(forKey: AppSettingsKey.aiCustomCommands.rawValue) == nil)
    }

    @MainActor
    @Test func creatingACustomAICommandRefusesADuplicateNameWithoutLosingTheSavedCommand() throws {
        let scratch = try ScratchDefaults("ai-custom-commands")
        let store = AISettingsStore(defaults: scratch.defaults)
        let saved = try store.addCustomCommand(CustomAICommand(name: "Translate", prompt: "Hello"))
        #expect(throws: {
            ($0 as? CustomAICommandValidationError)?.errorDescription
                == "An AI command with this name already exists."
        }) {
            try store.addCustomCommand(CustomAICommand(name: " translate ", prompt: "Different"))
        }
        #expect(store.customCommands == [saved])
        #expect(AISettingsStore(defaults: scratch.defaults).customCommands == [saved])
    }

    @MainActor
    @Test func editingACustomAICommandRefusesAnotherCommandsNameWithoutLosingEitherCommand() throws {
        let scratch = try ScratchDefaults("ai-custom-commands")
        let store = AISettingsStore(defaults: scratch.defaults)
        let first = try store.addCustomCommand(CustomAICommand(name: "Translate", prompt: "Hello"))
        let second = try store.addCustomCommand(CustomAICommand(name: "Summarize", prompt: "Summary"))
        var edited = second
        edited.name = "TRANSLATE"
        #expect(throws: {
            ($0 as? CustomAICommandValidationError)?.errorDescription
                == "An AI command with this name already exists."
        }) {
            try store.updateCustomCommand(edited)
        }
        #expect(store.customCommands == [first, second])
        #expect(AISettingsStore(defaults: scratch.defaults).customCommands == [first, second])
    }
}
