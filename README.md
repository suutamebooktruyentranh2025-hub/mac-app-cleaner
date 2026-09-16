<p align="center">
  <img src="Sources/MacAppCleaner/Resources/AppIcon.png" width="128" height="128" alt="MacAppCleaner App Icon" />
</p>

<h1 align="center">MacAppCleaner</h1>

<p align="center">
  <strong>Ứng dụng dọn dẹp, gỡ bỏ phần mềm chuyên sâu, phân tích dung lượng ổ đĩa APFS &amp; quản lý Thư viện / AI Models dành cho macOS.</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.0%2B-007AFF?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.0" />
  <img src="https://img.shields.io/badge/UI-SwiftUI_Native-0A84FF?style=flat-square" alt="SwiftUI Native" />
  <img src="https://img.shields.io/badge/Arch-Apple_Silicon_%26_Intel-34C759?style=flat-square" alt="Apple Silicon & Intel" />
  <img src="https://img.shields.io/badge/SafetyGuard-Protected-AF52DE?style=flat-square" alt="SafetyGuard Protected" />
</p>

> Được xây dựng 100% bằng **Swift 6 & SwiftUI**, giao diện native macOS sắc nét, siêu nhẹ, tốc độ quét APFS cực nhanh có **cache cây thư mục đa cấp**, và tích hợp **Hàng rào an toàn (SafetyGuard)** ngăn chặn 100% việc xoá nhầm file hệ điều hành.

---

## 📸 Giao Diện Ứng Dụng

### 🗑️ Gỡ Ứng Dụng & Quét Tàn Dư Chuyên Sâu
<p align="center">
  <img src="docs/images/screenshot-uninstaller.png" alt="Gỡ ứng dụng và quét tệp tàn dư" width="100%" />
</p>

### 📊 Phân Tích Dung Lượng Ổ Đĩa (APFS + Cache Đa Cấp)
<p align="center">
  <img src="docs/images/screenshot-disk-analyzer.png" alt="Phân tích dung lượng ổ đĩa APFS" width="100%" />
</p>

### 📚 Quản Lý Thư Viện Dev & AI Models (Ollama, LM Studio, Homebrew, npm, pip, Docker)
<p align="center">
  <img src="docs/images/screenshot-libraries.png" alt="Quản lý thư viện lập trình và AI Models" width="100%" />
</p>

---

## 🌟 Tính Năng Nổi Bật

### 1. 🗑️ Gỡ Bỏ Hoàn Toàn Ứng Dụng (Deep Residual Uninstaller)
* **Thuật toán quét tàn dư chuyên sâu** (Kế thừa và tối ưu từ chuẩn mã nguồn mở của **Pearcleaner** & **AppCleaner**).
* Tự động phát hiện và liên kết mọi tệp rác mà các ứng dụng để lại:
  * `~/Library/Application Support/{BundleID | AppName}`
  * `~/Library/Caches/{BundleID | AppName}`
  * `~/Library/Preferences/{BundleID}.plist`
  * `~/Library/Saved Application State/{BundleID}.savedState`
  * `~/Library/Containers/{BundleID}` (Dữ liệu hộp cát Sandbox)
  * `~/Library/Group Containers/{AppGroup}`
  * `~/Library/Logs/{BundleID | AppName}`
  * `~/Library/WebKit/{BundleID}`
  * `~/Library/HTTPStorages/{BundleID}`
  * `~/Library/LaunchAgents` & `/Library/LaunchAgents` (Tiến trình chạy nền khởi động cùng máy)
* **Đọc Header nhị phân Mach-O**: Nhận diện kiến trúc CPU chính xác (**Apple Silicon `arm64`**, **Intel `x86_64`**, hoặc **Universal 2**).
* **Tuỳ chọn linh hoạt**: Bảng danh sách tệp con kèm hộp kiểm (checkbox) cho phép người dùng chọn lọc từng tệp muốn giữ lại hoặc xoá.

### 2. 📊 Phân Tích Dung Lượng Ổ Đĩa (Disk Storage Analyzer)
* **Kiến trúc phân cấp thư mục trực quan** (Lấy cảm hứng từ sự tiện lợi của **OmniDiskSweeper**).
* **Cache cây thư mục đa cấp bền vững**: Tự động lưu toàn bộ cây dung lượng xuống ổ đĩa, mở lại hoặc click vào thư mục con hiển thị **tức thì** mà không cần quét lại từ đầu; hỗ trợ quét làm mới thông minh từng nhánh.
* Quét đệ quy đa luồng cực nhanh qua Swift Concurrency `TaskGroup` và đo đạc kích thước thực tế phân bổ trên hệ thống tệp APFS (`totalFileAllocatedSizeKey`).
* Tự động sắp xếp thư mục từ lớn nhất đến nhỏ nhất kèm thanh tỷ lệ phần trăm dung lượng trực quan, breadcrumb gọn gàng, và thao tác nhanh (**Mở trong Finder** / **Chuyển vào Thùng Rác**).
* **Bộ lọc thông minh tức thì**:
  * **Tệp lớn (>500MB)**: Gom nhóm các tệp video, file nén, disk images (`.dmg`, `.iso`)...
  * **Tệp khổng lồ (>2GB)**: Phát hiện ngay lập tức các tệp chiếm dụng bộ nhớ nghiêm trọng nhất.

