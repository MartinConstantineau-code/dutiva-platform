package ca.dutiva.dutiva_wellness

/**
 * Mira's bubble window: the same Dart app, which draws only her
 * conversation here (it is told "bubble"). Behind the same app lock, with
 * the same vault, as the app's window.
 */
class MiraBubbleActivity : WellnessActivity() {
    override val surface = "bubble"
}
