# AutoRoute Pro — v1.0.0 / Build 12

Ứng dụng iOS Native độc lập, chuyển logic quản lý đơn và tối ưu tuyến từ `index.php` trong Downloads.zip sang Swift. Không can thiệp tiến trình Foody, không gửi thao tác nhận đơn. Bundle ID `vn.phau.autoroutepro`. iPhone ARM64, iOS 15 trở lên.

## Build trên GitHub Actions

1. Giải nén ZIP. Đưa **toàn bộ nội dung thư mục AutoRoutePro** lên thư mục gốc repo GitHub (bao gồm thư mục ẩn `.github`).
2. Mở Actions → **Build AutoRoute Pro IPA** → Run workflow. Workflow cũng chạy khi push vào main/master.
3. Workflow chạy kiểm thử core, tạo project Xcode bằng XcodeGen, build Release cho iPhone và xuất artifact `AutoRoute-Pro-v1.0.0-build12-unsigned` chứa IPA.
4. IPA không ký. Cần ký bằng phương thức hợp lệ phù hợp thiết bị / tài khoản Apple trước khi cài. Không có chứng chỉ hoặc provisioning profile trong source.

### Build trực tiếp trên Mac

```sh
brew install xcodegen
xcodegen generate
open AutoRoutePro.xcodeproj
```
Chọn scheme AutoRoutePro, chọn thiết bị và cấu hình Signing & Capabilities với team của bạn. XcodeGen tạo `.xcodeproj` từ `project.yml`; project sinh tự động không nằm sẵn trong ZIP.

## Các màn hình

- Đơn hàng: TK1/TK2/Gộp 2 TK; tổng tiền công/COD; mã đơn, mã vận đơn, địa chỉ lấy → giao, khoảng cách; tìm kiếm; chọn số liên hệ cửa hàng/khách hàng, gọi điện, sao chép hoặc mở trình xem ảnh lưu trữ; xem tuyến riêng.
- Lộ trình: Apple MapKit Native, pin đánh số, màu lấy/giao/gộp, căn bản đồ, toàn màn hình, chi tiết điểm; tuyến riêng hoặc tất cả; ước tính khoảng cách, thời gian, thứ tự, GPS, sao chép; mở Google Maps xe máy từng điểm hoặc theo chặng (Apple Maps chỉ hiển thị trong app). Nét đứt nối các điểm là **sơ đồ thứ tự**, không phải đường đi thực tế.
- Tiện ích: lấy link ảnh bản ghi có sẵn từ host, lưu dữ liệu ảnh gốc vào thư viện Ảnh, chia sẻ.
- Cài đặt: URL HTTPS, tự đồng bộ 30 giây khi đang mở app, GPS, giữ màn hình sáng, sáng/tối/theo hệ thống.

## Nguồn JSON

- https://phau.io.vn/autopick-data/orders-tk1-latest.json
- https://phau.io.vn/autopick-data/orders-tk2-latest.json

Đọc qua URLSession ephemeral, tải khi khởi động và đổi tài khoản; lưu bản chuẩn hóa cục bộ có file protection và loại khỏi backup. Nếu host lỗi, giữ cache và báo lỗi. Dùng Last-Modified để nhận biết file cũ; nếu thiếu header, hiển thị thời gian tải và không khẳng định thời gian cập nhật file. Build 2 loại bỏ nhập JSON thủ công; cache thủ công cũ được bỏ khi khởi động để đồng bộ lại host. Không đóng gói dữ liệu khách hàng thực tế. Nên bảo vệ JSON bằng xác thực trên host; bản này chưa triển khai cơ chế đăng nhập riêng.

## Thuật toán

- Hỗ trợ cấu trúc API mới `data.orders[].delivery_orders[].delivery_order` + `order`, dạng cũ `delivery_order` + `orders`, và đơn phẳng theo PHP.
- Phí nhóm nhiều đơn dùng `shipping_fee` từng đơn; nhóm một đơn dùng `total_earnings_amount`, dự phòng `shipping_fee`. COD từ `order.cod_amount`. Khoảng cách đơn từ `delivery_distance` (m → km), nếu thiếu dùng Haversine × 1.3 và ghi ước tính.
- Gộp TK1/TK2 theo ID; loại điểm đã hoàn thành (`pickup_time`, `complete_time`) ở tầng thuật toán, không hiện trạng thái chờ lấy/chờ giao trên UI.
- Gộp điểm cách ≤40 m; chế độ strict chỉ gộp cùng loại, giữ ràng buộc lấy trước giao sau mỗi đơn. Free cho phép gộp khác loại và đảo chiều nếu không cố định GPS.
- Haversine × 1.3, thời gian xe máy `speed = 17 + 11*(1-exp(-km/5))`, `minutes = km/speed*60 + 0.6`. Mặc định thời gian lấy 5 phút, giao 4 phút; cộng 1.5 phút mỗi item bổ sung cùng điểm.
- 1–20 điểm: Held-Karp open path, ma trận DP Double n×2^(n−1), khoảng 80 MiB ở 20 điểm. GPS không tính vào giới hạn. Tìm tối ưu chính xác với ma trận ước tính; không cam kết tuyến nhanh nhất ngoài đường thật.
- 21–500 điểm: multi-start nearest neighbor, 2-opt, Or-opt, ILS có ngân sách khoảng 1 giây cho giai đoạn cải thiện (không gồm bước tạo tuyến ban đầu). Giới hạn an toàn 500 điểm. Tác vụ chạy riêng, có hủy và tránh tính lại dữ liệu không đổi.
- OSRM trong PHP gốc để trống; bản này dùng mô hình ước tính, không có cấu hình OSRM. GPS mặc định tắt, người dùng bật và cấp quyền để tính điểm xuất phát. Mặc định strict ở mọi chế độ.

