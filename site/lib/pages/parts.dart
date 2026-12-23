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
$note${productChips(l, p)}
</a>
</li>''';
}

/// A grid of app cards.
String appGrid(Lang l, Iterable<Product> items) =>
    '<ul class="cards products">\n${items.map((p) => appCard(l, p)).join('\n')}\n</ul>';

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

/// Jump to this product's full proposed plans and comparisons. The plans
/// are not sold on these pages; the existing pricing data remains canonical.
String productPlansLink(Lang l, Product p) => button(
  p.id == 'hr'
      ? const Msg('/pricing', '/fr/tarifs').of(l)
      : '${const Msg('/plans', '/fr/forfaits').of(l)}#plan-${p.id}',
  const Msg('See plans', 'Voir les forfaits').of(l),
); // [FR self-authored]
