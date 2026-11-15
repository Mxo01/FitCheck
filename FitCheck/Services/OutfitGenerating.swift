/// The one way a look is asked for.
///
/// The four transitions that hang off an answer — a complete look, an
/// incomplete one, the model being out of reach, and the request being
/// cancelled — are the heart of the app, and not one of them can be reached
/// where the live model exists: neither CI nor the Simulator carries
/// Apple Intelligence assets, and faking the model is forbidden because the
/// product promises to *say* it is unavailable rather than guess.
///
/// Behind this seam `AppState` is driven by a stub in the unit target, while
/// the real request stays in `OutfitGenerator` and its Apple-framework path.
protocol OutfitGenerating: Sendable {
    func generate(_ request: OutfitGenerator.Request) async -> GenerationOutcome
}

/// The build's answer: whatever Apple Intelligence returns, forwarded as it
/// comes, with no rule of its own added on top.
struct LiveOutfitGenerator: OutfitGenerating {
    func generate(_ request: OutfitGenerator.Request) async -> GenerationOutcome {
        await OutfitGenerator.generate(request)
    }
}
