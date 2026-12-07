import SwiftUI
import Photos
import UIKit
import ImageIO
import Foundation

// Fetches, previews and saves the call-screen image a configured host renders.
struct StoredImageViewer: View {
    @AppStorage("recordImageCalledEndpoint") private var source1 = ImageEndpoint.defaultCalled
    @AppStorage("recordImageNotCalledEndpoint") private var source2 = ""
    @State private var selectedSource = 1
    @State private var phone: String
    private var endpoint: String { selectedSource == 1 ? source1 : source2 }
    private var hostLabel: String {
        let raw = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw), let host = url.host, !host.isEmpty else { return "Host chưa hợp lệ" }
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return path.isEmpty ? host : "\(host)/\(path)"
    }

    init(initialPhone: String = "") {
        _phone = State(initialValue: initialPhone)
    }
    @State private var image: UIImage?
    @State private var original: Data?
    @State private var message = ""
    @State private var loading = false
    @State private var saving = false
    @State private var expanded = false
    @FocusState private var phoneFocused: Bool
    @Environment(\.dismiss) private var dismiss
    private let limit = 25 * 1024 * 1024

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Số điện thoại liên hệ").font(.headline)
                    TextField("Nhập số điện thoại (VD: 0982042346)", text: $phone)
                        .keyboardType(.phonePad).textFieldStyle(.roundedBorder)
                        .focused($phoneFocused)
                        .disabled(loading || saving)
                    if !phone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       ImageEndpoint.normalizedPhone(phone) == nil {
                        Label("Số điện thoại không hợp lệ.", systemImage: "exclamationmark.circle")
                            .font(.caption).foregroundColor(accent)
                    }
                    Text("Nguồn ảnh lưu trữ").font(.headline)
                    Picker("Nguồn ảnh", selection: $selectedSource) {
                        Text("Đã gọi").tag(1)
                        Text("Chưa gọi").tag(2)
                    }.pickerStyle(.segmented).disabled(loading || saving)
                    if endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Label("Chưa cấu hình URL cho nguồn này trong Cài đặt.", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundColor(amber)
                    } else if ImageEndpoint.httpsURL(endpoint) == nil {
                        Label("URL nguồn phải là HTTPS hợp lệ.", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundColor(amber)
                    } else {
                        Label(hostLabel, systemImage: "network").font(.caption).foregroundColor(.secondary)
                    }
                    Text("Số điện thoại được gửi đến Host khi bấm tải ảnh. Chỉ dùng số bạn được phép tra cứu.").font(.caption).foregroundColor(.secondary)
                    Button { Task { await load() } } label: {
                        if loading { ProgressView().tint(.white) }
                        else { Label("Tải ảnh từ Host", systemImage: "arrow.down.circle") }
                    }.buttonStyle(LargeActionStyle(color: accent))
                        .disabled(loading || saving || ImageEndpoint.requestURL(endpoint: endpoint, phone: phone) == nil)
                }.panel()
                if loading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Đang tải ảnh từ Host…").font(.footnote).foregroundColor(.secondary)
                    }.frame(maxWidth: .infinity, minHeight: 120)
                } else if image == nil, message.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.on.rectangle.angled").font(.largeTitle).foregroundColor(.secondary)
                        Text("Ảnh do Host trả về sẽ hiển thị tại đây.").font(.footnote).foregroundColor(.secondary)
                    }.frame(maxWidth: .infinity, minHeight: 160)
                }
                if let image = image {
                    VStack(spacing: 12) {
                        Button { expanded = true } label: {
                            Image(uiImage: image).resizable().scaledToFit()
                                .frame(maxHeight: 460).frame(maxWidth: .infinity)
                                .accessibilityLabel("Xem ảnh toàn màn hình")
                        }.buttonStyle(.plain)
                        Button { save() } label: { Label(saving ? "Đang lưu…" : "Lưu ảnh về máy", systemImage: "square.and.arrow.down") }
                            .buttonStyle(LargeActionStyle(color: mint)).disabled(saving || loading)
                    }.panel()
                }
                if !message.isEmpty { Text(message).font(.footnote).foregroundColor(.secondary) }
            }.padding()
        }.modifier(Background()).navigationTitle("Lấy ảnh")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Xong") { phoneFocused = false }
            }
        }
        .onChange(of: selectedSource) { _ in clearImage() }
        .onChange(of: phone) { _ in clearImage() }
        .fullScreenCover(isPresented: $expanded) {
            if let image = image { FullImagePreview(image: image) }
        }
    }

    private func clearImage() {
        image = nil; original = nil; message = ""
    }

    @MainActor private func load() async {
        guard !loading, !saving else { return }
        phoneFocused = false
        clearImage()
        guard let url = ImageEndpoint.requestURL(endpoint: endpoint, phone: phone) else {
            message = "Kiểm tra số điện thoại và URL HTTPS trong Cài đặt."
            return
        }
        loading = true
        defer { loading = false }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 45
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        do {
            let first = try await download(url, session: session)
            // The endpoint may send a PNG attachment instead of a text link.
            // Use the file bytes directly, irrespective of Content-Type.
            if try presentImage(first.data) { return }
            // The host may answer with an HTML page that carries the picture as
            // inline SVG and expects JavaScript to build the PNG on the device.
            // Rasterize that markup here, since no image file or link is served.
            if ImageEndpoint.isHTML(first.data), let svg = ImageEndpoint.svgMarkup(from: first.data) {
                if let png = try? await SVGImageRenderer.png(from: svg, size: ImageEndpoint.svgSize(svg)),
                   try presentImage(png) { return }
                message = "Host trả ảnh dạng SVG nhưng iOS chưa dựng được ảnh. Thử lại sau."
                return
            }
            if let link = ImageEndpoint.htmlImageLink(from: first.data, relativeTo: url) {
                let second = try await download(link, session: session)
                if try presentImage(second.data) { return }
                message = invalidImageMessage(second)
                return
            }
            if first.data.count <= 16 * 1024, let link = ImageEndpoint.imageURL(from: first.data) {
                let second = try await download(link, session: session)
                if try presentImage(second.data) { return }
                message = invalidImageMessage(second)
                return
            }
            message = invalidImageMessage(first)
        } catch let error as ImageDownloadError {
            message = error.message
        } catch {
            let code = (error as NSError).code
            message = "Không tải được ảnh (mã lỗi \(code)). Kiểm tra mạng hoặc URL Host."
        }
    }

    private struct DownloadedImage {
        let data: Data
        let mime: String
    }

    private enum ImageDownloadError: Error {
        case invalidResponse, status(Int), tooLarge, dimensions, empty
        var message: String {
            switch self {
            case .invalidResponse: return "Phản hồi Host không hợp lệ."
            case .status(let code): return "Host trả HTTP \(code). Kiểm tra URL hoặc quyền truy cập."
            case .tooLarge: return "Ảnh vượt quá giới hạn 25 MB."
            case .dimensions: return "Ảnh vượt quá giới hạn 40 megapixel."
            case .empty: return "Host trả file rỗng (0 byte)."
            }
        }
    }

    private func download(_ url: URL, session: URLSession) async throws -> DownloadedImage {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("image/png,image/*;q=0.9,application/octet-stream;q=0.8,*/*;q=0.5", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse,
              let finalURL = http.url, ImageEndpoint.httpsURL(finalURL.absoluteString) != nil else {
            throw ImageDownloadError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else { throw ImageDownloadError.status(http.statusCode) }
        guard response.expectedContentLength <= Int64(limit) else { throw ImageDownloadError.tooLarge }
        var data = Data()
        if response.expectedContentLength > 0 { data.reserveCapacity(Int(response.expectedContentLength)) }
        for try await byte in bytes {
            guard data.count < limit else { throw ImageDownloadError.tooLarge }
            data.append(byte)
        }
        guard !data.isEmpty else { throw ImageDownloadError.empty }
        return DownloadedImage(data: data, mime: http.mimeType ?? "không có Content-Type")
    }

    @MainActor private func presentImage(_ raw: Data) throws -> Bool {
        // Recover the original PNG stream from harmless extra response bytes.
        // For an ordinary PNG this produces exactly the same bytes.
        let data = ImageEndpoint.pngPayload(from: raw) ?? raw
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let h = properties[kCGImagePropertyPixelHeight] as? NSNumber,
              w.doubleValue > 0, h.doubleValue > 0 else { return false }
        guard w.doubleValue * h.doubleValue <= 40_000_000 else { throw ImageDownloadError.dimensions }
        if let decoded = UIImage(data: data) {
            original = data
            image = decoded
            return true
        }
        // Some image payloads are readable by ImageIO but not UIImage(data:).
        guard let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return false }
        original = data
        image = UIImage(cgImage: cg)
        return true
    }

    private func invalidImageMessage(_ result: DownloadedImage) -> String {
        if ImageEndpoint.isHTML(result.data) {
            return "Host trả trang HTML \(result.data.count) byte nhưng không có ảnh hoặc SVG để hiển thị. Kiểm tra URL nguồn ảnh."
        }
        return "Host trả \(result.data.count) byte · \(result.mime), nhưng iOS không đọc được ảnh. Kiểm tra file PNG gốc hoặc phản hồi API."
    }

    private func save() {
        guard let data = original, !saving else { return }
        saving = true; message = ""
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { saving = false; message = "Chưa có quyền thêm ảnh." }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }) { ok, error in
                DispatchQueue.main.async {
                    saving = false
                    message = ok ? "Đã lưu ảnh vào thư viện iPhone." : error?.localizedDescription ?? "Không lưu được ảnh."
                }
            }
        }
    }
}

