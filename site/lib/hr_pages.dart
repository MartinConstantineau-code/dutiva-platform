// HR's public pages, carried from the dutiva.ca React site (ADR-0025,
// ADR-0027): the legal hub and its policies, help, guides, blog, FAQ, about,
// pricing, templates, known limitations, the changelog and the comparisons,
// with their English and French slugs unchanged.
//
// Their words are not retyped here: tool/import_hr/import_hr.mjs read them
// from the HR repo's own modules into content/hr/*.json, already resolved per
// language, and this file renders that JSON with the site's components. Each
// page is a list of blocks; the block kinds are the cases of [_block].

import 'dart:convert';
import 'dart:io';

import 'hr_templates.dart';
import 'money.dart';
import 'site.dart';

/// The JSON files, in the order their pages are listed in the sitemap.
const hrContentFiles = [
  'about.json',
  'pricing.json',
  'guides.json',
  'blog.json',
  'compare.json',
  'help.json',
  'legal.json',
];

/// One carried page: its section (`hr`, `guides`, `blog`, `legal`, `help`,
/// `company`, `compare`) and its page.
class HrPage {
  const HrPage(this.id, this.section, this.page);
  final String id;
  final String section;
  final Page page;
}

/// Carried pages this site now builds itself: HR's pricing, in
/// lib/pages/pricing.dart, since its plans changed (ADR-0033), and About, the
/// company's own page in lib/pages/about.dart (the founder, 2026-11-29). The
/// importer still writes them; they are left out here.
const builtHere = {'pricing', 'about'};

final _cache = <String, List<HrPage>>{};

/// Every carried page, read from [root]/content/hr.
List<HrPage> hrPages({String root = '.'}) => _cache.putIfAbsent(root, () {
  final out = <HrPage>[];
  for (final name in hrContentFiles) {
    final list = jsonDecode(File('$root/content/hr/$name').readAsStringSync()) as List;
    for (final raw in list.cast<Map<String, dynamic>>()) {
      if (builtHere.contains(raw['id'])) continue;
      out.add(_page(raw));
    }
  }
  return out;
});

Msg _msg(dynamic m) => Msg((m as Map)['en'] as String, m['fr'] as String);

HrPage _page(Map<String, dynamic> raw) {
  final body = raw['body'] as Map<String, dynamic>;
  final blocks = {
    for (final l in Lang.values) l: (body[l.name] as List).cast<Map<String, dynamic>>(),
  };
  final title = _msg(raw['title']);
  return HrPage(
    raw['id'] as String,
    raw['section'] as String,
    Page(
      path: _msg(raw['path']),
      title: Msg(_siteTitle(title.en), _siteTitle(title.fr)),
      description: _msg(raw['description']),
      serifTitles: true,
      app: 'hr',
      body: (l) {
        final html = blocks[l]!.map((b) => _block(b, l)).join('\n');
        // A page with a breadcrumb needs no second way back above its title.
        return html.contains('class="wrap crumbs"') ? html.replaceAll(_backLine, '') : html;
      },
    ),
  );
}

final _backLine = RegExp(r'<p><a class="back" href="[^"]*">[^<]*</a></p>\n');

/// A carried title as every page here ends: no closing full stop, and the
/// company's name after a bar unless the title opens or ends with it.
String _siteTitle(String t) {
  final s = t.endsWith('.') ? t.substring(0, t.length - 1) : t;
  final named = s.startsWith('Dutiva') || RegExp(r'Dutiva( Help| Aide)?$').hasMatch(s);
  return named ? s : '$s | Dutiva';
}

// ------------------------------------------------------------------ text --

final _money = RegExp(r'\{money:([A-Z]{3}):(\d+(?:\.\d+)?)\}');

/// Escaped text, with HR's amounts in the site's money format.
String _t(Object? s, Lang l) =>
    esc(s as String).replaceAllMapped(_money, (m) => formatMoney(m[2]!, m[1]!, french: l.french));

