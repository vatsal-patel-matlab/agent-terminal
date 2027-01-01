/// The phone page's code. Text from Claude or the Mac only ever becomes text nodes, never HTML.
/// Do not write a closing script tag inside it, also not in a comment.
enum PhonePageScript {
    static let text = [tools, connection, pairing, screens, request, pullRequest, boot].joined(separator: "\n")

    private static let tools = #"""
        'use strict';
        const root = document.getElementById('app');
        const note = document.getElementById('note');
        const icons = {
          none: '\u2013', ready: '\u25CB', working: '\u25D4', permission: '!', question: '?', done: '\u2713', failed: '\u2715'
        };

        function el(tag, props, ...kids) {
          const node = document.createElement(tag);
          for (const [name, value] of Object.entries(props || {})) {
            if (typeof value === 'function') node.addEventListener(name, value);
            else if (value === true) node.setAttribute(name, '');
            else if (value !== null && value !== undefined && value !== false) node.setAttribute(name, value);
          }
          node.append(...kids.filter(kid => kid !== null && kid !== undefined && kid !== false));
          return node;
        }

        function button(label, action, look) {
          return el('button', { type: 'button', class: look, click: action }, label);
        }

        function field(label, input) {
          return el('label', { class: 'field' }, label, input);
        }

        function problemLine() {
          return el('p', { class: 'problem', role: 'status' });
        }

        function bar(heading, canGoBack, extra) {
          const back = canGoBack && el('button', { type: 'button', 'aria-label': 'Back', click: goBack }, '\u2039');
          return el('header', { class: 'bar' }, back, heading, extra);
        }

        function heading(text) {
          return el('h1', { tabindex: '-1' }, text);
        }

        function statusBadge(session) {
          const kind = Object.hasOwn(icons, session.status) ? session.status : 'none';
          return el('span', { class: 'status ' + kind },
            el('span', { class: 'icon', 'aria-hidden': 'true' }, icons[kind]), session.statusText);
        }

        // The Mac may send the same fields in another order each time.
        function stable(value) {
          return JSON.stringify(value, (key, part) =>
            part && typeof part === 'object' && !Array.isArray(part)
              ? Object.fromEntries(Object.entries(part).sort(([a], [b]) => (a < b ? -1 : 1))) : part);
        }

        // Rebuilds a part of the page only when its data changed, so typed text and focus stay.
        // Returns true when it did.
        function section(node, make) {
          let last;
          return value => {
            const now = stable(value);
            if (now === last) return false;
            last = now;
            const active = document.activeElement;
            const key = node.contains(active) ? active.dataset.key : null;
            node.replaceChildren(...make(value));
            if (key) node.querySelector('[data-key="' + CSS.escape(key) + '"]')?.focus({ preventScroll: true });
            return true;
          };
        }

        // Runs one action at a time for the buttons in a box. A refusal is shown and nothing typed is lost.
        async function run(box, problem, action, staysOff) {
          const buttons = [...box.querySelectorAll('button')].filter(item => !item.disabled);
          buttons.forEach(item => { item.disabled = true; });
          problem.textContent = 'Please wait\u2026';
          try {
            await action();
            problem.textContent = staysOff ? 'Sent' : '';
            if (staysOff) return;
          } catch (error) {
            problem.textContent = error.message;
          }
          buttons.forEach(item => { item.disabled = false; });
        }
        """#

    private static let connection = #"""
        const lostText = 'No connection to the Mac';
        const notPaired = 'This phone is not paired. Scan the code on your Mac.';
        const pollEvery = 2000;
        const drafts = new Map();
        let view = null;
        let timer = 0;
        let busy = false;
        let started = false;
        let ended = false;

        class Problem extends Error {
          constructor(text, lost) {
            super(text);
            this.lost = lost === true;
          }
        }

        function lost(body) {
          return new Problem(body ? lostText + '. It may still have arrived, so look before you try again.' : lostText, true);
        }

