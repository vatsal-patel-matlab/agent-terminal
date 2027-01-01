import AgentCore
import CryptoKit
import Foundation

/// The one web page the phone loads. It asks for nothing from outside this Mac.
enum PhonePage {
    static let response = PhoneResponse.html(
        document,
        scriptHash: hash(PhonePageScript.text),
        styleHash: hash(PhonePageStyle.text)
    )

    /// The hashes cover the exact text between the tags, so nothing may be added around it.
    private static let document = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover, interactive-widget=resizes-content">
        <meta name="color-scheme" content="light dark">
        <title>Agent Terminal</title>
        <style>\(PhonePageStyle.text)</style>
        </head>
        <body>
        <p id="note" role="status"></p>
        <main id="app"></main>
        <noscript>This page needs JavaScript.</noscript>
        <script>\(PhonePageScript.text)</script>
        </body>
        </html>
        """

    private static func hash(_ text: String) -> String {
        Data(SHA256.hash(data: Data(text.utf8))).base64EncodedString()
    }
}
