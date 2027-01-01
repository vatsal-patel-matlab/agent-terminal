/// Answering a request, and making a pull request.
extension PhonePageScript {
    static let request = #"""
        const partNames = {
          command: 'Command', says: 'Claude says', path: 'File', address: 'Address',
          removed: 'Text to remove', added: 'Text to add', other: 'Other details'
        };
        let cardLock = 0;

        function requestCard(path, request, card) {
          if (!request) return [];
          // A new request can appear under a finger that was about to tap something else.
          card.inert = true;
          clearTimeout(cardLock);
          cardLock = setTimeout(() => { card.inert = false; }, 700);
          if (request.kind === 'tool') return toolCard(path, request, card);
          if (request.kind === 'question') return questionCard(path, request, card);
          return [el('h2', {}, 'Answer on the Mac'), el('p', {}, 'Claude is waiting for you in its tab on the Mac.')];
        }

        async function sendAnswer(path, card, problem, body) {
          await run(card, problem, () => call(path + '/answer', body, 30), true);
          refresh();
        }

        function toolCard(path, request, card) {
          const problem = problemLine();
          const reason = el('input', { type: 'text', autocomplete: 'off' });
          const parts = request.parts.map(part => el('div', {},
            el('strong', {}, partNames[part.kind] || partNames.other),
            el('pre', { class: part.kind }, part.text)));
          const deny = button('Deny', () => sendAnswer(path, card, problem,
            { request: request.id, decision: 'deny', reason: reason.value }));
          const allow = button('Allow', () => sendAnswer(path, card, problem,
            { request: request.id, decision: 'allow' }), 'main');
          return [
            el('h2', {}, 'Claude wants to use ' + request.tool),
            request.folder && el('p', { class: 'muted' }, 'In ' + request.folder),
            ...parts,
            request.canAllow !== true && el('p', {}, 'This cannot be shown completely. To allow it, answer on the Mac.'),
            field('Reason, if you deny (optional)', reason),
            problem,
            el('div', { class: 'row' }, deny, request.canAllow === true && allow)
          ].filter(part => part);
        }

        function questionGroup(question, name) {
          const type = question.several ? 'checkbox' : 'radio';
          const inputs = question.options.map(() => el('input', { type, name }));
          const own = el('input', { type, name });
          const ownText = el('input', {
            type: 'text', autocomplete: 'off', 'aria-label': 'Your own answer',
            input: () => { if (ownText.value.trim()) own.checked = true; }
          });
          const rows = question.options.map((option, index) => el('label', { class: 'option' }, inputs[index],
            el('span', {}, option.label, option.description && el('span', { class: 'muted' }, option.description))));
          const box = el('fieldset', {},
            el('legend', {}, question.header && el('span', { class: 'muted' }, question.header + ': '), question.text),
            question.several && el('p', { class: 'muted' }, 'You can pick more than one.'),
            ...rows, el('label', { class: 'option' }, own, el('span', {}, 'Your own answer')), ownText);
          // Nil when this question still has no answer.
          function read() {
            const picked = inputs.flatMap((input, index) => (input.checked ? [index] : []));
            const other = own.checked ? ownText.value.trim() : null;
            return other === '' || (other === null && !picked.length) ? null : { picked, other };
          }
          return { box, read };
        }

        function questionCard(path, request, card) {
          const problem = problemLine();
          const groups = request.questions.map((question, index) => questionGroup(question, request.id + '-' + index));
          const send = button('Send answer', () => {
            const choices = groups.map(group => group.read());
            if (choices.includes(null)) {
              problem.textContent = 'Answer every question first.';
              return;
            }
            sendAnswer(path, card, problem, { request: request.id, decision: 'answer', choices });
          }, 'main');
          return [el('h2', {}, 'Claude has a question'), ...groups.map(group => group.box), problem, el('div', { class: 'row' }, send)];
        }
        """#

    static let pullRequest = #"""
        function pullRequestAbout(preview) {
          return [
            el('dl', {},
              el('dt', {}, 'From branch'), el('dd', {}, preview.branch),
              el('dt', {}, 'Into'), el('dd', {}, preview.target)),
            el('h2', {}, 'Changed files (' + preview.files.length + ')'),
            el('ul', { class: 'lines' }, ...preview.files.map(fileRow))
          ];
        }

        function pullRequestScreen(id) {
          const path = '/api/session/' + encodeURIComponent(id) + '/pr';
          const about = el('div');
          const title = el('input', { type: 'text', autocomplete: 'off' });
          const text = el('textarea', { rows: '8' });
          const fields = el('div', { class: 'cards', hidden: true }, field('Title', title), field('Text', text));
          const scroll = el('div', { class: 'scroll' }, about, fields);
          const problem = problemLine();
          let stamp = null;
          // Asking for the state only checks that this phone is still paired. The preview itself must not change by itself.
          const screen = { path: '/api/state', update() {} };

          const look = () => run(dock, problem, async () => {
            make.hidden = true;
            const preview = await call(path, null, 60);
            stamp = preview.stamp;
            about.replaceChildren(...pullRequestAbout(preview));
            title.value = title.value || preview.title;
            text.value = text.value || preview.text;
            fields.hidden = make.hidden = false;
          });
          const make = button('Make PR', () => run(dock, problem, async () => {
            const made = await call(path, { stamp, title: title.value, text: text.value }, 180);
            if (view !== screen) return;
            dock.hidden = true;
            scroll.replaceChildren(el('p', { role: 'status' }, '\u2713 Pull request made'), pullRequestLink(made.url));
          }), 'main');
          make.hidden = true;
          const dock = el('div', { class: 'dock' }, problem, el('div', { class: 'row' }, button('Look again', look), make));
          root.replaceChildren(bar(heading('Make a pull request'), true), scroll, dock);
          look();
          return screen;
        }
        """#
}