## Ảnh lưu trữ

Build 4 loại bỏ bộ dựng ảnh cuộc gọi. Trình xem ảnh nhận URL HTTPS trực tiếp đến file PNG/JPG/HEIC/WebP có sẵn, không truy vấn bằng số điện thoại, không thêm chữ/logo, hỗ trợ lưu ảnh gốc và phóng to. Giới hạn tải 25 MB và 40 megapixel; khả năng lưu từng định dạng tùy iOS. Chỉ sử dụng ảnh mà bạn được phép truy cập.

## Kiểm thử

```sh
swiftc -O Core/*.swift Tests/CoreTests.swift -o /tmp/route-tests
/tmp/route-tests
```
Đã chạy trên Swift 6.2.1 Linux: kiểm tra parser, phí, COD, số điện thoại, loại trùng, gộp điểm, ràng buộc thứ tự, Held-Karp đối chiếu vét cạn, bài toán 20 điểm, heuristic 22 điểm. Đã parse cú pháp tất cả file Swift. Xem TEST-RESULTS.txt.

**Chưa chạy Xcode build hoặc thử thiết bị** do môi trường đóng gói là Linux, không có Apple SDK. Build 1 đã thành công trên GitHub; Build 2 cần xác nhận bằng workflow mới. Chưa có IPA nhị phân và chưa benchmark trên iPhone 7 Plus. Kiểm tra quyền GPS, Photos, layout màn hình nhỏ, mở Maps và hiệu năng 20 điểm trên thiết bị sau build.

## Build 2

- Điểm lấy và tiền công đỏ cam; điểm giao xanh ngọc; COD vàng cam. Nút thao tác đơn tối thiểu 48pt, lựa chọn SĐT toàn hàng.
- Dẫn đường chỉ Google Maps, `travelmode=two-wheeler` và `dir_action=navigate`; Google Maps có thể không hỗ trợ chế độ này trên một số thiết bị/khu vực.
- Workflow xuất source ZIP sạch bằng `git archive` trước khi biên dịch IPA; cả hai artifact mang số Build 2. Source ZIP không chứa dữ liệu khách hàng hoặc file build.

## Build 3

- Icon cam và đường tuyến trắng theo mẫu người dùng chọn, chuẩn hóa thành nền kín RGB, iOS tự bo góc. Tất cả kích thước AppIcon cập nhật, 1024 px cho marketing.
- Giữ tính năng Build 2 và ảnh minh họa có nhãn phân biệt lịch sử thật.
- Workflow xuất ZIP và IPA Build 3.

## Build 4

- Thay bộ tạo ảnh minh họa bằng trình xem file ảnh đã lưu; không kết nối endpoint sinh ảnh hoặc tra cứu theo số điện thoại.
- Giữ màu, icon, MapKit và thuật toán của Build 3. Workflow xuất IPA và source ZIP Build 4.

## Build 5

- Cài đặt hai URL file ảnh HTTPS cố định, lưu bằng AppStorage; chọn Nguồn 1/Nguồn 2 hoặc nhập link thủ công trong trình xem ảnh.
- Không truy vấn theo SĐT, không sinh ảnh, không thay đổi byte ảnh lưu trữ. Các giới hạn và kiểm tra định dạng giữ nguyên.
- Workflow xuất IPA và source ZIP Build 5.

## Build 6

