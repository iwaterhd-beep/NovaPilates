(function () {
  const KEY = 'nova-theme';
  const root = document.documentElement;

  const ICON = `
    <svg class="theme-icon theme-icon-moon" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M21 14.3A9 9 0 0 1 9.7 3 7.5 7.5 0 1 0 21 14.3z"/></svg>
    <svg class="theme-icon theme-icon-sun" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="4" fill="none" stroke="currentColor" stroke-width="1.6"/><path fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" d="M12 3v1.6M12 19.4V21M3 12h1.6M19.4 12H21M5.6 5.6l1.1 1.1M17.3 17.3l1.1 1.1M5.6 18.4l1.1-1.1M17.3 6.7l1.1-1.1"/></svg>
  `;

  function systemTheme() {
    try {
      return window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
    } catch (e) {
      return 'light';
    }
  }

  function storedTheme() {
    try {
      return localStorage.getItem(KEY);
    } catch (e) {
      return null;
    }
  }

  function current() {
    return root.getAttribute('data-theme') === 'dark' ? 'dark' : 'light';
  }

  function syncButtons() {
    const dark = current() === 'dark';
    document.querySelectorAll('[data-theme-toggle]').forEach((btn) => {
      btn.setAttribute('aria-pressed', dark ? 'true' : 'false');
      btn.setAttribute('aria-label', dark ? 'Activar modo claro' : 'Activar modo oscuro');
      btn.title = dark ? 'Modo claro' : 'Modo oscuro';
    });
  }

  function apply(theme) {
    const next = theme === 'dark' ? 'dark' : 'light';
    root.setAttribute('data-theme', next);
    root.style.colorScheme = next;
    const meta = document.querySelector('meta[name="theme-color"]');
    if (meta) meta.setAttribute('content', next === 'dark' ? '#141210' : '#4D403A');
    syncButtons();
  }

  function set(theme, persist) {
    apply(theme);
    if (persist) {
      try { localStorage.setItem(KEY, theme); } catch (e) { /* ignore */ }
    }
  }

  function toggle() {
    set(current() === 'dark' ? 'light' : 'dark', true);
  }

  function makeButton() {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'theme-toggle';
    btn.setAttribute('data-theme-toggle', '');
    btn.innerHTML = ICON;
    return btn;
  }

  function mount() {
    if (!document.querySelector('[data-theme-toggle]')) {
      const navActions = document.querySelector('.nav-actions');
      const topbarRight = document.querySelector('.topbar-right');
      const topbar = document.querySelector('.topbar');
      const legalNav = document.querySelector('.legal-nav');
      const wrap = document.querySelector('body > .wrap, main.wrap');
      const card = document.querySelector('.card');
      const host =
        navActions ||
        topbarRight ||
        topbar ||
        legalNav ||
        wrap ||
        card;
      if (host) {
        const btn = makeButton();
        if (host === wrap) {
          btn.classList.add('theme-toggle--float');
          host.prepend(btn);
        } else if (host === topbar && !topbarRight) {
          host.appendChild(btn);
        } else if (host === navActions) {
          host.prepend(btn);
        } else {
          host.appendChild(btn);
        }
      }
    }
    syncButtons();
  }

  apply(storedTheme() || systemTheme());

  document.addEventListener('click', (e) => {
    const btn = e.target.closest('[data-theme-toggle]');
    if (!btn) return;
    e.preventDefault();
    toggle();
  });

  try {
    window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', (ev) => {
      if (!storedTheme()) apply(ev.matches ? 'dark' : 'light');
    });
  } catch (e) { /* ignore */ }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', mount);
  } else {
    mount();
  }

  window.NovaTheme = { apply, set, toggle, mount, current };
})();
