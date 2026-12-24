import UIKit

/// Multi-brand Pro Cinema Monitor (Canon, Sony, Fujifilm, Panasonic) for iOS 12.5.8 through iOS 26.
/// Automatically adapts between iPad 4:3, iPhone Landscape, and iPhone Portrait layouts.
final class MonitorViewController: UIViewController {

    // MARK: - Transports & Engines
    private let canonClient = CCAPIClient()
    private let sonyClient = SonyAPIClient()
    private let panasonicClient = PanasonicAPIClient()
    private let fujiClient = FujifilmClient()
    private let usbClient = USBCameraClient()
    private let bleClient = BluetoothCameraClient()
    private let scopesEngine = VideoScopesEngine()

    private var activeWiFiTransport: CameraTransportProtocol {
        switch settings.brand {
        case .canon: return canonClient
        case .sony: return sonyClient
        case .fujifilm: return fujiClient
        case .panasonic: return panasonicClient
        }
    }

    // MARK: - State
    private var settings = MonitorSettings.load()
    private var exposure = CameraExposureState()
    private var takeLog: [TakeLogEntry] = []
    private var demoTimer: Timer?
    private var demoPhase: CGFloat = 0
    private var recTimer: Timer?
    private var recSeconds = 0
    private var isAnalyzing = false
    private var currentZoom: CGFloat = 1.0

    // MARK: - Views
    private let brandBadge = UILabel()
    private let statusDot = UIView()
    private let statusLabel = UILabel()
    private let specLabel = UILabel()
    private let batteryLabel = UILabel()
    private let tallyBadge = UILabel()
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

    private let waveformView = WaveformView()
    private let histogramView = HistogramView()

    // Bottom Exposure Strip
    private let fpsButton = ControlPillButton(caption: "FPS", value: "24p")
    private let shutterButton = ControlPillButton(caption: "SHUTTER", value: "1/50")
    private let apertureButton = ControlPillButton(caption: "IRIS", value: "f/2.8")
    private let isoButton = ControlPillButton(caption: "ISO", value: "800")
    private let wbButton = ControlPillButton(caption: "WB", value: "5600K")

    // Right Rail Tools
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

