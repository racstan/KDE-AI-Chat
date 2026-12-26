.pragma library
// How many tokens a direct reply may have (max_tokens), used by DirectRequest.qml
// and QuickActions.qml. kdeaichat/schedule_context.py max_tokens follows the same rules.
//
// lengthChoice - the chat's Response length: 0 Default, 1 Short ... 4 Comprehensive
// configured   - "Longest reply" in Settings › Chat; 0 = Automatic
// place        - Privacy.placeOf(baseUrl): "here", "network" or "cloud"

var NONE = -1;  // no max_tokens in the request: the server decides
var DEFAULT = 4096;
var BY_LENGTH = [0, 512, 1024, 4096, 8192];

function limitFor(lengthChoice, configured, apiType, place) {
    var byLength = BY_LENGTH[Number(lengthChoice) || 0] || 0;
    if (byLength > 0)
        return byLength;
    if (Number(configured) > 0)
        return Math.floor(Number(configured));
    // Your own server costs nothing per token, so nothing cuts it short (#21). Anthropic's API needs a number.
    return apiType !== "anthropic" && (place === "here" || place === "network") ? NONE : DEFAULT;
}
