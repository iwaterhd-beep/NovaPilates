function escHome(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function formatPlanPrice(b) {
  if (b.precio == null || b.precio === '') return 'Consultar';
  const n = Number(b.precio);
  if (!Number.isFinite(n)) return 'Consultar';
  const formatted = Number.isInteger(n) ? String(n) : n.toFixed(2).replace('.', ',');
  return `${formatted} €`;
}

let homePlansByKey = new Map();

function indexHomePlans(plans) {
  homePlansByKey = new Map();
  (plans || []).forEach((p, i) => {
    const key = p.id || `plan-${i}`;
    homePlansByKey.set(key, { ...p, id: key });
  });
}

function renderHomePlans(grid, plans) {
  if (!grid) return;
  indexHomePlans(plans);
  grid.innerHTML = plans
    .map((p) => {
      const isPriority = !!p.is_priority;
      return `
      <article class="card plan-card ${isPriority ? 'plan-card--priority' : ''}" data-plan-key="${escHome(p.id)}">
        <div class="plan-card-main">
          ${isPriority ? '<span class="plan-badge">La más completa</span>' : '<span class="plan-badge plan-badge--ghost" aria-hidden="true"></span>'}
          <p class="plan-tag">${escHome(p.web_tag)}</p>
          <h3 class="plan-title">${escHome(p.nombre)}</h3>
          <p class="plan-price">${escHome(formatPlanPrice(p))}<span class="plan-period">${escHome(p.periodo_label || 'al mes')}</span></p>
          <p class="plan-card-desc">${escHome(p.lema || p.descripcion || '')}</p>
          <ul class="plan-card-highlights">
            ${(p.highlights || []).map(h => `<li>${escHome(h)}</li>`).join('')}
          </ul>
        </div>
        <button type="button" class="btn ${isPriority ? 'btn-primary' : 'btn-outline'} plan-card-btn" onclick="novaPagarMembresia({ nombre: '${escHome(p.nombre)}' })">
          Pagar con tarjeta
        </button>
        <button type="button" class="btn btn-ghost plan-card-btn" onclick="openStudioInviteModal('${escHome(p.nombre)}')">
          Pagar en el estudio
        </button>
      </article>`;
    })
    .join('');
  renderMembershipConditions(grid);
}

function renderMembershipConditions(grid) {
  if (!grid) return;
  let legal = document.getElementById('plansLegal');
  if (!legal) {
    legal = document.createElement('div');
    legal.id = 'plansLegal';
    legal.className = 'plans-legal';
    grid.insertAdjacentElement('afterend', legal);
  }
  legal.innerHTML = typeof novaPlansLegalHTML === 'function'
    ? novaPlansLegalHTML(escHome)
    : '';
}

function ensureStudioInviteModal() {
  if (document.getElementById('studioInviteModal')) return;
  const wrap = document.createElement('div');
  wrap.innerHTML = `
    <div class="studio-modal-backdrop" id="studioInviteModalBackdrop" onclick="closeStudioInviteModal()"></div>
    <div class="studio-modal" id="studioInviteModal" role="dialog" aria-modal="true" aria-labelledby="studioInviteTitle" hidden>
      <div class="studio-modal-box">
        <button type="button" class="studio-modal-close" onclick="closeStudioInviteModal()" aria-label="Cerrar">×</button>
        <span class="studio-modal-tag">Te esperamos en NŌVA</span>
        <h2 class="studio-modal-title" id="studioInviteTitle">Comienza tu experiencia</h2>
        <p class="studio-modal-desc" id="studioInviteDesc">
          Para garantizar una experiencia cuidada y personalizada, todos los pagos y activaciones de membresía se realizan directamente en el centro.
        </p>
        <div class="studio-modal-info-box">
          <strong>Estudio NŌVA:</strong> Av. José Rodríguez de la Borbolla Camoyán, 10 · Dos Hermanas, Sevilla<br>
          <strong>Horario de recepción:</strong> Lunes a Viernes de 08:00 a 21:00
        </div>
        <div class="studio-modal-actions">
          <a class="btn btn-primary" id="studioInviteInstagramBtn" href="${NOVA_INSTAGRAM_DM_URL}" target="_blank" rel="noopener noreferrer">
            Escríbenos por Instagram
          </a>
          <button type="button" class="btn btn-outline" onclick="closeStudioInviteModal()">
            Volver a explorar
          </button>
        </div>
      </div>
    </div>`;
  while (wrap.firstChild) document.body.appendChild(wrap.firstChild);
}

window.openStudioInviteModal = function(planName) {
  ensureStudioInviteModal();
  const name = planName || 'tu membresía';
  const title = document.getElementById('studioInviteTitle');
  const desc = document.getElementById('studioInviteDesc');
  const igBtn = document.getElementById('studioInviteInstagramBtn');
  if (title) title.textContent = `Membresía ${name}`;
  if (desc) {
    desc.textContent = `Has seleccionado ${name}. En NŌVA nos gusta conocerte personalmente, mostrarte el espacio y configurar tu acceso en recepción. Todos los pagos se realizan directamente en el centro.`;
  }
  if (igBtn) igBtn.href = NOVA_INSTAGRAM_DM_URL;
  const modal = document.getElementById('studioInviteModal');
  const backdrop = document.getElementById('studioInviteModalBackdrop');
  if (modal && backdrop) {
    modal.hidden = false;
    requestAnimationFrame(() => {
      modal.classList.add('is-open');
      backdrop.classList.add('is-open');
    });
  }
};

window.closeStudioInviteModal = function() {
  const modal = document.getElementById('studioInviteModal');
  const backdrop = document.getElementById('studioInviteModalBackdrop');
  if (!modal) return;
  modal.classList.remove('is-open');
  if (backdrop) backdrop.classList.remove('is-open');
  setTimeout(() => {
    modal.hidden = true;
  }, 250);
};

async function loadPublicPlans() {
  const grid = document.getElementById('plansGrid');
  if (!grid) return;
  renderHomePlans(grid, NOVA_MEMBERSHIPS);
}

function initScrollNav() {
  const nav = document.querySelector('.nav');
  if (!nav) return;
  const onScroll = () => {
    if (window.scrollY > 24) nav.classList.add('is-scrolled');
    else nav.classList.remove('is-scrolled');
  };
  window.addEventListener('scroll', onScroll, { passive: true });
  onScroll();
}

function initHeroMotion() {
  const copy = document.querySelector('.hero-copy');
  if (copy) copy.classList.add('is-ready');
}

function initHeroVideo() {
  const video = document.querySelector('.hero-video');
  if (!video) return;
  video.muted = true;
  video.defaultMuted = true;
  video.loop = true;
  video.playsInline = true;
  video.setAttribute('playsinline', '');
  video.setAttribute('webkit-playsinline', '');
  const tryPlay = () => {
    const playPromise = video.play();
    if (playPromise && typeof playPromise.catch === 'function') {
      playPromise.catch(() => {});
    }
  };
  tryPlay();
  video.addEventListener('pause', () => {
    if (document.hidden) return;
    tryPlay();
  });
  video.addEventListener('stalled', tryPlay);
  video.addEventListener('suspend', tryPlay);
  document.addEventListener('visibilitychange', () => {
    if (!document.hidden) tryPlay();
  });
  window.addEventListener('pageshow', tryPlay);
  window.addEventListener('focus', tryPlay);
  document.addEventListener('touchstart', tryPlay, { once: true, passive: true });
  document.addEventListener('click', tryPlay, { once: true });
}

function bindInstagramLinks() {
  document.querySelectorAll('.js-instagram-link').forEach((el) => {
    el.href = NOVA_INSTAGRAM_DM_URL;
  });
}

function novaIsStandalone() {
  return window.matchMedia('(display-mode: standalone)').matches
    || window.navigator.standalone === true;
}

function novaIsIos() {
  const ua = navigator.userAgent || '';
  return /iPad|iPhone|iPod/.test(ua)
    || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
}

let novaInstallPrompt = null;

window.addEventListener('beforeinstallprompt', (event) => {
  event.preventDefault();
  novaInstallPrompt = event;
});

window.addEventListener('appinstalled', () => {
  novaInstallPrompt = null;
  closeAddHomeAppModal();
  document.querySelectorAll('.js-add-home-app').forEach((btn) => {
    btn.hidden = true;
  });
});

function registerNovaPwa() {
  if (!('serviceWorker' in navigator)) return;
  navigator.serviceWorker.register('/sw.js').catch(() => {});
}

function ensureAddHomeAppModal() {
  if (document.getElementById('addHomeAppModal')) return;
  const wrap = document.createElement('div');
  wrap.innerHTML = `
    <div class="studio-modal-backdrop" id="addHomeAppModalBackdrop"></div>
    <div class="studio-modal" id="addHomeAppModal" role="dialog" aria-modal="true" aria-labelledby="addHomeAppTitle" hidden>
      <div class="studio-modal-box">
        <button type="button" class="studio-modal-close" data-close-a2hs aria-label="Cerrar">×</button>
        <span class="studio-modal-tag">Acceso directo</span>
        <h2 class="studio-modal-title" id="addHomeAppTitle">Añade NŌVA a tu móvil</h2>
        <p class="studio-modal-desc" id="addHomeAppDesc"></p>
        <div class="studio-modal-info-box">
          <ol class="a2hs-steps" id="addHomeAppSteps"></ol>
        </div>
        <div class="studio-modal-actions">
          <button type="button" class="btn btn-primary" data-close-a2hs>Entendido</button>
        </div>
      </div>
    </div>`;
  while (wrap.firstChild) document.body.appendChild(wrap.firstChild);
  const close = () => closeAddHomeAppModal();
  document.getElementById('addHomeAppModalBackdrop')?.addEventListener('click', close);
  document.querySelectorAll('[data-close-a2hs]').forEach((el) => el.addEventListener('click', close));
}

function openAddHomeAppModal() {
  ensureAddHomeAppModal();
  const desc = document.getElementById('addHomeAppDesc');
  const steps = document.getElementById('addHomeAppSteps');
  if (novaIsIos()) {
    if (desc) desc.textContent = 'En iPhone y iPad hay que hacerlo desde Safari. En unos toques NŌVA queda junto al resto de apps.';
    if (steps) {
      steps.innerHTML = `
        <li>Abre esta página en <strong>Safari</strong> (no en Instagram ni Chrome).</li>
        <li>Pulsa el botón <strong>Compartir</strong> (cuadrado con flecha hacia arriba).</li>
        <li>Elige <strong>Añadir a pantalla de inicio</strong>.</li>
        <li>Confirma <strong>Añadir</strong>. El icono de NŌVA aparecerá en tu pantalla.</li>`;
    }
  } else if (/Android/i.test(navigator.userAgent || '')) {
    if (desc) desc.textContent = 'Así queda NŌVA como un acceso directo en tu pantalla de inicio o en el cajón de apps.';
    if (steps) {
      steps.innerHTML = `
        <li>Abre el menú del navegador <strong>(⋮)</strong> arriba a la derecha.</li>
        <li>Pulsa <strong>Añadir a la pantalla de inicio</strong> o <strong>Instalar aplicación</strong>.</li>
        <li>Confirma. El icono de NŌVA quedará junto a tus otras apps.</li>`;
    }
  } else {
    if (desc) desc.textContent = 'Puedes instalar NŌVA como aplicación en este ordenador. En el móvil, el mismo botón deja el icono en la pantalla de inicio.';
    if (steps) {
      steps.innerHTML = `
        <li>En Chrome o Edge, abre el menú <strong>(⋮)</strong>.</li>
        <li>Elige <strong>Instalar NŌVA</strong> o <strong>Instalar aplicación</strong>.</li>
        <li>En el móvil: Safari (iPhone) o el menú del navegador (Android) → <strong>Añadir a pantalla de inicio</strong>.</li>`;
    }
  }
  const modal = document.getElementById('addHomeAppModal');
  const backdrop = document.getElementById('addHomeAppModalBackdrop');
  if (!modal || !backdrop) return;
  modal.hidden = false;
  requestAnimationFrame(() => {
    modal.classList.add('is-open');
    backdrop.classList.add('is-open');
  });
}

function closeAddHomeAppModal() {
  const modal = document.getElementById('addHomeAppModal');
  const backdrop = document.getElementById('addHomeAppModalBackdrop');
  if (!modal) return;
  modal.classList.remove('is-open');
  if (backdrop) backdrop.classList.remove('is-open');
  setTimeout(() => {
    modal.hidden = true;
  }, 250);
}

async function onAddHomeAppClick() {
  if (novaIsStandalone()) return;
  if (novaInstallPrompt) {
    novaInstallPrompt.prompt();
    try {
      await novaInstallPrompt.userChoice;
    } catch (_) {}
    novaInstallPrompt = null;
    return;
  }
  openAddHomeAppModal();
}

function bindAddHomeAppButtons() {
  const installed = novaIsStandalone();
  document.querySelectorAll('.js-add-home-app').forEach((btn) => {
    btn.hidden = installed;
    btn.addEventListener('click', onAddHomeAppClick);
  });
}

function novaReduceMotion() {
  return window.matchMedia('(prefers-reduced-motion: reduce)').matches;
}

function initRevealMotion() {
  const root = document.getElementById('page-root');
  if (!root) return;
  const nodes = root.querySelectorAll(
    '.empezar-head, .view-card, .process-head, .process-step, .plans-head, .plan-card, .ritual-soon, .donde-info, .donde-map, .contacto-inner'
  );
  if (novaReduceMotion()) {
    nodes.forEach((n) => n.classList.add('is-in'));
    return;
  }
  document.documentElement.classList.add('js-motion');
  nodes.forEach((n, i) => {
    n.classList.add('reveal');
    n.style.setProperty('--reveal-delay', `${(i % 4) * 70}ms`);
  });
  const io = new IntersectionObserver((entries) => {
    entries.forEach((entry) => {
      if (!entry.isIntersecting) return;
      entry.target.classList.add('is-in');
      io.unobserve(entry.target);
    });
  }, { threshold: 0.14, rootMargin: '0px 0px -10% 0px' });
  nodes.forEach((n) => io.observe(n));
}

function initScrollProgress() {
  const bar = document.querySelector('.scroll-progress i');
  if (!bar) return;
  const onScroll = () => {
    const max = document.documentElement.scrollHeight - window.innerHeight;
    const p = max > 0 ? Math.min(1, window.scrollY / max) : 0;
    bar.style.transform = `scaleX(${p})`;
  };
  window.addEventListener('scroll', onScroll, { passive: true });
  onScroll();
}

function initHeroParallax() {
  const media = document.querySelector('.hero-media');
  if (!media || novaReduceMotion()) return;
  let ticking = false;
  const onScroll = () => {
    if (ticking) return;
    ticking = true;
    requestAnimationFrame(() => {
      const y = window.scrollY;
      if (y < window.innerHeight * 1.25) {
        media.style.transform = `translate3d(0, ${Math.round(y * 0.32)}px, 0)`;
      }
      ticking = false;
    });
  };
  window.addEventListener('scroll', onScroll, { passive: true });
}

function initNavSpy() {
  const links = [...document.querySelectorAll('.nav-links a[href^="#"]')];
  if (!links.length) return;
  const map = links
    .map((a) => {
      const id = a.getAttribute('href').slice(1);
      const el = document.getElementById(id);
      return el ? { a, el } : null;
    })
    .filter(Boolean);
  const setCurrent = () => {
    const y = window.scrollY + 140;
    let current = map[0];
    map.forEach((item) => {
      if (item.el.offsetTop <= y) current = item;
    });
    links.forEach((a) => a.classList.toggle('is-current', a === current?.a));
  };
  window.addEventListener('scroll', setCurrent, { passive: true });
  setCurrent();
}

function initBackToTop() {
  if (document.getElementById('backToTop')) return;
  const btn = document.createElement('a');
  btn.id = 'backToTop';
  btn.href = '#inicio';
  btn.className = 'back-to-top';
  btn.setAttribute('aria-label', 'Volver arriba');
  btn.textContent = '↑';
  document.body.appendChild(btn);
  const onScroll = () => {
    btn.classList.toggle('is-visible', window.scrollY > 640);
  };
  window.addEventListener('scroll', onScroll, { passive: true });
  onScroll();
}

async function loadHomeSections() {
  const root = document.getElementById('page-root');
  if (!root) return;
  try {
    const response = await fetch('sections/home_zen.html?v=26');
    if (!response.ok) throw new Error('No se pudo cargar la home.');
    root.innerHTML = await response.text();
    await loadPublicPlans();
    initScrollNav();
    initHeroMotion();
    initHeroVideo();
    initHeroParallax();
    initScrollProgress();
    initNavSpy();
    initBackToTop();
    bindInstagramLinks();
    bindAddHomeAppButtons();
    if (typeof initNovaNav === 'function') initNovaNav();
    if (window.NovaTheme && typeof window.NovaTheme.mount === 'function') window.NovaTheme.mount();
    initRevealMotion();
  } catch (error) {
    console.error('Error cargando portada:', error);
  }
}

registerNovaPwa();
loadHomeSections();
