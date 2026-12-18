//
//  HybridLiveOTAWebView.swift
//  SmartGimbalPro
//
//  Hướng 1 — Hybrid Live OTA (WKWebView + Native Swift Bridge).
//  UI & luồng màn hình chạy trực tiếp từ Vercel (/mobile-app), tự động cập nhật
//  mà không cần build lại Xcode; đồng bộ dữ liệu thật qua Supabase & điều khiển Camera/BLE native.
//

import SwiftUI
import WebKit
import UIKit

struct HybridLiveOTAShellView: View {
    @ObservedObject var store: SupabaseModuleStore
    @ObservedObject var ble: BLEGimbalManager
    @ObservedObject var camera: CameraService

    let onOpenCamera: () -> Void
    let onOpenGallery: () -> Void
    let onOpenBlePairing: () -> Void
    let onOpenCalibration: () -> Void
    let onSwitchToNative: () -> Void

    @State private var reloadTrigger: Int = 0
    @State private var isLoading: Bool = true
    @State private var loadError: String? = nil

    private let reloadNotification = NotificationCenter.default.publisher(for: Notification.Name("TFlowReloadLiveOtaUI"))

    private var targetOtaURL: URL {
        let baseStr = store.otaManifest?.url ?? "https://tflow-tech.vercel.app/mobile-app"
        let version = store.otaManifest?.version ?? store.currentLoadedOtaVersion
        var components = URLComponents(string: baseStr) ?? URLComponents(string: "https://tflow-tech.vercel.app/mobile-app")!
        components.queryItems = [
            URLQueryItem(name: "ota_v", value: version),
            URLQueryItem(name: "r", value: "\(reloadTrigger)")
        ]
        return components.url ?? URL(string: "https://tflow-tech.vercel.app/mobile-app")!
    }

    private var serializedStateJSON: String {
        let userDict: [String: Any] = [
            "fullName": store.currentUser.fullName,
            "email": store.currentUser.email,
            "phone": store.currentUser.phone,
            "address": store.currentUser.address,
            "city": store.currentUser.city,
            "gimbalSerial": store.currentUser.gimbalSerial,
            "warrantyDays": store.currentUser.warrantyDays
        ]
        let bleDict: [String: Any] = [
            "isConnected": ble.isConnected,
            "deviceName": ble.connectedPeripheralName.isEmpty ? store.deviceName : ble.connectedPeripheralName,
            "battery": ble.isConnected ? ble.batteryLevel : store.deviceBattery,
            "firmware": ble.firmwareVersion.isEmpty ? store.deviceFirmware : ble.firmwareVersion,
            "gimbalMode": ble.gimbalMode,
            "smoothPan": ble.smoothPan,
            "smoothTilt": ble.smoothTilt,
            "smoothRoll": ble.smoothRoll,
            "joystickDeadzone": ble.joystickDeadzone
        ]
        let camDict: [String: Any] = [
            "count": camera.capturedMedia.count,
            "photos": camera.realPhotoCount,
            "videos": camera.realVideoCount,
            "storage": camera.totalLibraryStorageBytesFormatted,
            "isProMode": camera.isProMode
        ]
        let otaDict: [String: Any] = [
            "loadedVersion": store.currentLoadedOtaVersion,
            "latestVersion": store.otaManifest?.version ?? store.currentLoadedOtaVersion,
            "hasPendingUpdate": store.hasPendingOtaUpdate,
            "notes": store.otaManifest?.notes ?? ""
        ]
        let root: [String: Any] = [
            "user": userDict,
            "isAdmin": store.isAdmin,
            "tier": store.userTier,
            "modules": store.modules,
            "ble": bleDict,
            "cameraStats": camDict,
            "ota": otaDict
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: root),
              let json = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return json
    }

