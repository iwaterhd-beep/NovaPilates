/** Datos públicos compartidos de NŌVA (fácil de ajustar). */
const NOVA_INSTAGRAM_URL = 'https://www.instagram.com/novapilatestudios/';
const NOVA_INSTAGRAM_DM_URL = 'https://ig.me/m/novapilatestudios';

const NOVA_MEMBERSHIPS = [
  {
    id: 'nova-diario',
    web_tag: 'CLASE SUELTA',
    nombre: 'Bono Diario',
    precio: 14,
    periodo_label: '/ clase',
    lema: 'Acceso a una clase de la disciplina que elijas.',
    cta: 'Elegir clase suelta',
    highlights: [
      'Una clase, la disciplina que elijas',
      'Cualquier horario, según disponibilidad',
      'Cambios con 24 h de antelación'
    ]
  },
  {
    id: 'nova-essential',
    web_tag: '8 CLASES',
    nombre: 'Essential',
    precio: 99,
    periodo_label: '/ 28 días',
    lema: '8 clases por ciclo (2 por semana).',
    highlights: [
      'Sin límite de horario',
      'Todas las disciplinas del estudio',
      'Sin permanencia'
    ]
  },
  {
    id: 'nova-priority',
    web_tag: 'EXPERIENCIA COMPLETA',
    nombre: 'Priority',
    precio: 147,
    periodo_label: '/ 28 días',
    is_priority: true,
    lema: '20 clases por ciclo (hasta 5 por semana).',
    highlights: [
      'Sin límite de horario ni disciplina',
      'Talleres, eventos y beneficios NŌVA',
      'La experiencia más completa'
    ]
  }
];

const NOVA_MEMBERSHIP_CONDITIONS_INTRO = 'Essential y Priority';
const NOVA_MEMBERSHIP_CONDITIONS = [
  'Validez de 28 días desde la activación. Sin permanencia.',
  'Pago con domiciliación (renovación cada 28 días) o en recepción, sin renovación.',
  'Puedes cancelar la renovación automática antes del siguiente cobro.'
];
const NOVA_DIARIO_NOTE = 'Bono Diario: reserva una fecha concreta. Si no asistes, queda consumido. Sin renovación.';

function novaPlansLegalHTML(esc) {
  const escape = typeof esc === 'function' ? esc : (s) => String(s ?? '');
  const intro = NOVA_MEMBERSHIP_CONDITIONS_INTRO || '';
  const lines = NOVA_MEMBERSHIP_CONDITIONS || [];
  const note = NOVA_DIARIO_NOTE || '';
  return `
    <div class="plans-legal-grid">
      <div class="plans-legal-block">
        ${intro ? `<p class="plans-legal-kicker">${escape(intro)}</p>` : ''}
        <ul class="plans-legal-list">${lines.map((line) => `<li>${escape(line)}</li>`).join('')}</ul>
      </div>
      ${note ? `<p class="plans-legal-note">${escape(note)}</p>` : ''}
    </div>`;
}

function closeNovaNav() {
  const nav = document.querySelector('.nav');
  const toggle = document.querySelector('.nav-toggle');
  if (!nav) return;
  nav.classList.remove('is-open');
  document.body.classList.remove('nav-lock');
  if (toggle) {
    toggle.setAttribute('aria-expanded', 'false');
    toggle.setAttribute('aria-label', 'Abrir menú');
  }
}

function initNovaNav() {
  const nav = document.querySelector('.nav');
  const toggle = document.querySelector('.nav-toggle');
  if (!nav || !toggle || toggle.dataset.bound === '1') return;
  toggle.dataset.bound = '1';
  toggle.addEventListener('click', () => {
    const open = !nav.classList.contains('is-open');
    nav.classList.toggle('is-open', open);
    document.body.classList.toggle('nav-lock', open);
    toggle.setAttribute('aria-expanded', open ? 'true' : 'false');
    toggle.setAttribute('aria-label', open ? 'Cerrar menú' : 'Abrir menú');
  });
  nav.querySelectorAll('.nav-links a').forEach((link) => {
    link.addEventListener('click', closeNovaNav);
  });
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') closeNovaNav();
  });
  window.addEventListener('resize', () => {
    if (window.innerWidth > 960) closeNovaNav();
  });
}
