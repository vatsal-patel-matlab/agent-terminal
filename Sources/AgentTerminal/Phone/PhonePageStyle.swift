import AppKit

/// The look of the phone page. The dark colours are the app's own.
enum PhonePageStyle {
    static let text = colours + rules

    private static let colours = """
        :root {
          color-scheme: light dark;
          --window: #f6f6f8; --raised: #ffffff; --text: #1c1c1f; --muted: #5a5a62; --line: #d2d2d8;
          --accent: \(hex(Theme.accent)); --link: #1f5cc4;
          --working: #0f6b7e; --permission: #855400; --question: #7a3fa8; --done: #1c7040; --failed: #b92d27;
        }
        @media (prefers-color-scheme: dark) {
          :root {
            --window: \(hex(Theme.window)); --raised: \(hex(Theme.raised)); --text: \(hex(Theme.text));
            --muted: \(hex(Theme.mutedText)); --line: #3a3a40; --link: \(hex(Theme.accentText));
            --working: \(hex(Theme.statusWorking)); --permission: \(hex(Theme.statusPermission));
            --question: \(hex(Theme.statusQuestion)); --done: \(hex(Theme.statusDone));
            --failed: \(hex(Theme.statusFailed));
          }
        }

        """

    private static func hex(_ color: NSColor) -> String {
        let parts = [color.redComponent, color.greenComponent, color.blueComponent]
        return "#" + parts.map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined()
    }

    /// Inputs use 16 px text, because iPhones zoom in on anything smaller.
    private static let rules = #"""
        * { box-sizing: border-box; }
        [hidden] { display: none !important; }
        body {
          margin: 0; height: 100vh; height: 100dvh; display: flex; flex-direction: column;
          background: var(--window); color: var(--text);
          font: 16px/1.45 -apple-system, system-ui, sans-serif; -webkit-text-size-adjust: 100%;
          padding: env(safe-area-inset-top) env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left);
        }
        h1, h2, p, ul, ol, dl, dd, fieldset { margin: 0; padding: 0; }
        h1 { font-size: 18px; flex: 1; min-width: 0; overflow-wrap: anywhere; outline: none; }
        h2 { font-size: 17px; overflow-wrap: anywhere; }
        ul, ol { list-style: none; }
        a { color: var(--link); overflow-wrap: anywhere; display: inline-block; padding: 11px 0; }
        #note { padding: 8px 16px; color: var(--failed); font-weight: 600; text-align: center; }
        #note:empty { display: none; }
        #app { flex: 1; min-height: 0; display: flex; flex-direction: column; }
        .bar { display: flex; align-items: center; gap: 8px; min-height: 52px; padding: 4px 16px; border-bottom: 1px solid var(--line); }
        .scroll { flex: 1; min-height: 0; overflow-y: auto; padding: 16px; display: flex; flex-direction: column; gap: 12px; }
        .scroll > * { flex-shrink: 0; }
        .dock { padding: 10px 16px; border-top: 1px solid var(--line); display: flex; flex-direction: column; gap: 8px; }
        .row { display: flex; flex-wrap: wrap; gap: 8px; }
        .row button { flex: 1; }
        .message { margin: auto; padding: 24px; text-align: center; display: flex; flex-direction: column; gap: 16px; }
        .number { font: 700 48px/1.2 ui-monospace, monospace; letter-spacing: 0.08em; }
        .muted { color: var(--muted); font-size: 14px; overflow-wrap: anywhere; }
        .problem:empty { display: none; }
        button, input, select, textarea { font: inherit; color: inherit; }
        button {
          min-height: 44px; min-width: 44px; padding: 8px 16px; border-radius: 10px;
          border: 1px solid var(--line); background: var(--raised); touch-action: manipulation;
        }
        button.main { background: var(--accent); border-color: var(--accent); color: #ffffff; font-weight: 600; }
        button:disabled { opacity: 0.5; }
        :focus-visible { outline: 3px solid var(--link); outline-offset: 2px; }
        input[type="text"], select, textarea {
          width: 100%; min-height: 44px; padding: 10px 12px; border-radius: 10px;
          border: 1px solid var(--muted); background: var(--raised);
        }
        textarea { resize: vertical; }
        .field { display: flex; flex-direction: column; gap: 6px; font-weight: 600; }
        .field > * { font-weight: 400; }
        .cards, .chat { display: flex; flex-direction: column; gap: 10px; }
        .session { width: 100%; padding: 12px 14px; text-align: left; display: flex; flex-direction: column; gap: 4px; }
        .session strong { overflow-wrap: anywhere; }
        .status { display: inline-flex; align-items: center; gap: 6px; font-size: 14px; font-weight: 600; color: var(--muted); }
        .status.working { color: var(--working); }
        .status.permission { color: var(--permission); }
        .status.question { color: var(--question); }
        .status.done { color: var(--done); }
        .status.failed { color: var(--failed); }
        .icon { min-width: 1em; text-align: center; font-weight: 700; }
        details { border: 1px solid var(--line); border-radius: 10px; padding: 0 12px; }
        summary { min-height: 44px; line-height: 44px; }
        .lines { padding-bottom: 10px; display: flex; flex-direction: column; gap: 6px; font-size: 14px; }
        .lines li { overflow-wrap: anywhere; }
        .chat li { padding: 10px 12px; border-radius: 10px; background: var(--raised); border: 1px solid var(--line); }
        .chat li.you { border-left: 4px solid var(--link); }
        .text { white-space: pre-wrap; overflow-wrap: anywhere; }
        .card {
          padding: 14px; border: 2px solid var(--permission); border-radius: 12px; background: var(--raised);
          display: flex; flex-direction: column; gap: 12px;
        }
        pre {
          margin: 4px 0 0; padding: 10px; border: 1px solid var(--line); border-radius: 8px; background: var(--window);
          font: 14px/1.45 ui-monospace, monospace; white-space: pre-wrap; overflow-wrap: anywhere;
        }
        pre.removed { color: var(--failed); }
        pre.added { color: var(--done); }
        fieldset { border: 0; min-width: 0; display: flex; flex-direction: column; gap: 4px; }
        legend { padding: 0; font-weight: 600; overflow-wrap: anywhere; }
        .option { display: flex; align-items: flex-start; gap: 10px; min-height: 44px; padding: 10px 0; }
        .option input { width: 22px; height: 22px; margin: 0; flex-shrink: 0; }
        .option span { min-width: 0; overflow-wrap: anywhere; }
        .option .muted { display: block; }
        dt { color: var(--muted); font-size: 14px; }
        dd { overflow-wrap: anywhere; margin-bottom: 8px; }
        """#
}
