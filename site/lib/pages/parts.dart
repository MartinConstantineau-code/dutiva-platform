// The pieces the home page, the two sides and the product pages share: an
// app's card, a grid of them, the cross-links that make the apps read as one
// family, and the assistants. Marks are written as {asset:...} and replaced
// with their hashed paths when the site is built.

import '../products.dart';
import '../site.dart';

String _mark(Product p, {int size = 48}) => p.mark == null
    ? '<span class="mono" aria-hidden="true">${esc(p.name.en.split(' ').last[0])}</span>'
    : '<img${p.id == 'hr' ? ' class="tile"' : ''} src="{asset:${p.mark}}" alt="" '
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

/// The end of every product page: the other apps on the same side.
String moreFrom(Lang l, Product self) {
  final others = listedFor(self.side).where((p) => p.id != self.id).take(3);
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
    'Drafts why you own something, in your words, for you to edit and accept.',
    'Rédige pourquoi vous détenez un placement, dans vos mots, pour que vous le modifiiez et '
        'l’acceptiez.', // [FR self-authored]
  ),
  'wellness': Msg(
    'Remembers what you logged and points back at patterns.',
    'Se souvient de ce que vous avez noté et signale des patterns.', // [FR self-authored]
  ),
  'press': Msg('Drafts and suggests.', 'Rédige et suggère.'), // [FR self-authored]
  'ops': Msg('Proposes the heading. You steer.', 'Propose le cap. Vous tenez la barre.'),
  'sentinel': Msg('Explains, drafts and proposes.', 'Explique, rédige et propose.'),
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
