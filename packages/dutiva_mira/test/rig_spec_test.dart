// The port spec's own check values (rig.md, Appendix A and A.2): two
// independent hand transcriptions of avatar/rig.js, written before the
// prototype was ever run. The port, the recorded goldens and these agree.

import 'package:dutiva_mira/dutiva_mira.dart' show MiraGesture;
import 'package:dutiva_mira/src/rig/rig.dart';
import 'package:dutiva_mira/src/rig/tables.dart';
import 'package:flutter_test/flutter_test.dart';

MiraRig _rig() => MiraRig(t: 0, svg: true);

const _still = (wag: 0.0, idle: 0.0, breath: 0.0, sxB: 1.0, syB: 1.0, by: 0.0);

void main() {
  test('mouth(0, 0, .3, 0, 0): neutral, silent', () {
    final a = (_rig()..debugMouth(0, 0, .3, 0, 0)).out.attrs;
    expect(
      a['mf.d'],
      'M-19.9 -1.3 C-11.2 0.2 -6.0 0.5 0.0 1.1 C6.0 0.5 11.2 0.2 19.9 -1.3 '
      'C11.2 0.2 6.0 1.1 0.0 1.1 C-6.0 1.1 -11.2 0.2 -19.9 -1.3 Z',
    );
    expect(a['ml.d'], 'M-20.5 -1.3 C-11.2 0.2 -6.0 0.5 0.0 1.1 C6.0 0.5 11.2 0.2 20.5 -1.3');
    expect(a['teeth.d'], 'M-16.7 -10.3 L16.7 -10.3 L16.7 0.1 Q0.0 2.5 -16.7 0.1 Z');
    expect([a['tongue.cy'], a['tongue.rx'], a['tongue.opacity']], ['0.54', '9.96', '0.00']);
    expect(
      a['lipu.d'],
      'M-20.9 -1.3 C-12.7 -5.4 -9.5 -5.0 -5.2 -4.8 Q-2.2 -4.7 0.0 -3.0 Q2.2 -4.7 5.2 -4.8 '
      'C9.5 -5.0 12.7 -5.4 20.9 -1.3 C11.2 0.2 6.0 0.5 0.0 1.1 C-6.0 0.5 -11.2 0.2 -20.9 -1.3 Z',
    );
    expect(
      a['lipl.d'],
      'M-19.3 -0.9 C-11.2 0.2 -6.0 1.1 0.0 1.1 C6.0 1.1 11.2 0.2 19.3 -0.9 '
      'C14.7 7.7 7.2 9.3 0.0 9.3 C-7.2 9.3 -14.7 7.7 -19.3 -0.9 Z',
    );
    expect(a['lph.d'], 'M-3.5 4.7 C-1.0 3.2 5.0 3.2 8.0 4.7 C5.0 6.0 -1.0 6.0 -3.5 4.7 Z');
    expect(a['mcr.d'], 'M-21.3 -1.9 l-.5 1.2 M21.3 -1.9 l.5 1.2');
    expect(a['mch.cy'], '13.93');
    expect(a['nlR.d'], 'M317.5 333 C321.5 339 324 345 325.9 349.7');
    expect(a['nlR.opacity'], '0.00');
    expect(a['nlL.d'], 'M285 334 C281.5 339 279.5 345 274.6 349.7');
  });

  test('mouth on viseme aa (exact voice), FF (tuck) and a full smile', () {
    final aa = (_rig()..debugMouth(.78, .2, .3 * (1 - .4 * .78), 0, 0)).out.attrs;
    expect(
      aa['mf.d'],
      'M-20.4 -0.9 C-11.4 -0.9 -6.0 -1.5 0.0 -0.9 C6.0 -1.5 11.4 -0.9 20.4 -0.9 '
      'C11.4 8.3 6.0 14.4 0.0 14.4 C-6.0 14.4 -11.4 8.3 -20.4 -0.9 Z',
    );
    expect(aa['teeth.d'], 'M-17.1 -9.9 L17.1 -9.9 L17.1 3.5 Q0.0 5.9 -17.1 3.5 Z');
    expect([aa['tongue.cy'], aa['tongue.rx'], aa['tongue.opacity']], ['13.82', '10.19', '1.00']);
    expect(aa['mch.cy'], '27.33');
    expect(aa['mcr.d'], 'M-21.8 -1.5 l-.5 1.2 M21.8 -1.5 l.5 1.2');
    final ff = (_rig()..debugMouth(.15, .1, .3 * (1 - .4 * .15), 1, 0)).out.attrs;
    expect(
      ff['mf.d'],
      'M-20.2 -1.2 C-11.3 -0.0 -6.0 0.2 0.0 0.8 C6.0 0.2 11.3 -0.0 20.2 -1.2 '
      'C11.3 1.7 6.0 3.7 0.0 3.7 C-6.0 3.7 -11.3 1.7 -20.2 -1.2 Z',
      reason: 'JS prints a tiny negative as -0.0',
    );
    expect(ff['teeth.d'], 'M-17.0 -10.2 L17.0 -10.2 L17.0 3.3 Q0.0 5.7 -17.0 3.3 Z');
    final smile = (_rig()..debugMouth(0, 0, 1, 0, 0)).out.attrs;
    expect(smile['nlR.d'], 'M317.5 333 C321.5 339 324 345 328.0 346.8');
    expect([smile['nlR.opacity'], smile['nlL.opacity']], ['0.30', '0.26']);
  });

  test('eyes: her left eye open, her right at the closed instant of a blink', () {
    final r = (_rig()..debugEye(false, 1, 0, 0, 0)).out.attrs;
    expect(r['ewR.d'], 'M-15.5 1.7 C-10.0 -9.1 5.4 -13.6 16.5 -1.5 C8.5 6.7 -7.5 8.3 -15.5 1.7 Z');
    expect(
      r['eshR.d'],
      'M-15.5 1.7 C-10.0 -9.1 5.4 -13.6 16.5 -1.5 C5.4 -9.8 -10.0 -5.3 -15.5 1.7 Z',
    );
    expect(
      r['elR.d'],
      'M-16.5 2.0 C-10.0 -10.2 5.4 -15.9 19.3 -3.5 L17.1 -0.6 C5.4 -13.1 -10.0 -8.6 -16.5 2.0 Z',
    );
    expect(r['elaR.d'], 'M5.0 -9.4 l2.0 -2.1 M9.8 -7.7 l2.6 -2.4 M13.8 -5.1 l2.3 -1.9 ');
    expect(r['ecrR.d'], 'M-12.0 -8.5 C-5.4 -14.3 5.4 -18.6 16.5 -9.2');
    expect(r['ecrR.opacity'], '0.90');
    expect(r['ebR.d'], 'M16.7 -0.9 C8.5 7.5 -7.5 9.2 -12.5 2.6');
    expect([r['etdR.cx'], r['etdR.cy']], ['-13.50', '2']);
    expect(r['irR.transform'], 'translate(0.00 -1.70)');
    final l = (_rig()..debugEye(true, 0, 0, 0, 0)).out.attrs;
    expect(l['ewL.d'], 'M15.5 1.7 C10.0 5.1 -5.4 2.3 -16.5 -1.5 C-8.5 3.1 7.5 4.9 15.5 1.7 Z');
    expect(l['ecrL.opacity'], '0.00');
    expect(l['irL.transform'], 'translate(0.00 0.70)');
    expect(l['elaL.d'], 'M-5.0 0.7 l-1.0 -1.0 M-9.8 -0.5 l-1.3 -1.2 M-13.8 -1.6 l-1.1 -1.0 ');
  });

  test('the jaw at rest and at viseme aa (a drop of 2.7)', () {
    final rig = _rig()..debugJaw(0);
    expect(
      rig.out.attrs['faceFill.d'],
      'M237.0 264.0C236.0 224.0 264.0 196.0 300.0 196.0C338.0 196.0 371.0 224.0 370.0 266.0'
      'C370.0 290.0 367.0 308.0 359.0 326.0C351.0 346.0 338.0 366.0 321.0 380.0'
      'C313.0 386.5 305.0 392.0 297.0 392.5C289.5 392.5 282.0 388.0 275.0 382.0'
      'C260.0 369.0 251.0 349.0 245.0 327.0C239.0 312.0 237.0 288.0 237.0 264.0Z',
    );
    rig.debugJaw(.78);
    expect(
      rig.out.attrs['faceFill.d'],
      'M237.0 264.0C236.0 224.0 264.0 196.0 300.0 196.0C338.0 196.0 371.0 224.0 370.0 266.0'
      'C370.0 290.0 367.0 308.0 359.0 326.0C351.0 346.6 338.0 367.8 321.0 382.4'
      'C313.0 389.1 305.0 394.7 297.0 395.2C289.5 395.2 282.0 390.7 275.0 384.5'
      'C260.0 370.9 251.0 349.7 245.0 327.0C239.0 312.0 237.0 288.0 237.0 264.0Z',
    );
  });

  test('arms and hands at rest (still: no sway, no breath)', () {
    final rig = _rig()
      ..debugArm(true, restArms.l, _still)
      ..debugArm(false, restArms.r, _still);
    final a = rig.out.attrs;
    expect(
      a['aUL.d'],
      'M217.2 387.4 Q209.3 438.8 205.7 490.8 A16 16 0 0 0 237.4 495.2 Q248.3 444.2 254.8 392.6 '
      'L253.8 392.5 A18 18 0 0 0 218.2 387.5 Z',
    );
    expect(
      a['aUlL.d'],
      'M217.2 387.4 Q209.3 438.8 205.7 490.8 A16 16 0 0 0 237.4 495.2 Q246.7 451.5 252.9 407.4',
    );
    expect(
      a['aFL.d'],
      'M208.7 502.5 Q234.2 537.1 263.0 569.3 L282.3 555.0 Q260.0 518.0 234.4 483.5 Z',
    );
    expect(
      a['aFlL.d'],
      'M208.7 502.5 Q234.2 537.1 263.0 569.3 M282.3 555.0 Q261.7 520.8 238.3 488.7',
    );
    expect(a['aCL.d'], 'M253.5 560.2 L262.6 571.5 L284.6 555.2 L276.4 543.2 Z');
    expect(a['handL.transform'], 'translate(272.7 562.1) rotate(-75.0) scale(1.000 1)');
    expect([a['aUdL.d'], a['aUdL.opacity']], ['M220.2 401.9 L210.4 489.4', '0.07']);
    expect([a['aFoL.d'], a['aFoL.opacity']], ['M236.8 489.1 Q233.0 487.5 229.8 490.9', '0.49']);
    expect(
      a['aUR.d'],
      'M347.2 392.0 Q354.7 443.4 366.5 494.2 A16 16 0 0 0 398.1 489.2 Q393.6 437.3 384.8 386.0 '
      'L383.8 386.2 A18 18 0 0 0 348.2 391.8 Z',
    );
    expect(
      a['aFR.d'],
      'M369.9 481.6 Q342.7 514.9 318.5 550.7 L337.1 565.9 Q367.4 535.1 394.7 501.9 Z',
    );
    expect(a['handR.transform'], 'translate(327.8 558.3) rotate(75.0) scale(-1.000 1)');
    expect([a['aUdR.d'], a['aUdR.opacity']], ['M354.4 405.0 L370.6 491.5', '0.17']);
    expect([a['aFoR.d'], a['aFoR.opacity']], ['M366.8 487.5 Q369.6 490.9 374.3 489.6', '0.57']);
    // The resting hand: back of the hand, key 0.10,0.36,1.
    expect(
      a['hlF1L.d'],
      'M6.5 31.1 C6.5 32.2 6.3 35.4 6.3 37.5 C6.4 39.7 6.6 41.8 6.6 44.0 C6.6 46.2 6.4 49.5 6.2 50.7 '
      'C6.1 52.0 5.9 51.4 5.9 51.5 C5.8 53.0 4.5 54.2 3.0 54.1 C1.5 54.0 0.4 52.8 0.4 51.3 '
      'C0.4 51.1 0.2 51.8 0.1 50.5 C0.1 49.3 -0.0 46.1 -0.0 44.0 C-0.0 41.8 0.1 39.7 0.1 37.6 '
      'C0.0 35.5 -0.2 32.3 -0.3 31.3',
    );
    expect(a['hoF1L.d'], '${a['hlF1L.d']} Z');
    expect(a['hlUL.d'], '', reason: 'the thumb is under the palm');
    expect(
      a['hnlL.d'],
      'M11.6 47.7 L11.5 49.0 Q9.5 49.6 7.8 48.5 L8.0 47.3 Q9.9 46.3 11.6 47.7 Z '
      'M5.1 51.2 L5.0 52.6 Q3.0 53.5 1.2 52.4 L1.3 51.0 Q3.2 49.9 5.1 51.2 Z '
      'M-1.3 48.7 L-1.1 50.0 Q-2.8 51.2 -4.7 50.6 L-4.9 49.2 Q-3.3 47.8 -1.3 48.7 Z '
      'M-8.4 42.2 L-8.3 43.2 Q-9.8 44.1 -11.5 43.6 L-11.6 42.5 Q-10.1 41.2 -8.4 42.2 Z '
      'M21.2 29.9 L21.3 33.3 Q19.2 35.6 16.8 33.5 L16.6 30.2 Q18.8 28.9 21.2 29.9 Z ',
    );
  });

  test('an open palm (openR): nails gone, the thumb over the palm', () {
    final a = (_rig()..debugArm(false, miraGestures[MiraGesture.openR]!.r!, _still)).out.attrs;
    expect(a['hnlR.d'], '');
    expect(
      a['hlUR.d'],
      'M14.4 4.1 C15.1 4.8 16.9 7.0 18.3 8.4 C19.7 9.7 21.0 10.2 22.9 12.4 C24.7 14.7 27.8 19.2 29.2 21.7 '
      'C30.6 24.2 31.0 26.5 31.4 27.4 C32.2 29.1 31.6 31.0 29.9 31.8 C28.3 32.6 26.4 32.0 25.6 30.4 '
      'C25.1 29.6 24.1 27.8 22.6 25.8 C21.0 23.8 18.0 20.2 16.3 18.3 C14.6 16.4 13.9 15.8 12.5 14.5 '
      'C11.1 13.3 8.7 11.5 8.0 10.9',
    );
    expect(a['hlTR.d'], '');
  });

  test('legs settled: crossed, standing (the arc radius in full)', () {
    final rig = _rig();
    final crossed = legPoses['crossed']!, standing = legPoses['standing']!;
    rig.debugLeg(true, crossed.l, 0, reduce: true);
    rig.debugLeg(false, crossed.r, 0, reduce: true);
    var a = rig.out.attrs;
    expect(
      a['gThL.d'],
      'M238.3 619.6C241.3 640.4 248.2 660.5 253.1 681.0C256.0 696.0 268.8 703.7 283.8 700.8'
      'C298.8 697.9 307.8 686.0 304.9 671.0C301.8 650.1 300.3 629.0 295.7 608.4'
      'A29.282552299351366 29.282552299351366 0 0 0 238.3 619.6Z',
    );
    expect(
      a['gSnL.d'],
      'M257.5 677.3C261.0 722.5 266.9 767.7 271.5 812.9Q287.2 815.5 302.5 811.1'
      'C301.8 765.6 302.3 720.1 300.5 674.7Z',
    );
    expect(
      a['gShL.d'],
      'M288.2 810.5 C277.2 809.9 270.8 817.8 270.3 827.8 C269.7 838.8 274.2 843.7 286.4 844.4 '
      'C298.6 845.0 303.6 840.5 304.2 829.6 C304.7 819.6 299.2 811.1 288.2 810.5 Z',
    );
    expect(
      [a['fSL.cx'], a['fSL.cy'], a['fSL.rx'], a['fSL.opacity']],
      ['286.9', '848.0', '23.0', '0.28'],
    );
    expect(
      a['gThR.d'],
      'M316.7 588.8C293.0 604.1 271.0 622.0 248.2 638.7C235.8 646.7 233.5 660.9 241.5 673.3'
      'C249.5 685.7 263.4 689.4 275.8 681.3C300.3 667.3 325.9 654.9 349.3 639.2'
      'A30.05779714583991 30.05779714583991 0 0 0 316.7 588.8Z',
    );
    expect(
      a['gShR.d'],
      'M238.4 757.9 C231.6 751.4 220.2 758.4 209.2 769.8 C196.4 783.1 188.9 800.4 193.3 804.6 '
      'C197.6 808.8 214.7 800.8 227.5 787.5 C238.5 776.1 245.2 764.5 238.4 757.9 Z',
    );
    expect([a['fSR.cx'], a['fSR.rx'], a['fSR.opacity']], ['209.4', '17.3', '0.13']);
    rig.debugLeg(true, standing.l, 0, reduce: true);
    a = rig.out.attrs;
    expect(
      a['gThL.d'],
      'M234.0 614.2C236.0 669.6 242.4 724.9 246.0 780.2C246.0 784.6 263.7 801.2 268.1 801.1'
      'C272.5 801.1 290.0 784.2 290.0 779.8C292.5 724.4 300.7 669.1 300.0 613.8'
      'A33 33 0 0 0 234.0 614.2Z',
    );
    expect(
      a['gSnL.d'],
      'M246.0 780.2C248.0 828.5 251.7 876.9 254.5 925.2Q270.0 928.5 285.5 924.8'
      'C287.0 876.5 289.0 828.1 290.0 779.8Z',
    );
    expect(
      [a['fSL.cx'], a['fSL.cy'], a['fSL.rx'], a['fSL.opacity']],
      ['268.2', '959.1', '23.0', '0.28'],
    );
  });
}
