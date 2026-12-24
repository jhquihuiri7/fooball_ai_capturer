// La página donde una plataforma pide permiso para usar un canal (C-03, ADR 0040 de football-ai).
// Va en una sesión del navegador del sistema: Google no la deja en una vista propia. Comparte la
// sesión de Safari, así que casi nunca hay que escribir la contraseña.

import AuthenticationServices
import UIKit

@MainActor
final class SignInSession: NSObject {
    struct NotOpened: Error {}

    private let window: UIWindow
    private let onResult: (Result<URL?, Error>) -> Void

    /// Nadie más retiene la sesión ni a quien le da la ventana: se guardan hasta contestar, una vez.
    private var running: (SignInSession, ASWebAuthenticationSession)?

    private init(window: UIWindow, onResult: @escaping (Result<URL?, Error>) -> Void) {
        self.window = window
        self.onResult = onResult
    }

    /// La dirección con la que vuelve, o nil si la persona cerró la página.
    static func open(_ url: URL, scheme: String) async throws -> URL? {
        guard let window = QrScanner.topViewController()?.view.window else { throw NotOpened() }
        return try await withCheckedThrowingContinuation { continuation in
            SignInSession(window: window) { continuation.resume(with: $0) }.start(url, scheme)
        }
    }

    private func start(_ url: URL, _ scheme: String) {
        // El esquema no hace falta declararlo: la sesión se queda con la vuelta, y ninguna otra app la ve.
        let session = ASWebAuthenticationSession(url: url, callback: .customScheme(scheme)) { back, error in
            let closed = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
            let result: Result<URL?, Error> = if let error, !closed { .failure(error) } else { .success(back) }
            Task { @MainActor in self.finish(result) }
        }
        session.presentationContextProvider = self
        running = (self, session)
        if !session.start() { finish(.failure(NotOpened())) }
    }

    private func finish(_ result: Result<URL?, Error>) {
        guard running != nil else { return }
        running = nil
        onResult(result)
    }
}

extension SignInSession: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for _: ASWebAuthenticationSession) -> ASPresentationAnchor {
        window
    }
}
