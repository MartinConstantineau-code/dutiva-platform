// Simplified drawings of each app's main screen (the founder, 2026-11-29:
// mockups for now, until the apps settle). Each is a small SVG inside the
// page: no request, no script, drawn in the site's own colours (site.css,
// .mock) so it follows the light and dark themes, with its words in both
// languages. They show what a screen is for, never real data or a promise:
// placeholder bars stand in for text, and the few words are the app's own.

import '../products.dart';
import '../site.dart';
import 'product_previews.dart';

/// One piece of a screen, top to bottom.
sealed class MockPart {
  const MockPart();
}

/// A chat bubble; [mine] sits on the right, in the accent.
class Bubble extends MockPart {
  const Bubble(this.text, {this.mine = false, this.lines = 0});
  final Msg text;
  final bool mine;

  /// Placeholder lines under the text.
  final int lines;
}

/// A card: a title, an optional line under it, an optional chip on its right.
class Row extends MockPart {
  const Row(this.title, {this.sub, this.chip, this.check = false});
  final Msg title;
  final Msg? sub;
  final Msg? chip;

  /// A tick box on its left (a habit, a task).
  final bool check;
}

/// A row of small labels.
class Pills extends MockPart {
  const Pills(this.labels, {this.first = true});
  final List<Msg> labels;

  /// The first is chosen.
  final bool first;
}

/// A heading inside the screen.
class Heading extends MockPart {
  const Heading(this.text);
  final Msg text;
}

/// Placeholder text: [n] grey bars.
class Bars extends MockPart {
  const Bars(this.n);
  final int n;
}

/// A grid of tiles with a label each (a shelf).
class Tiles extends MockPart {
  const Tiles(this.labels);
  final List<Msg> labels;
}

/// One screen: the app, the screen's name, its parts and its button.
class Mock {
  const Mock(this.product, this.screen, this.parts, {this.button});
  final Product product;
  final Msg screen;
  final List<MockPart> parts;
  final Msg? button;

  /// Every word drawn, for the tests (each must fit its line).
  Iterable<Msg> get words sync* {
    yield screen;
    if (button != null) yield button!;
    for (final p in parts) {
      switch (p) {
        case Bubble(:final text):
          yield text;
        case Row(:final title, :final sub, :final chip):
          yield title;
          if (sub != null) yield sub;
          if (chip != null) yield chip;
        case Pills(:final labels):
          yield* labels;
        case Heading(:final text):
          yield text;
        case Bars():
          break;
        case Tiles(:final labels):
          yield* labels;
      }
    }
  }
}

const _w = 240.0;
const _pad = 16.0;
const _inner = _w - 2 * _pad;

String _t(String cls, double x, double y, String s, {String anchor = 'start'}) =>
    '<text class="$cls" x="${x.toStringAsFixed(0)}" y="${y.toStringAsFixed(0)}"'
    '${anchor == 'start' ? '' : ' text-anchor="$anchor"'}>${esc(s)}</text>';

String _r(String cls, double x, double y, double w, double h, double rx) =>
    '<rect class="$cls" x="${x.toStringAsFixed(0)}" y="${y.toStringAsFixed(0)}" '
    'width="${w.toStringAsFixed(0)}" height="${h.toStringAsFixed(0)}" rx="${rx.toStringAsFixed(0)}"/>';

/// The drawing, as inline SVG with its own description.
/// Each line must fit where it's drawn: a rough width per character for the
/// two sizes, erring wide, so the build fails rather than a word spilling out.
final _misfits = <String>[];

void _fits(String s, double room, {bool bold = false}) {
  final need = s.length * (bold ? 7.0 : 6.3);
  if (need > room) {
    _misfits.add('"$s" needs ${need.round()} px, has ${room.round()}');
  }
}

String mockSvg(Lang l, Mock m) => productPreview(l, m.product);

/// Two apps' drawings side by side, the second set lower, under one
/// caption: the opening of the home page and the two sides (the 2026-11-30
/// audit: a picture of the apps where the page had none). Decorative beside
/// the words, so it is hidden on phones, where it would push them down.
String mockPair(Lang l, Mock a, Mock b) =>
    '<figure class="mock-pair">${_svg(l, a)}${_svg(l, b)}'
    '<figcaption class="fine">${esc(const Msg('Simplified drawings, not screenshots.', 'Des dessins simplifiés, pas des captures d’écran.').of(l))}</figcaption></figure>'; // [FR self-authored]

