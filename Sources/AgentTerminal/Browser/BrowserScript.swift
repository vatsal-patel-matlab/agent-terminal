/// JavaScript that reads and uses a page. It runs apart from the page's own scripts, which cannot see or change it.
enum BrowserScript {
    static let consoleHandler = "agentConsole"

    /// Each is the body of an async function. The names of its arguments are in the comment.
    static let read = shared + """
    const lines = [];
    for (const el of document.querySelectorAll(controls)) {
      if (!isVisible(el)) continue;
      if (lines.length === maxControls) { lines.push('(more controls are not shown)'); break; }
      lines.push(describe(el));
    }
    const text = (document.body ? document.body.innerText : '').replace(/\\n{3,}/g, '\\n\\n').trim();
    const shown = text.length > maxText ? text.slice(0, maxText) + '\\n(more text is not shown)' : text;
    return `${document.title}\\n${location.href}\\n\\nText:\\n${shown}\\n\\nControls:\\n${lines.join('\\n') || '(none)'}`;
    """

    /// target
    static let click = shared + """
    const el = find(target);
    if (el.disabled) throw new Error(`${target} is disabled`);
    el.scrollIntoView({ block: 'center', inline: 'center', behavior: 'instant' });
    const box = el.getBoundingClientRect();
    const at = { clientX: box.left + box.width / 2, clientY: box.top + box.height / 2 };
    const top = document.elementFromPoint(at.clientX, at.clientY);
    const label = top && top.closest('label');
    if (top && !el.contains(top) && !top.contains(el) && !(label && label.control === el)) {
      throw new Error(`${target} is covered by <${top.tagName.toLowerCase()}> ${nameOf(top)}`);
    }
    const options = { bubbles: true, cancelable: true, composed: true, view: window, button: 0, ...at };
    el.dispatchEvent(new PointerEvent('pointerdown', { ...options, buttons: 1, isPrimary: true }));
    el.dispatchEvent(new MouseEvent('mousedown', { ...options, buttons: 1 }));
    if (el.focus) el.focus({ preventScroll: true });
    el.dispatchEvent(new PointerEvent('pointerup', { ...options, isPrimary: true }));
    el.dispatchEvent(new MouseEvent('mouseup', options));
    const name = nameOf(el);
    el.click();
    return `Clicked ${name || target}.`;
    """

    /// target, text
    static let fill = shared + """
    const el = find(target);
    if (el.disabled || el.readOnly) throw new Error(`${target} cannot be changed`);
    el.focus();
    if (el.tagName === 'SELECT') {
      const option = [...el.options].find(o => o.value === text || o.text.trim() === text.trim());
      if (!option) throw new Error(`No such option. Options: ${[...el.options].map(o => o.text.trim()).join(', ')}`);
      el.value = option.value;
    } else if (el.isContentEditable) {
      getSelection().selectAllChildren(el);
      document.execCommand('insertText', false, text);
      return `Filled ${target}.`;
    } else if (el.tagName === 'TEXTAREA' || (el.tagName === 'INPUT' && !notText.includes(el.type))) {
      el.value = text;
      if (el.value !== text && el.type !== 'textarea') throw new Error(`The field did not take this text. Its type is ${el.type}`);
    } else {
      throw new Error(`${target} is not a text field or a list. Use click`);
    }
    el.dispatchEvent(new Event('input', { bubbles: true, composed: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    return `Filled ${target}.`;
    """

    /// key
    static let press = """
    const el = document.activeElement || document.body;
    const options = { key, code: key, bubbles: true, cancelable: true, composed: true };
    const goesOn = el.dispatchEvent(new KeyboardEvent('keydown', options));
    if (goesOn && key === 'Enter') {
      if (el.tagName === 'INPUT' && el.form) el.form.requestSubmit();
      else if (['BUTTON', 'A', 'SUMMARY'].includes(el.tagName)) el.click();
    }
    el.dispatchEvent(new KeyboardEvent('keyup', options));
    return `Pressed ${key}.`;
    """

    /// text
    static let shows = "return !!document.body && document.body.innerText.includes(text);"