struct FullImagePreview: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @GestureState private var magnification: CGFloat = 1
    var body: some View {
        VStack {
            HStack { Spacer(); Button("Đóng") { dismiss() }.padding() }
            GeometryReader { geometry in
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(width: geometry.size.width * min(4, max(1, scale * magnification)),
                               height: geometry.size.height * min(4, max(1, scale * magnification)))
                        .gesture(MagnificationGesture().updating($magnification) { value, state, _ in state = value }
                            .onEnded { value in scale = min(4, max(1, scale * value)) })
                        .onTapGesture(count: 2) { scale = scale == 1 ? 2 : 1 }
                }
            }
        }.background(Color.black).preferredColorScheme(.dark)
    }
}
struct ShareSheet:UIViewControllerRepresentable{let items:[Any];func makeUIViewController(context:Context)->UIActivityViewController{UIActivityViewController(activityItems:items,applicationActivities:nil)};func updateUIViewController(_ uiViewController:UIActivityViewController,context:Context){}}
struct ToolsView: View {
    @EnvironmentObject var store: Store
    let onImage: () -> Void
    @State private var share = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: "photo.on.rectangle.angled").font(.largeTitle).foregroundColor(accent)
                    Text("Ảnh lưu trữ").font(.title2.bold())
                    Text("Lấy ảnh do Host tạo từ số điện thoại, xem và lưu vào thư viện Ảnh.").font(.subheadline).foregroundColor(.secondary)
                    Button(action: onImage) { Label("Lấy ảnh", systemImage: "photo") }.buttonStyle(LargeActionStyle(color: accent))
                }.panel()
                Button { share = true } label: { Label("Chia sẻ lộ trình", systemImage: "square.and.arrow.up") }
                    .buttonStyle(LargeActionStyle())
                    .disabled(store.route?.legs.isEmpty != false)
            }.padding()
        }.modifier(Background()).navigationTitle("Tiện ích")
            .sheet(isPresented: $share) {
                if let r = store.route { ShareSheet(items: [routeText(r)]) }
            }
    }
}
struct ImageSourcesView: View {
    @AppStorage("recordImageCalledEndpoint") private var source1 = ImageEndpoint.defaultCalled
    @AppStorage("recordImageNotCalledEndpoint") private var source2 = ""
    var body: some View {
        Form {
            Section("URL ảnh đã gọi") {
                TextField("https://host/index.php", text: $source1)
                    .keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true)
                Button("Khôi phục URL mặc định") { source1 = ImageEndpoint.defaultCalled }
                Button("Xóa URL", role: .destructive) { source1 = "" }.disabled(source1.isEmpty)
            }
            Section("URL ảnh chưa gọi") {
                TextField("https://host/index.php", text: $source2)
                    .keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true)
                Button("Xóa URL", role: .destructive) { source2 = "" }.disabled(source2.isEmpty)
            }
            Section {
                Text("App tự thêm hoặc thay tham số phone khi bấm tải ảnh. Host có thể trả ảnh trực tiếp, trang HTML có ảnh/SVG, hoặc link ảnh HTTPS. Chỉ dùng nguồn bạn được phép truy cập; app chỉ hiển thị và lưu ảnh Host trả về.").font(.caption)
            }
        }.navigationTitle("URL lấy ảnh")
    }
}
struct SettingsView:View{@EnvironmentObject var store:Store
    var body:some View{Form{Section("Nguồn JSON"){NavigationLink("URL tài khoản"){SourcesView()};Toggle("Tự động đồng bộ",isOn:$store.autoSync);if store.autoSync{LabeledContentCompat(label:"Chu kỳ",value:"30 giây")};Text("Tải khi mở app và khi chuyển tài khoản. Cảnh báo nếu Last-Modified cũ hơn 10 phút.").font(.caption)};Section("Ảnh lưu trữ"){NavigationLink("URL lấy ảnh"){ImageSourcesView()}};Section("Lộ trình"){LabeledContentCompat(label:"Bản đồ",value:"Apple Maps");LabeledContentCompat(label:"Dẫn đường",value:"Google Maps · Xe máy");LabeledContentCompat(label:"Held-Karp",value:"1–20 điểm");LabeledContentCompat(label:"Trên 20 điểm",value:"Heuristic");LabeledContentCompat(label:"Gộp điểm",value:"40 m");Toggle("Lấy trước – giao sau",isOn:$store.strict);Toggle("Sử dụng GPS",isOn:$store.useGPS);Text("Thời gian xe máy ước tính. Google Maps nhận yêu cầu chế độ xe máy.").font(.caption)};Section("Thiết bị"){Toggle("Giữ màn hình sáng",isOn:$store.keepAwake);Picker("Giao diện",selection:$store.appearance){Text("Hệ thống").tag("system");Text("Tối").tag("dark");Text("Sáng").tag("light")}};Section{VStack(spacing:6){Image(systemName:"point.topleft.down.curvedto.point.bottomright.up").font(.largeTitle).foregroundColor(accent);Text("AutoRoute Pro").font(.headline);Text("v1.0.0 · Build 12").font(.caption).foregroundColor(.secondary)}.frame(maxWidth:.infinity).padding(.vertical,12)}}.navigationTitle("Cài đặt")}}
struct LabeledContentCompat:View{let label:String;let value:String;var body:some View{HStack{Text(label);Spacer();Text(value).foregroundColor(.secondary).multilineTextAlignment(.trailing)}}}
struct SourcesView:View{@EnvironmentObject var store:Store;var body:some View{Form{Section("TK1"){TextField("URL HTTPS",text:$store.url1).keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true);Button("Dùng nguồn host TK1"){store.restoreHost("tk1")}};Section("TK2"){TextField("URL HTTPS",text:$store.url2).keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true);Button("Dùng nguồn host TK2"){store.restoreHost("tk2")}};Button("Đồng bộ tài khoản đang chọn"){Task{await store.refresh()}};Text("Chỉ dùng nguồn dữ liệu bạn được phép truy cập. Nên bảo vệ JSON trên host bằng xác thực.").font(.caption)}.navigationTitle("Nguồn dữ liệu")}}