### 3. 📚 Quản Lý Thư Viện Lập Trình & AI Models
* Quét và thống kê dung lượng các gói cài đặt & mô hình AI cục bộ: **Ollama**, **LM Studio**, **HuggingFace Hub**, **Jan**, **Homebrew**, **npm / pnpm / yarn**, **Python pip**, **Docker**, **CocoaPods / Xcode DerivedData**...
* Hỗ trợ gỡ bỏ an toàn thông qua lệnh CLI chuẩn hoặc chuyển vào Thùng Rác, kiểm duyệt qua SafetyGuard trước khi thực thi.

### 4. 🛡️ Hàng Rào An Toàn Tuyệt Đối (SafetyGuard Engine)
* **Danh sách trắng bất khả xâm phạm (Hardcoded System Whitelist)**:
  * Toàn bộ các đường dẫn được bảo vệ bởi SIP (System Integrity Protection): `/System`, `/usr`, `/bin`, `/sbin`, `/private/var/vm` (swapfile, sleepimage của macOS kernel), `/private/var/db`, `/private/etc`, `/Library/Apple`.
  * Toàn bộ ứng dụng hệ thống của Apple: Các ứng dụng có Bundle ID `com.apple.*` trong `/System/Applications` (Finder, Safari, System Settings, Terminal...).
  * Dữ liệu bảo mật cốt lõi người dùng: `~/.ssh`, `~/Library/Keychains`, `~/Library/Accounts`.
* **Cơ chế khoá trên giao diện**:
  * Hiển thị biểu tượng khiên bảo vệ 🛡️ màu tím.
  * **Nút Xoá và Hộp kiểm bị VÔ HIỆU HÓA HOÀN TOÀN (Disabled)** đối với mọi tệp/app hệ thống để loại trừ 100% rủi ro làm hỏng macOS.

### 5. ♻️ Chuẩn Xoá An Toàn Apple (Safe Trash Protocol)
* 100% thao tác xoá file được thực hiện thông qua `FileManager.default.trashItem(at:resultingItemURL:)`.
* Toàn bộ ứng dụng và tệp tàn dư được đưa nguyên vẹn vào **Thùng Rác (Trash)** của macOS.
* Người dùng có thể click chuột phải trong Trash và chọn **"Put Back" (Khôi phục)** về đúng vị trí cũ bất cứ lúc nào nếu lỡ tay.

---

## 💻 Yêu Cầu Hệ Thống
* **Hệ điều hành:** macOS 14.0 (Sonoma) hoặc macOS 15.0 (Sequoia) trở lên.
* **Kiến trúc chip:** Apple Silicon (M1, M2, M3, M4...) hoặc Intel `x86_64`.
* **Môi trường lập trình (để build):**
  * Xcode 15/16 hoặc Command Line Tools (`xcode-select --install`).
  * Swift 6.0+.

---

## 🛠️ Hướng Dẫn Build & Đóng Gói Từ A Đến Z

### Bước 1: Mở Terminal và di chuyển vào thư mục dự án
```bash
cd mac-app-cleaner
```

### Bước 2: Chạy kiểm thử tự động (Unit Tests)
Đảm bảo toàn bộ 95 bài kiểm thử tự động về cơ chế bảo vệ an toàn, dò tìm tàn dư, cache cây ổ đĩa, AI Model scanners và phân tích dung lượng đều vượt qua:
```bash
swift test
```
*Kết quả kỳ vọng: `Executed 95 tests, with 0 failures`.*

---

### Cách 1: Đóng gói thành File Ứng Dụng `.app` & `.dmg` (Khuyến Nghị)

Dự án đã tích hợp sẵn script tự động hoá biên dịch bản tối ưu (`release`), tạo bundle macOS chuẩn (`Info.plist`, `AppIcon.icns`, `PkgInfo`) và ký mã Ad-hoc:

```bash
# Đóng gói thành build/MacAppCleaner.app
./scripts/build-app.sh

# (Tuỳ chọn) Đóng gói thêm bộ cài đặt kéo-thả build/MacAppCleaner.dmg
./scripts/build-dmg.sh
```

**Cài đặt / Build đè lên bản hiện tại trong `/Applications`:**
```bash
./scripts/build-app.sh && rm -rf /Applications/MacAppCleaner.app && cp -R build/MacAppCleaner.app /Applications/ && open /Applications/MacAppCleaner.app
```