        canonClient.delegate = self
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
        startCurrentMode()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { _ in
            self.applyLayout(for: size)
        })
    }

    deinit {
        demoTimer?.invalidate()
        recTimer?.invalidate()
        stopAllTransports()
    }

    // MARK: - UI Construction

    private func buildUI() {
        // Top HUD Bar
        let topBar = UIView()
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
            brandBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 46),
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

        specLabel.font = MonitorPalette.monoFont(size: 10, weight: .medium)
        specLabel.textColor = MonitorPalette.textMuted

        batteryLabel.font = MonitorPalette.monoFont(size: 10.5, weight: .bold)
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
            tallyBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 112),
            tallyBadge.heightAnchor.constraint(equalToConstant: 26)
        ])

        reportButton.setTitle("RPT 0", for: .normal)
        reportButton.titleLabel?.font = MonitorPalette.monoFont(size: 10.5, weight: .bold)
        reportButton.setTitleColor(MonitorPalette.accentCyan, for: .normal)
        reportButton.backgroundColor = MonitorPalette.accentCyan.withAlphaComponent(0.14)
        reportButton.layer.cornerRadius = 6
        reportButton.layer.borderWidth = 1
        reportButton.layer.borderColor = MonitorPalette.accentCyan.withAlphaComponent(0.45).cgColor
        reportButton.contentEdgeInsets = UIEdgeInsets(top: 5, left: 8, bottom: 5, right: 8)

        settingsButton.setTitle("CONFIG", for: .normal)
        settingsButton.titleLabel?.font = MonitorPalette.monoFont(size: 10.5, weight: .bold)
        settingsButton.setTitleColor(MonitorPalette.accentAmber, for: .normal)
        settingsButton.backgroundColor = MonitorPalette.accentAmber.withAlphaComponent(0.14)
        settingsButton.layer.cornerRadius = 6
        settingsButton.layer.borderWidth = 1
        settingsButton.layer.borderColor = MonitorPalette.accentAmber.withAlphaComponent(0.45).cgColor
        settingsButton.contentEdgeInsets = UIEdgeInsets(top: 5, left: 9, bottom: 5, right: 9)

        let leftHUD = UIStackView(arrangedSubviews: [brandBadge, statusDot, statusLabel, specLabel])
        leftHUD.axis = .horizontal
        leftHUD.alignment = .center
        leftHUD.spacing = 7

        let rightHUD = UIStackView(arrangedSubviews: [batteryLabel, reportButton, settingsButton])
        rightHUD.axis = .horizontal
        rightHUD.alignment = .center
        rightHUD.spacing = 7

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

        // Preview Canvas with Zoom/Flip/Anamorphic Transform Container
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

        guideOverlay.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.addSubview(guideOverlay)
        pin(guideOverlay, to: previewContainer)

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
        previewContainer.addGestureRecognizer(pinch)
        previewContainer.addGestureRecognizer(doubleTap)

        // Exposure Strip
        let expStrip = UIStackView(arrangedSubviews: [fpsButton, shutterButton, apertureButton, isoButton, wbButton])
        expStrip.axis = .horizontal
        expStrip.spacing = 6
        expStrip.distribution = .fillEqually

        // Scopes Dock
        bottomScopesStack.axis = .horizontal
        bottomScopesStack.spacing = 8
        bottomScopesStack.distribution = .fillEqually
        bottomScopesStack.addArrangedSubview(waveformView)
        bottomScopesStack.addArrangedSubview(histogramView)
        scopeHeightConstraint = bottomScopesStack.heightAnchor.constraint(equalToConstant: 108)
        scopeHeightConstraint?.isActive = true

        // Record Button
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
            recWrap.heightAnchor.constraint(greaterThanOrEqualToConstant: 72)
        ])

        let row1 = UIStackView(arrangedSubviews: [zebraToggle, falseColorToggle])
        row1.axis = .horizontal; row1.spacing = 6; row1.distribution = .fillEqually
        let row2 = UIStackView(arrangedSubviews: [peakingToggle, scopeModeToggle])
        row2.axis = .horizontal; row2.spacing = 6; row2.distribution = .fillEqually
        let row3 = UIStackView(arrangedSubviews: [guideToggle, anamorphicToggle])
        row3.axis = .horizontal; row3.spacing = 6; row3.distribution = .fillEqually

        falseColorToggle.activeColor = MonitorPalette.accentMagenta
        peakingToggle.activeColor = MonitorPalette.accentGreen
        scopeModeToggle.activeColor = MonitorPalette.accentCyan

        rightRailStack.axis = .vertical
        rightRailStack.spacing = 6
        rightRailStack.addArrangedSubview(recWrap)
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

    private func pin(_ child: UIView, to parent: UIView) {
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: parent.topAnchor),
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
        ])
    }

    private func applyLayout(for size: CGSize) {
        let isPortrait = size.height > size.width
        let aspect = max(size.width, size.height) / max(1, min(size.width, size.height))
        let isIPadLike = UIDevice.current.userInterfaceIdiom == .pad || aspect < 1.55

        if isPortrait {
            mainStack.axis = .vertical
            rightRailStack.axis = .horizontal
            scopeHeightConstraint?.constant = 90
            specLabel.isHidden = true
        } else {
            mainStack.axis = .horizontal
            rightRailStack.axis = .vertical
            scopeHeightConstraint?.constant = isIPadLike ? 124 : 84
            specLabel.isHidden = !isIPadLike
        }

        bottomScopesStack.isHidden = !settings.showWaveform && !settings.showHistogram
        waveformView.isHidden = !settings.showWaveform
        histogramView.isHidden = !settings.showHistogram
    }

    private func wireActions() {
        settingsButton.addTarget(self, action: #selector(openSettings), for: .touchUpInside)
        reportButton.addTarget(self, action: #selector(openReport), for: .touchUpInside)
        recordButton.addTarget(self, action: #selector(recordTapped), for: .touchUpInside)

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

    // MARK: - Brand & Mode Sync

    private func syncExposureWithBrand() {
        exposure.brand = settings.brand
        exposure.modelName = settings.brand.defaultModel
        exposure.codec = settings.brand.defaultCodec
        brandBadge.text = settings.brand.shortBadge
        brandBadge.backgroundColor = settings.brand.accentColor
        refreshHUDLabels()
    }

    private func stopAllTransports() {
        demoTimer?.invalidate()
        demoTimer = nil
        canonClient.stop()
        sonyClient.stop()
        panasonicClient.stop()
        fujiClient.stop()
        usbClient.stop()
        bleClient.stop()
    }

    private func startCurrentMode() {
        stopAllTransports()
        syncExposureWithBrand()

        switch settings.mode {
        case .demo:
            updateStatus("DEMO • \(settings.brand.name.uppercased())", color: MonitorPalette.accentAmber)
            demoTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                self.demoPhase += 0.08
                self.audioMeter.levelL = Float(0.32 + 0.35 * abs(sin(self.demoPhase * 1.4)))
                self.audioMeter.levelR = Float(0.28 + 0.33 * abs(cos(self.demoPhase * 1.2)))
                let frame = VideoScopesEngine.makeDemoFrame(phase: self.demoPhase, brand: self.settings.brand)
                self.ingestFrame(frame)
            }
        case .wifi:
            let transport = activeWiFiTransport
            transport.host = settings.host
            transport.port = settings.port
            updateStatus("\(settings.brand.name.uppercased()) WI-FI…", color: MonitorPalette.accentCyan)
            transport.connect()
        case .usb:
            updateStatus("USB SCAN…", color: MonitorPalette.accentCyan)
            usbClient.startScanning()
        case .bluetooth:
            updateStatus("BLE SCAN…", color: MonitorPalette.accentCyan)
            bleClient.startScanning(for: settings.brand)
        }
    }

    private func updateStatus(_ text: String, color: UIColor) {
        statusLabel.text = text.uppercased()
        statusDot.backgroundColor = color
    }

    private func refreshHUDLabels() {
        fpsButton.setValue(exposure.frameRate)
        shutterButton.setValue(exposure.shutterSpeed)
        apertureButton.setValue(exposure.aperture)
        isoButton.setValue(exposure.iso)
        wbButton.setValue(exposure.whiteBalance)
        batteryLabel.text = "BAT \(exposure.batteryText)"
        specLabel.text = "\(exposure.modelName)  •  \(exposure.codec)"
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

            if self.settings.showWaveform {
                self.waveformView.maxIRE = res.maxLumaIRE
                self.waveformView.avgIRE = res.avgLumaIRE
                self.waveformView.redColumns = res.redParade
                self.waveformView.greenColumns = res.greenParade
                self.waveformView.blueColumns = res.blueParade
                self.waveformView.lumaColumns = res.lumaWaveform
            }
            if self.settings.showHistogram {
                self.histogramView.bins = res.histogramBins
            }
        }
    }

    // MARK: - Actions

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

    @objc private func toggleZebra() {
        settings.showZebra.toggle()
        settings.save()
        applyTransformAndToggles()
    }

    @objc private func toggleFalseColor() {
        settings.showFalseColor.toggle()
        settings.save()
        applyTransformAndToggles()
    }

    @objc private func togglePeaking() {
        settings.showPeaking.toggle()
        settings.save()
        applyTransformAndToggles()
    }

    @objc private func cycleScopeMode() {
        settings.scopeMode = settings.scopeMode.next()
        settings.save()
        applyTransformAndToggles()
    }

    @objc private func cycleGuide() {
        settings.aspectGuide = settings.aspectGuide.next()
        settings.save()
        applyTransformAndToggles()
    }

    @objc private func cycleAnamorphic() {
        settings.anamorphic = settings.anamorphic.next()
        settings.save()
        applyTransformAndToggles()
    }

    @objc private func recordTapped() {
        if exposure.isRecording && settings.confirmBeforeStop {
            let alert = UIAlertController(
                title: "Stop Recording?",
                message: "Confirm to end the current take.",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "Keep Recording", style: .cancel))
            alert.addAction(UIAlertAction(title: "Stop", style: .destructive) { [weak self] _ in
                self?.executeRecordToggle()
            })
            present(alert, animated: true)
        } else {
            executeRecordToggle()
        }
    }

    private func executeRecordToggle() {
        switch settings.mode {
        case .wifi:
            activeWiFiTransport.toggleRecording()
        case .bluetooth:
            bleClient.sendRecordTrigger(start: !exposure.isRecording)
            exposure.isRecording.toggle()
            updateRecordingUI()
        case .demo, .usb:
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
            }
        } else {
            recTimer?.invalidate()
            recTimer = nil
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

// MARK: - Delegates

extension MonitorViewController: CameraTransportDelegate {
    func transportDidUpdateStatus(_ status: String, isConnected: Bool) {
        updateStatus(status, color: isConnected ? MonitorPalette.accentGreen : MonitorPalette.accentAmber)
    }

    func transportDidReceiveFrame(_ image: UIImage) {
        ingestFrame(image)
    }

    func transportDidUpdateState(_ state: CameraExposureState) {
        let recChanged = state.isRecording != exposure.isRecording
        exposure = state
        refreshHUDLabels()
        if recChanged { updateRecordingUI() }
    }

    func transportDidFailWithError(_ message: String) {
        showAlert(message)
    }
}

extension MonitorViewController: USBCameraClientDelegate {
    func usbDidUpdateStatus(_ status: String, isConnected: Bool) {
        updateStatus(status, color: isConnected ? MonitorPalette.accentGreen : MonitorPalette.accentAmber)
    }

    func usbDidFailWithError(_ message: String) {
        showAlert(message)
    }
}

extension MonitorViewController: BluetoothCameraClientDelegate {
    func bleDidUpdateStatus(_ status: String, isConnected: Bool) {
        updateStatus(status, color: isConnected ? MonitorPalette.accentGreen : MonitorPalette.accentAmber)
    }

    func bleDidDiscoverCamera(name: String, brandHint: String) {
        exposure.modelName = "\(brandHint) \(name)"
        refreshHUDLabels()
    }

    func bleDidFailWithError(_ message: String) {
        showAlert(message)
    }
}

extension MonitorViewController: SettingsViewControllerDelegate {
    func settingsDidApply(_ settings: MonitorSettings) {
        self.settings = settings
        applyTransformAndToggles()
        applyLayout(for: view.bounds.size)
        startCurrentMode()
    }
}