    /// Runs inside the page, so it sees the page's own variables.
    static func evaluate(_ functionBody: String) -> String {
        """
        const value = await (async () => {
        \(functionBody)
        })();
        const text = typeof value === 'string' ? value : JSON.stringify(value, null, 2);
        return text === undefined ? String(value) : text;
        """
    }

    /// Sends console messages and errors to the app.
    static let recordConsole = """
    (() => {
      const handler = window.webkit.messageHandlers.\(consoleHandler);
      const show = v => {
        if (typeof v === 'string') return v;
        if (v instanceof Error) return v.stack ? `${v}\\n${v.stack}` : String(v);
        try { return JSON.stringify(v) ?? String(v); } catch { return String(v); }
      };
      const send = (level, values) => { try { handler.postMessage(`${level}: ${values.map(show).join(' ')}`); } catch {} };
      for (const level of ['log', 'info', 'warn', 'error', 'debug']) {
        const original = console[level];
        console[level] = function (...values) { send(level, values); return original.apply(this, values); };
      }
      addEventListener('error', e => {
        if (e.message) send('error', [`${e.message} (${e.filename}:${e.lineno})`]);
        else if (e.target && e.target !== window) send('error', [`Could not load ${e.target.src || e.target.href || e.target.tagName}`]);
      }, true);
      addEventListener('unhandledrejection', e => send('error', ['Unhandled rejection:', e.reason]));
    })();
    """

    private static let shared = """
    const maxText = 12000, maxControls = 150, maxName = 80;
    const notText = ['checkbox', 'radio', 'file', 'submit', 'button', 'reset', 'image'];
    const controls = 'a[href],button,input:not([type=hidden]),select,textarea,summary,[contenteditable=""],[contenteditable=true],[onclick],'
      + ['button', 'link', 'checkbox', 'radio', 'tab', 'menuitem', 'option', 'switch', 'combobox', 'textbox'].map(r => `[role=${r}]`).join(',');
    const refs = globalThis.agentRefs ??= { next: 1, byRef: new Map(), byElement: new WeakMap() };
    const short = s => { s = (s || '').replace(/\\s+/g, ' ').trim(); return s.length > maxName ? s.slice(0, maxName) + '…' : s; };
    const isVisible = el => el.getClientRects().length > 0 && getComputedStyle(el).visibility === 'visible';
    const nameOf = el => short(el.getAttribute('aria-label') || (el.labels && el.labels[0] && el.labels[0].innerText)
      || el.placeholder || el.innerText || el.title || el.alt || (notText.includes(el.type) && el.value) || el.name);
    const refOf = el => {
      let ref = refs.byElement.get(el);
      if (!ref) { ref = `e${refs.next++}`; refs.byElement.set(el, ref); refs.byRef.set(ref, new WeakRef(el)); }
      return ref;
    };
    const describe = el => {
      const tag = el.tagName.toLowerCase();
      const kind = el.getAttribute('role') || { a: 'link', select: 'list' }[tag] || (tag === 'input' ? `input ${el.type}` : tag);
      const parts = [refOf(el), kind, JSON.stringify(nameOf(el))];
      if (tag === 'select') parts.push(`value=${JSON.stringify(short(el.selectedOptions[0]?.text))}`);
      else if (el.type === 'password') parts.push(el.value ? 'filled' : 'empty');
      else if ('value' in el && ['input', 'textarea'].includes(tag) && !notText.includes(el.type)) parts.push(`value=${JSON.stringify(short(el.value))}`);
      if (el.checked || el.getAttribute('aria-checked') === 'true') parts.push('checked');
      if (el.disabled) parts.push('disabled');
      return parts.join(' ');
    };
    const find = target => {
      const isRef = /^e\\d+$/.test(target);
      const el = isRef ? refs.byRef.get(target)?.deref() : document.querySelector(target);
      if (!el || !el.isConnected) throw new Error(isRef ? `${target} is not on this page any more. Use read again` : `Nothing matches ${target}`);
      return el;
    };

    """
}