String _svg(Lang l, Mock m) {
  _misfits.clear();
  final out = StringBuffer();
  var y = 30.0;
  // The frame and the screen.
  // The app's bar: its mark and the screen's name.
  out
    ..write(
      '<image href="{asset:${m.product.mark}}" x="$_pad" y="${y - 2}" width="22" height="22"/>',
    )
    ..write(_t('t', _pad + 30, y + 14, m.screen.of(l)));
  _fits(m.screen.of(l), _inner - 30, bold: true);
  y += 40;
  for (final p in m.parts) {
    switch (p) {
      case Heading(:final text):
        _fits(text.of(l), _inner, bold: true);
        out.write(_t('t', _pad, y + 12, text.of(l)));
        y += 24;
      case Bars(:final n):
        for (var i = 0; i < n; i++) {
          out.write(_r('b', _pad, y, i == n - 1 ? _inner * .6 : _inner, 7, 3.5));
          y += 14;
        }
        y += 6;
      case Bubble(:final text, :final mine, :final lines):
        final h = 30.0 + lines * 13;
        final bw = mine ? _inner * .9 : _inner;
        _fits(text.of(l), bw - 24, bold: mine);
        final x = mine ? _w - _pad - bw : _pad;
        out
          ..write(_r(mine ? 'a' : 's', x, y, bw, h, 12))
          ..write(_t(mine ? 'w' : 'u', x + 12, y + 19, text.of(l)));
        for (var i = 0; i < lines; i++) {
          out.write(_r('b', x + 12, y + 30 + i * 13, (bw - 24) * (i == lines - 1 ? .55 : 1), 6, 3));
        }
        y += h + 10;
      case Row(:final title, :final sub, :final chip, :final check):
        final h = sub == null ? 38.0 : 52.0;
        out.write(_r('s', _pad, y, _inner, h, 10));
        var tx = _pad + 12;
        if (check) {
          out.write(_r('a', tx, y + h / 2 - 7, 14, 14, 4));
          tx += 22;
        }
        final cw = chip == null ? 0.0 : chip.of(l).length * 6.0 + 16;
        _fits(title.of(l), _w - _pad - 12 - tx - (chip == null ? 0 : cw + 10), bold: true);
        if (sub != null) _fits(sub.of(l), _w - _pad - 12 - tx);
        out.write(_t('t', tx, y + (sub == null ? 24 : 21), title.of(l)));
        if (sub != null) out.write(_t('u', tx, y + 38, sub.of(l)));
        if (chip != null) {
          out
            ..write(_r('c', _w - _pad - 10 - cw, y + 9, cw, 20, 10))
            ..write(_t('v', _w - _pad - 10 - cw / 2, y + 23, chip.of(l), anchor: 'middle'));
        }
        y += h + 8;
      case Pills(:final labels, :final first):
        var x = _pad;
        for (var i = 0; i < labels.length; i++) {
          final s = labels[i].of(l);
          final pw = s.length * 6.2 + 14;
          final on = first && i == 0;
          out
            ..write(_r(on ? 'a' : 's', x, y, pw, 24, 12))
            ..write(_t(on ? 'w' : 'u', x + pw / 2, y + 16, s, anchor: 'middle'));
          x += pw + 6;
        }
        if (x - 6 > _w - _pad) {
          throw StateError('mocks.dart: pills overflow: ${labels.map((m) => m.of(l))}');
        }
        y += 34;
      case Tiles(:final labels):
        const cols = 3;
        const gap = 8.0;
        const tw = (_inner - gap * (cols - 1)) / cols;
        for (var i = 0; i < labels.length; i++) {
          final x = _pad + (i % cols) * (tw + gap);
          final ty = y + (i ~/ cols) * (tw + 26);
          out
            ..write(_r('s', x, ty, tw, tw, 8))
            ..write(_r(i.isEven ? 'a' : 'b', x + tw / 2 - 12, ty + tw / 2 - 14, 24, 28, 3))
            ..write(_t('u', x + tw / 2, ty + tw + 16, labels[i].of(l), anchor: 'middle'));
        }
        y += ((labels.length + cols - 1) ~/ cols) * (tw + 26) + 4;
    }
  }
  // As tall as its content: the button, then the frame's foot.
  final h = y + (m.button == null ? 16 : 70);
  if (m.button != null) {
    _fits(m.button!.of(l), _inner - 24, bold: true);
    out
      ..write(_r('a', _pad, y + 8, _inner, 38, 19))
      ..write(_t('w', _w / 2, y + 32, m.button!.of(l), anchor: 'middle'));
  }
  if (_misfits.isNotEmpty) {
    throw StateError('mocks.dart: ${_misfits.join('; ')}');
  }
  final label = Msg(
    'A simplified drawing of ${m.product.name.en}: ${m.screen.en}',
    'Un dessin simplifié de ${m.product.name.fr} : ${m.screen.fr}',
  ).of(l); // [FR self-authored]
  return '<svg class="mock" viewBox="0 0 ${_w.toInt()} ${h.toInt()}" '
      'role="img" aria-label="${esc(label)}">${_r('f', 0, 0, _w, h, 30)}${_r('k', 8, 8, _w - 16, h - 16, 24)}$out</svg>';
}

