//
//  MainTabShellView.swift
//  SmartGimbalPro
//
//  T-Flow Pro S1 — Modular SwiftUI Architecture (iOS 16.0+)
//  Figma Node 96:3 — 20_splash, 26_home / 26_home_land, & 5-Tab Bottom Bar (with T-Flow Bot).
//

import SwiftUI
import UIKit
import Combine

// MARK: - =====================================================================
// 7. MAIN TAB NAVIGATION SHELL (FIGMA NODE 96:3 — 5 TABS + SPLASH + AUTH GATE)
// =====================================================================

struct MainTabShellView: View {
    @EnvironmentObject var store: SupabaseModuleStore
    @EnvironmentObject var ble: BLEGimbalManager
    @EnvironmentObject var camera: CameraService
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    @State private var showSplash: Bool = true
    @State private var showCameraStudio: Bool = false
    @State private var showNativeGallerySheet: Bool = false
    @State private var focPushWorkItem: DispatchWorkItem? = nil
    @State private var isApplyingCloudFoc: Bool = false
    @AppStorage("tflow_use_live_ota_ui") private var useLiveOtaUI: Bool = true

    private let focPollTimer = Timer.publish(every: 8, on: .main, in: .common).autoconnect()
    private let openCameraNotification = NotificationCenter.default.publisher(for: Notification.Name("TFlowOpenCameraStudio"))

    init() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor { trait in
            trait.userInterfaceStyle == .light
                ? UIColor(red: 0.97, green: 0.98, blue: 0.99, alpha: 0.96)
                : UIColor(red: 0.05, green: 0.05, blue: 0.07, alpha: 0.98)
        }
        appearance.shadowColor = UIColor { trait in
            trait.userInterfaceStyle == .light
                ? UIColor.black.withAlphaComponent(0.08)
                : UIColor.white.withAlphaComponent(0.08)
        }

        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    var body: some View {
        ZStack {
            if !store.isLoggedIn {
                AuthSignInGateView()
            } else {
                loggedInHostView
            }

            if showSplash {
                SplashLaunchScreenView()
                    .transition(.opacity)
                    .zIndex(999)
            }
        }
        .onAppear(perform: handleOnAppear)
        .onChange(of: store.currentUser.email) { _ in handleAccountSwitch() }
        .onChange(of: store.isLoggedIn) { loggedIn in
            camera.switchMediaAccount(email: loggedIn ? store.currentUser.email : "")
            store.resetGimbalSettingsSession()
            if loggedIn {
                store.syncWithCloud()
                store.fetchGimbalSettings()
                store.checkOtaManifest()
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                store.syncWithCloud()
                store.fetchGimbalSettings()
                store.checkOtaManifest()
            }
        }
        .onReceive(focPollTimer) { _ in
            store.fetchGimbalSettings()
        }
        .onChange(of: store.cloudGimbalSettings) { cfg in
            if let cfg = cfg { applyCloudFocSettings(cfg) }
        }
        .onChange(of: ble.smoothPan) { _ in scheduleFocPush() }
        .onChange(of: ble.smoothTilt) { _ in scheduleFocPush() }
        .onChange(of: ble.smoothRoll) { _ in scheduleFocPush() }
        .onChange(of: ble.joystickDeadzone) { _ in scheduleFocPush() }
        .onChange(of: camera.isProMode) { isPro in
            if !isPro && store.activeMainTab > 2 {
                store.activeMainTab = (store.activeMainTab == 4 ? 2 : 0)
            }
        }
        .onReceive(openCameraNotification) { _ in
            if store.isLoggedIn { showCameraStudio = true }
        }
    }

