import Foundation

/// Run with the optimized search implementation, outside the UI and the Swift test runner.
@main
struct SearchBenchmark {
    static func main() {
        let apps = AppIndex.scan()
        let recent = Array(apps.prefix(12).map { $0.url.path })
        let queries = ["s", "sa", "saf", "safa", "safar", "safari", "ca", "calc", "mail", "vsc",
                       "kldr", "ä", "ü", "xml", "qzx", "e", "1", "system", "term", "ap", "systemeinstellungen"]
        print("\(apps.count) Apps, \(recent.count) zuletzt verwendete Apps simuliert")
        let clock = ContinuousClock()
        for terms in [[""], queries] {
            var samples = [Double]()
            var hits = 0
            for _ in 0..<max(200, 3000 / terms.count) {
                for query in terms {
                    let start = clock.now
                    let result = AppIndex.search(query, in: apps, recent: recent)
                    let elapsed = (clock.now - start).components
                    samples.append(Double(elapsed.seconds) * 1e6 + Double(elapsed.attoseconds) / 1e12)
                    hits += result.count
                }
            }
            samples.sort()
            let label = terms.count == 1 ? "Leere Suche" : "Texteingabe"
            let median = samples[samples.count / 2]
            let p95 = samples[samples.count * 95 / 100]
            print("\(label) · \(samples.count) Aufrufe · \(hits) Treffer · Median \(median) µs · p95 \(p95) µs")
        }
    }
}