String _href(Object? to) {
  final h = switch (to as String) {
    '/pricing' => '/hr/pricing',
    '/fr/tarifs' => '/fr/rh/tarifs',
    final other => other,
  };
  return h.startsWith('http') ? '${esc(h)}" rel="noopener' : esc(h);
}

String _a(Map<String, dynamic> link, Lang l, {String cls = ''}) =>
    '<a${cls.isEmpty ? '' : ' class="$cls"'} href="${_href(link['href'])}">'
    '${_t(link['label'], l)}</a>';

List<Map<String, dynamic>> _list(Object? v) =>
    (v as List? ?? const []).cast<Map<String, dynamic>>();

/// A list of blocks. Cards after a group's heading (`h3`) take `h4`
/// titles, so a screen reader's list of headings nests them under it.
String _blocks(Object? v, Lang l) {
  var grouped = false;
  return _list(v)
      .map((b) {
        if (b['t'] == 'h3') grouped = true;
        return b['t'] == 'cards' ? _cards(b, l, heading: grouped ? 'h4' : 'h3') : _block(b, l);
      })
      .join('\n');
}

// ---------------------------------------------------------------- blocks --

String _block(Map<String, dynamic> b, Lang l) => switch (b['t']) {
  'crumbs' => _crumbs(b, l),
  'hero' =>
    '<section class="hero"><div class="wrap">\n'
        '<p class="eyebrow">${_t(b['eyebrow'], l)}</p>\n'
        '<h1>${headline(_t(b['title'], l))}</h1>\n'
        '<p class="lead">${_t(b['intro'], l)}</p>\n'
        '</div></section>',
  'section' =>
    '<section class="band"><div class="wrap">\n'
        '<h2>${_t(b['title'], l)}</h2>\n'
        '${b['intro'] == null ? '' : '<p class="intro">${_t(b['intro'], l)}</p>\n'}'
        '${_blocks(b['blocks'], l)}\n'
        '</div></section>',
  'p' => _p(b, l),
  'h3' => '<h3 class="group">${_t(b['text'], l)}</h3>',
  'quote' => '<blockquote class="quote"><p>${_t(b['text'], l)}</p></blockquote>',
  'signature' => _signature(b, l),
  'cards' => _cards(b, l),
  'faq' =>
    '<div class="faq">\n${_list(b['items']).map((i) => '<details class="card"><summary>${_t(i['q'], l)}</summary><p>${_t(i['a'], l)}</p></details>').join('\n')}\n</div>',
  'facts' =>
    '<dl class="facts">\n${_list(b['items']).map((i) => '<div><dt>${_t(i['label'], l)}</dt><dd>${i['href'] == null ? _t(i['value'], l) : '<a href="${esc(i['href'] as String)}">${_t(i['value'], l)}</a>'}</dd></div>').join('\n')}\n</dl>',
  'list' =>
    '<ul class="lines${b['small'] == true ? ' small' : ''}">${(b['items'] as List).map((i) => '<li>${_t(i, l)}</li>').join()}</ul>',
  'items' =>
    '<ul class="lines">${_list(b['items']).map((i) => '<li>${i['lead'] == null ? '' : '<strong>${_t(i['lead'], l)}</strong>'}${_t(i['text'], l)}</li>').join()}</ul>',
  'chips' => _chips(b, l),
  'links' =>
    '<ul class="link-row">${_list(b['items']).map((i) => '<li>${_a(i, l)}</li>').join()}</ul>',
  'table' => _table(b, l),
  'plans' => _plans(b, l),
  'notice' => '<div class="wrap">${'<p class="notice">${_t(b['text'], l)}</p>'}</div>',
  'aside' =>
    '<section class="band"><div class="wrap"><div class="aside">\n'
        '<h2>${_t(b['title'], l)}</h2>\n<p>${_t(b['body'], l)}</p>\n'
        '<p>${_a({'href': b['href'], 'label': b['action']}, l)}</p>\n'
        '</div></div></section>',
  'cta' =>
    '<section class="band tint"><div class="wrap">\n'
        '<h2>${_t(b['title'], l)}</h2>\n<p class="intro">${_t(b['body'], l)}</p>\n'
        '<div class="actions">${_button(b['href'], b['action'], l, primary: true)}'
        '${b['more'] == null ? '' : _button((b['more'] as Map)['href'], (b['more'] as Map)['label'], l)}</div>\n'
        '</div></section>',
  'timeline' => _timeline(b, l),
  'doc' => _doc(b, l),
  final t => throw StateError('content/hr: unknown block "$t"'),
};

