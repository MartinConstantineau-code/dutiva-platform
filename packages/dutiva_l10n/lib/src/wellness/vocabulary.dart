// Ported from the Wellness repo (commit 995b633),
// supabase/functions/_shared/guide.ts: BANNED_TERMS, the copy rule FI8.
// The patterns are the web's, verbatim, in both languages.

part of '../../wellness.dart';

/// Words a Wellness string never uses, in either language: clinical framing
/// ("treatment", "symptoms", "relapse"), surveillance ("monitor",
/// "detect", "alerts") and scorekeeping ("streaks", "missed", "behind").
///
/// The web applies the rule to the field guide's strings. The native port
/// applies it to every Wellness string except the two standing notices,
/// which name what the product is not ("not ... treatment", "not a
/// therapist").
final List<RegExp> wellnessBannedTerms = [
  for (final p in const [
    r'\bcare plan\b',
    r'\bsafety plan\b',
    r'\bcrisis plan\b',
    r'\brecovery plan\b',
    r'\bwellness plan\b',
    r'\btreatment\b',
    r'\bsymptoms?\b',
    r'\brelapse\b',
    r'\bwarning signs?\b',
    r'\btriggers?\b',
    r'\bdetect\w*',
    r'\bmonitor\w*',
    r'\balerts?\b',
    r'\btrack your progress\b',
    r'\bstreaks?\b',
    r'\bmissed\b',
    r'\bbehind\b',
    r'\boverdue\b',
    r'\bcomplete your guide\b',
    r'\bplan de (?:soins|sécurité|crise|rétablissement)\b',
    r'\btraitement\b',
    r'\bsymptôme',
    r'\brechute\b',
    r'\bsignes? avant-coureurs?\b',
    r'\bdéclencheur',
    r'\bdétect',
    r'\bsurveill',
    r'\balerte',
    r'\bsuivre vos progrès\b',
    r'\bséries?\b',
    r'\bmanqué',
    r'\ben retard\b',
    r'\bcomplétez votre guide\b',
  ])
    RegExp(p, caseSensitive: false),
];

/// The first banned pattern in [text], or null.
RegExp? wellnessBannedIn(String text) {
  for (final re in wellnessBannedTerms) {
    if (re.hasMatch(text)) return re;
  }
  return null;
}
