import UIKit
import CoreImage

/// Lightweight, thread-safe cinema Look / LUT preview processor (iOS 12.0+ compatible).
final class LookEngine {

    private let context = CIContext(options: nil)

    func apply(look: LookPreset, to image: UIImage) -> UIImage {
        guard look != .off, let cgImage = image.cgImage else { return image }
        let input = CIImage(cgImage: cgImage)
        var output: CIImage = input

        switch look {
        case .off:
            return image
        case .rec709:
            // Punchy Rec.709-style contrast & saturation lift for flat Log footage
            if let controls = CIFilter(name: "CIColorControls") {
                controls.setValue(output, forKey: kCIInputImageKey)
                controls.setValue(1.24, forKey: kCIInputContrastKey)
                controls.setValue(1.18, forKey: kCIInputSaturationKey)
                controls.setValue(-0.02, forKey: kCIInputBrightnessKey)
                if let res = controls.outputImage { output = res }
            }
        case .monochrome:
            if let mono = CIFilter(name: "CIPhotoEffectNoir") {
                mono.setValue(output, forKey: kCIInputImageKey)
                if let res = mono.outputImage { output = res }
            }
        case .tealOrange:
            if let controls = CIFilter(name: "CIColorControls") {
                controls.setValue(output, forKey: kCIInputImageKey)
                controls.setValue(1.18, forKey: kCIInputContrastKey)
                controls.setValue(1.12, forKey: kCIInputSaturationKey)
                if let res = controls.outputImage { output = res }
            }
            if let temp = CIFilter(name: "CITemperatureAndTint") {
                temp.setValue(output, forKey: kCIInputImageKey)
                temp.setValue(CIVector(x: 5600, y: 0), forKey: "inputNeutral")
                temp.setValue(CIVector(x: 6800, y: -12), forKey: "inputTargetNeutral")
                if let res = temp.outputImage { output = res }
            }
        case .warmFilm:
            if let temp = CIFilter(name: "CITemperatureAndTint") {
                temp.setValue(output, forKey: kCIInputImageKey)
                temp.setValue(CIVector(x: 6200, y: 0), forKey: "inputNeutral")
                temp.setValue(CIVector(x: 5100, y: 8), forKey: "inputTargetNeutral")
                if let res = temp.outputImage { output = res }
            }
            if let controls = CIFilter(name: "CIColorControls") {
                controls.setValue(output, forKey: kCIInputImageKey)
                controls.setValue(1.12, forKey: kCIInputContrastKey)
                controls.setValue(1.06, forKey: kCIInputSaturationKey)
                if let res = controls.outputImage { output = res }
            }
        }

        guard let outCG = context.createCGImage(output, from: input.extent) else { return image }
        return UIImage(cgImage: outCG, scale: image.scale, orientation: image.imageOrientation)
    }
}