    var body: some View {
        ZStack {
            HybridLiveOTAWebView(
                url: targetOtaURL,
                stateJSON: serializedStateJSON,
                reloadTrigger: reloadTrigger,
                store: store,
                ble: ble,
                camera: camera,
                onOpenCamera: onOpenCamera,
                onOpenGallery: onOpenGallery,
                onOpenBlePairing: onOpenBlePairing,
                onOpenCalibration: onOpenCalibration,
                onSwitchToNative: onSwitchToNative,
                onReloadOta: performHardOtaReload,
                onLoadingChanged: { loading, err in
                    isLoading = loading
                    loadError = err
                    if !loading && err == nil, let latest = store.otaManifest?.version {
                        store.markOtaVersionLoaded(latest)
                    }
                }
            )
            .ignoresSafeArea()

            if isLoading {
                VStack(spacing: 10) {
                    ProgressView()
                        .scaleEffect(1.1)
                        .tint(Color(red: 1.0, green: 0.84, blue: 0.04))
                    Text("Đang đồng bộ giao diện Live OTA...")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if let err = loadError {
                offlineFallbackOverlay(message: err)
            }
        }
        .onReceive(reloadNotification) { _ in
            performHardOtaReload()
        }
    }

    private func offlineFallbackOverlay(message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 42, weight: .semibold))
                .foregroundColor(Color(UIColor.systemOrange))
            Text("Không tải được Live OTA")
                .font(.system(size: 19, weight: .bold))
            Text(message)
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            HStack(spacing: 12) {
                Button("Thử lại") {
                    loadError = nil
                    performHardOtaReload()
                }
                .buttonStyle(.borderedProminent)

                Button("Dùng giao diện gốc") {
                    onSwitchToNative()
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
    }

    private func performHardOtaReload() {
        HybridLiveOTAWebView.clearWebCache {
            store.checkOtaManifest()
            reloadTrigger += 1
        }
    }
}

struct HybridLiveOTAWebView: UIViewRepresentable {
    let url: URL
    let stateJSON: String
    let reloadTrigger: Int

    let store: SupabaseModuleStore
    let ble: BLEGimbalManager
    let camera: CameraService

    let onOpenCamera: () -> Void
    let onOpenGallery: () -> Void
    let onOpenBlePairing: () -> Void
    let onOpenCalibration: () -> Void
    let onSwitchToNative: () -> Void
    let onReloadOta: () -> Void
    let onLoadingChanged: (Bool, String?) -> Void

    static func clearWebCache(completion: @escaping () -> Void) {
        let types = Set([WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache])
        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) {
            DispatchQueue.main.async {
                completion()
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let contentController = WKUserContentController()
        contentController.add(context.coordinator, name: "tflowNative")

        let config = WKWebViewConfiguration()
        config.userContentController = contentController
        config.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = true

        context.coordinator.lastReloadTrigger = reloadTrigger
        context.coordinator.lastLoadedBaseURL = Self.baseEndpointKey(url)
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        webView.load(request)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        let currentBase = Self.baseEndpointKey(url)
        if context.coordinator.lastReloadTrigger != reloadTrigger || context.coordinator.lastLoadedBaseURL != currentBase {
            context.coordinator.lastReloadTrigger = reloadTrigger
            context.coordinator.lastLoadedBaseURL = currentBase
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            webView.load(request)
            return
        }
        if context.coordinator.lastPushedStateJSON != stateJSON {
            context.coordinator.pushState(stateJSON, into: webView)
        }
    }

    private static func baseEndpointKey(_ url: URL) -> String {
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        comps?.query = nil
        comps?.fragment = nil
        return comps?.string ?? url.absoluteString
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: HybridLiveOTAWebView
        var lastReloadTrigger: Int = -1
        var lastLoadedBaseURL: String = ""
        var lastPushedStateJSON: String = ""

        init(_ parent: HybridLiveOTAWebView) {
            self.parent = parent
        }

        func pushState(_ json: String, into webView: WKWebView) {
            lastPushedStateJSON = json
            let js = "window.__tflowReceiveNativeState && window.__tflowReceiveNativeState(\(json));"
            DispatchQueue.main.async {
                webView.evaluateJavaScript(js, completionHandler: nil)
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.onLoadingChanged(true, nil)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.onLoadingChanged(false, nil)
                self.pushState(self.parent.stateJSON, into: webView)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if let http = navigationResponse.response as? HTTPURLResponse,
               navigationResponse.isForMainFrame,
               http.statusCode >= 400 {
                decisionHandler(.cancel)
                DispatchQueue.main.async {
                    self.parent.onLoadingChanged(false, "Máy chủ trả về mã HTTP \(http.statusCode)")
                }
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async {
                self.parent.onLoadingChanged(false, error.localizedDescription)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async {
                self.parent.onLoadingChanged(false, error.localizedDescription)
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "tflowNative",
                  let dict = message.body as? [String: Any],
                  let action = dict["action"] as? String else { return }

            DispatchQueue.main.async {
                switch action {
                case "openCamera":
                    if let isPro = dict["isPro"] as? Bool {
                        self.parent.camera.setCameraInterfaceMode(pro: isPro)
                    }
                    self.parent.onOpenCamera()
                case "setUiMode":
                    if let isPro = dict["isPro"] as? Bool {
                        self.parent.camera.setCameraInterfaceMode(pro: isPro)
                    }
                case "openGallery":
                    self.parent.onOpenGallery()
                case "openBlePairing":
                    self.parent.onOpenBlePairing()
                case "openCalibration":
                    self.parent.onOpenCalibration()
                case "switchToNativeMode":
                    self.parent.onSwitchToNative()
                case "reloadOta":
                    self.parent.onReloadOta()
                case "checkOta":
                    self.parent.store.checkOtaManifest()
                case "syncNow":
                    self.parent.store.syncWithCloud()
                case "logout":
                    self.parent.store.logout()
                case "setGimbalMode":
                    if let mode = dict["mode"] as? String {
                        self.parent.ble.setGimbalModeWithHaptic(mode)
                    }
                case "updateFoc":
                    let pan = (dict["pan"] as? NSNumber)?.doubleValue ?? (self.parent.ble.smoothPan * 100.0)
                    let tilt = (dict["tilt"] as? NSNumber)?.doubleValue ?? (self.parent.ble.smoothTilt * 100.0)
                    let damping = (dict["damping"] as? NSNumber)?.doubleValue ?? (self.parent.ble.smoothRoll * 100.0)
                    let deadzone = (dict["deadzone"] as? NSNumber)?.doubleValue ?? self.parent.ble.joystickDeadzone
                    self.parent.ble.smoothPan = max(0.01, min(1.0, pan / 100.0))
                    self.parent.ble.smoothTilt = max(0.01, min(1.0, tilt / 100.0))
                    self.parent.ble.smoothRoll = max(0.01, min(1.0, damping / 100.0))
                    self.parent.ble.joystickDeadzone = max(0.0, min(20.0, deadzone))
                    if dict["immediate"] as? Bool == true {
                        self.parent.store.pushGimbalSettings(
                            panSpeed: Int(pan.rounded()),
                            tiltSpeed: Int(tilt.rounded()),
                            damping: Int(damping.rounded()),
                            deadzone: Int(deadzone.rounded())
                        )
                    }
                case "updateProfile":
                    let cur = self.parent.store.currentUser
                    self.parent.store.updatePersonalProfile(
                        fullName: (dict["fullName"] as? String) ?? cur.fullName,
                        email: cur.email,
                        phone: (dict["phone"] as? String) ?? cur.phone,
                        address: cur.address,
                        city: cur.city,
                        district: cur.district,
                        shippingNotes: cur.shippingNotes,
                        jobTitle: cur.jobTitle,
                        cameraSetup: cur.cameraSetup,
                        gimbalSerial: (dict["gimbalSerial"] as? String) ?? cur.gimbalSerial
                    )
                case "toggleModule":
                    if self.parent.store.isAdmin, let idx = (dict["index"] as? NSNumber)?.intValue {
                        self.parent.store.toggleModule(at: idx)
                    }
                default:
                    break
                }
            }
        }
    }
}