String _button(Object? href, Object? label, Lang l, {bool primary = false}) {
  final h = href as String;
  return '<a class="btn${primary ? ' primary' : ''}" href="${_href(h)}">${_t(label, l)}</a>';
}

String _p(Map<String, dynamic> b, Lang l) {
  final cls = [
    if (b['small'] == true) 'fine',
    if (b['center'] == true) 'center',
    if (b['strong'] == true) 'strong',
  ].join(' ');
  final lead = b['lead'] == null ? '' : '<strong>${_t(b['lead'], l)}</strong>';
  final mail = b['mail'] == null
      ? ''
      : ' <a href="mailto:${esc(b['mail'] as String)}">${esc(b['mail'] as String)}</a>';
  return '<p${cls.isEmpty ? '' : ' class="$cls"'}>$lead${_t(b['text'], l)}$mail</p>';
}

String _crumbs(Map<String, dynamic> b, Lang l) {
  final items = _list(b['items'])
      .map(
        (i) => i['href'] == null
            ? '<li aria-current="page">${_t(i['name'], l)}</li>'
            : '<li><a href="${esc(i['href'] as String)}">${_t(i['name'], l)}</a></li>',
      )
      .join();
  const label = Msg('Breadcrumb', 'Fil d’Ariane');
  return '<nav class="wrap crumbs" aria-label="${esc(label.of(l))}"><ol>$items</ol></nav>';
}

String _signature(Map<String, dynamic> b, Lang l) =>
    '<div class="signature">\n'
    '<img src="{asset:${b['photo']}}" alt="${_t(b['photoAlt'], l)}" width="120" height="120">\n'
    '<div>\n<p class="strong">${_t(b['name'], l)}</p>\n'
    '<p class="fine">${_t(b['role'], l)}</p>\n<p class="fine">${_t(b['place'], l)}</p>\n'
    '<p>${_a(b['link'] as Map<String, dynamic>, l)}</p>\n</div>\n</div>';

String _cards(Map<String, dynamic> b, Lang l, {String heading = 'h3'}) {
  final numbered = b['numbered'] == true;
  final tag = numbered ? 'ol' : 'ul';
  final items = _list(b['items'])
      .map((c) {
        final title = c['href'] == null
            ? _t(c['title'], l)
            : '<a href="${esc(c['href'] as String)}">${_t(c['title'], l)}</a>';
        final kind = (c['tag'] as Map?)?['kind'];
        return [
          '<li class="card${c['href'] == null ? '' : ' linked'}">',
          if (c['meta'] != null) '<p class="kicker">${_t(c['meta'], l)}</p>',
          '<$heading>$title</$heading>',
          if (c['tag'] != null)
            '<p><span class="chip risk-$kind">${_t((c['tag'] as Map)['text'], l)}</span>'
                '${_tierChip(c['title'], l)}</p>',
          '<p>${_t(c['body'], l)}</p>',
          if (c['chips'] != null)
            '<ul class="chips">${(c['chips'] as List).map((j) => '<li class="chip">${_t(j, l)}</li>').join()}</ul>',
          if (c['link'] != null)
            '<p class="more"><a href="${esc(c['href'] as String)}">${_t(c['link'], l)}</a></p>',
          '</li>',
        ].join();
      })
      .join('\n');
  final list = '<$tag class="cards${numbered ? ' steps' : ''}">\n$items\n</$tag>';
  // A band of cards straight under the opening (the blog's articles) gets
  // a heading for readers that list them, so h3 never follows h1 (the
  // 2026-11-30 audit).
  return b['band'] == true
      ? '<section class="band"><div class="wrap"><h2 class="sr">${esc(const Msg('Articles', 'Articles').of(l))}</h2>$list</div></section>'
      : list;
}

