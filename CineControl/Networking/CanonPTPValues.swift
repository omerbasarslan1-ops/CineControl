import Foundation

/// Canon EOS APEX / PTP value decoder adapted from R8Control.
enum CanonPTPValues {

    static func isoName(_ v: UInt32) -> String {
        if v == 0 { return "Auto" }
        let stops = [100,125,160,200,250,320,400,500,640,800,1000,1250,1600,2000,2500,3200,4000,5000,6400,8000,10000,12800,16000,20000,25600,32000,40000,51200,64000,80000,102400]
        let approx = 100.0 * pow(2.0, (Double(v) - 72.0) / 8.0)
        return "\(nearest(approx, in: stops))"
    }

    static func shutterName(_ v: UInt32) -> String {
        let seconds = pow(2.0, (56.0 - Double(v)) / 8.0)
        if seconds >= 0.3 {
            return String(format: "%g\"", (seconds * 10.0).rounded() / 10.0)
        }
        let denoms = [4,5,6,8,10,13,15,20,25,30,40,50,60,80,100,125,160,200,250,320,400,500,640,800,1000,1250,1600,2000,2500,3200,4000,5000,6400,8000,10000,12800,16000]
        return "1/\(nearest(1.0 / seconds, in: denoms))"
    }

    static func apertureName(_ v: UInt32) -> String {
        let f = pow(2.0, (Double(v) - 8.0) / 16.0)
        let stops: [Double] = [1.2,1.4,1.6,1.8,2,2.2,2.5,2.8,3.2,3.5,4,4.5,5,5.6,6.3,7.1,8,9,10,11,13,14,16,18,20,22,25,29,32,36,40]
        let best = stops.min { abs(log($0 / f)) < abs(log($1 / f)) } ?? f
        return String(format: "f/%g", best)
    }

    static func wbName(_ v: UInt32) -> String {
        let names: [UInt32: String] = [
            0: "Auto", 1: "Daylight", 2: "Cloudy", 3: "Tungsten",
            4: "Fluorescent", 5: "Flash", 6: "Custom", 8: "Shade",
            9: "Kelvin", 23: "AWB White"
        ]
        return names[v] ?? "WB \(v)"
    }

    private static func nearest(_ x: Double, in list: [Int]) -> Int {
        guard x > 0 else { return list.first ?? 100 }
        return list.min { abs(log(Double($0) / x)) < abs(log(Double($1) / x)) } ?? Int(x)
    }
}