        // Keep fetch in its normal mode: in same-origin mode the browser may send no real Origin, and the Mac refuses that.
        async function call(path, body, seconds = 15) {
          const options = { cache: 'no-store', signal: AbortSignal.timeout(seconds * 1000) };
          if (body) {
            options.method = 'POST';
            options.headers = { 'Content-Type': 'application/json' };
            options.body = JSON.stringify(body);
          }
          let reply;
          let data;
          try {
            reply = await fetch(path, options);
          } catch {
            throw lost(body);
          }
          if (reply.status === 403) {
            if (path.startsWith('/api/')) end(notPaired);
            throw new Problem(notPaired);
          }
          try {
            data = await reply.json();
          } catch {
            throw lost(body);
          }
          if (!reply.ok) throw new Problem(typeof data?.error === 'string' ? data.error : 'Something went wrong');
          return data;
        }

        function say(text) {
          if (note.textContent !== text) note.textContent = text;
        }

        function message(title, ...kids) {
          root.replaceChildren(el('section', { class: 'message' }, el('h1', { tabindex: '-1' }, title), ...kids));
          root.querySelector('h1').focus();
        }

        function end(text) {
          ended = true;
          view = null;
          clearTimeout(timer);
          drafts.clear();
          say('');
          message('Agent Terminal', el('p', { role: 'alert' }, text));
        }

        async function refresh() {
          clearTimeout(timer);
          if (busy || ended || !view || document.hidden) return;
          busy = true;
          const asked = view;
          try {
            const data = await call(asked.path);
            if (asked === view) {
              asked.update(data);
              say('');
            }
          } catch (error) {
            if (asked === view) say(error.message);
          }
          busy = false;
          if (asked !== view) refresh();
          else timer = setTimeout(refresh, pollEvery);
        }

        // The open screen lives in the browser history, so the phone's own Back works and a reload stays here.
        function render() {
          if (!started || ended) return;
          const place = history.state || {};
          const open = { create: createScreen, session: sessionScreen, pr: pullRequestScreen }[place.name] || listScreen;
          view = open(place.id);
          say('');
          root.querySelector('h1').focus();
          refresh();
        }

        function go(place, replaces) {
          if (replaces) history.replaceState(place, '', '/');
          else history.pushState(place, '', '/');
          render();
        }

        function goBack() {
          if (history.length > 1) history.back();
          else go({ name: 'list' }, true);
        }
        """#

    private static let pairing = #"""
        function phoneName() {
          const agent = navigator.userAgent;
          if (/iPhone/.test(agent)) return 'iPhone';
          if (/iPad/.test(agent) || (/Macintosh/.test(agent) && navigator.maxTouchPoints > 1)) return 'iPad';
          if (/Android/.test(agent)) return 'Android phone';
          return 'Browser';
        }

        async function pair(code) {
          message('Pair this phone', el('p', {}, 'Connecting to your Mac\u2026'));
          let answer;
          try {
            answer = await call('/pair', { code, name: phoneName() });
          } catch (error) {
            end(error.lost ? lostText + '. Make a new code and scan it.' : 'This code did not work. Make a new one on your Mac.');
            return;
          }
          message('Pair this phone',
            el('p', { class: 'number' }, answer.number),
            el('p', {}, 'Check that your Mac shows the same number, then click Pair on the Mac.'));
          await waitForMac(answer.ticket);
        }

        async function waitForMac(ticket) {
          let state = 'waiting';
          while (state === 'waiting') {
            await new Promise(done => setTimeout(done, 1000));
            try {
              state = (await call('/pair/status', { ticket })).state;
              say('');
            } catch (error) {
              if (error.lost) say(lostText);
              else state = 'refused';
            }
          }
          if (state === 'paired') start();
          else end('Your Mac did not pair this phone. Make a new code on your Mac.');
        }

        function start() {
          started = true;
          render();
        }
        """#

    private static let boot = #"""
        addEventListener('popstate', render);
        document.addEventListener('visibilitychange', refresh);
        // A second scan can open in this same tab.
        addEventListener('hashchange', () => { if (location.hash.length > 1) location.reload(); });

        const code = location.hash.slice(1);
        if (code) {
          history.replaceState(null, '', '/');
          pair(code);
        } else {
          start();
        }
        """#
}