/// On the templates page, the plans a template comes with (lib/hr_templates.dart).
String _tierChip(Object? title, Lang l) {
  if (title is! String) return '';
  final tier = tierOf(title);
  return tier == null ? '' : ' <span class="chip preview">${esc(tier.label.of(l))}</span>';
}

String _chips(Map<String, dynamic> b, Lang l) {
  final list =
      '<ul class="chips">${(b['items'] as List).map((i) => '<li class="chip">${_t(i, l)}</li>').join()}</ul>';
  return b['band'] == true ? '<div class="wrap">$list</div>' : list;
}

String _price(Map<String, dynamic> p, Lang l, {String? currency}) {
  if (p['money'] == null) return _t(p['text'], l);
  return '${esc(formatMoney(p['money'] as String, currency ?? 'CAD', french: l.french))}'
      '<span class="per">${_t(p['per'], l)}</span>';
}

String _cell(Map<String, dynamic> c, Lang l) => switch (c['check']) {
  true => '<span class="yes" role="img" aria-label="${_t(c['label'], l)}"></span>',
  false => '<span class="no" role="img" aria-label="${_t(c['label'], l)}"></span>',
  _ => _t(c['text'], l),
};

String _table(Map<String, dynamic> b, Lang l) {
  final head = _list(b['head']);
  final caption = b['caption'] == null
      ? ''
      : '<caption class="sr">${_t(b['caption'], l)}</caption>';
  final th = head
      .map(
        (h) =>
            '<th scope="col">${_t(h['text'], l)}'
            '${h['sub'] == null ? '' : '<span class="sub">${_price(h['sub'] as Map<String, dynamic>, l)}</span>'}</th>',
      )
      .join();
  final groups = _list(b['groups'])
      .map((g) {
        final heading = g['heading'] == null
            ? ''
            : '<tr class="group"><th scope="rowgroup" colspan="${head.length}">${_t(g['heading'], l)}</th></tr>';
        final rows = _list(g['rows'])
            .map(
              (r) =>
                  '<tr><th scope="row">${_t(r['th'], l)}</th>'
                  '${_list(r['cells']).map((c) => '<td>${_cell(c, l)}</td>').join()}</tr>',
            )
            .join('\n');
        return '<tbody>$heading\n$rows\n</tbody>';
      })
      .join('\n');
  // The box scrolls sideways on a narrow window: focusable and named, so a
  // keyboard can scroll it too.
  final name = b['caption'] == null ? '' : ' aria-label="${_t(b['caption'], l)}"';
  return '<div class="table-wrap" tabindex="0" role="region"$name>'
      '<table>$caption<thead><tr>$th</tr></thead>\n$groups\n</table></div>';
}

String _plans(Map<String, dynamic> b, Lang l) {
  final plans = _list(b['items']);
  // HR's free plan gives its name as its price ("Free", then "Free"): shown
  // as an amount like the others, as the HR page shows it.
  final per = plans.map((p) => (p['price'] as Map)['per']).firstWhere((x) => x != null);
  final items = plans
      .map((p) {
        final price = p['price'] as Map<String, dynamic>;
        if (price['money'] == null && price['text'] == p['name']) {
          p = {
            ...p,
            'price': {'money': '0', 'per': per},
          };
        }
        final popular = p['popular'] == true;
        return [
          '<li class="card plan${popular ? ' popular' : ''}">',
          if (p['badge'] != null) '<p><span class="chip open">${_t(p['badge'], l)}</span></p>',
          '<h3>${_t(p['name'], l)}</h3>',
          '<p class="price">${_price(p['price'] as Map<String, dynamic>, l, currency: p['currency'] as String?)}</p>',
          '<p>${_t(p['desc'], l)}</p>',
          if (p['note'] != null) '<p class="fine">${_t(p['note'], l)}</p>',
          '<ul class="lines">${(p['features'] as List).map((f) => '<li>${_t(f, l)}</li>').join()}</ul>',
          if (p['href'] != null)
            '<div class="actions">${_button(p['href'], p['action'], l, primary: popular)}</div>'
          else
            '<p class="fine">${_t(p['action'], l)}</p>',
          '</li>',
        ].join();
      })
      .join('\n');
  return '<section class="band"><div class="wrap"><ul class="cards plans">\n$items\n</ul></div></section>';
}

