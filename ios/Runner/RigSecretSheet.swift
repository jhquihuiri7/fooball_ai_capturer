// La hoja del QR de alta del soporte (IOS-97): la pinta el nativo para que el secreto S no
// pase nunca por Dart. Enseña un secreto nuevo; se adopta solo al confirmar que el otro
// iPhone lo leyó. Cancelar, o dejarlo caducar, deja el soporte como estaba.

import CoreImage.CIFilterBuiltins
import RigCore
import UIKit

final class RigSecretSheetController: UIViewController {
    /// Lado del QR en puntos: se lee desde otro móvil a un brazo de distancia.
    private static let qrSide: CGFloat = 260
    /// Margen blanco alrededor, en puntos: sin él fallan muchas cámaras.
    private static let quietZone: CGFloat = 28
    /// Píxeles por módulo al generar la imagen, para que no salga borrosa.
    private static let modulePixels: CGFloat = 12
    /// Cada cuánto se refresca la cuenta atrás, en s.
    private static let tickS: TimeInterval = 1

    private var alta: RigSecretQr
    private let onResult: (RigSecretQr?) -> Void
    private var finished = false
    private var timer: Timer?

    private let image = UIImageView()
    private let countdown = UILabel()
    private let confirm = UIButton(type: .system)

    init(onResult: @escaping (RigSecretQr?) -> Void) {
        alta = .fresh(nowS: Self.nowS())
        self.onResult = onResult
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("no se usa") }

    /// Hora de pared: la caducidad la compara el otro móvil con la suya.
    static func nowS() -> Int64 { Int64(Date().timeIntervalSince1970) }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let title = label("Dar de alta el otro iPhone", size: 24, weight: .semibold)
        let hint = label("En el otro iPhone abre Zero y pulsa «Escanear QR de alta». "
            + "No dejes que nadie más lo fotografíe.", size: 15, weight: .regular)

        let card = UIView()
        card.backgroundColor = .white
        card.layer.cornerRadius = 20
        image.translatesAutoresizingMaskIntoConstraints = false
        image.layer.magnificationFilter = .nearest
        image.isAccessibilityElement = true
        image.accessibilityLabel = "Código QR de alta"
        card.addSubview(image)

        countdown.textColor = .lightGray
        countdown.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        countdown.textAlignment = .center

        confirm.titleLabel?.font = .systemFont(ofSize: 18, weight: .semibold)
        confirm.setTitleColor(.white, for: .normal)
        confirm.addTarget(self, action: #selector(confirmTapped), for: .touchUpInside)

        let cancel = UIButton(type: .system)
        cancel.setTitle("Cancelar", for: .normal)
        cancel.setTitleColor(.lightGray, for: .normal)
        cancel.titleLabel?.font = .systemFont(ofSize: 17)
        cancel.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [title, hint, card, countdown, confirm, cancel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -24),
            stack.centerYAnchor.constraint(equalTo: safe.centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: Self.qrSide),
            image.heightAnchor.constraint(equalToConstant: Self.qrSide),
            image.topAnchor.constraint(equalTo: card.topAnchor, constant: Self.quietZone),
            image.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -Self.quietZone),
            image.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: Self.quietZone),
            image.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -Self.quietZone),
            confirm.heightAnchor.constraint(equalToConstant: 48),
            cancel.heightAnchor.constraint(equalToConstant: 48),
        ])
        refresh()
        let t = Timer(timeInterval: Self.tickS, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        timer?.invalidate()
        finish(with: nil)
    }

    private var expired: Bool { Self.nowS() >= alta.expiresS }

    private func refresh() {
        if expired {
            image.image = nil
            countdown.text = "El QR caducó"
            confirm.setTitle("Generar otro", for: .normal)
            return
        }
        if image.image == nil { image.image = Self.qr(alta.text) }
        countdown.text = "Caduca en \(alta.expiresS - Self.nowS()) s"
        confirm.setTitle("Ya lo escaneó", for: .normal)
    }

    /// Con el QR vigente, adopta su secreto. Caducado, enseña otro: quien lo leyó a tiempo
    /// tiene que leer el nuevo.
    @objc private func confirmTapped() {
        if expired {
            alta = .fresh(nowS: Self.nowS())
            image.image = nil
            refresh()
            return
        }
        close(with: alta)
    }

    @objc private func cancelTapped() { close(with: nil) }

    private func close(with resultado: RigSecretQr?) {
        // `viewDidDisappear` puede llegar antes que el cierre: el resultado va primero.
        pending = resultado
        dismiss(animated: true) { self.finish(with: resultado) }
    }

    private var pending: RigSecretQr?

    private func finish(with resultado: RigSecretQr?) {
        guard !finished else { return }
        finished = true
        onResult(resultado ?? pending)
    }

    private func label(_ text: String, size: CGFloat, weight: UIFont.Weight) -> UILabel {
        let l = UILabel()
        l.text = text
        l.textColor = .white
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textAlignment = .center
        l.numberOfLines = 0
        return l
    }

    private static func qr(_ text: String) -> UIImage? {
        let filtro = CIFilter.qrCodeGenerator()
        filtro.message = Data(text.utf8)
        filtro.correctionLevel = "M"
        guard let salida = filtro.outputImage?
            .transformed(by: CGAffineTransform(scaleX: modulePixels, y: modulePixels)),
            let cg = CIContext().createCGImage(salida, from: salida.extent)
        else { return nil }
        return UIImage(cgImage: cg)
    }
}

enum RigSecretSheet {
    /// Enseña el QR y espera. nil si se cancela.
    @MainActor
    static func present() async -> RigSecretQr? {
        guard let top = QrScanner.topViewController() else { return nil }
        return await withCheckedContinuation { continuation in
            top.present(RigSecretSheetController { continuation.resume(returning: $0) }, animated: true)
        }
    }
}
