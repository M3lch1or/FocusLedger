/// Public bridge to upstream's internal analogous-color implementation.
public enum FocusLedgerHarmony {
    public static func analogous(argb: Int) -> [Int] {
        TemperatureCache(Hct(argb)).analogous(count: 7, divisions: 18).map { $0.toInt() }
    }
}

extension FocusLedgerHarmony {
    public static func color(hue: Double, chroma: Double, tone: Double) -> Int {
        Hct.from(hue, chroma, tone).toInt()
    }
}
