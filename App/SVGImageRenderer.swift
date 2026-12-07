import UIKit
import WebKit

/// Draws the inline SVG returned by the PHP image endpoint into PNG bytes.
/// The host builds that picture in JavaScript, so it never serves a PNG file.
/// Rasterization mirrors the page's own SVG -> canvas -> PNG flow.
@MainActor
final class SVGImageRenderer: NSObject, WKNavigationDelegate {
    private enum RenderError: Error { case load, snapshot, timeout }

    private var loadContinuation: CheckedContinuation<Void, Error>?

    static func png(from svg: String, size: ImageEndpoint.ImageSize) async throws -> Data {
        let renderer = SVGImageRenderer()
        return try await renderer.render(
            svg: svg,
            size: CGSize(width: CGFloat(size.width), height: CGFloat(size.height))
        )
    }

    private func render(svg: String, size: CGSize) async throws -> Data {
        let web = WKWebView(frame: CGRect(origin: .zero, size: size), configuration: WKWebViewConfiguration())
        web.isOpaque = false
        web.backgroundColor = .clear
        web.navigationDelegate = self
        web.scrollView.isScrollEnabled = false
        web.scrollView.bounces = false

        let holder = UIView(frame: CGRect(x: -size.width, y: -size.height, width: size.width, height: size.height))
        holder.isUserInteractionEnabled = false
        holder.alpha = 0.01
        holder.addSubview(web)
        if let window = Self.keyWindow { window.addSubview(holder) }
        defer { holder.removeFromSuperview() }

        let width = Int(size.width)
        let height = Int(size.height)
        let html = """
        <!doctype html><html><head><meta charset="utf-8">\
        <meta name="viewport" content="width=\(width), initial-scale=1, maximum-scale=1">\
        <style>html,body{margin:0;padding:0;width:\(width)px;height:\(height)px;overflow:hidden;background:#000}\
        svg{display:block;width:\(width)px;height:\(height)px}</style>\
        </head><body>\(svg)</body></html>
        """
        try await load(html, in: web)

        if let png = try? await canvasPNG(in: web, width: width, height: height) {
            return png
        }

        let shot = try await snapshot(web, width: size.width)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            shot.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let png = image.pngData() else { throw RenderError.snapshot }
        return png
    }

    private func canvasPNG(in web: WKWebView, width: Int, height: Int) async throws -> Data {
        let script = """
        const svg = document.querySelector('svg');
        if (!svg) { return null; }
        const markup = new XMLSerializer().serializeToString(svg);
        const blob = new Blob([markup], { type: 'image/svg+xml;charset=utf-8' });
        const objectURL = URL.createObjectURL(blob);
        try {
            const image = await new Promise((resolve, reject) => {
                const element = new Image();
                element.onload = () => resolve(element);
                element.onerror = () => reject(new Error('svg'));
                element.src = objectURL;
            });
            const canvas = document.createElement('canvas');
            canvas.width = \(width);
            canvas.height = \(height);
            const context = canvas.getContext('2d');
            context.drawImage(image, 0, 0, \(width), \(height));
            return canvas.toDataURL('image/png');
        } finally {
            URL.revokeObjectURL(objectURL);
        }
        """
        let result: Any? = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Any?, Error>) in
            web.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { result in
                switch result {
                case .success(let value): continuation.resume(returning: value)
                case .failure(let error): continuation.resume(throwing: error)
                }
            }
        }
        guard let dataURL = result as? String, let comma = dataURL.firstIndex(of: ",") else {
            throw RenderError.snapshot
        }
        guard let png = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...])) else {
            throw RenderError.snapshot
        }
        return png
    }

    private func load(_ html: String, in web: WKWebView) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            loadContinuation = continuation
            web.loadHTMLString(html, baseURL: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
                Task { @MainActor in self?.finishLoad(RenderError.timeout) }
            }
        }
    }

    private func finishLoad(_ error: Error?) {
        guard let continuation = loadContinuation else { return }
        loadContinuation = nil
        if let error = error { continuation.resume(throwing: error) }
        else { continuation.resume() }
    }

    private func snapshot(_ web: WKWebView, width: CGFloat) async throws -> UIImage {
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = NSNumber(value: Double(width))
        configuration.afterScreenUpdates = true
        return try await web.takeSnapshot(configuration: configuration)
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in self.finishLoad(nil) }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in self.finishLoad(RenderError.load) }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in self.finishLoad(RenderError.load) }
    }

    private static var keyWindow: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow }) ?? scenes.first?.windows.first
    }
}