---

### Cách 2: Chạy trực tiếp từ dòng lệnh (Dành cho Lập trình viên)
Nếu muốn khởi chạy nhanh trong lúc code hoặc debug:
```bash
swift run MacAppCleaner
```

---

### Cách 3: Mở & Phát Triển Bằng Xcode
Dự án sử dụng chuẩn **Swift Package Manager**, không cần cài đặt thêm CocoaPods hay Carthage:
```bash
open Package.swift
```
1. Xcode sẽ tự động nạp toàn bộ cấu trúc dự án.
2. Trên thanh toolbar đỉnh của Xcode, chọn Scheme **`MacAppCleaner`** và đích là **`My Mac`**.
3. Nhấn tổ hợp phím **`Cmd + R`** để Build & Run, hoặc **`Cmd + U`** để chạy bộ Test Suite.

---

## 🔑 Cấp Quyền Full Disk Access (FDA) để Quét Toàn Diện

Mặc định, cơ chế Sandbox và bảo mật của macOS giới hạn quyền truy cập vào các thư mục như `~/Library/Containers` (dữ liệu của các app tải từ App Store) hoặc `~/Library/Safari`. Để `MacAppCleaner` có thể quét sạch 100% tệp tàn dư:

1. Mở **Cài đặt hệ thống (System Settings)** trên máy Mac.
2. Vào mục **Quyền riêng tư & Bảo mật (Privacy & Security)** > **Toàn quyền truy cập ổ đĩa (Full Disk Access)**.
3. Bấm vào dấu `+`, chọn tệp `MacAppCleaner.app` và gạt công tắc sang trạng thái **Bật (Enabled)**.
*(Ứng dụng cũng có sẵn nút bấm mở nhanh cài đặt này ngay trên thanh banner đầu màn hình).*

---

## 📂 Cấu Trúc Mã Nguồn

```
mac-app-cleaner/
├── Package.swift                                      # Manifest cấu hình Swift Package (Swift 6.0)
├── scripts/
│   ├── build-app.sh                                   # Script đóng gói thành MacAppCleaner.app
│   ├── build-dmg.sh                                   # Script đóng gói bộ cài MacAppCleaner.dmg
│   └── generate-app-icon.swift                        # Script tạo AppIcon.icns & AppIcon.png
├── docs/
│   ├── images/                                        # Ảnh giao diện hiển thị trong README
│   │   ├── screenshot-uninstaller.png
│   │   ├── screenshot-disk-analyzer.png
│   │   └── screenshot-libraries.png
│   └── superpowers/                                   # Tài liệu thiết kế (specs) & kế hoạch (plans)
├── Sources/
│   ├── MacAppCleaner/                                 # GUI Target (SwiftUI)
│   │   ├── MacAppCleanerApp.swift                     # Điểm khởi chạy @main App
│   │   ├── Resources/
│   │   │   ├── AppIcon.png                            # Biểu tượng ứng dụng
│   │   │   └── AppIcon.icns                           # Icon bundle cho macOS
│   │   ├── ViewModels/
│   │   │   ├── AppUninstallerViewModel.swift          # Quản lý gỡ app & quét tàn dư
│   │   │   ├── DiskAnalyzerViewModel.swift            # Quản lý phân tích dung lượng & cache cây
│   │   │   └── LibraryManagerViewModel.swift          # Quản lý thư viện dev & AI Models
│   │   └── Views/
│   │       ├── MainView.swift                         # Layout chính NavigationSplitView
│   │       ├── Uninstaller/                           # Các màn hình gỡ ứng dụng
│   │       ├── DiskAnalyzer/                          # Các màn hình phân tích ổ đĩa
│   │       ├── Libraries/                             # Các màn hình quản lý thư viện & AI Models
│   │       └── Components/                            # RowActionButton, AppIconView, PermissionBanner...
│   └── MacAppCleanerKit/                              # Core Logic Library Target
│       ├── Models/                                    # InstalledApp, DiskItem, DiskNavigationStack, LibraryItem...
│       ├── Services/                                  # DiskScanner, ResidualScanner, AppCache, SafetyGuard, Trash...
│       └── Extensions/                                # ByteCountFormatter+Ext
└── Tests/
    └── MacAppCleanerTests/                            # 95 Unit Tests toàn diện (SafetyGuard, Scanners, Cache, Navigation...)
```

---

## ⚖️ Giấy Phép & Bản Quyền
Dự án được phát triển cho mục đích quản trị hệ thống và dọn dẹp máy tính cá nhân. Thiết kế tuân thủ nghiêm ngặt các nguyên tắc Apple Human Interface Guidelines và triết lý an toàn dữ liệu.
