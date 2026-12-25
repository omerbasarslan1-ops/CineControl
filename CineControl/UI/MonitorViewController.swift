import UIKit

/// CineControl v4.0 — Real-Camera-First Pro Cinema Monitor (iOS 12.5.8 to iOS 26).
/// Adds USB-C/UVC live receiver, Canon PTP-over-USB control, real Sony Live View stream decoder,
/// one-tap Wi-Fi <-> USB-C toggle, AF half-press button, pulsing FULL-screen tally dot, and SIGPIPE fixes.
final class MonitorViewController: UIViewController {

    // MARK: - Transports & Engines
    private let canonPTPClient = CanonPTPIPClient()
    private let canonCCAPIClient = CCAPIClient()
    private let sonyClient = SonyAPIClient()
    private let panasonicClient = PanasonicAPIClient()
    private let fujiClient = FujifilmClient()
    private let usbClient = USBCameraClient()
    private let bleClient = BluetoothCameraClient()
    private let scopesEngine = VideoScopesEngine()

    private var activeWiFiTransport: CameraTransportProtocol {
        switch settings.brand {
        case .canon:
            return settings.canonProtocol == .ptpIP ? canonPTPClient : canonCCAPIClient
        case .sony: return sonyClient
        case .fujifilm: return fujiClient
        case .panasonic: return panasonicClient
        }
    }

    // MARK: - State
    private var settings = MonitorSettings.load()
    private var exposure = CameraExposureState()
    private var takeLog: [TakeLogEntry] = []
    private var testTimer: Timer?
    private var testPhase: CGFloat = 0
    private var recTimer: Timer?
    private var recSeconds = 0
    private var isAnalyzing = false
    private var currentZoom: CGFloat = 1.0
    private var hasReceivedRealFrame = false

    // MARK: - Views
    private let topBar = UIView()
    private let brandBadge = UILabel()
    private let statusDot = UIView()
    private let statusLabel = UILabel()
    private let thermalLabel = UILabel()
    private let batteryLabel = UILabel()
    private let tallyBadge = UILabel()
    private let quickUSBButton = UIButton(type: .system)
    private let fullScreenButton = UIButton(type: .system)
    private let reportButton = UIButton(type: .system)
    private let settingsButton = UIButton(type: .system)

    private let previewContainer = UIView()
    private let previewTransformView = UIView()
    private let previewImageView = UIImageView()
    private let zebraImageView = UIImageView()
    private let falseColorImageView = UIImageView()
    private let peakingImageView = UIImageView()
    private let guideOverlay = AspectGuideOverlayView()
    private let audioMeter = AudioMeterView()
    private let fullScreenTallyDot = UIView()

    private let waitingOverlay = UIView()
    private let waitingTitle = UILabel()
    private let waitingDetail = UILabel()
    private let retryButton = UIButton(type: .system)

    private let waveformView = WaveformView()
    private let histogramView = HistogramView()
    private let expStrip = UIStackView()

    private let fpsButton = ControlPillButton(caption: "FPS", value: "24p")
    private let shutterButton = ControlPillButton(caption: "SHUTTER", value: "1/50")
    private let apertureButton = ControlPillButton(caption: "IRIS", value: "f/2.8")
    private let isoButton = ControlPillButton(caption: "ISO", value: "800")
    private let wbButton = ControlPillButton(caption: "WB", value: "5600K")

    private let afButton = ControlPillButton(caption: "FOCUS", value: "AF")
    private let zebraToggle = ControlPillButton(caption: "ZEBRA", value: "95%")
    private let falseColorToggle = ControlPillButton(caption: "F.COLOR", value: "OFF")
    private let peakingToggle = ControlPillButton(caption: "PEAK", value: "OFF")
    private let scopeModeToggle = ControlPillButton(caption: "SCOPE", value: "LUMA")
    private let guideToggle = ControlPillButton(caption: "GUIDE", value: "16:9")
    private let anamorphicToggle = ControlPillButton(caption: "DESQZ", value: "1.0x")

    private let recordButton = UIButton(type: .custom)
    private let recordInner = UIView()

    private let mainStack = UIStackView()
    private let rightRailStack = UIStackView()
    private let bottomScopesStack = UIStackView()
    private var scopeHeightConstraint: NSLayoutConstraint?