String _timeline(Map<String, dynamic> b, Lang l) {
  final items = _list(b['items'])
      .map(
        (e) =>
            '<li class="card"><p class="kicker"><time datetime="${esc(e['date'] as String)}">${_t(e['when'], l)}</time></p>'
            '<h2>${_t(e['title'], l)}</h2><p>${_t(e['body'], l)}</p></li>',
      )
      .join('\n');
  // HR's own log; every app's changes, HR's included, are in What's new.
  final whatsNew = l.french ? '/fr/nouveautes' : '/whats-new';
  return '<section class="band"><div class="wrap narrow">\n<p class="fine">${_t(b['byline'], l)} · '
      '<a href="$whatsNew">${esc(const Msg('Every app’s changes are in What’s new', 'Les changements de chaque application sont dans Nouveautés').of(l))}</a></p>\n' // [FR self-authored]
      '<ol class="timeline">\n$items\n</ol>\n</div></section>';
}

String _doc(Map<String, dynamic> b, Lang l) {
  final lang = b['lang'] == null ? '' : ' lang="${b['lang'] == 'fr' ? 'fr-CA' : 'en-CA'}"';
  final back = b['back'] as Map<String, dynamic>;
  final meta = _list(b['meta']);
  final out = <String>[
    '<article class="wrap narrow doc">',
    '<p>${_a(back, l, cls: 'back')}</p>',
    if (b['note'] != null) '<p class="notice">${_t(b['note'], l)}</p>',
    '<div$lang>',
    if (b['kicker'] != null) '<p class="kicker">${_t(b['kicker'], l)}</p>',
    '<h1>${headline(_t(b['title'], l))}</h1>',
    if (b['byline'] != null) '<p class="fine">${_t(b['byline'], l)}</p>',
    if (meta.isNotEmpty)
      '<p class="fine">${meta.map((m) => '${_t(m['label'], l)}${m['iso'] == null ? _t(m['display'], l) : '<time datetime="${esc(m['iso'] as String)}">${_t(m['display'], l)}</time>'}').join(' · ')}</p>',
    if (b['lead'] != null) '<p class="lead">${_t(b['lead'], l)}</p>',
    if (b['callout'] != null)
      '<div class="callout">${(b['callout'] as List).map((c) => '<p>${_t(c, l)}</p>').join()}</div>',
    for (final s in _list(b['sections']))
      '<section>${s['heading'] == null ? '' : '<h2>${_t(s['heading'], l)}</h2>'}\n${_blocks(s['blocks'], l)}</section>',
    '</div>',
    if (b['box'] != null) _box(b['box'] as Map<String, dynamic>, l),
    if (_list((b['related'] as Map?)?['items']).isNotEmpty)
      _related(b['related'] as Map<String, dynamic>, l),
    if (b['fine'] != null) '<p class="fine disclaimer">${_t(b['fine'], l)}</p>',
    '</article>',
  ];
  return out.join('\n');
}

String _box(Map<String, dynamic> box, Lang l) =>
    '<section class="card box"><h2>${_t(box['title'], l)}</h2><p>${_t(box['body'], l)}</p>'
    '<ul class="link-row">${_list(box['links']).map((i) => '<li>${_a(i, l)}</li>').join()}</ul></section>';

String _related(Map<String, dynamic> r, Lang l) =>
    '<section class="related"><h2>${_t(r['title'], l)}</h2>'
    '<ul>${_list(r['items']).map((i) => '<li>${_a(i, l)}</li>').join()}</ul></section>';