    private var loggedInHostView: some View {
        Group {
            if useLiveOtaUI {
                HybridLiveOTAShellView(
                    store: store,
                    ble: ble,
                    camera: camera,
                    onOpenCamera: { showCameraStudio = true },
                    onOpenGallery: { showNativeGallerySheet = true },
                    onOpenBlePairing: { store.showPairingModal = true },
                    onOpenCalibration: {
                        ble.startCoGCalibration()
                        ble.showCalibrationModal = true
                    },
                    onSwitchToNative: { useLiveOtaUI = false }
                )
            } else {
                authenticatedTabShell
            }
        }
        .fullScreenCover(isPresented: $showCameraStudio) {
            CameraStudioNativeView(onBackToHomeHub: { showCameraStudio = false })
                .environmentObject(store)
                .environmentObject(ble)
                .environmentObject(camera)
        }
        .sheet(isPresented: $showNativeGallerySheet) {
            MediaGallerySheetView(camera: camera, isEmbeddedTab: false)
        }
        .sheet(isPresented: $store.showPairingModal) { BLEPairingScanSheetView() }
        .sheet(isPresented: $store.showPermissionsModal) { SystemPermissionsSheetView() }
        .sheet(isPresented: $store.showSignInSheet) { AuthSignInGateView() }
        .sheet(isPresented: $store.showAiCopilotSheet) {
            TFlowAIChatAssistantView(
                isEmbeddedTab: false,
                onOpenCamera: {
                    store.showAiCopilotSheet = false
                    showCameraStudio = true
                }
            )
        }
        .sheet(isPresented: $ble.showCalibrationModal) {
            AutoCalibrationModalView(ble: ble)
        }
    }

    private var authenticatedTabShell: some View {
        TabView(selection: $store.activeMainTab) {
            HomeControlHubView(
                onOpenCamera: { showCameraStudio = true }
            )
            .tabItem { Label("Quay", systemImage: "camera.fill") }
            .tag(0)

            MediaGallerySheetView(camera: camera, isEmbeddedTab: true)
                .tabItem { Label("Thư viện", systemImage: "photo.on.rectangle") }
                .tag(1)

            if camera.isProMode {
                GimbalDeviceHubView()
                    .tabItem { Label("Thiết bị", systemImage: "gyroscope") }
                    .tag(2)

                TFlowAIChatAssistantView(
                    isEmbeddedTab: true,
                    onOpenCamera: { showCameraStudio = true }
                )
                .tabItem { Label("T-Flow Bot", systemImage: "sparkles") }
                .tag(3)

                UserProfilePermissionsView()
                    .tabItem { Label("Hồ sơ", systemImage: "person.crop.circle.fill") }
                    .tag(4)
            } else {
                BasicSettingsTabView()
                    .tabItem { Label("Cài đặt", systemImage: "gearshape.fill") }
                    .tag(2)
            }
        }
        .tint(Color(red: 0.98, green: 0.72, blue: 0.10))
        .toolbarBackground(
            colorScheme == .light
                ? Color(red: 0.97, green: 0.98, blue: 0.99).opacity(0.96)
                : Color(red: 0.05, green: 0.05, blue: 0.07).opacity(0.98),
            for: .tabBar
        )
        .toolbarBackground(.visible, for: .tabBar)
    }

    private func handleOnAppear() {
        camera.switchMediaAccount(email: store.isLoggedIn ? store.currentUser.email : "")
        if store.isLoggedIn {
            store.syncWithCloud()
            store.fetchGimbalSettings()
        }
        store.checkOtaManifest()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) {
            withAnimation(.easeOut(duration: 0.35)) {
                showSplash = false
            }
        }
    }

    private func handleAccountSwitch() {
        camera.switchMediaAccount(email: store.isLoggedIn ? store.currentUser.email : "")
        store.resetGimbalSettingsSession()
        store.fetchGimbalSettings()
    }

    private func applyCloudFocSettings(_ cfg: SupabaseModuleStore.CloudGimbalSettings) {
        isApplyingCloudFoc = true
        ble.smoothPan = max(0.01, min(1.0, Double(cfg.pan_speed) / 100.0))
        ble.smoothTilt = max(0.01, min(1.0, Double(cfg.tilt_speed) / 100.0))
        ble.smoothRoll = max(0.01, min(1.0, Double(cfg.damping) / 100.0))
        ble.joystickDeadzone = Double(cfg.deadzone)
        DispatchQueue.main.async {
            isApplyingCloudFoc = false
        }
    }

    private func scheduleFocPush() {
        guard !isApplyingCloudFoc, store.isLoggedIn else { return }
        focPushWorkItem?.cancel()
        let work = DispatchWorkItem {
            store.pushGimbalSettings(
                panSpeed: Int((ble.smoothPan * 100).rounded()),
                tiltSpeed: Int((ble.smoothTilt * 100).rounded()),
                damping: Int((ble.smoothRoll * 100).rounded()),
                deadzone: Int(ble.joystickDeadzone.rounded())
            )
        }
        focPushWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }
}