// ------------------------------------------------------------ the screens --

const hrMock = Mock(hr, Msg('Ellis', 'Ellis'), [
  Bubble(Msg('Notice after 3 years?', 'Préavis après 3 ans ?'), mine: true),
  Bubble(Msg('ESA 2000, s. 57', 'LNE 2000, art. 57'), lines: 4),
  Row(
    Msg('Termination letter', 'Lettre de cessation'),
    sub: Msg('Ready for your review', 'Prête pour votre révision'),
  ),
  Row(Msg('Policy review due', 'Politique à revoir'), chip: Msg('Task', 'Tâche')),
], button: Msg('Draft the letter', 'Rédiger la lettre'));

const careersMock = Mock(careers, Msg('Open roles', 'Postes ouverts'), [
  Pills([Msg('All', 'Tous'), Msg('Ottawa', 'Ottawa'), Msg('Remote', 'À distance')]),
  Row(
    Msg('Office administrator', 'Adjoint administratif'),
    sub: Msg('Ottawa · Full time', 'Ottawa · Temps plein'),
  ),
  Row(
    Msg('Payroll clerk', 'Commis à la paie'),
    sub: Msg('Gatineau · Part time', 'Gatineau · Temps partiel'),
  ),
  Row(
    Msg('Bilingual receptionist', 'Réceptionniste bilingue'),
    sub: Msg('Remote · Contract', 'À distance · Contrat'),
  ),
], button: Msg('Apply', 'Postuler'));

const investMock = Mock(invest, Msg('Check-ups', 'Bilans'), [
  Heading(Msg('Why you own each one', 'Pourquoi vous les détenez')),
  Row(
    Msg('Index fund', 'Fonds indiciel'),
    sub: Msg('Long-term growth', 'Croissance à long terme'),
    chip: Msg('Holds', 'Tient'),
  ),
  Row(
    Msg('Bank shares', 'Actions bancaires'),
    sub: Msg('Steady dividends', 'Dividendes stables'),
    chip: Msg('Check', 'À voir'),
  ),
  Bubble(Msg('Tally: one question for you', 'Tally : une question'), lines: 2),
], button: Msg('Answer the check-up', 'Répondre au bilan'));

const wellnessMock = Mock(wellness, Msg('Today', 'Aujourd’hui'), [
  Heading(Msg('How are you today?', 'Comment allez-vous ?')),
  Pills([Msg('Calm', 'Calme'), Msg('Okay', 'Ça va'), Msg('Tired', 'Fatigué')], first: false),
  Row(Msg('A short walk', 'Une courte marche'), check: true),
  Row(Msg('Water with lunch', 'De l’eau au dîner'), check: true),
  Bubble(Msg('Mira: want to write it down?', 'Mira : l’écrire ?'), lines: 1),
], button: Msg('Open your journal', 'Ouvrir votre journal'));

