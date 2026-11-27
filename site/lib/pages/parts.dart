// The pieces the home page, the two sides and the product pages share: an
// app's card, a grid of them, the cross-links that make the apps read as one
// family, and the assistants. Marks are written as {asset:...} and replaced
// with their hashed paths when the site is built.

import '../products.dart';
import '../site.dart';

String _mark(Product p, {int size = 48}) =>
    '<img${p.id == 'hr' ? ' class="tile"' : ''} src="{asset:${p.mark}}" alt="" '
    'width="$size" height="$size">';

/// One app's card, linking to its page (or, for Careers, its app).
String appCard(Lang l, Product p) {
  final external = p.path.of(l).startsWith('http');
  final note = p.previewNote == null
      ? ''
      : '<p class="preview-note">${esc(p.previewNote!.of(l))}</p>\n';
  return '''<li class="card product${p.notOpenYet ? ' soon' : ''}">
<a href="${esc(p.path.of(l))}"${external ? ' rel="noopener"' : ''}>
<div class="product-head">
${_mark(p)}
<div><span class="product-area">${esc(p.area.of(l))}</span>
<h3>${esc(navLabel(p).of(l))}</h3></div>
</div>
<p>${esc(p.oneLine.of(l))}</p>
$note${chips(l, earlyPreview, p.access.label, p.access.kind)}
</a>
</li>''';
}

/// A grid of app cards.
String appGrid(Lang l, Iterable<Product> items) =>
    '<ul class="cards products">\n${items.map((p) => appCard(l, p)).join('\n')}\n</ul>';

/// A compact row of apps: mark, name and status, for the home page's doors.
String appRows(Lang l, Iterable<Product> items) {
  final rows = items
      .map(
        (p) =>
            '<li>${_mark(p, size: 32)}<span>${esc(navLabel(p).of(l))}</span>'
            '${chip(l, p.access.label, p.access.kind)}</li>',
      )
      .join('\n');
  return '<ul class="app-rows">\n$rows\n</ul>';
}

/// The end of every product page: every other app on the same side.
String moreFrom(Lang l, Product self) {
  final others = listedFor(self.side).where((p) => p.id != self.id);
  final title = Msg(
    'More from Dutiva ${self.side.label.en.toLowerCase()}',
    'Plus de Dutiva ${self.side.label.fr.toLowerCase()}', // [FR self-authored]
  );
  return section(
    l,
    title,
    '${appGrid(l, others)}\n'
    '<p class="links"><a href="${self.side.path.of(l)}">${esc(const Msg('See every app', 'Voir toutes les applications').of(l))}</a></p>', // [FR self-authored]
    tint: true,
  );
}

/// Each assistant, in one line, by the app it lives in.
const assistantLines = {
  'hr': Msg(
    'Names the statute, not just the province, and drafts the next step for your review.',
    'Nomme la loi, pas seulement la province, et rédige la prochaine étape pour que vous la '
        'révisiez.', // [FR self-authored]
  ),
  'invest': Msg(
    'Helps you put into words why you own an investment. You edit it and decide whether to '
        'keep it.',
    'Vous aide à mettre en mots pourquoi vous détenez un placement. Vous le modifiez et '
        'décidez de le garder ou non.', // [FR self-authored]
  ),
  'wellness': Msg(
    'Remembers what you’ve logged and points out patterns you might have missed.',
    'Se souvient de ce que vous avez noté et vous signale des tendances qui auraient pu vous '
        'échapper.', // [FR self-authored]
  ),
  'press': Msg(
    'Helps you write releases and pitches, and makes suggestions you can take or leave.',
    'Vous aide à rédiger communiqués et démarches, et fait des suggestions que vous retenez '
        'ou non.',
  ), // [FR self-authored]
  'ops': Msg(
    'Suggests next steps across your records. You decide which ones to take.',
    'Suggère les prochaines étapes dans vos dossiers. Vous choisissez celles à suivre.',
  ), // [FR self-authored]
  'sentinel': Msg(
    'Explains what the checks found in plain words and suggests what to look at first.',
    'Explique en mots simples ce que les vérifications ont trouvé et suggère quoi regarder '
        'en premier.',
  ), // [FR self-authored]
};

/// The assistants, side by side: the thread that runs through every app.
String assistants(Lang l) {
  final items = products
      .map((p) {
        final name = p.id == 'hr' ? const Msg('The Advisor', 'Le Conseiller').of(l) : p.assistant;
        return '<li class="card assistant${p.notOpenYet ? ' soon' : ''}">'
            '<p class="who"><strong>${esc(name)}</strong> '
            '<span>${esc(const Msg('in', 'dans').of(l))} ${esc(navLabel(p).of(l))}</span></p>'
            '<p>${esc(assistantLines[p.id]!.of(l))}</p></li>';
      })
      .join('\n');
  return '<ul class="cards assistants">\n$items\n</ul>';
}
