package ca.dutiva.dutiva_wellness

// local_auth (the app lock) needs a FragmentActivity: WellnessActivity is
// one, drawing the engine it shares with Mira's bubble (WellnessEngine).
class MainActivity : WellnessActivity() {
    override val surface = "app"
}