const economieMock = Mock(economie, Msg('Today', 'Aujourd’hui'), [
  Row(
    Msg('Daily budget', 'Budget quotidien'),
    sub: Msg('One next action', 'Une prochaine action'),
    chip: Msg('Quiet', 'Calme'),
  ),
  Row(Msg('Groceries', 'Épicerie'), sub: Msg('Recorded', 'Consigné')),
  Row(Msg('Winter savings', 'Épargne d’hiver'), sub: Msg('Goal active', 'Objectif actif')),
], button: Msg('Plan ahead', 'Planifier'));

const intelligenceMock = Mock(intelligence, Msg('Assistant', 'Assistant'), [
  Bubble(Msg('What does this photo show?', 'Que montre cette photo ?'), mine: true),
  Bubble(
    Msg('A shelf with three labelled boxes.', 'Une tablette aux boîtes étiquetées.'),
    lines: 1,
  ),
  Row(Msg('Call the clinic', 'Appeler la clinique'), sub: Msg('Tomorrow at 9:00', 'Demain à 9 h')),
], button: Msg('Ask Intelligence', 'Demander à Intelligence'));

const libraryMock = Mock(library, Msg('Your shelf', 'Votre rayon'), [
  Pills([Msg('All', 'Tout'), Msg('Books', 'Livres'), Msg('Video', 'Vidéo')]),
  Tiles([
    Msg('Book', 'Livre'),
    Msg('PDF', 'PDF'),
    Msg('Photo', 'Photo'),
    Msg('Film', 'Film'),
    Msg('Music', 'Musique'),
    Msg('Notes', 'Notes'),
  ]),
], button: Msg('Add a file', 'Ajouter un fichier'));

const pressMock = Mock(press, Msg('Plan', 'Plan'), [
  Heading(Msg('Spring launch', 'Lancement du printemps')),
  Row(
    Msg('News release', 'Communiqué'),
    sub: Msg('English and French', 'Français et anglais'),
    chip: Msg('Draft', 'Ébauche'),
  ),
  Row(Msg('Media list', 'Liste médias'), sub: Msg('12 contacts', '12 contacts')),
  Row(Msg('Coverage', 'Retombées'), sub: Msg('3 mentions logged', '3 mentions consignées')),
], button: Msg('Ask Paige to draft', 'Demander à Paige'));

const opsMock = Mock(ops, Msg('Work', 'Travail'), [
  Pills([Msg('Work', 'Travail'), Msg('Records', 'Dossiers'), Msg('People', 'Contacts')]),
  Row(
    Msg('Renew insurance', 'Renouveler l’assurance'),
    sub: Msg('Due in 2 weeks', 'Dans 2 semaines'),
    check: true,
  ),
  Row(
    Msg('Board minutes', 'Procès-verbal'),
    sub: Msg('Kept under Governance', 'Classé : gouvernance'),
    check: true,
  ),
  Row(Msg('Annual return', 'Rapport annuel'), chip: Msg('Remind', 'Rappel')),
], button: Msg('Add to the record', 'Ajouter au dossier'));

const sentinelMock = Mock(sentinel, Msg('Estate', 'Actifs'), [
  Heading(Msg('What you own', 'Ce que vous possédez')),
  Row(
    Msg('Website', 'Site Web'),
    sub: Msg('Checked today', 'Vérifié aujourd’hui'),
    chip: Msg('Clear', 'RAS'),
  ),
  Row(
    Msg('Mail server', 'Messagerie'),
    sub: Msg('Checked today', 'Vérifié aujourd’hui'),
    chip: Msg('1 finding', '1 constat'),
  ),
  Row(Msg('Office laptops', 'Portables'), sub: Msg('Next check Monday', 'Prochaine : lundi')),
], button: Msg('Review the finding', 'Voir le constat'));

/// Every drawing, by product id.
const mocks = {
  'hr': hrMock,
  'careers': careersMock,
  'invest': investMock,
  'wellness': wellnessMock,
  'library': libraryMock,
  'press': pressMock,
  'ops': opsMock,
  'sentinel': sentinelMock,
};