// MARK: - 20_splash_dark: Splash Boot Screen

private struct SplashLaunchScreenView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var pulseScale: CGFloat = 0.96

    private var accentYellow: Color {
        Color(red: 1.00, green: 0.84, blue: 0.04) // #FFD60A
    }

    var body: some View {
        ZStack {
            (colorScheme == .light ? Color(red: 0.96, green: 0.96, blue: 0.98) : Color.black)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: colorScheme == .light
                                    ? [Color.white, Color(red: 0.92, green: 0.92, blue: 0.95)]
                                    : [Color(red: 0.17, green: 0.17, blue: 0.18), Color(red: 0.08, green: 0.08, blue: 0.09)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 96, height: 96)
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .stroke(Color.primary.opacity(0.10), lineWidth: 1)
                        )
                        .shadow(color: accentYellow.opacity(0.16), radius: 20, y: 8)

                    ZStack {
                        Circle()
                            .stroke(accentYellow, lineWidth: 3)
                            .frame(width: 44, height: 44)
                        Circle()
                            .fill(accentYellow)
                            .frame(width: 12, height: 12)
                        Rectangle()
                            .fill(accentYellow)
                            .frame(width: 3, height: 10)
                            .offset(y: -25)
                        Rectangle()
                            .fill(accentYellow)
                            .frame(width: 3, height: 10)
                            .offset(y: 25)
                        Rectangle()
                            .fill(accentYellow)
                            .frame(width: 10, height: 3)
                            .offset(x: -25)
                        Rectangle()
                            .fill(accentYellow)
                            .frame(width: 10, height: 3)
                            .offset(x: 25)
                    }
                    .scaleEffect(pulseScale)
                }
                .padding(.bottom, 24)

                Text("Smart Gimbal")
                    .font(.system(size: 30, weight: .bold))
                    .tracking(-0.5)
                    .foregroundColor(.primary)

                Text("Hệ thống chống rung 3 trục điện ảnh")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(.secondary)
                    .padding(.top, 6)

                Spacer()

                VStack(spacing: 12) {
                    ProgressView()
                        .tint(accentYellow)
                        .scaleEffect(1.05)

                    Text("KHỞI TẠO HỆ THỐNG FOC 4.0")
                        .font(.system(size: 12, weight: .semibold))
                        .tracking(1.0)
                        .foregroundColor(.secondary)
                }
                .padding(.bottom, 54)
            }
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    pulseScale = 1.04
                }
            }
        }
    }
}

// MARK: - 26_home & 26_home_land: Trung Tâm Điều Khiển (Tab 0 Home Hub)

private struct HomeControlHubView: View {
    @EnvironmentObject var store: SupabaseModuleStore
    @EnvironmentObject var ble: BLEGimbalManager
    @EnvironmentObject var camera: CameraService
    @Environment(\.colorScheme) private var colorScheme

    var onOpenCamera: () -> Void

    @State private var selectedBasicPreset: String = "walk"
    private let accentYellow = Color(red: 1.00, green: 0.84, blue: 0.04) // #FFD60A

    private var surfaceBackground: Color {
        Color(UIColor.systemGroupedBackground)
    }

