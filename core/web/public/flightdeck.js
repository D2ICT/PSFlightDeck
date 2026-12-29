// Small changes Pode.Web 1.0.0-rc1 has no setting for.
document.addEventListener('DOMContentLoaded', () => {
    const menu = document.getElementById('sidebarMenu');
    if (!menu) { return; }

    // Title at the top of the menu, and version and address at the bottom.
    const title = document.createElement('div');
    title.className = 'fd-title';
    title.innerHTML = '<img src="/flightdeck/logo.svg" width="34" height="34" alt=""><span>PowerShell<br>Flight Deck</span>';
    menu.prepend(title);
    const foot = document.createElement('div');
    foot.className = 'fd-foot';
    menu.append(foot);

    // Modules starts open, and Updates goes below it.
    const group = menu.querySelector('.nav-group-title a');
    const list = group && document.querySelector(group.getAttribute('href'));
    if (list) {
        list.classList.add('show');
        group.setAttribute('aria-expanded', 'true');
        group.querySelector('.page-group-arrow').classList.replace('mdi-chevron-right', 'mdi-chevron-down');
    }
    const updates = menu.querySelector('a[name="Updates"]');
    const decks = list;
    if (updates && decks) { decks.after(updates.closest('li')); }

    // "Admin (2)" becomes the name on the left and the count on the right.
    list?.querySelectorAll('a.nav-link > div').forEach((item) => {
        const [, name, count] = /^\s*(.*) \((\d+)\)\s*$/.exec(item.textContent) ?? [];
        if (!name) { return; }
        item.replaceChildren(...[name, count].map((text) => Object.assign(document.createElement('span'), { textContent: text })));
    });

    fetch('/menu').then((r) => r.json()).then((info) => {
        foot.innerText = `Core Version ${info.version}\n${info.address}`;
        // A module can be added while Flight Deck runs, so the counts are read again.
        Object.entries(info.decks).forEach(([name, count]) => {
            const item = list?.querySelector(`a[name="${name}"] > div > span:last-child`);
            if (item) { item.textContent = count; }
        });
        showUpdates(info);
    });

    // The badge shows how many modules have an update. The first check can still be running when the page opens.
    const showUpdates = (info, tries = 10) => {
        if (!info.ready && tries) {
            setTimeout(() => fetch('/menu').then((r) => r.json()).then((next) => showUpdates(next, tries - 1)), 2000);
            return;
        }
        if (!updates || !info.updates) { return; }
        const text = `${info.updates} module${info.updates === 1 ? ' has' : 's have'} an update`;
        const badge = Object.assign(document.createElement('span'), { className: 'fd-count', textContent: info.updates, title: text });
        updates.querySelector('div').append(badge);
    };
});

// Table search in Pode.Web 1.0.0-rc1 sends the typed text as it is, so an "&" cuts it short. This encodes it.
$.ajaxPrefilter((options) => {
    const table = /\/elements\/table\/([^/?]+)/.exec(options.url);
    const box = table && document.getElementById(`filter_${table[1]}`);
    if (!box || typeof options.data !== 'string') { return; }
    options.data = options.data.replace(`Filter=${box.value}`, () => `Filter=${encodeURIComponent(box.value)}`);
});

// A new search also stays on the current page. With no page marked as current, Pode.Web asks for page 1.
document.addEventListener('input', (e) => {
    if (!e.target.matches('.pode-table-filter')) { return; }
    document.querySelectorAll(`nav[for="${e.target.getAttribute('for')}"] .page-link.active`).forEach((link) => link.classList.remove('active'));
}, true);

// Column headings can be reached and sorted with the keyboard, page arrows have names, and search boxes have labels.
const labels = { 'filter_recent-runs': 'Search script or tenant' };
const tidy = () => {
    document.querySelectorAll("table[pode-sort='true'] th:not([tabindex])").forEach((th) => { th.tabIndex = 0; });
    document.querySelectorAll('.page-previous span, .page-next span').forEach((span) => {
        const text = span.closest('.page-previous') ? 'Previous' : 'Next';
        if (span.textContent !== text) { span.textContent = text; }
    });
    // Pode.Web links this label to the box around the tick box, so clicking the words would do nothing.
    document.querySelectorAll('.pode-form-checkbox > label').forEach((label) => {
        const boxes = label.parentElement.querySelectorAll('input');
        if (boxes.length === 1 && label.htmlFor !== boxes[0].id) { label.htmlFor = boxes[0].id; }
    });
    document.querySelectorAll('input.pode-table-filter:not([data-labelled])').forEach((box) => {
        box.dataset.labelled = 'yes';
        box.placeholder = '';
        const label = Object.assign(document.createElement('label'), { htmlFor: box.id, textContent: labels[box.id] ?? 'Find a module', className: 'fd-label' });
        box.closest('.input-group').prepend(label);
    });
};
new MutationObserver(tidy).observe(document.documentElement, { childList: true, subtree: true });
document.addEventListener('keydown', (e) => {
    if (!e.target.matches("table[pode-sort='true'] th") || !['Enter', ' '].includes(e.key)) { return; }
    e.preventDefault();
    e.target.click();
});

// Pode.Web puts the class of a dialog with a form on the form. The orange button and the focus below need it on the dialog.
document.addEventListener('show.bs.modal', (e) => {
    if (e.target.querySelector('form.fd-risk')) { e.target.classList.add('fd-risk'); }
});

// The changed script dialog opens with the focus on Do not run, so that pressing Enter by accident does not run the script.
document.addEventListener('shown.bs.modal', (e) => {
    if (e.target.matches('.fd-risk')) { e.target.querySelector('.modal-footer [data-bs-dismiss]')?.focus(); }
});

// The tenant check opens by itself, stays open until it is answered, and "No" closes the session.
// Without this script, nothing can run either: Flight Deck itself waits for the answer.
new MutationObserver(() => {
    const check = document.querySelector('#check-tenant.modal:not([data-opened])');
    if (!check) { return; }
    check.dataset.opened = 'yes';
    bootstrap.Modal.getOrCreateInstance(check, { backdrop: 'static', keyboard: false }).show();
    check.querySelector('.modal-footer [data-bs-dismiss]')?.addEventListener('click', () => document.getElementById('close-session')?.click());
}).observe(document.documentElement, { childList: true, subtree: true });