    override var prefersStatusBarHidden: Bool { return true }
    override var prefersHomeIndicatorAutoHidden: Bool { return true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = MonitorPalette.background

        canonPTPClient.delegate = self
        canonCCAPIClient.delegate = self
        sonyClient.delegate = self
        panasonicClient.delegate = self
        fujiClient.delegate = self
        usbClient.delegate = self
        bleClient.delegate = self

        syncExposureWithBrand()
        buildUI()
        wireActions()
        applyTransformAndToggles()
        applyLayout(for: view.bounds.size)
        updateThermalBadge()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(updateThermalBadge),
            name: ProcessInfo.thermalStateDidChangeNotification,
            object: nil
        )
        startCurrentMode()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { _ in
            self.applyLayout(for: size)
        })
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        testTimer?.invalidate()
        recTimer?.invalidate()
        stopAllTransports()
    }

    private func buildUI() {
        topBar.backgroundColor = MonitorPalette.surface
        topBar.layer.borderColor = MonitorPalette.border.cgColor
        topBar.layer.borderWidth = 1
        topBar.layer.cornerRadius = 8
        topBar.translatesAutoresizingMaskIntoConstraints = false

        brandBadge.font = MonitorPalette.monoFont(size: 10, weight: .bold)
        brandBadge.textColor = .white
        brandBadge.textAlignment = .center
        brandBadge.layer.cornerRadius = 4
        brandBadge.clipsToBounds = true
        brandBadge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            brandBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
            brandBadge.heightAnchor.constraint(equalToConstant: 20)
        ])

        statusDot.layer.cornerRadius = 4.5
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            statusDot.widthAnchor.constraint(equalToConstant: 9),
            statusDot.heightAnchor.constraint(equalToConstant: 9)
        ])

        statusLabel.font = MonitorPalette.monoFont(size: 10.5, weight: .bold)
        statusLabel.textColor = MonitorPalette.textPrimary

        thermalLabel.font = MonitorPalette.monoFont(size: 9.5, weight: .bold)
        thermalLabel.textColor = MonitorPalette.accentGreen

        batteryLabel.font = MonitorPalette.monoFont(size: 10, weight: .bold)
        batteryLabel.textColor = MonitorPalette.accentGreen

        tallyBadge.text = "STBY 00:00:00"
        tallyBadge.font = MonitorPalette.monoFont(size: 11.5, weight: .bold)
        tallyBadge.textColor = MonitorPalette.textPrimary
        tallyBadge.textAlignment = .center
        tallyBadge.backgroundColor = MonitorPalette.surfaceElevated
        tallyBadge.layer.cornerRadius = 6
        tallyBadge.clipsToBounds = true
        tallyBadge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            tallyBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 110),
            tallyBadge.heightAnchor.constraint(equalToConstant: 26)
        ])

        styleHeaderButton(quickUSBButton, title: "USB-C", color: MonitorPalette.accentCyan)
        styleHeaderButton(fullScreenButton, title: "FULL", color: MonitorPalette.textPrimary)
        styleHeaderButton(reportButton, title: "RPT 0", color: MonitorPalette.accentCyan)
        styleHeaderButton(settingsButton, title: "CONFIG", color: MonitorPalette.accentAmber)

        let leftHUD = UIStackView(arrangedSubviews: [brandBadge, statusDot, statusLabel, thermalLabel])
        leftHUD.axis = .horizontal; leftHUD.alignment = .center; leftHUD.spacing = 6

        let rightHUD = UIStackView(arrangedSubviews: [batteryLabel, quickUSBButton, fullScreenButton, reportButton, settingsButton])
        rightHUD.axis = .horizontal; rightHUD.alignment = .center; rightHUD.spacing = 5

        let topContent = UIStackView(arrangedSubviews: [leftHUD, tallyBadge, rightHUD])
        topContent.axis = .horizontal
        topContent.alignment = .center
        topContent.distribution = .equalSpacing
        topContent.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(topContent)

        NSLayoutConstraint.activate([
            topBar.heightAnchor.constraint(equalToConstant: 40),
            topContent.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 10),
            topContent.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -10),
            topContent.centerYAnchor.constraint(equalTo: topBar.centerYAnchor)
        ])

        previewContainer.backgroundColor = .black
        previewContainer.layer.cornerRadius = 10
        previewContainer.layer.borderWidth = 2
        previewContainer.layer.borderColor = MonitorPalette.border.cgColor
        previewContainer.clipsToBounds = true
        previewContainer.isUserInteractionEnabled = true

        previewTransformView.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.addSubview(previewTransformView)
        pin(previewTransformView, to: previewContainer)

        for iv in [previewImageView, falseColorImageView, zebraImageView, peakingImageView] {
            iv.contentMode = .scaleAspectFit
            iv.translatesAutoresizingMaskIntoConstraints = false
            previewTransformView.addSubview(iv)
            pin(iv, to: previewTransformView)
        }

        waitingOverlay.backgroundColor = UIColor(red: 0.04, green: 0.05, blue: 0.06, alpha: 0.90)
        waitingOverlay.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.addSubview(waitingOverlay)
        pin(waitingOverlay, to: previewContainer)

        waitingTitle.font = MonitorPalette.monoFont(size: 16, weight: .bold)
        waitingTitle.textColor = MonitorPalette.textPrimary
        waitingTitle.textAlignment = .center

        waitingDetail.font = UIFont.systemFont(ofSize: 12.5)
        waitingDetail.textColor = MonitorPalette.textMuted
        waitingDetail.textAlignment = .center
        waitingDetail.numberOfLines = 0

        retryButton.setTitle("RETRY CONNECTION", for: .normal)
        retryButton.titleLabel?.font = MonitorPalette.monoFont(size: 12, weight: .bold)
        retryButton.setTitleColor(.black, for: .normal)
        retryButton.backgroundColor = MonitorPalette.accentAmber
        retryButton.layer.cornerRadius = 8
        retryButton.contentEdgeInsets = UIEdgeInsets(top: 10, left: 18, bottom: 10, right: 18)

        let waitStack = UIStackView(arrangedSubviews: [waitingTitle, waitingDetail, retryButton])
        waitStack.axis = .vertical
        waitStack.alignment = .center
        waitStack.spacing = 12
        waitStack.translatesAutoresizingMaskIntoConstraints = false
        waitingOverlay.addSubview(waitStack)
        NSLayoutConstraint.activate([
            waitStack.centerXAnchor.constraint(equalTo: waitingOverlay.centerXAnchor),
            waitStack.centerYAnchor.constraint(equalTo: waitingOverlay.centerYAnchor),
            waitStack.leadingAnchor.constraint(greaterThanOrEqualTo: waitingOverlay.leadingAnchor, constant: 24),
            waitStack.trailingAnchor.constraint(lessThanOrEqualTo: waitingOverlay.trailingAnchor, constant: -24)
        ])

        guideOverlay.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.addSubview(guideOverlay)
        pin(guideOverlay, to: previewContainer)

        fullScreenTallyDot.backgroundColor = MonitorPalette.accentRed
        fullScreenTallyDot.layer.cornerRadius = 7
        fullScreenTallyDot.isHidden = true
        fullScreenTallyDot.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.addSubview(fullScreenTallyDot)
        NSLayoutConstraint.activate([
            fullScreenTallyDot.topAnchor.constraint(equalTo: previewContainer.topAnchor, constant: 14),
            fullScreenTallyDot.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor, constant: -14),
            fullScreenTallyDot.widthAnchor.constraint(equalToConstant: 14),
            fullScreenTallyDot.heightAnchor.constraint(equalToConstant: 14)
        ])

        audioMeter.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.addSubview(audioMeter)
        NSLayoutConstraint.activate([
            audioMeter.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor, constant: 10),
            audioMeter.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor, constant: -10),
            audioMeter.widthAnchor.constraint(equalToConstant: 96),
            audioMeter.heightAnchor.constraint(equalToConstant: 20)
        ])

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(resetZoom))
        doubleTap.numberOfTapsRequired = 2
        let singleTap = UITapGestureRecognizer(target: self, action: #selector(toggleFullScreen))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        previewContainer.addGestureRecognizer(pinch)
        previewContainer.addGestureRecognizer(doubleTap)
        previewContainer.addGestureRecognizer(singleTap)

        expStrip.axis = .horizontal
        expStrip.spacing = 6
        expStrip.distribution = .fillEqually
        [fpsButton, shutterButton, apertureButton, isoButton, wbButton].forEach { expStrip.addArrangedSubview($0) }

        bottomScopesStack.axis = .horizontal
        bottomScopesStack.spacing = 8
        bottomScopesStack.distribution = .fillEqually
        bottomScopesStack.addArrangedSubview(waveformView)
        bottomScopesStack.addArrangedSubview(histogramView)
        scopeHeightConstraint = bottomScopesStack.heightAnchor.constraint(equalToConstant: 108)
        scopeHeightConstraint?.isActive = true

        recordButton.backgroundColor = UIColor(white: 0.14, alpha: 1.0)
        recordButton.layer.cornerRadius = 32
        recordButton.layer.borderWidth = 3
        recordButton.layer.borderColor = MonitorPalette.textPrimary.cgColor
        recordButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            recordButton.widthAnchor.constraint(equalToConstant: 64),
            recordButton.heightAnchor.constraint(equalToConstant: 64)
        ])
        recordInner.backgroundColor = MonitorPalette.accentRed
        recordInner.layer.cornerRadius = 21
        recordInner.isUserInteractionEnabled = false
        recordInner.translatesAutoresizingMaskIntoConstraints = false
        recordButton.addSubview(recordInner)
        NSLayoutConstraint.activate([
            recordInner.centerXAnchor.constraint(equalTo: recordButton.centerXAnchor),
            recordInner.centerYAnchor.constraint(equalTo: recordButton.centerYAnchor),
            recordInner.widthAnchor.constraint(equalToConstant: 42),
            recordInner.heightAnchor.constraint(equalToConstant: 42)
        ])

        let recWrap = UIView()
        recWrap.translatesAutoresizingMaskIntoConstraints = false
        recWrap.addSubview(recordButton)
        NSLayoutConstraint.activate([
            recordButton.centerXAnchor.constraint(equalTo: recWrap.centerXAnchor),
            recordButton.centerYAnchor.constraint(equalTo: recWrap.centerYAnchor),
            recWrap.heightAnchor.constraint(greaterThanOrEqualToConstant: 70)
        ])

        afButton.activeColor = MonitorPalette.accentCyan
        let row0 = UIStackView(arrangedSubviews: [afButton, scopeModeToggle])
        row0.axis = .horizontal; row0.spacing = 6; row0.distribution = .fillEqually
        let row1 = UIStackView(arrangedSubviews: [zebraToggle, falseColorToggle])
        row1.axis = .horizontal; row1.spacing = 6; row1.distribution = .fillEqually
        let row2 = UIStackView(arrangedSubviews: [peakingToggle, guideToggle])
        row2.axis = .horizontal; row2.spacing = 6; row2.distribution = .fillEqually
        let row3 = UIStackView(arrangedSubviews: [anamorphicToggle])
        row3.axis = .horizontal; row3.spacing = 6; row3.distribution = .fillEqually

        falseColorToggle.activeColor = MonitorPalette.accentMagenta
        peakingToggle.activeColor = MonitorPalette.accentGreen
        scopeModeToggle.activeColor = MonitorPalette.accentCyan

        rightRailStack.axis = .vertical
        rightRailStack.spacing = 6
        rightRailStack.addArrangedSubview(recWrap)
        rightRailStack.addArrangedSubview(row0)
        rightRailStack.addArrangedSubview(row1)
        rightRailStack.addArrangedSubview(row2)
        rightRailStack.addArrangedSubview(row3)
        rightRailStack.widthAnchor.constraint(greaterThanOrEqualToConstant: 158).isActive = true

        let centerCol = UIStackView(arrangedSubviews: [previewContainer, expStrip, bottomScopesStack])
        centerCol.axis = .vertical
        centerCol.spacing = 6

        mainStack.axis = .horizontal
        mainStack.spacing = 8
        mainStack.addArrangedSubview(centerCol)
        mainStack.addArrangedSubview(rightRailStack)

        let root = UIStackView(arrangedSubviews: [topBar, mainStack])
        root.axis = .vertical
        root.spacing = 6
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: safe.topAnchor, constant: 6),
            root.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 8),
            root.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -8),
            root.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -6)
        ])
    }

    private func styleHeaderButton(_ btn: UIButton, title: String, color: UIColor) {
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = MonitorPalette.monoFont(size: 10, weight: .bold)
        btn.setTitleColor(color, for: .normal)
        btn.backgroundColor = color.withAlphaComponent(0.14)
        btn.layer.cornerRadius = 6
        btn.layer.borderWidth = 1
        btn.layer.borderColor = color.withAlphaComponent(0.45).cgColor
        btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 7, bottom: 5, right: 7)
    }

    private func pin(_ child: UIView, to parent: UIView) {
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: parent.topAnchor),
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
        ])
    }

    private func applyLayout(for size: CGSize) {
        let isFull = settings.layoutMode == .fullScreen
        topBar.isHidden = isFull
        expStrip.isHidden = isFull
        rightRailStack.isHidden = isFull
        bottomScopesStack.isHidden = isFull || (!settings.showWaveform && !settings.showHistogram)
        fullScreenButton.setTitle(isFull ? "HUD" : "FULL", for: .normal)
        fullScreenTallyDot.isHidden = !(isFull && exposure.isRecording)

        let isPortrait = size.height > size.width
        let aspect = max(size.width, size.height) / max(1, min(size.width, size.height))
        let isIPadLike = UIDevice.current.userInterfaceIdiom == .pad || aspect < 1.55

        if isPortrait {
            mainStack.axis = .vertical
            rightRailStack.axis = .horizontal
            scopeHeightConstraint?.constant = 90
        } else {
            mainStack.axis = .horizontal
            rightRailStack.axis = .vertical
            scopeHeightConstraint?.constant = isIPadLike ? 124 : 84
        }

        waveformView.isHidden = !settings.showWaveform
        histogramView.isHidden = !settings.showHistogram
        quickUSBButton.setTitle(settings.mode == .usb ? "WI-FI" : "USB-C", for: .normal)
    }

    private func wireActions() {
        quickUSBButton.addTarget(self, action: #selector(toggleQuickUSB), for: .touchUpInside)
        fullScreenButton.addTarget(self, action: #selector(toggleFullScreen), for: .touchUpInside)
        settingsButton.addTarget(self, action: #selector(openSettings), for: .touchUpInside)
        reportButton.addTarget(self, action: #selector(openReport), for: .touchUpInside)
        retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
        recordButton.addTarget(self, action: #selector(recordTapped), for: .touchUpInside)

        afButton.addTarget(self, action: #selector(afTapped), for: .touchUpInside)
        zebraToggle.addTarget(self, action: #selector(toggleZebra), for: .touchUpInside)
        falseColorToggle.addTarget(self, action: #selector(toggleFalseColor), for: .touchUpInside)
        peakingToggle.addTarget(self, action: #selector(togglePeaking), for: .touchUpInside)
        scopeModeToggle.addTarget(self, action: #selector(cycleScopeMode), for: .touchUpInside)
        guideToggle.addTarget(self, action: #selector(cycleGuide), for: .touchUpInside)
        anamorphicToggle.addTarget(self, action: #selector(cycleAnamorphic), for: .touchUpInside)

        fpsButton.addTarget(self, action: #selector(pickFPS), for: .touchUpInside)
        shutterButton.addTarget(self, action: #selector(pickShutter), for: .touchUpInside)
        apertureButton.addTarget(self, action: #selector(pickAperture), for: .touchUpInside)
        isoButton.addTarget(self, action: #selector(pickISO), for: .touchUpInside)
        wbButton.addTarget(self, action: #selector(pickWB), for: .touchUpInside)
    }

    private func syncExposureWithBrand() {
        exposure.brand = settings.brand
        exposure.modelName = settings.brand.defaultModel
        exposure.codec = settings.brand.defaultCodec
        brandBadge.text = settings.brand.shortBadge
        brandBadge.backgroundColor = settings.brand.accentColor
        refreshHUDLabels()
    }

    private func stopAllTransports() {
        testTimer?.invalidate()
        testTimer = nil
        canonPTPClient.stop()
        canonCCAPIClient.stop()
        sonyClient.stop()
        panasonicClient.stop()
        fujiClient.stop()
        usbClient.stop()
        bleClient.stop()
    }

    private func startCurrentMode() {
        stopAllTransports()
        hasReceivedRealFrame = false
        syncExposureWithBrand()
        UIApplication.shared.isIdleTimerDisabled = true
        quickUSBButton.setTitle(settings.mode == .usb ? "WI-FI" : "USB-C", for: .normal)

        switch settings.mode {
        case .wifi:
            let transport = activeWiFiTransport
            transport.host = settings.host
            transport.port = settings.port
            transport.autoReconnect = settings.autoReconnect
            let protoName = settings.brand == .canon ? settings.canonProtocol.title : "Wi-Fi"
            showWaitingOverlay(
                title: "CONNECTING TO \(settings.brand.name.uppercased())",
                detail: "Endpoint: \(settings.host):\(settings.port) (\(protoName))\nJoin your camera's Wi-Fi network first.\nAuto-reconnect keeps 30+ min shoots alive."
            )
            updateStatus("LINKING…", color: MonitorPalette.accentCyan)
            transport.connect()
        case .usb:
            showWaitingOverlay(
                title: "USB-C / UVC SCAN",
                detail: USBCameraClient.isSupportedOnDevice
                    ? "Connect \(settings.brand.name) via USB-C data cable, Lightning-to-USB-3 adapter, or HDMI-to-USB-C capture card (iOS 17+)."
                    : "iOS 12.5.8 doesn't support USB PTP or UVC. Tap WI-FI to use Canon PTP/IP (15740) on iPad mini 2."
            )
            updateStatus("USB-C SCAN…", color: MonitorPalette.accentCyan)
            usbClient.startScanning(for: settings.brand)
        case .bluetooth:
            showWaitingOverlay(
                title: "BLUETOOTH SCAN",
                detail: "Put your \(settings.brand.name) camera into Bluetooth pairing mode."
            )
            updateStatus("BLE SCAN…", color: MonitorPalette.accentCyan)
            bleClient.startScanning(for: settings.brand)
        case .testChart:
            waitingOverlay.isHidden = true
            updateStatus("TEST CHART", color: MonitorPalette.accentAmber)
            testTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                self.testPhase += 0.08
                self.audioMeter.levelL = Float(0.32 + 0.35 * abs(sin(self.testPhase * 1.4)))
                self.audioMeter.levelR = Float(0.28 + 0.33 * abs(cos(self.testPhase * 1.2)))
                self.ingestFrame(VideoScopesEngine.makeDemoFrame(phase: self.testPhase, brand: self.settings.brand))
            }
        }
    }

    private func showWaitingOverlay(title: String, detail: String) {
        waitingTitle.text = title
        waitingDetail.text = detail
        waitingOverlay.isHidden = false
    }

    private func updateStatus(_ text: String, color: UIColor) {
        statusLabel.text = text.uppercased()
        statusDot.backgroundColor = color
    }

    @objc private func updateThermalBadge() {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal:
            thermalLabel.text = "TEMP OK"
            thermalLabel.textColor = MonitorPalette.accentGreen
        case .fair:
            thermalLabel.text = "WARM"
            thermalLabel.textColor = MonitorPalette.accentAmber
        case .serious, .critical:
            thermalLabel.text = "HOT!"
            thermalLabel.textColor = MonitorPalette.accentRed
        @unknown default:
            thermalLabel.text = "OK"
        }
    }

    private func refreshHUDLabels() {
        fpsButton.setValue(exposure.frameRate)
        shutterButton.setValue(exposure.shutterSpeed)
        apertureButton.setValue(exposure.aperture)
        isoButton.setValue(exposure.iso)
        wbButton.setValue(exposure.whiteBalance)
        let cardSuffix = exposure.cardRemaining == "--" ? "" : "  \(exposure.cardRemaining)"
        batteryLabel.text = "BAT \(exposure.batteryText)\(cardSuffix)"
        reportButton.setTitle("RPT \(takeLog.count)", for: .normal)
    }

    private func applyTransformAndToggles() {
        zebraToggle.isActiveTool = settings.showZebra
        zebraToggle.setValue(settings.showZebra ? "\(Int(round(settings.zebraThreshold)))%" : "OFF")
        falseColorToggle.isActiveTool = settings.showFalseColor
        falseColorToggle.setValue(settings.showFalseColor ? "ON" : "OFF")
        peakingToggle.isActiveTool = settings.showPeaking
        peakingToggle.setValue(settings.showPeaking ? settings.peakingColor.label : "OFF")
        scopeModeToggle.isActiveTool = settings.scopeMode == .rgbParade
        scopeModeToggle.setValue(settings.scopeMode.label)
        waveformView.mode = settings.scopeMode
        guideToggle.isActiveTool = settings.aspectGuide != .off
        guideToggle.setValue(settings.aspectGuide.label)
        guideOverlay.guide = settings.aspectGuide
        guideOverlay.showSafeAreas = settings.showSafeAreas
        anamorphicToggle.isActiveTool = settings.anamorphic != .off
        anamorphicToggle.setValue(settings.anamorphic.label)

        let sx = settings.anamorphic.scaleX * currentZoom * (settings.flipHorizontal ? -1 : 1)
        let sy = currentZoom * (settings.flipVertical ? -1 : 1)
        previewTransformView.transform = CGAffineTransform(scaleX: sx, y: sy)

        if !settings.showZebra { zebraImageView.image = nil }
        if !settings.showFalseColor { falseColorImageView.image = nil }
        if !settings.showPeaking { peakingImageView.image = nil }
    }

    private func ingestFrame(_ image: UIImage) {
        if !waitingOverlay.isHidden { waitingOverlay.isHidden = true }
        hasReceivedRealFrame = true
        previewImageView.image = image

        guard !isAnalyzing else { return }
        isAnalyzing = true
        scopesEngine.analyze(
            image: image,
            showZebra: settings.showZebra,
            zebraThresholdIRE: settings.zebraThreshold,
            showFalseColor: settings.showFalseColor,
            showPeaking: settings.showPeaking,
            peakingColor: settings.peakingColor
        ) { [weak self] res in
            guard let self = self else { return }
            self.isAnalyzing = false
            self.zebraImageView.image = self.settings.showZebra ? res.zebraOverlay : nil
            self.falseColorImageView.image = self.settings.showFalseColor ? res.falseColorOverlay : nil
            self.peakingImageView.image = self.settings.showPeaking ? res.peakingOverlay : nil

            if self.settings.showWaveform && !self.bottomScopesStack.isHidden {
                self.waveformView.maxIRE = res.maxLumaIRE
                self.waveformView.avgIRE = res.avgLumaIRE
                self.waveformView.redColumns = res.redParade
                self.waveformView.greenColumns = res.greenParade
                self.waveformView.blueColumns = res.blueParade
                self.waveformView.lumaColumns = res.lumaWaveform
            }
            if self.settings.showHistogram && !self.bottomScopesStack.isHidden {
                self.histogramView.bins = res.histogramBins
            }
        }
    }

    @objc private func toggleQuickUSB() {
        settings.mode = (settings.mode == .usb) ? .wifi : .usb
        settings.save()
        startCurrentMode()
    }

    @objc private func afTapped() {
        afButton.isActiveTool = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.afButton.isActiveTool = false
        }
        switch settings.mode {
        case .wifi: activeWiFiTransport.triggerAF()
        case .usb: usbClient.triggerAF()
        default: break
        }
    }

    @objc private func retryTapped() { startCurrentMode() }

    @objc private func toggleFullScreen() {
        settings.layoutMode = settings.layoutMode.next()
        settings.save()
        UIView.animate(withDuration: 0.2) {
            self.applyLayout(for: self.view.bounds.size)
            self.view.layoutIfNeeded()
        }
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        if gesture.state == .changed {
            currentZoom = max(1.0, min(4.0, currentZoom * gesture.scale))
            gesture.scale = 1.0
            applyTransformAndToggles()
        }
    }

    @objc private func resetZoom() {
        currentZoom = 1.0
        applyTransformAndToggles()
    }

    @objc private func toggleZebra() { settings.showZebra.toggle(); settings.save(); applyTransformAndToggles() }
    @objc private func toggleFalseColor() { settings.showFalseColor.toggle(); settings.save(); applyTransformAndToggles() }
    @objc private func togglePeaking() { settings.showPeaking.toggle(); settings.save(); applyTransformAndToggles() }
    @objc private func cycleScopeMode() { settings.scopeMode = settings.scopeMode.next(); settings.save(); applyTransformAndToggles() }
    @objc private func cycleGuide() { settings.aspectGuide = settings.aspectGuide.next(); settings.save(); applyTransformAndToggles() }
    @objc private func cycleAnamorphic() { settings.anamorphic = settings.anamorphic.next(); settings.save(); applyTransformAndToggles() }

    @objc private func recordTapped() {
        if exposure.isRecording && settings.confirmBeforeStop {
            let alert = UIAlertController(title: "Stop Recording?", message: "Confirm to end the current take.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Keep Recording", style: .cancel))
            alert.addAction(UIAlertAction(title: "Stop", style: .destructive) { [weak self] _ in self?.executeRecordToggle() })
            present(alert, animated: true)
        } else {
            executeRecordToggle()
        }
    }

    private func executeRecordToggle() {
        switch settings.mode {
        case .wifi:
            activeWiFiTransport.toggleRecording()
        case .usb:
            usbClient.toggleRecording()
        case .bluetooth:
            bleClient.sendRecordTrigger(start: !exposure.isRecording)
            exposure.isRecording.toggle()
            updateRecordingUI()
        case .testChart:
            exposure.isRecording.toggle()
            updateRecordingUI()
        }
    }

    private func updateRecordingUI() {
        let rec = exposure.isRecording
        UIView.animate(withDuration: 0.16) {
            self.recordInner.layer.cornerRadius = rec ? 6 : 21
            self.recordInner.transform = rec ? CGAffineTransform(scaleX: 0.72, y: 0.72) : .identity
            self.previewContainer.layer.borderColor = rec ? MonitorPalette.accentRed.cgColor : MonitorPalette.border.cgColor
        }
        fullScreenTallyDot.isHidden = !(settings.layoutMode == .fullScreen && rec)
        if rec {
            recSeconds = 0
            tallyBadge.backgroundColor = MonitorPalette.accentRed
            tallyBadge.textColor = .white
            updateTallyClock()
            recTimer?.invalidate()
            recTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                self.recSeconds += 1
                self.updateTallyClock()
                if self.settings.layoutMode == .fullScreen {
                    UIView.animate(withDuration: 0.35) {
                        self.fullScreenTallyDot.alpha = (self.recSeconds % 2 == 0) ? 1.0 : 0.3
                    }
                }
            }
        } else {
            recTimer?.invalidate()
            recTimer = nil
            fullScreenTallyDot.alpha = 1.0
            tallyBadge.backgroundColor = MonitorPalette.surfaceElevated
            tallyBadge.textColor = MonitorPalette.textPrimary
            tallyBadge.text = "STBY 00:00:00"
            logCompletedTake()
        }
    }

    private func updateTallyClock() {
        let h = recSeconds / 3600
        let m = (recSeconds % 3600) / 60
        let s = recSeconds % 60
        tallyBadge.text = String(format: "REC %02d:%02d:%02d", h, m, s)
    }

    private func logCompletedTake() {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let entry = TakeLogEntry(
            takeNumber: takeLog.count + 1,
            timestamp: formatter.string(from: Date()),
            brand: settings.brand.name,
            model: exposure.modelName,
            durationSeconds: recSeconds,
            fps: exposure.frameRate,
            iso: exposure.iso,
            shutter: exposure.shutterSpeed,
            aperture: exposure.aperture,
            whiteBalance: exposure.whiteBalance,
            codec: exposure.codec
        )
        takeLog.append(entry)
        refreshHUDLabels()
    }

    @objc private func openSettings() {
        let vc = SettingsViewController()
        vc.delegate = self
        vc.settings = settings
        vc.modalPresentationStyle = .formSheet
        present(vc, animated: true)
    }

    @objc private func openReport() {
        let vc = CameraReportViewController()
        vc.takes = takeLog
        vc.modalPresentationStyle = .formSheet
        present(vc, animated: true)
    }

    private func presentPicker(title: String, options: [String], path: String, source: UIView) {
        let alert = UIAlertController(title: "\(settings.brand.name) • \(title)", message: nil, preferredStyle: .actionSheet)
        for opt in options {
            alert.addAction(UIAlertAction(title: opt, style: .default) { [weak self] _ in
                guard let self = self else { return }
                if self.settings.mode == .wifi {
                    self.activeWiFiTransport.setParameter(path: path, value: opt)
                } else {
                    switch path {
                    case "fps": self.exposure.frameRate = opt
                    case "iso": self.exposure.iso = opt
                    case "tv": self.exposure.shutterSpeed = opt
                    case "av": self.exposure.aperture = opt
                    case "wb": self.exposure.whiteBalance = opt
                    default: break
                    }
                    self.refreshHUDLabels()
                }
            })
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = source
            pop.sourceRect = source.bounds
        }
        present(alert, animated: true)
    }

    @objc private func pickFPS() { presentPicker(title: "Frame Rate", options: exposure.availableFPS, path: "fps", source: fpsButton) }
    @objc private func pickShutter() { presentPicker(title: "Shutter Speed", options: exposure.availableShutter, path: "tv", source: shutterButton) }
    @objc private func pickAperture() { presentPicker(title: "Aperture / Iris", options: exposure.availableAperture, path: "av", source: apertureButton) }
    @objc private func pickISO() { presentPicker(title: "ISO", options: exposure.availableISO, path: "iso", source: isoButton) }
    @objc private func pickWB() { presentPicker(title: "White Balance", options: exposure.availableWB, path: "wb", source: wbButton) }

    private func showAlert(_ message: String) {
        let alert = UIAlertController(title: "Camera Status", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

extension MonitorViewController: CameraTransportDelegate {
    func transportDidUpdateStatus(_ status: String, isConnected: Bool) {
        updateStatus(status, color: isConnected ? MonitorPalette.accentGreen : MonitorPalette.accentAmber)
        if isConnected { waitingOverlay.isHidden = hasReceivedRealFrame }
    }
    func transportDidReceiveFrame(_ image: UIImage) { ingestFrame(image) }
    func transportDidUpdateState(_ state: CameraExposureState) {
        let recChanged = state.isRecording != exposure.isRecording
        exposure = state
        refreshHUDLabels()
        if recChanged { updateRecordingUI() }
    }
    func transportDidFailWithError(_ message: String) { showAlert(message) }
}

extension MonitorViewController: USBCameraClientDelegate {
    func usbDidUpdateStatus(_ status: String, isConnected: Bool) {
        updateStatus(status, color: isConnected ? MonitorPalette.accentGreen : MonitorPalette.accentAmber)
        if isConnected { waitingOverlay.isHidden = hasReceivedRealFrame }
    }
    func usbDidReceiveFrame(_ image: UIImage) { ingestFrame(image) }
    func usbDidUpdateState(_ state: CameraExposureState) {
        let recChanged = state.isRecording != exposure.isRecording
        exposure = state
        refreshHUDLabels()
        if recChanged { updateRecordingUI() }
    }
    func usbDidFailWithError(_ message: String) { showAlert(message) }
}

extension MonitorViewController: BluetoothCameraClientDelegate {
    func bleDidUpdateStatus(_ status: String, isConnected: Bool) {
        updateStatus(status, color: isConnected ? MonitorPalette.accentGreen : MonitorPalette.accentAmber)
    }
    func bleDidDiscoverCamera(name: String, brandHint: String) {
        exposure.modelName = "\(brandHint) \(name)"
        refreshHUDLabels()
    }
    func bleDidFailWithError(_ message: String) { showAlert(message) }
}

extension MonitorViewController: SettingsViewControllerDelegate {
    func settingsDidApply(_ settings: MonitorSettings) {
        self.settings = settings
        applyTransformAndToggles()
        applyLayout(for: view.bounds.size)
        startCurrentMode()
    }
}