    private var cardBackground: Color {
        Color(UIColor.secondarySystemGroupedBackground)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let isLandscape = geo.size.width > geo.size.height

                if !camera.isProMode && !isLandscape {
                    // BASIC MODE: 1-Screen, Zero-Scroll, Top Display + Bottom Thumb Zone
                    VStack(spacing: 12) {
                        basicDisplayHeaderCard
                        Spacer(minLength: 8)
                        VStack(spacing: 12) {
                            modeSwitchPill
                            basicPresetRow
                            basicQuickPairRow
                            basicPrimaryLaunchButton
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(surfaceBackground.ignoresSafeArea())
                } else {
                    ScrollView(showsIndicators: false) {
                        if isLandscape {
                            HStack(alignment: .top, spacing: 18) {
                                VStack(alignment: .leading, spacing: 14) {
                                    headerTitleBlock(isLandscape: true)
                                    deviceHeroCard
                                    modeSwitchPill
                                    cameraLaunchButton
                                }
                                .frame(maxWidth: .infinity)

                                VStack(alignment: .leading, spacing: 16) {
                                    if camera.isProMode {
                                        templatesSection
                                        quickTipsSection
                                    } else {
                                        basicPresetRow
                                        basicQuickPairRow
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .padding(.horizontal, 20)
                            .padding(.top, 12)
                            .padding(.bottom, 28)
                        } else {
                            VStack(alignment: .leading, spacing: 14) {
                                headerTitleBlock(isLandscape: false)
                                deviceHeroCard
                                Spacer(minLength: 12)
                                modeSwitchPill
                                templatesSection
                                quickTipsSection
                                cameraLaunchButton
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 12)
                            .padding(.bottom, 24)
                            .frame(minHeight: geo.size.height)
                        }
                    }
                    .background(surfaceBackground.ignoresSafeArea())
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var basicDisplayHeaderCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("T-FLOW PRO")
                        .font(.system(size: 11.5, weight: .bold))
                        .tracking(0.8)
                        .foregroundColor(accentYellow)

                    Text("Sẵn sàng quay")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(.primary)
                }

                Spacer()

                HStack(spacing: 6) {
                    Circle()
                        .fill(ble.isConnected ? Color(UIColor.systemGreen) : Color(UIColor.systemOrange))
                        .frame(width: 8, height: 8)
                    Text(ble.isConnected ? "Đã kết nối • \(ble.batteryLevel)%" : "Chưa kết nối")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.primary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(cardBackground))
                .overlay(Capsule().stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 0.5))
            }

            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(UIColor.tertiarySystemFill))
                        .frame(width: 56, height: 68)
                    Image(systemName: "gyroscope")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundColor(accentYellow)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(ble.isConnected ? (ble.connectedPeripheralName.isEmpty ? "Smart Gimbal Pro" : ble.connectedPeripheralName) : "Chế độ Dễ Dùng (1 Tay)")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.primary)
                    Text(ble.isConnected
                         ? "Gimbal đã sẵn sàng. Chọn kiểu quay bên dưới và bấm Quay ngay."
                         : "Chạm Kết nối hoặc bấm Quay ngay để quay luôn bằng điện thoại.")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(cardBackground))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 0.5))
        }
    }

    private var modeSwitchPill: some View {
        HStack(spacing: 4) {
            modeSwitchButton(title: "Cơ bản", isSelected: !camera.isProMode) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    camera.setCameraInterfaceMode(pro: false)
                }
            }
            modeSwitchButton(title: "Nâng cao", isSelected: camera.isProMode) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    camera.setCameraInterfaceMode(pro: true)
                }
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(cardBackground))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 0.5))
    }

    private func modeSwitchButton(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: isSelected ? .bold : .semibold))
                .foregroundColor(isSelected ? .black : .secondary)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isSelected ? accentYellow : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    private var basicPresetRow: some View {
        HStack(spacing: 10) {
            basicPresetCard(id: "walk", icon: "figure.walk", title: "Đi bộ", subtitle: "Êm & tự nhiên") {
                selectedBasicPreset = "walk"
                ble.setGimbalModeWithHaptic("PF")
                ble.smoothPan = 0.60
                ble.smoothTilt = 0.50
                ble.smoothRoll = 0.75
                ble.joystickDeadzone = 5
            }
            basicPresetCard(id: "run", icon: "figure.run", title: "Chạy bộ", subtitle: "Bám nhanh") {
                selectedBasicPreset = "run"
                ble.setGimbalModeWithHaptic("Follow")
                ble.smoothPan = 0.85
                ble.smoothTilt = 0.75
                ble.smoothRoll = 0.45
                ble.joystickDeadzone = 3
            }
            basicPresetCard(id: "lock", icon: "lock.fill", title: "Giữ yên", subtitle: "Khóa góc") {
                selectedBasicPreset = "lock"
                ble.setGimbalModeWithHaptic("Lock")
                ble.smoothPan = 0.50
                ble.smoothTilt = 0.40
                ble.smoothRoll = 0.85
                ble.joystickDeadzone = 6
            }
        }
    }

    private func basicPresetCard(id: String, icon: String, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        let isActive = selectedBasicPreset == id
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                Text(title)
                    .font(.system(size: 13.5, weight: .bold))
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundColor(isActive ? .primary.opacity(0.85) : .secondary)
                    .lineLimit(1)
            }
            .foregroundColor(isActive ? accentYellow : .primary)
            .frame(maxWidth: .infinity)
            .frame(height: 80)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isActive ? accentYellow.opacity(0.16) : cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isActive ? accentYellow : Color(UIColor.separator).opacity(0.35), lineWidth: isActive ? 1.2 : 0.5)
            )
        }
        .buttonStyle(.plain)
    }

    private var basicQuickPairRow: some View {
        HStack(spacing: 10) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                store.showPairingModal = true
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .foregroundColor(Color(UIColor.systemBlue))
                    Text("Kết nối")
                }
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(cardBackground))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 0.5))
            }
            .buttonStyle(.plain)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                ble.startCoGCalibration()
                ble.showCalibrationModal = true
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "scope")
                        .foregroundColor(Color(UIColor.systemGreen))
                    Text("Cân bằng")
                }
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(cardBackground))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
        }
    }

    private var basicPrimaryLaunchButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            onOpenCamera()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "camera.fill")
                    .font(.system(size: 20, weight: .bold))
                Text("Quay ngay")
                    .font(.system(size: 18, weight: .bold))
            }
            .foregroundColor(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 60)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(accentYellow)
            )
            .shadow(color: accentYellow.opacity(0.28), radius: 14, y: 6)
        }
        .buttonStyle(.plain)
    }

    private func headerTitleBlock(isLandscape: Bool) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SMART GIMBAL")
                    .font(.system(size: 12, weight: .bold))
                    .tracking(0.8)
                    .foregroundColor(accentYellow)

                Text("Trung tâm điều khiển")
                    .font(.system(size: isLandscape ? 24 : 28, weight: .bold))
                    .foregroundColor(.primary)
            }

            Spacer()

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                store.activeMainTab = 3
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .bold))
                    Text("T-Flow Bot")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Capsule().fill(accentYellow))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 4)
    }

    private var deviceHeroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(ble.isConnected ? Color(UIColor.systemGreen) : Color(UIColor.systemOrange))
                            .frame(width: 8, height: 8)
                            .shadow(color: (ble.isConnected ? Color.green : Color.orange).opacity(0.65), radius: 4)

                        Text(ble.isConnected ? "ĐÃ KẾT NỐI" : "CHỜ GHÉP ĐÔI BLE")
                            .font(.system(size: 12, weight: .semibold))
                            .tracking(0.4)
                            .foregroundColor(ble.isConnected ? Color(UIColor.systemGreen) : Color(UIColor.systemOrange))
                    }

                    Text(ble.connectedPeripheralName.isEmpty ? "Smart Gimbal S1" : ble.connectedPeripheralName)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(.primary)

                    Text("Cân bằng 3 trục hoàn hảo • Khóa trục Tilt")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }

                Spacer()

                Button {
                    if !ble.isConnected {
                        store.showPairingModal = true
                    } else {
                        store.activeMainTab = 2
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(ble.isConnected ? "\(ble.batteryLevel)%" : "--%")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.primary)
                        Image(systemName: ble.isConnected ? "battery.75" : "antenna.radiowaves.left.and.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(ble.isConnected ? Color(UIColor.systemGreen) : accentYellow)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(UIColor.tertiarySystemFill))
                    )
                }
                .buttonStyle(.plain)
            }

            Divider()

            HStack {
                HStack(spacing: 4) {
                    Text("Chế độ:")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                    Text("Theo dõi \(ble.gimbalMode)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.primary)
                }

                Spacer()

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    store.activeMainTab = 2
                } label: {
                    HStack(spacing: 3) {
                        Text("Cài đặt thiết bị")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Color(UIColor.systemBlue))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 0.5)
        )
    }

    private var cameraLaunchButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            onOpenCamera()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "camera.fill")
                    .font(.system(size: 20, weight: .bold))
                Text(camera.isProMode ? "Mở Camera Pro 4K" : "Quay ngay")
                    .font(.system(size: 18, weight: .bold))
            }
            .foregroundColor(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(accentYellow)
            )
            .shadow(color: accentYellow.opacity(0.28), radius: 14, y: 6)
        }
        .buttonStyle(.plain)
    }

    private var templatesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("MẪU QUAY ĐIỆN ẢNH")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary)
                Spacer()
                Button {
                    onOpenCamera()
                } label: {
                    Text("Xem tất cả")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Color(UIColor.systemBlue))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            HStack(spacing: 12) {
                templateCard(
                    badge: "360°",
                    title: "Inception Roll",
                    subtitle: "Xoay ống kính vô cực",
                    colors: [Color(red: 0.25, green: 0.16, blue: 0.06), Color(red: 0.80, green: 0.52, blue: 0.10)],
                    symbol: "rotate.3d"
                ) {
                    ble.setGimbalModeWithHaptic("360°")
                    onOpenCamera()
                }

                templateCard(
                    badge: "ZOOM",
                    title: "Dolly Hitchcock",
                    subtitle: "Thu phóng quang học",
                    colors: [Color(red: 0.09, green: 0.20, blue: 0.36), Color(red: 0.18, green: 0.45, blue: 0.85)],
                    symbol: "camera.metering.center.weighted"
                ) {
                    ble.setGimbalModeWithHaptic("Follow")
                    camera.setZoom("2x")
                    ble.showToast("Cinema Template: Dolly Hitchcock Zoom")
                    onOpenCamera()
                }
            }
        }
    }

    private func templateCard(
        badge: String,
        title: String,
        subtitle: String,
        colors: [Color],
        symbol: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                        .frame(height: 100)
                        .overlay(
                            Image(systemName: symbol)
                                .font(.system(size: 38, weight: .light))
                                .foregroundColor(.white.opacity(0.32))
                                .offset(x: 26, y: 10)
                        )

                    Text(badge)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.60)))
                        .padding(8)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .padding(10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(cardBackground)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }

    private var quickTipsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("HƯỚNG DẪN & MẸO NHANH")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.secondary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    ble.showCalibrationModal = true
                } label: {
                    quickTipRow(
                        icon: "questionmark.circle",
                        iconBg: Color(UIColor.systemBlue),
                        title: "Cách cân bằng 3 trục vật lý",
                        subtitle: "Bảo vệ động cơ và tăng 2h pin"
                    )
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 56)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    camera.aiTrackingEnabled = true
                    onOpenCamera()
                } label: {
                    quickTipRow(
                        icon: "face.smiling",
                        iconBg: Color(UIColor.systemOrange),
                        title: "Sử dụng AI ActiveTrack 6.0",
                        subtitle: "Bám nét chủ thể khi di chuyển nhanh"
                    )
                }
                .buttonStyle(.plain)
            }
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 0.5)
            )
        }
    }

    private func quickTipRow(icon: String, iconBg: Color, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(iconBg)
                    .frame(width: 28, height: 28)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundColor(.primary)
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundColor(.secondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(UIColor.tertiaryLabel))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

// MARK: - Basic Mode Tab 2: Cài Đặt (1-Handed Thumb Zone, 4 Essential Items)

private struct BasicSettingsTabView: View {
    @EnvironmentObject var store: SupabaseModuleStore
    @EnvironmentObject var ble: BLEGimbalManager
    @EnvironmentObject var camera: CameraService

    private let accentYellow = Color(red: 1.00, green: 0.84, blue: 0.04)

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                // Top Display-Only Profile Summary
                VStack(alignment: .leading, spacing: 14) {
                    Text("Cài đặt")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundColor(.primary)

                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [accentYellow, Color(red: 1.00, green: 0.62, blue: 0.04)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 56, height: 56)
                            Text(store.currentUser.avatarInitials)
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(.black)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(store.currentUser.fullName.isEmpty ? "Thành viên T-Flow" : store.currentUser.fullName)
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            Text(store.currentUser.email.isEmpty ? "--" : store.currentUser.email)
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }

                        Spacer()
                    }
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(UIColor.secondarySystemGroupedBackground)))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 0.5))
                }

                Spacer(minLength: 8)

                // Bottom Thumb Zone: 4 Essential Items
                VStack(alignment: .leading, spacing: 10) {
                    Text("CHẾ ĐỘ GIAO DIỆN")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 4)

                    HStack(spacing: 4) {
                        modeToggleButton(title: "Cơ bản", isSelected: !camera.isProMode) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                camera.setCameraInterfaceMode(pro: false)
                            }
                        }
                        modeToggleButton(title: "Nâng cao", isSelected: camera.isProMode) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                camera.setCameraInterfaceMode(pro: true)
                            }
                        }
                    }
                    .padding(4)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(UIColor.secondarySystemGroupedBackground)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 0.5))

                    VStack(spacing: 0) {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            store.showPairingModal = true
                        } label: {
                            settingsRow(
                                icon: "dot.radiowaves.left.and.right",
                                iconBg: Color(UIColor.systemBlue),
                                title: "Kết nối Gimbal (Bluetooth)",
                                subtitle: ble.isConnected
                                    ? "Đã kết nối • Pin \(ble.batteryLevel)%"
                                    : "Chạm để ghép nối tay cầm"
                            )
                        }
                        .buttonStyle(.plain)

                        Divider().padding(.leading, 56)

                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            ble.startCoGCalibration()
                            ble.showCalibrationModal = true
                        } label: {
                            settingsRow(
                                icon: "scope",
                                iconBg: Color(UIColor.systemGreen),
                                title: "Cân bằng tự động 3 trục",
                                subtitle: "Chỉnh thẳng góc máy chỉ với 1 chạm"
                            )
                        }
                        .buttonStyle(.plain)

                        Divider()

                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            store.logout()
                        } label: {
                            Text("Đăng xuất tài khoản")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(Color(UIColor.systemRed))
                                .frame(maxWidth: .infinity, minHeight: 52)
                        }
                        .buttonStyle(.plain)
                    }
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(UIColor.secondarySystemGroupedBackground)))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 0.5))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func modeToggleButton(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: isSelected ? .bold : .semibold))
                .foregroundColor(isSelected ? .black : .secondary)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(isSelected ? accentYellow : Color.clear))
        }
        .buttonStyle(.plain)
    }

    private func settingsRow(icon: String, iconBg: Color, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(iconBg)
                    .frame(width: 30, height: 30)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundColor(.primary)
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(UIColor.tertiaryLabel))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}
