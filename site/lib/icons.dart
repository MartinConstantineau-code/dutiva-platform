// The site's small line drawings (the founder, 2026-11-29: simple
// illustrations of how each app works). One family, drawn on a 24-unit grid
// with round strokes, coloured by site.css (.ic) so they follow the theme.
// A card gets its drawing by its English title (cards() in site.dart); a
// title with none is drawn without one.

const _chat = '<path d="M4 5h16v11H10l-6 4z"/>';
const _doc = '<path d="M7 3h7l4 4v14H7zM14 3v4h4M10 12h5M10 16h4"/>';
const _folder = '<path d="M3 6h6l2 2h10v11H3zM3 11h18"/>';
const _pen = '<path d="M4 20l4-1L19 8l-3-3L5 16zM14 7l3 3"/>';
const _question =
    '<circle cx="12" cy="12" r="9"/><path d="M9.5 9.5a2.5 2.5 0 1 1 3.4 2.3c-.6.3-.9.8-.9 1.4M12 17h0"/>';
const _gauge = '<path d="M4 18a8 8 0 1 1 16 0M12 18l4-5M3 18h18"/>';
const _search = '<circle cx="11" cy="11" r="6"/><path d="M16 16l5 5"/>';
const _user = '<circle cx="12" cy="8" r="4"/><path d="M4 21c1-4 4-6 8-6s7 2 8 6"/>';
const _send = '<path d="M3 11l18-8-7 18-3-7zM11 14l10-11"/>';
const _checks = '<path d="M4 6l2 2 3-3M12 7h8M4 13l2 2 3-3M12 14h8M12 20h8"/>';
const _book = '<path d="M5 4h11a3 3 0 0 1 3 3v13H8a3 3 0 0 1-3-3zM5 17a3 3 0 0 1 3-3h11"/>';
const _trend = '<path d="M3 17l6-6 4 4 8-8M15 7h6v6"/>';
const _heart = '<path d="M12 20s-7-4.5-9-9a5 5 0 0 1 9-3 5 5 0 0 1 9 3c-2 4.5-9 9-9 9z"/>';
const _people =
    '<circle cx="8" cy="9" r="3"/><circle cx="16" cy="9" r="3"/><path d="M2 20c.5-3 3-5 6-5s5.5 2 6 5M14 15c3 0 5.5 2 6 5"/>';
const _shelf = '<path d="M4 4v16M9 4v16M13 5l4 15M3 20h18"/>';
const _play = '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M10 9l5 3-5 3z"/>';
const _cloud = '<path d="M7 18a4 4 0 0 1-.5-8A6 6 0 0 1 18 11a3.5 3.5 0 0 1 0 7z"/>';
const _undo = '<path d="M9 14L4 9l5-5M4 9h11a5 5 0 0 1 0 10h-4"/>';
const _calendar =
    '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4M7 14h4"/>';
const _megaphone = '<path d="M3 10v4h4l8 5V5L7 10zM18 9a4 4 0 0 1 0 6"/>';
const _eye =
    '<path d="M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>';
const _globe =
    '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18"/>';
const _link =
    '<path d="M10 14a4 4 0 0 0 6 0l3-3a4 4 0 0 0-6-6l-1 1M14 10a4 4 0 0 0-6 0l-3 3a4 4 0 0 0 6 6l1-1"/>';
const _building =
    '<path d="M4 21V5l8-2v18M12 8h8v13M3 21h18M7 8h2M7 12h2M7 16h2M15 12h2M15 16h2"/>';
const _server =
    '<rect x="3" y="4" width="18" height="7" rx="2"/><rect x="3" y="13" width="18" height="7" rx="2"/><path d="M7 7.5h0M7 16.5h0"/>';
const _flag = '<path d="M5 21V4h12l-2 4 2 4H5"/>';
const _shield = '<path d="M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6zM9 12l2 2 4-4"/>';

const _tag = '<path d="M3 12V4h8l10 10-8 8zM7.5 8h0"/>';
const _spark = '<path d="M12 3v5M12 16v5M3 12h5M16 12h5M6 6l3 3M15 15l3 3M18 6l-3 3M9 15l-3 3"/>';
const _mail = '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M3 7l9 6 9-6"/>';
const _lock =
    '<rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>';

/// The footer's drawings, beside the company's own links (build.dart).
const footerIcons = (
  about: _building,
  assistants: _chat,
  pricing: _tag,
  whatsNew: _spark,
  security: _shield,
  contact: _mail,
  privacy: _lock,
);

/// A card's drawing, by its English title.
const cardIcons = {
  // HR: how it works.
  'Ask': _chat,
  'Draft': _doc,
  'Keep the record': _folder,
  // Invest: how it works.
  'Say why you own it': _pen,
  'Answer a few questions': _question,
  'See where each one stands': _gauge,
  // Careers: how it works.
  'Browse': _search,
  'Create a profile': _user,
  'Apply': _send,
  // Wellness: what it does.
  'Check in, keep habits': _checks,
  'A private journal': _book,
  'Trends, not verdicts': _trend,
  'Mira keeps track with you': _heart,
  'A moderated community': _people,
  // Library: what it does.
  'Everything on one shelf': _shelf,
  'Open them in the app': _play,
  'Find what you kept': _search,
  'Your own storage, if you want it': _cloud,
  'A way back': _undo,
  // Press: on the desk.
  'Plan': _calendar,
  'Studio': _pen,
  'Media': _megaphone,
  'Signal': _eye,
  'Newsroom': _globe,
  // Ops: what it holds.
  'Relationships': _link,
  'Work': _checks,
  'Records': _folder,
  'Entities': _building,
  // Sentinel: what it does.
  'Estate': _server,
  'Watch': _eye,
  'Findings': _flag,
  'Intel': _doc,
  'Standing': _shield,
};
