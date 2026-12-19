.pragma library

// The one reduced-motion check (t11, audit U50): Plasma's "Animation speed: Instant"
// (System Settings › General Behavior) makes Kirigami's durations 0. Every animation
// of the widget asks this: the panel icon's animation and video, its badge pulse,
// the history slide, message buttons fading in and the read-aloud highlight.
// `units` is Kirigami.Units.
function reduced(units) {
    return !units || Number(units.longDuration) <= 1;
}
