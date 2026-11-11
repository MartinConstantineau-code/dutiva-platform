/// Dutiva Wellness's design tokens: colour, shape, type, spacing and motion
/// for every Wellness client, generated from `tokens/wellness.json`.
///
/// A separate library from Invest's ([DutivaTokens] in
/// `dutiva_design.dart`): the products have different palettes and colour
/// roles, and a Wellness app imports only its own. The Wellness theme
/// builder comes with `apps/wellness`.
library;

import 'package:flutter/material.dart';

import 'dutiva_design.dart' show DutivaTokens;

part 'src/wellness_tokens.g.dart';