- Hai nguồn endpoint HTTPS độc lập: Đã gọi (mặc định https://phau.io.vn/upload/getlink.php), Chưa gọi (để trống tới khi cấu hình).
- Mở Lấy ảnh từ đơn hàng/điểm dừng sẽ điền số liên hệ đã chọn; Tiện ích cho phép nhập số. Chỉ gửi tham số phone khi bấm Lấy ảnh; URLComponents thay tham số phone hiện có và giữ các tham số khác.
- Endpoint trả URL HTTPS dạng văn bản thuần, chuỗi JSON hoặc object có url/link/image_url/download_url. Tải file ảnh thật ở bước hai, giữ byte gốc, giới hạn 25 MB/40 megapixel. Không dựng ảnh, không thêm nhãn, không thay đổi lịch sử cuộc gọi.
- Chỉ dùng bản ghi thực tế được phép truy cập; host cần xác thực, kiểm soát quyền và trả đúng nguồn. Không kiểm thử với số điện thoại thật. Chưa xác minh hợp đồng API host hoặc build thiết bị.
- Workflow xuất IPA và source ZIP Build 6.

## Build 7

- Sửa lấy ảnh: chấp nhận dữ liệu ảnh trả trực tiếp (kể cả attachment/octet-stream); kiểm tra byte ảnh bằng ImageIO, giữ hỗ trợ link HTTPS dạng text/JSON, giữ giới hạn 25 MB và 40 megapixel. Chỉ xem, phóng to và lưu ảnh gốc. Hai nguồn cấu hình giữ nguyên.
- Danh sách thứ tự di chuyển: thẻ đồng chiều rộng, khoảng cách/thời gian ở đầu thẻ, mã vận đơn externalCode bên dưới địa chỉ, tiền công màu xanh lá; nút Google Maps rộng trong thẻ. Mọi số tiền trong danh sách đơn dùng xanh lá. Không đổi thuật toán.
- Workflow xuất IPA/source ZIP Build 7. Chưa kiểm thử endpoint thật hoặc thiết bị.

## Build 8

- Khôi phục màu vàng cam cũ (amber) cho COD từng đơn và tổng COD; tiền công vẫn xanh lá.
- Chi tiết điểm dừng hiển thị Mã vận đơn từ external_order_code; nếu thiếu thì ghi Chưa có, không dùng mã đơn hàng thay thế.
- Giữ nguyên chức năng và bố cục khác của Build 7. Workflow xuất IPA/source ZIP Build 8.

## Build 9

- Khôi phục danh sách thứ tự di chuyển dạng thẻ gọn như Build 6: số thứ tự trái, thông tin giữa, km/thời gian phải; nút Google Maps riêng bên phải hình tròn 48pt. Nút dẫn đường toàn tuyến dạng capsule, nút mở toàn tuyến ở tiêu đề hình tròn.
- Mã vận đơn vẫn nằm dưới địa chỉ, không dùng mã đơn thay thế; giữ màu tiền và COD như Build 8. Tiền công không lặp trong thẻ lộ trình gọn. Không đổi thuật toán hay chức năng ảnh.

## Build 10

- Đưa nút Google Maps tròn 48pt vào bên trong cùng thẻ điểm dừng, giữ bố cục gọn của Build 9. Hai vùng bấm độc lập: nội dung mở chi tiết, biểu tượng mở Google Maps. Không thay đổi chức năng khác.

## Build 11

- Sắp xếp lại thẻ thứ tự di chuyển: hàng đầu gồm số thứ tự, loại điểm, tài khoản, km/thời gian và nút Google Maps tròn 48pt trong thẻ. Phần nội dung bên dưới sử dụng gần hết chiều rộng cho tên, địa chỉ và mã vận đơn; điểm gộp tách từng đơn. Nút Google Maps độc lập với thao tác mở chi tiết. Giữ nguyên màu tiền, ảnh và thuật toán.

## Build 12 (bản trước)

- Khôi phục bố cục thẻ lộ trình một hàng của Build 10, chuyển nút Google Maps tròn 48pt sang bên trái trong thẻ. Giữ các vùng bấm độc lập và không thay đổi chức năng khác.

## Build 12 (bản hiện tại, đổi số từ 13)

- Giữ nguyên bố cục gọn một hàng của Build 12, chuyển nút Google Maps hình tròn 48pt từ trái sang phải, bên trong thẻ. Không thay đổi các chức năng khác.

### Build 12 – bản sửa bố cục và ảnh

- Gom km, thời gian và nút Google Maps tròn vào một cột phải trong thẻ, bỏ chevron dư; vùng nội dung rộng hơn, giữ mã vận đơn và các nút độc lập.
- Tải ảnh bằng GET, Accept hỗ trợ PNG/attachment, nhận ảnh trực tiếp hoặc link như trước. Tách luồng PNG nguyên gốc nếu response có byte thừa; bổ sung giải mã ImageIO dự phòng, phân biệt lỗi HTTP, file rỗng, giới hạn và lỗi ảnh theo kích thước/Content-Type. Không ghi số điện thoại vào lỗi. Giữ giới hạn 25 MB/40 MP và 2 nguồn có thể cấu hình. Không thay đổi lịch sử cuộc gọi hay tạo ảnh.
- Giữ nguyên số Build 12 theo yêu cầu. Kiểm thử bằng fixture, chưa xác nhận endpoint thật hoặc iPhone.
- Sửa lỗi lấy ảnh với endpoint trả trang HTML chứa SVG (`getlink.php?phone=…`, `index.php?phone=…`): nhận diện phản hồi HTML, trích khối `<svg>`, dựng thành PNG 1170×2532 bằng WKWebView rồi hiển thị và lưu; bổ sung đọc thẻ `<img src>` trong HTML (tuyệt đối hoặc tương đối). Vẫn giữ hỗ trợ ảnh trực tiếp và link text/JSON. Không đổi số Build 12.
- Cập nhật màn hình Lấy ảnh: nút mờ khi thiếu số điện thoại hoặc URL chưa hợp lệ, hiện Host/đường dẫn đang dùng, cảnh báo số điện thoại và URL, trạng thái đang tải, vùng xem ảnh trống; nội dung mô tả đúng việc Host tạo ảnh từ số điện thoại. Không đổi số Build 12.
