// El selector de fotos del sistema, para el logo de una organización (A-05). Va en otro proceso:
// la app solo recibe la foto que se elige, así que no pide permiso para ver el carrete.

import PhotosUI
import UIKit

@MainActor
final class ImagePicker: NSObject {
    /// Lado mayor del PNG, en px. De sobra para el gráfico: la app lo reduce otra vez al preparar
    /// el logo.
    private static let maxSide: CGFloat = 1024

    private let onResult: (Data?) -> Void

    /// El selector no retiene a quien le escucha: se retiene solo hasta contestar, una vez.
    private var pending: ImagePicker?

    private init(onResult: @escaping (Data?) -> Void) {
        self.onResult = onResult
        super.init()
        pending = self
    }

    /// La foto elegida, en PNG; nil si se cancela o no se puede leer.
    static func present() async -> Data? {
        guard let top = QrScanner.topViewController() else { return nil }
        return await withCheckedContinuation { continuation in
            var options = PHPickerConfiguration()
            options.filter = .images
            let sheet = PHPickerViewController(configuration: options)
            let picker = ImagePicker { continuation.resume(returning: $0) }
            sheet.delegate = picker
            sheet.presentationController?.delegate = picker
            top.present(sheet, animated: true)
        }
    }

    private func finish(_ data: Data?) {
        guard pending != nil else { return }
        pending = nil
        onResult(data)
    }

    /// Derecha, en sRGB y con su transparencia.
    private static func png(_ image: UIImage) -> Data {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let k = min(1, maxSide / max(pixels.width, pixels.height, 1))
        let size = CGSize(width: max(1, (pixels.width * k).rounded()), height: max(1, (pixels.height * k).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

extension ImagePicker: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let chosen = results.first?.itemProvider, chosen.canLoadObject(ofClass: UIImage.self) else {
            return finish(nil)
        }
        chosen.loadObject(ofClass: UIImage.self) { image, _ in
            let image = image as? UIImage
            Task { @MainActor in self.finish(image.map(Self.png)) }
        }
    }
}

extension ImagePicker: UIAdaptivePresentationControllerDelegate {
    /// Bajar la hoja con el dedo también es cancelar.
    func presentationControllerDidDismiss(_: UIPresentationController) {
        finish(nil)
    }
}
