import AppKit

@MainActor
final class RewriteService: NSObject {
    private let client = OpenAIClient()

    private static let styleInstructions = """
        Preserve the author's original style and format as closely as possible.
        This takes priority over any earlier instruction to formalize or restructure the text.
        Keep the original phrasing, line breaks, and level of formality where possible.
        Keep straight quotes straight and single quotes single.
        Preserve semicolons, lowercase openings, contractions, and shorthand like 'asap' as written.
        Make only the edits needed to fix clear grammar mistakes or confusing wording.
        Keep the text sounding like the author wrote it.
        """

    @objc(rewrite:userData:error:)
    func rewrite(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>?
    ) {
        error?.pointee = nil

        do {
            guard let selection = pasteboard.string(forType: .string),
                  !selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ServiceError.emptySelection
            }
            guard let key = try APIKeychain.read(), !key.isEmpty else {
                throw ServiceError.missingKey
            }
            var instructions = RewritePreferences.prompt
            if userData == "keepStyle" {
                instructions += "\n\n" + Self.styleInstructions
            }
            let replacement = try client.rewrite(
                selection,
                instructions: instructions,
                model: RewritePreferences.model,
                apiKey: key
            )

            pasteboard.clearContents()
            guard pasteboard.setString(replacement, forType: .string) else {
                throw ServiceError.cannotWrite
            }
        } catch let failure {
            error?.pointee = failure.localizedDescription as NSString
        }
    }

    private enum ServiceError: LocalizedError {
        case emptySelection, missingKey, cannotWrite

        var errorDescription: String? {
            switch self {
            case .emptySelection:
                "Select some text to rewrite."
            case .missingKey:
                "Add an OpenAI API key in Custom Rewrite → Settings."
            case .cannotWrite:
                "Custom Rewrite couldn’t return the rewritten text."
            }
        }
    }
}
