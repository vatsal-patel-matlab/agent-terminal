/// The session list, a new session, and one open session.
extension PhonePageScript {
    static let screens = [lists, session].joined(separator: "\n")

    private static let lists = #"""
        function sessionRow(session) {
          return el('li', {}, el('button',
            { type: 'button', class: 'session', 'data-key': session.id, click: () => go({ name: 'session', id: session.id }) },
            el('strong', {}, session.title),
            statusBadge(session),
            session.needsYou && el('strong', {}, 'Needs you'),
            el('span', { class: 'muted' }, session.project + ' \u00B7 ' + session.branch),
            !session.live && el('span', { class: 'muted' }, 'Not running')));
        }

        function listScreen() {
          const waiting = el('p', { role: 'status' });
          const list = el('ul', { class: 'cards' });
          const showWaiting = section(waiting, count => [count ? 'Sessions that need you: ' + count : '']);
          const showList = section(list, sessions => sessions.length
            ? sessions.map(sessionRow) : [el('li', { class: 'muted' }, 'No phone sessions yet.')]);
          root.replaceChildren(
            bar(heading('Phone sessions')),
            el('div', { class: 'scroll' }, waiting, list),
            el('div', { class: 'dock' }, button('New session', () => go({ name: 'create' }), 'main')));
          return {
            path: '/api/state',
            update(data) {
              showWaiting(data.sessions.filter(item => item.needsYou).length);
              showList(data.sessions);
            }
          };
        }

        function createScreen() {
          const project = el('select');
          const task = el('textarea', { rows: '6' });
          const problem = problemLine();
          const empty = el('p', { hidden: true }, 'No projects yet. Add one in Phone Access on your Mac.');
          const showProjects = section(project, list => list.map(item => el('option', { value: item.id }, item.name)));
          const screen = {
            path: '/api/state',
            update(data) {
              const before = project.selectedOptions[0]?.textContent;
              if (showProjects(data.projects)) {
                const same = [...project.options].find(option => option.textContent === before);
                if (same) same.selected = true;
              }
              empty.hidden = data.projects.length > 0;
              dock.hidden = data.projects.length === 0;
            }
          };
          const dock = el('div', { class: 'dock', hidden: true }, problem, button('Start', () => run(dock, problem, async () => {
            const made = await call('/api/start', { project: project.value, task: task.value }, 120);
            if (view === screen) go({ name: 'session', id: made.id }, true);
          }), 'main'));
          root.replaceChildren(
            bar(heading('New session'), true),
            el('div', { class: 'scroll' }, empty, field('Project', project), field('Task for Claude', task)),
            dock);
          return screen;
        }
        """#

    private static let session = #"""
        function fold(name, row) {
          const title = el('summary', {}, name);
          const list = el('ul', { class: 'lines' });
          const show = section(list, items => items.map(row));
          const box = el('details', {}, title, list);
          return {
            box,
            update(items) {
              if (show(items)) title.textContent = name + ' (' + items.length + ')';
              box.hidden = items.length === 0;
            }
          };
        }

        function stepRow(step) {
          return el('li', {}, el('strong', {}, step.kind), ' ' + step.text);
        }

        function fileRow(file) {
          const added = Number.isInteger(file.added) ? ' +' + file.added : '';
          const removed = Number.isInteger(file.removed) ? ' \u2212' + file.removed : '';
          return el('li', {}, el('strong', {}, file.change), ' ' + file.path, el('span', { class: 'muted' }, added + removed));
        }

        function pullRequestLink(address) {
          return /^https:\/\/github\.com\//.test(address)
            ? el('a', { href: address, target: '_blank', rel: 'noreferrer' }, address) : el('span', {}, address);
        }

        // Claude's text grows while it writes, so each message is changed in place.
        function chatUpdater(list) {
          const shown = new Map();
          return items => {
            const ids = new Set(items.map(item => item.id));
            for (const [id, row] of shown) {
              if (ids.has(id)) continue;
              row.box.remove();
              shown.delete(id);
            }
            items.forEach((item, index) => {
              let row = shown.get(item.id);
              if (!row) {
                const isYou = item.role === 'you';
                const text = el('div', { class: 'text' });
                row = { text, box: el('li', { class: isYou ? 'you' : 'claude' }, el('strong', {}, isYou ? 'You' : 'Claude'), text) };
                shown.set(item.id, row);
              }
              if (row.text.textContent !== item.text) row.text.textContent = item.text;
              if (list.children[index] !== row.box) list.insertBefore(row.box, list.children[index] || null);
            });
          };
        }

        function promptDock(id, path) {
          const problem = problemLine();
          const text = el('textarea', { rows: '2', input: () => drafts.set(id, text.value) });
          text.value = drafts.get(id) || '';
          const send = button('Send', () => run(dock, problem, async () => {
            const sent = text.value;
            await call(path + '/prompt', { text: sent }, 30);
            if (text.value === sent) {
              text.value = '';
              drafts.delete(id);
            }
            refresh();
          }), 'main');
          const stop = button('Stop', () => run(dock, problem, async () => {
            await call(path + '/stop', {}, 30);
            refresh();
          }));
          const label = field('Prompt', text);
          const off = el('p', { class: 'muted', hidden: true }, 'This session is not running, so it takes no prompts.');
          const dock = el('div', { class: 'dock' }, problem, off, label,
            el('div', { class: 'row' }, stop, button('Make PR', () => go({ name: 'pr', id })), send));
          function update(data) {
            label.hidden = send.hidden = !data.live;
            off.hidden = data.live;
            stop.hidden = !data.live || !['working', 'permission', 'question'].includes(data.status);
          }
          return { dock, update };
        }

        function sessionScreen(id) {
          const path = '/api/session/' + encodeURIComponent(id);
          const title = heading('Session');
          const state = el('div', { role: 'status' });
          const about = el('div', { class: 'muted' });
          const steps = fold('Steps', stepRow);
          const files = fold('Changed files', fileRow);
          const chat = el('ol', { class: 'chat' });
          const card = el('section', { class: 'card', 'aria-label': 'Request', hidden: true });
          const prompt = promptDock(id, path);
          const scroll = el('div', { class: 'scroll' }, about, steps.box, files.box, chat, card);
          root.replaceChildren(bar(title, true, state), scroll, prompt.dock);

          const showState = section(state, data => [statusBadge(data)]);
          const showAbout = section(about, data => [data.project + ' \u00B7 ' + data.branch,
            data.url && el('div', {}, 'Pull request: ', pullRequestLink(data.url))]
            .filter(part => part));
          const showChat = chatUpdater(chat);
          const showRequest = section(card, request => requestCard(path, request, card));
          let isFirst = true;
          return {
            path,
            update(data) {
              const atEnd = isFirst || scroll.scrollHeight - scroll.scrollTop - scroll.clientHeight < 80;
              isFirst = false;
              if (title.textContent !== data.title) title.textContent = data.title;
              showState({ status: data.status, statusText: data.statusText });
              showAbout({ project: data.project, branch: data.branch, url: data.pullRequest });
              steps.update(data.steps);
              files.update(data.files);
              showChat(data.chat);
              card.hidden = !data.request;
              const isNew = showRequest(data.request) && data.request;
              prompt.update(data);
              if (atEnd) scroll.scrollTop = scroll.scrollHeight;
              // Start at the top of a long request, so nothing above the buttons is missed.
              if (atEnd && isNew) card.scrollIntoView({ block: 'start' });
            }
          };
        }
        """#
}
