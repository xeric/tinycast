import Foundation
import Testing

@testable import Tinycast

struct AICommandTemplateTests {
    @Test func namedArgumentsKeepTheirOrderAndDefaultsRenderIntoThePrompt() {
        let template = AICommandTemplate(
            "Translate {argument name=\"Text\"} to {argument name=\"Language\" default=\"Chinese\"}.")
        #expect(template.issue == nil)
        #expect(template.arguments.map(\.id) == ["named:Text", "named:Language"])
        #expect(template.arguments.map(\.name) == ["Text", "Language"])
        #expect(template.arguments.map(\.isRequired) == [true, false])
        #expect(template.arguments.map(\.defaultValue) == [nil, "Chinese"])
        #expect(
            template.render(values: ["named:Text": "hello"])
                == "Translate \"\"\"hello\"\"\" to \"\"\"Chinese\"\"\".")
    }

    @Test func anExplicitValueOverridesADefaultWithoutReparsingItsContents() {
        let template = AICommandTemplate("{argument name=\"Text\" default=\"fallback\"}")
        #expect(template.render(values: ["named:Text": "{argument}"]) == "\"\"\"{argument}\"\"\"")
        #expect(template.render(values: ["named:Text": ""]) == "\"\"\"\"\"\"")
    }

    @Test func repeatedNamedArgumentsShareOneInputButRenderEveryOccurrence() {
        let template = AICommandTemplate(
            "{argument name=\"Text\"} / {argument name=\"Text\" | raw} / {argument}")
        #expect(template.issue == nil)
        #expect(template.arguments.map(\.id) == ["named:Text", "anonymous:1"])
        #expect(
            template.render(values: ["named:Text": "hello", "anonymous:1": "world"])
                == "\"\"\"hello\"\"\" / hello / \"\"\"world\"\"\"")
    }

    @Test func optionsWithoutADefaultStillRequireAnExplicitArgument() throws {
        let template = AICommandTemplate("{argument name=\"Language\" options=\" Chinese, English, , \"}")
        let argument = try #require(template.arguments.first)
        #expect(template.issue == nil)
        #expect(argument.options == ["Chinese", "English"])
        #expect(argument.isRequired)
        #expect(argument.inputPlaceholder == "Language: Chinese / English")
        #expect(argument.detail == "Chinese, English")
    }

    @Test func anEmptyDefaultIsOptionalRatherThanAMissingRequiredValue() throws {
        let template = AICommandTemplate("{argument name=\"Text\" default=\"\"}")
        let argument = try #require(template.arguments.first)
        #expect(template.issue == nil)
        #expect(argument.defaultValue == "")
        #expect(!argument.isRequired)
        #expect(template.render(values: [:]) == "\"\"\"\"\"\"")
    }

    @Test(arguments: [
        "{argument", "{argument name=\"Text\"", "{argument name=\"\"}",
        "{argument name=Text}", "{argument default=Chinese}", "{argument options=\" , \"}"
    ])
    func malformedArgumentsAreReported(_ prompt: String) {
        #expect(AICommandTemplate(prompt).issue == .invalidArgument)
    }

    @Test func aFourthDistinctArgumentIsRejectedButRepeatedNamesDoNotConsumeTheLimit() {
        #expect(AICommandTemplate("{argument} {argument} {argument}").issue == nil)
        #expect(AICommandTemplate("{argument} {argument} {argument} {argument}").issue == .tooManyArguments)
        #expect(
            AICommandTemplate(String(repeating: "{argument name=\"Text\"}", count: 4)).arguments.count == 1)
        #expect(AICommandTemplate(String(repeating: "{argument name=\"Text\"}", count: 4)).issue == nil)
    }

    @Test func textWithAnArgumentPrefixButNoArgumentTokenIsLeftAlone() {
        let template = AICommandTemplate("Explain {argumentative} and {arguments}.")
        #expect(template.issue == nil)
        #expect(template.arguments.isEmpty)
        #expect(template.render(values: [:]) == template.prompt)
    }

    @Test func aSpaceAfterTheWholeCommandNameFocusesOnlyItsFirstArgument() {
        let command = CustomAICommand(name: "Translate", prompt: "{argument} {argument}")
        #expect(command.firstArgumentIDAfterSpace(previousQuery: "translate", newQuery: "translate ") == "anonymous:1")
        #expect(command.firstArgumentIDAfterSpace(previousQuery: "Trans", newQuery: "Trans ") == nil)
        #expect(command.firstArgumentIDAfterSpace(previousQuery: "Translate", newQuery: "Translate  ") == nil)
        #expect(
            CustomAICommand(name: "Translate", prompt: "No arguments").firstArgumentIDAfterSpace(
                previousQuery: "Translate", newQuery: "Translate ") == nil)
    }
}
