import UIKit
import CoreMotion
import Photos

/// CineControl v5.1 — Widescreen-Fixed Pro Cinema Monitor (iOS 12.5.8 to iOS 26).
/// Features: App logo splash reveal, spring UI animations & haptics, non-blocking toast banner,
/// animated AF focus reticle, Look/LUT preview, virtual horizon level, quick 2x/4x focus mag,
/// SNAP frame grab with shutter flash, Good-Take star & clip markers, live FPS/resolution telemetry,
/// shutter angle helper, persistent take log, and memory-warning hardening.
final class MonitorViewController: UIViewController {

    // MARK: - Transports & Engines
    private let canonPTPClient = CanonPTPIPClient()
    private let canonCCAPIClient = CCAPIClient()
    private let sonyClient = SonyAPIClient()
    private let panasonicClient = PanasonicAPIClient()
    private let fujiClient = FujifilmClient()
    private let usbClient = USBCameraClient()
    private let bleClient = BluetoothCameraClient()
    private let breRemote = CanonBRERemote()
    private let proxyRecorder = PreviewRecorder()
    private let scopesEngine = VideoScopesEngine()
    private let lookEngine = LookEngine()
    private let lookQueue = DispatchQueue(label: "com.cinecontrol.look", qos: .userInteractive)
    private let motionManager = CMMotionManager()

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
    private var takeLog: [TakeLogEntry] = TakeLogStore.load()
    private var testTimer: Timer?
    private var testPhase: CGFloat = 0
    private var recTimer: Timer?
    private var recSeconds = 0
    private var currentTakeMarkers: [Int] = []
    private var currentTakeStarred = false
    private var isAnalyzing = false
    private var isApplyingLook = false
    private var currentZoom: CGFloat = 1.0
    private var panOffset = CGPoint.zero
    private var hasReceivedRealFrame = false
    private var lastRawFrame: UIImage?
    private let timelapseIntervals: [TimeInterval] = [0, 2, 5, 10, 30]
    private var timelapseIndex = 0
    private var timelapseTimer: Timer?
    private var selfTimerWorkItem: DispatchWorkItem?
    private var selfTimerRemaining = 0

    // Stream diagnostics
    private var frameCounter = 0
    private var lastFPSTime = CACurrentMediaTime()
    private var measuredFPS = 0
    private var lastResolutionText = ""

    // MARK: - Haptics
    private let hapticLight = UIImpactFeedbackGenerator(style: .light)
    private let hapticMedium = UIImpactFeedbackGenerator(style: .medium)
    private let hapticNote = UINotificationFeedbackGenerator()

    // MARK: - Views
    private let topBar = UIView()
    private let brandBadge = UILabel()
    private let statusDot = UIView()
    private let statusLabel = UILabel()
    private let streamDiagLabel = UILabel()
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
    private let focusReticle = UIView()
    private let flashOverlay = UIView()

    private let waitingOverlay = UIView()
    private let waitingLogo = UIImageView()
    private let waitingTitle = UILabel()
    private let waitingDetail = UILabel()
    private let retryButton = UIButton(type: .system)

    private let toastBanner = UIView()
    private let toastLabel = UILabel()
    private var toastHideWorkItem: DispatchWorkItem?

    private let waveformView = WaveformView()
    private let histogramView = HistogramView()
    private let expStrip = UIStackView()

    private let fpsButton = ControlPillButton(caption: "FPS", value: "24p")
    private let shutterButton = ControlPillButton(caption: "SHUTTER", value: "1/50")
    private let apertureButton = ControlPillButton(caption: "IRIS", value: "f/2.8")
    private let isoButton = ControlPillButton(caption: "ISO", value: "800")
    private let wbButton = ControlPillButton(caption: "WB", value: "5600K")

    private let afButton = ControlPillButton(caption: "FOCUS", value: "AF")
    private let magButton = ControlPillButton(caption: "MAG", value: "1.0x")
    private let zebraToggle = ControlPillButton(caption: "ZEBRA", value: "95%")
    private let falseColorToggle = ControlPillButton(caption: "F.COLOR", value: "OFF")
    private let peakingToggle = ControlPillButton(caption: "PEAK", value: "OFF")
    private let scopeModeToggle = ControlPillButton(caption: "SCOPE", value: "LUMA")
    private let guideToggle = ControlPillButton(caption: "GUIDE", value: "16:9")
    private let anamorphicToggle = ControlPillButton(caption: "DESQZ", value: "1.0x")
    private let lookToggle = ControlPillButton(caption: "LOOK", value: "OFF")
    private let levelToggle = ControlPillButton(caption: "LVL", value: "OFF")
    private let snapButton = ControlPillButton(caption: "STILL", value: "SNAP")
    private let markerButton = ControlPillButton(caption: "TAKE", value: "★")
    private let photoButton = ControlPillButton(caption: "SHUTTER", value: "PHOTO")
    private let proxyButton = ControlPillButton(caption: "PHONE", value: "PROXY")
    private let focusNearButton = ControlPillButton(caption: "FOCUS", value: "F-")
    private let focusFarButton = ControlPillButton(caption: "FOCUS", value: "F+")
    private let flipButton = ControlPillButton(caption: "MIRROR", value: "FLIP")
    private let timerButton = ControlPillButton(caption: "SELF", value: "10s")
    private let timelapseButton = ControlPillButton(caption: "TLAPSE", value: "OFF")

    private let recordButton = UIButton(type: .custom)
    private let recordInner = UIView()

    private let rootStack = UIStackView()
    private let mainStack = UIStackView()
    private let rightRailContainer = UIView()
    private let rightRailScrollView = UIScrollView()
    private let rightRailStack = UIStackView()
    private let bottomScopesStack = UIStackView()
    private var scopeHeightConstraint: NSLayoutConstraint?
    private var railWidthConstraint: NSLayoutConstraint?
    private var railHeightConstraint: NSLayoutConstraint?
    private var rootTopConstraint: NSLayoutConstraint?
    private var rootLeadConstraint: NSLayoutConstraint?
    private var rootTrailConstraint: NSLayoutConstraint?
    private var rootBotConstraint: NSLayoutConstraint?
    private var recWrapContainer = UIView()

    private var didShowLaunchReveal = false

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
        breRemote.delegate = self

        UIDevice.current.isBatteryMonitoringEnabled = true
        syncExposureWithBrand()
        buildUI()
        wireActions()
        applyTransformAndToggles()
        applyLayout(for: view.bounds.size)
        updateThermalBadge()
        updateLevelSensor()

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(updateThermalBadge), name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        nc.addObserver(self, selector: #selector(handleMemoryWarning), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        nc.addObserver(self, selector: #selector(handleAppBecameActive), name: UIApplication.didBecomeActiveNotification, object: nil)

        startCurrentMode()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !didShowLaunchReveal {
            didShowLaunchReveal = true
            playLaunchSplashReveal()
        }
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
        timelapseTimer?.invalidate()
        selfTimerWorkItem?.cancel()
        motionManager.stopDeviceMotionUpdates()
        stopAllTransports()
    }

    // MARK: - Launch Reveal Animation

    private func playLaunchSplashReveal() {
        guard let logoImg = UIImage(named: "LaunchLogo") else { return }
        let splash = UIView(frame: view.bounds)
        splash.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        splash.backgroundColor = MonitorPalette.background

        let iv = UIImageView(image: logoImg)
        iv.contentMode = .scaleAspectFit
        iv.layer.cornerRadius = 26
        iv.clipsToBounds = true
        iv.translatesAutoresizingMaskIntoConstraints = false
        iv.transform = CGAffineTransform(scaleX: 0.72, y: 0.72)
        iv.alpha = 0.0

        let title = UILabel()
        title.text = "CINECONTROL"
        title.font = MonitorPalette.monoFont(size: 16, weight: .bold)
        title.textColor = MonitorPalette.textPrimary
        title.alpha = 0.0
        title.translatesAutoresizingMaskIntoConstraints = false

        splash.addSubview(iv)
        splash.addSubview(title)
        view.addSubview(splash)

        NSLayoutConstraint.activate([
            iv.centerXAnchor.constraint(equalTo: splash.centerXAnchor),
            iv.centerYAnchor.constraint(equalTo: splash.centerYAnchor, constant: -14),
            iv.widthAnchor.constraint(equalToConstant: 112),
            iv.heightAnchor.constraint(equalToConstant: 112),
            title.centerXAnchor.constraint(equalTo: splash.centerXAnchor),
            title.topAnchor.constraint(equalTo: iv.bottomAnchor, constant: 14)
        ])

        UIView.animate(withDuration: 0.42, delay: 0.04, usingSpringWithDamping: 0.72, initialSpringVelocity: 0.6, options: [], animations: {
            iv.alpha = 1.0
            iv.transform = .identity
            title.alpha = 1.0
        }) { _ in
            UIView.animate(withDuration: 0.34, delay: 0.38, options: .curveEaseIn, animations: {
                iv.transform = CGAffineTransform(scaleX: 1.16, y: 1.16)
                splash.alpha = 0.0
            }) { _ in
                splash.removeFromSuperview()
            }
        }
    }

    // MARK: - UI Construction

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

        streamDiagLabel.font = MonitorPalette.monoFont(size: 9.5, weight: .medium)
        streamDiagLabel.textColor = MonitorPalette.accentCyan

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
            tallyBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 112),
            tallyBadge.heightAnchor.constraint(equalToConstant: 26)
        ])

        styleHeaderButton(quickUSBButton, title: "USB-C", color: MonitorPalette.accentCyan)
        styleHeaderButton(fullScreenButton, title: "FULL", color: MonitorPalette.textPrimary)
        styleHeaderButton(reportButton, title: "RPT \(takeLog.count)", color: MonitorPalette.accentCyan)
        styleHeaderButton(settingsButton, title: "CONFIG", color: MonitorPalette.accentAmber)

        let leftHUD = UIStackView(arrangedSubviews: [brandBadge, statusDot, statusLabel, streamDiagLabel, thermalLabel])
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

        // Preview Canvas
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

        // Waiting-for-real-camera overlay
        waitingOverlay.backgroundColor = UIColor(red: 0.04, green: 0.05, blue: 0.06, alpha: 0.92)
        waitingOverlay.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.addSubview(waitingOverlay)
        pin(waitingOverlay, to: previewContainer)

        waitingLogo.image = UIImage(named: "LaunchLogo")
        waitingLogo.contentMode = .scaleAspectFit
        waitingLogo.layer.cornerRadius = 16
        waitingLogo.clipsToBounds = true
        waitingLogo.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            waitingLogo.widthAnchor.constraint(equalToConstant: 64),
            waitingLogo.heightAnchor.constraint(equalToConstant: 64)
        ])

        waitingTitle.font = MonitorPalette.monoFont(size: 15, weight: .bold)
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

        let waitStack = UIStackView(arrangedSubviews: [waitingLogo, waitingTitle, waitingDetail, retryButton])
        waitStack.axis = .vertical
        waitStack.alignment = .center
        waitStack.spacing = 10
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

        // Animated AF focus reticle
        focusReticle.frame = CGRect(x: 0, y: 0, width: 72, height: 72)
        focusReticle.layer.borderWidth = 2
        focusReticle.layer.borderColor = MonitorPalette.accentCyan.cgColor
        focusReticle.layer.cornerRadius = 6
        focusReticle.alpha = 0
        focusReticle.isUserInteractionEnabled = false
        previewContainer.addSubview(focusReticle)

        // Shutter flash overlay for SNAP still grabs
        flashOverlay.backgroundColor = .white
        flashOverlay.alpha = 0
        flashOverlay.isUserInteractionEnabled = false
        flashOverlay.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.addSubview(flashOverlay)
        pin(flashOverlay, to: previewContainer)

        // Minimal pulsing REC tally dot visible in FULL screen mode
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

        // Non-blocking toast banner
        toastBanner.backgroundColor = MonitorPalette.surfaceElevated.withAlphaComponent(0.95)
        toastBanner.layer.cornerRadius = 8
        toastBanner.layer.borderWidth = 1
        toastBanner.layer.borderColor = MonitorPalette.accentAmber.withAlphaComponent(0.6).cgColor
        toastBanner.alpha = 0
        toastBanner.isUserInteractionEnabled = false
        toastBanner.translatesAutoresizingMaskIntoConstraints = false

        toastLabel.font = MonitorPalette.monoFont(size: 11, weight: .bold)
        toastLabel.textColor = MonitorPalette.textPrimary
        toastLabel.textAlignment = .center
        toastLabel.numberOfLines = 2
        toastLabel.translatesAutoresizingMaskIntoConstraints = false
        toastBanner.addSubview(toastLabel)
        previewContainer.addSubview(toastBanner)
        NSLayoutConstraint.activate([
            toastBanner.topAnchor.constraint(equalTo: previewContainer.topAnchor, constant: 12),
            toastBanner.centerXAnchor.constraint(equalTo: previewContainer.centerXAnchor),
            toastBanner.leadingAnchor.constraint(greaterThanOrEqualTo: previewContainer.leadingAnchor, constant: 18),
            toastBanner.trailingAnchor.constraint(lessThanOrEqualTo: previewContainer.trailingAnchor, constant: -18),
            toastLabel.topAnchor.constraint(equalTo: toastBanner.topAnchor, constant: 7),
            toastLabel.bottomAnchor.constraint(equalTo: toastBanner.bottomAnchor, constant: -7),
            toastLabel.leadingAnchor.constraint(equalTo: toastBanner.leadingAnchor, constant: 12),
            toastLabel.trailingAnchor.constraint(equalTo: toastBanner.trailingAnchor, constant: -12)
        ])

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(resetZoom))
        doubleTap.numberOfTapsRequired = 2
        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handlePreviewTap(_:)))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        previewContainer.addGestureRecognizer(pinch)
        previewContainer.addGestureRecognizer(pan)
        previewContainer.addGestureRecognizer(doubleTap)
        previewContainer.addGestureRecognizer(singleTap)

        // Exposure Strip
        expStrip.axis = .horizontal
        expStrip.spacing = 6
        expStrip.distribution = .fillEqually
        [fpsButton, shutterButton, apertureButton, isoButton, wbButton].forEach { expStrip.addArrangedSubview($0) }

        // Scopes Dock
        bottomScopesStack.axis = .horizontal
        bottomScopesStack.spacing = 8
        bottomScopesStack.distribution = .fillEqually
        bottomScopesStack.addArrangedSubview(waveformView)
        bottomScopesStack.addArrangedSubview(histogramView)
        scopeHeightConstraint = bottomScopesStack.heightAnchor.constraint(equalToConstant: 104)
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

        recWrapContainer.translatesAutoresizingMaskIntoConstraints = false
        recWrapContainer.addSubview(recordButton)
        NSLayoutConstraint.activate([
            recordButton.centerXAnchor.constraint(equalTo: recWrapContainer.centerXAnchor),
            recordButton.centerYAnchor.constraint(equalTo: recWrapContainer.centerYAnchor),
            recWrapContainer.heightAnchor.constraint(equalToConstant: 70),
            recWrapContainer.widthAnchor.constraint(greaterThanOrEqualToConstant: 74)
        ])

        afButton.activeColor = MonitorPalette.accentCyan
        magButton.activeColor = MonitorPalette.accentAmber
        falseColorToggle.activeColor = MonitorPalette.accentMagenta
        peakingToggle.activeColor = MonitorPalette.accentGreen
        scopeModeToggle.activeColor = MonitorPalette.accentCyan
        lookToggle.activeColor = MonitorPalette.accentAmber
        levelToggle.activeColor = MonitorPalette.accentGreen
        snapButton.activeColor = MonitorPalette.accentCyan
        markerButton.activeColor = MonitorPalette.accentAmber
        photoButton.activeColor = MonitorPalette.accentCyan
        proxyButton.activeColor = MonitorPalette.accentRed
        focusNearButton.activeColor = MonitorPalette.accentCyan
        focusFarButton.activeColor = MonitorPalette.accentCyan
        flipButton.activeColor = MonitorPalette.accentAmber
        timerButton.activeColor = MonitorPalette.accentCyan
        timelapseButton.activeColor = MonitorPalette.accentAmber

        let row0 = makeRailRow([afButton, magButton])
        let row1 = makeRailRow([focusNearButton, focusFarButton])
        let row2 = makeRailRow([photoButton, proxyButton])
        let row3 = makeRailRow([zebraToggle, falseColorToggle])
        let row4 = makeRailRow([peakingToggle, guideToggle])
        let row5 = makeRailRow([scopeModeToggle, anamorphicToggle])
        let row6 = makeRailRow([lookToggle, levelToggle])
        let row7 = makeRailRow([snapButton, markerButton])
        let row8 = makeRailRow([flipButton, timerButton])
        let row9 = makeRailRow([timelapseButton])

        rightRailStack.axis = .vertical
        rightRailStack.spacing = 5
        rightRailStack.translatesAutoresizingMaskIntoConstraints = false
        [row0, row1, row2, row3, row4, row5, row6, row7, row8, row9].forEach { rightRailStack.addArrangedSubview($0) }

        rightRailScrollView.showsVerticalScrollIndicator = false
        rightRailScrollView.showsHorizontalScrollIndicator = false
        rightRailScrollView.alwaysBounceVertical = true
        rightRailScrollView.translatesAutoresizingMaskIntoConstraints = false
        rightRailScrollView.addSubview(rightRailStack)

        NSLayoutConstraint.activate([
            rightRailStack.topAnchor.constraint(equalTo: rightRailScrollView.topAnchor),
            rightRailStack.leadingAnchor.constraint(equalTo: rightRailScrollView.leadingAnchor),
            rightRailStack.trailingAnchor.constraint(equalTo: rightRailScrollView.trailingAnchor),
            rightRailStack.bottomAnchor.constraint(equalTo: rightRailScrollView.bottomAnchor),
            rightRailStack.widthAnchor.constraint(equalTo: rightRailScrollView.widthAnchor)
        ])

        rightRailContainer.translatesAutoresizingMaskIntoConstraints = false
        rightRailContainer.addSubview(recWrapContainer)
        rightRailContainer.addSubview(rightRailScrollView)
        NSLayoutConstraint.activate([
            recWrapContainer.topAnchor.constraint(equalTo: rightRailContainer.topAnchor),
            recWrapContainer.leadingAnchor.constraint(equalTo: rightRailContainer.leadingAnchor),
            recWrapContainer.trailingAnchor.constraint(equalTo: rightRailContainer.trailingAnchor),
            rightRailScrollView.topAnchor.constraint(equalTo: recWrapContainer.bottomAnchor, constant: 4),
            rightRailScrollView.leadingAnchor.constraint(equalTo: rightRailContainer.leadingAnchor),
            rightRailScrollView.trailingAnchor.constraint(equalTo: rightRailContainer.trailingAnchor),
            rightRailScrollView.bottomAnchor.constraint(equalTo: rightRailContainer.bottomAnchor)
        ])
        railWidthConstraint = rightRailContainer.widthAnchor.constraint(equalToConstant: 148)
        railHeightConstraint = rightRailContainer.heightAnchor.constraint(equalToConstant: 210)
        railWidthConstraint?.isActive = true

        let centerCol = UIStackView(arrangedSubviews: [previewContainer, expStrip, bottomScopesStack])
        centerCol.axis = .vertical
        centerCol.spacing = 6

        mainStack.axis = .horizontal
        mainStack.spacing = 8
        mainStack.addArrangedSubview(centerCol)
        mainStack.addArrangedSubview(rightRailContainer)

        rootStack.axis = .vertical
        rootStack.spacing = 6
        rootStack.addArrangedSubview(topBar)
        rootStack.addArrangedSubview(mainStack)
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rootStack)

        let safe = view.safeAreaLayoutGuide
        rootTopConstraint = rootStack.topAnchor.constraint(equalTo: safe.topAnchor, constant: 4)
        rootLeadConstraint = rootStack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 6)
        rootTrailConstraint = rootStack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -6)
        rootBotConstraint = rootStack.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -4)
        NSLayoutConstraint.activate([
            rootTopConstraint!,
            rootLeadConstraint!,
            rootTrailConstraint!,
            rootBotConstraint!
        ])
    }

    private func makeRailRow(_ views: [UIView]) -> UIStackView {
        let row = UIStackView(arrangedSubviews: views)
        row.axis = .horizontal
        row.spacing = 5
        row.distribution = .fillEqually
        return row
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
        rightRailContainer.isHidden = isFull
        bottomScopesStack.isHidden = isFull || (!settings.showWaveform && !settings.showHistogram)
        fullScreenButton.setTitle(isFull ? "HUD" : "FULL", for: .normal)
        fullScreenTallyDot.isHidden = !(isFull && exposure.isRecording)

        // True edge-to-edge full screen when HUD is hidden
        rootTopConstraint?.constant = isFull ? 0 : 4
        rootLeadConstraint?.constant = isFull ? 0 : 6
        rootTrailConstraint?.constant = isFull ? 0 : -6
        rootBotConstraint?.constant = isFull ? 0 : -4
        previewContainer.layer.cornerRadius = isFull ? 0 : 10
        previewContainer.layer.borderWidth = isFull ? 0 : 2

        let isPortrait = size.height > size.width
        let aspect = max(size.width, size.height) / max(1, min(size.width, size.height))
        let isIPadLike = UIDevice.current.userInterfaceIdiom == .pad || aspect < 1.55

        if isPortrait {
            mainStack.axis = .vertical
            railWidthConstraint?.isActive = false
            railHeightConstraint?.constant = isIPadLike ? 220 : 200
            railHeightConstraint?.isActive = !isFull
            scopeHeightConstraint?.constant = isIPadLike ? 102 : 76
        } else {
            mainStack.axis = .horizontal
            railHeightConstraint?.isActive = false
            railWidthConstraint?.constant = isIPadLike ? 164 : 138
            railWidthConstraint?.isActive = !isFull
            // Keep scopes compact on wide 19.5:9 / 20:9 iPhones so live view dominates
            scopeHeightConstraint?.constant = isIPadLike ? 114 : 68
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
        magButton.addTarget(self, action: #selector(cycleMag), for: .touchUpInside)
        zebraToggle.addTarget(self, action: #selector(toggleZebra), for: .touchUpInside)
        falseColorToggle.addTarget(self, action: #selector(toggleFalseColor), for: .touchUpInside)
        peakingToggle.addTarget(self, action: #selector(togglePeaking), for: .touchUpInside)
        scopeModeToggle.addTarget(self, action: #selector(cycleScopeMode), for: .touchUpInside)
        guideToggle.addTarget(self, action: #selector(cycleGuide), for: .touchUpInside)
        anamorphicToggle.addTarget(self, action: #selector(cycleAnamorphic), for: .touchUpInside)
        lookToggle.addTarget(self, action: #selector(cycleLook), for: .touchUpInside)
        levelToggle.addTarget(self, action: #selector(toggleLevel), for: .touchUpInside)
        snapButton.addTarget(self, action: #selector(snapTapped), for: .touchUpInside)
        markerButton.addTarget(self, action: #selector(markerTapped), for: .touchUpInside)
        photoButton.addTarget(self, action: #selector(photoTapped), for: .touchUpInside)
        proxyButton.addTarget(self, action: #selector(proxyTapped), for: .touchUpInside)
        focusNearButton.addTarget(self, action: #selector(focusNearTapped), for: .touchUpInside)
        focusFarButton.addTarget(self, action: #selector(focusFarTapped), for: .touchUpInside)
        flipButton.addTarget(self, action: #selector(toggleFlip), for: .touchUpInside)
        timerButton.addTarget(self, action: #selector(selfTimerTapped), for: .touchUpInside)
        timelapseButton.addTarget(self, action: #selector(cycleTimelapse), for: .touchUpInside)

        fpsButton.addTarget(self, action: #selector(pickFPS), for: .touchUpInside)
        shutterButton.addTarget(self, action: #selector(pickShutter), for: .touchUpInside)
        apertureButton.addTarget(self, action: #selector(pickAperture), for: .touchUpInside)
        isoButton.addTarget(self, action: #selector(pickISO), for: .touchUpInside)
        wbButton.addTarget(self, action: #selector(pickWB), for: .touchUpInside)
    }

    // MARK: - Animations (GPU-Accelerated)

    private func setPulse(on view: UIView, active: Bool) {
        let key = "cinecontrol.pulse"
        if active {
            guard view.layer.animation(forKey: key) == nil else { return }
            let anim = CABasicAnimation(keyPath: "opacity")
            anim.fromValue = 1.0
            anim.toValue = 0.25
            anim.duration = 0.65
            anim.autoreverses = true
            anim.repeatCount = .infinity
            anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            view.layer.add(anim, forKey: key)
        } else {
            view.layer.removeAnimation(forKey: key)
            view.layer.opacity = 1.0
        }
    }

    private func animateFocusReticle(at point: CGPoint) {
        focusReticle.center = point
        focusReticle.layer.borderColor = MonitorPalette.accentCyan.cgColor
        focusReticle.transform = CGAffineTransform(scaleX: 1.5, y: 1.5)
        focusReticle.alpha = 1.0

        UIView.animate(withDuration: 0.24, delay: 0, usingSpringWithDamping: 0.68, initialSpringVelocity: 0.9, options: [], animations: {
            self.focusReticle.transform = .identity
        }) { _ in
            UIView.animate(withDuration: 0.12, animations: {
                self.focusReticle.layer.borderColor = MonitorPalette.accentGreen.cgColor
                self.focusReticle.transform = CGAffineTransform(scaleX: 0.88, y: 0.88)
            }) { _ in
                UIView.animate(withDuration: 0.35, delay: 0.28, options: [], animations: {
                    self.focusReticle.alpha = 0.0
                })
            }
        }
    }

    private func showToast(_ message: String, color: UIColor = MonitorPalette.accentAmber, duration: TimeInterval = 2.0) {
        toastHideWorkItem?.cancel()
        toastLabel.text = message
        toastBanner.layer.borderColor = color.withAlphaComponent(0.75).cgColor
        toastBanner.transform = CGAffineTransform(translationX: 0, y: -14)

        UIView.animate(withDuration: 0.26, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0.5, options: [.allowUserInteraction], animations: {
            self.toastBanner.alpha = 1.0
            self.toastBanner.transform = .identity
        })

        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            UIView.animate(withDuration: 0.22) {
                self.toastBanner.alpha = 0.0
                self.toastBanner.transform = CGAffineTransform(translationX: 0, y: -10)
            }
        }
        toastHideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
    }

    // MARK: - Connection Management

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
        breRemote.stop()
    }

    private func startCurrentMode() {
        stopAllTransports()
        hasReceivedRealFrame = false
        lastRawFrame = nil
        frameCounter = 0
        measuredFPS = 0
        streamDiagLabel.text = ""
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
            updateStatus("LINKING…", color: MonitorPalette.accentCyan, pulse: true)
            transport.connect()
        case .usb:
            showWaitingOverlay(
                title: "USB-C / UVC SCAN",
                detail: USBCameraClient.isSupportedOnDevice
                    ? "Connect \(settings.brand.name) via USB-C data cable, Lightning-to-USB-3 adapter, or HDMI-to-USB-C capture card (iOS 17+)."
                    : "iOS 12.5.8 doesn't support USB PTP or UVC. Tap WI-FI to use Canon PTP/IP (15740) on iPad mini 2."
            )
            updateStatus("USB-C SCAN…", color: MonitorPalette.accentCyan, pulse: true)
            usbClient.startScanning(for: settings.brand)
        case .bluetooth:
            showWaitingOverlay(
                title: "BLUETOOTH SCAN",
                detail: "Put your \(settings.brand.name) camera into Bluetooth pairing mode."
            )
            updateStatus("BLE SCAN…", color: MonitorPalette.accentCyan, pulse: true)
            if settings.brand == .canon {
                breRemote.start()
            } else {
                bleClient.startScanning(for: settings.brand)
            }
        case .testChart:
            waitingOverlay.isHidden = true
            updateStatus("TEST CHART", color: MonitorPalette.accentAmber, pulse: false)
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
        if waitingOverlay.isHidden {
            waitingOverlay.alpha = 0
            waitingOverlay.isHidden = false
            UIView.animate(withDuration: 0.22) {
                self.waitingOverlay.alpha = 1
            }
        }
    }

    private func updateStatus(_ text: String, color: UIColor, pulse: Bool = false) {
        statusLabel.text = text.uppercased()
        statusDot.backgroundColor = color
        setPulse(on: statusDot, active: pulse)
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
            showToast("DEVICE HOT — CONSIDER LOWERING BRIGHTNESS", color: MonitorPalette.accentRed, duration: 3.0)
        @unknown default:
            thermalLabel.text = "OK"
        }
    }

    @objc private func handleMemoryWarning() {
        zebraImageView.image = nil
        falseColorImageView.image = nil
        peakingImageView.image = nil
        lastRawFrame = nil
    }

    @objc private func handleAppBecameActive() {
        UIApplication.shared.isIdleTimerDisabled = true
    }

    private func updateLevelSensor() {
        if settings.showLevel && motionManager.isDeviceMotionAvailable {
            motionManager.deviceMotionUpdateInterval = 1.0 / 20.0
            motionManager.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
                guard let self = self, let g = data?.gravity else { return }
                let angle: CGFloat
                let orient = UIApplication.shared.statusBarOrientation
                if orient == .landscapeLeft || orient == .landscapeRight {
                    angle = CGFloat(atan2(g.x, -g.y)) - (orient == .landscapeRight ? CGFloat.pi / 2 : -CGFloat.pi / 2)
                } else {
                    angle = CGFloat(atan2(g.x, -g.y))
                }
                self.guideOverlay.rollAngleRadians = angle
            }
        } else {
            motionManager.stopDeviceMotionUpdates()
        }
    }

    private func refreshHUDLabels() {
        fpsButton.setValue(exposure.frameRate)
        if let angle = exposure.shutterAngleText {
            shutterButton.setValue("\(exposure.shutterSpeed) (\(angle))")
        } else {
            shutterButton.setValue(exposure.shutterSpeed)
        }
        apertureButton.setValue(exposure.aperture)
        isoButton.setValue(exposure.iso)
        wbButton.setValue(exposure.whiteBalance)
        let batText: String
        if exposure.batteryText == "--%" && UIDevice.current.batteryLevel >= 0 {
            batText = "\(Int(round(UIDevice.current.batteryLevel * 100)))%"
        } else {
            batText = exposure.batteryText
        }
        let cardSuffix = exposure.cardRemaining == "--" ? "" : "  \(exposure.cardRemaining)"
        batteryLabel.text = "BAT \(batText)\(cardSuffix)"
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
        guideOverlay.showLevel = settings.showLevel
        guideOverlay.setNeedsDisplay()
        anamorphicToggle.isActiveTool = settings.anamorphic != .off
        anamorphicToggle.setValue(settings.anamorphic.label)
        lookToggle.isActiveTool = settings.lookPreset != .off
        lookToggle.setValue(settings.lookPreset.label)
        levelToggle.isActiveTool = settings.showLevel
        levelToggle.setValue(settings.showLevel ? "ON" : "OFF")
        magButton.isActiveTool = currentZoom > 1.01
        magButton.setValue(String(format: "%.1fx", currentZoom))
        markerButton.isActiveTool = exposure.isRecording && currentTakeStarred
        flipButton.isActiveTool = settings.flipHorizontal
        let tlSec = Int(timelapseIntervals[timelapseIndex])
        timelapseButton.isActiveTool = tlSec > 0
        timelapseButton.setValue(tlSec > 0 ? "\(tlSec)s" : "OFF")

        let maxX = max(0, previewContainer.bounds.width * (currentZoom - 1.0) / 2.0)
        let maxY = max(0, previewContainer.bounds.height * (currentZoom - 1.0) / 2.0)
        panOffset.x = min(max(panOffset.x, -maxX), maxX)
        panOffset.y = min(max(panOffset.y, -maxY), maxY)

        let sx = settings.anamorphic.scaleX * currentZoom * (settings.flipHorizontal ? -1 : 1)
        let sy = currentZoom * (settings.flipVertical ? -1 : 1)
        let tx = CGAffineTransform(translationX: panOffset.x, y: panOffset.y).scaledBy(x: sx, y: sy)
        UIView.animate(withDuration: 0.18, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.4, options: [.allowUserInteraction], animations: {
            self.previewTransformView.transform = tx
        })

        if !settings.showZebra { zebraImageView.image = nil }
        if !settings.showFalseColor { falseColorImageView.image = nil }
        if !settings.showPeaking { peakingImageView.image = nil }
    }

    private func ingestFrame(_ image: UIImage) {
        if !waitingOverlay.isHidden {
            UIView.animate(withDuration: 0.22, animations: {
                self.waitingOverlay.alpha = 0
            }) { _ in
                self.waitingOverlay.isHidden = true
                self.waitingOverlay.alpha = 1
            }
        }
        hasReceivedRealFrame = true
        lastRawFrame = image
        if proxyRecorder.isRecording, let cg = image.cgImage { proxyRecorder.append(cg) }

        // Stream FPS & resolution diagnostics
        frameCounter += 1
        let now = CACurrentMediaTime()
        if now - lastFPSTime >= 1.0 {
            measuredFPS = Int(round(Double(frameCounter) / (now - lastFPSTime)))
            frameCounter = 0
            lastFPSTime = now
            if let cg = image.cgImage {
                lastResolutionText = "\(cg.width)×\(cg.height)"
            }
            streamDiagLabel.text = "\(measuredFPS)fps \(lastResolutionText)"
        }

        // Apply preview Look/LUT on background queue without stalling live feed
        let look = settings.lookPreset
        if look == .off {
            previewImageView.image = image
        } else if !isApplyingLook {
            isApplyingLook = true
            lookQueue.async { [weak self] in
                guard let self = self else { return }
                let styled = self.lookEngine.apply(look: look, to: image)
                DispatchQueue.main.async {
                    self.isApplyingLook = false
                    self.previewImageView.image = styled
                }
            }
        }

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

    // MARK: - Actions

    @objc private func toggleQuickUSB() {
        hapticLight.impactOccurred()
        settings.mode = (settings.mode == .usb) ? .wifi : .usb
        settings.save()
        showToast(settings.mode == .usb ? "SWITCHED TO USB-C / UVC" : "SWITCHED TO WI-FI", color: MonitorPalette.accentCyan)
        startCurrentMode()
    }

    @objc private func handlePreviewTap(_ gesture: UITapGestureRecognizer) {
        let pt = gesture.location(in: previewContainer)
        if settings.layoutMode == .fullScreen {
            toggleFullScreen()
            return
        }
        if hasReceivedRealFrame {
            hapticLight.impactOccurred()
            animateFocusReticle(at: pt)
            switch settings.mode {
            case .wifi: activeWiFiTransport.triggerAF()
            case .usb: usbClient.triggerAF()
            default: break
            }
        } else {
            toggleFullScreen()
        }
    }

    @objc private func afTapped() {
        afButton.isActiveTool = true
        let center = CGPoint(x: previewContainer.bounds.midX, y: previewContainer.bounds.midY)
        animateFocusReticle(at: center)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            self.afButton.isActiveTool = false
        }
        switch settings.mode {
        case .wifi: activeWiFiTransport.triggerAF()
        case .usb: usbClient.triggerAF()
        default: break
        }
    }

    @objc private func cycleMag() {
        if currentZoom < 1.5 { currentZoom = 2.0 }
        else if currentZoom < 3.0 { currentZoom = 4.0 }
        else { currentZoom = 1.0 }
        applyTransformAndToggles()
        showToast(String(format: "FOCUS MAG %.1fx", currentZoom), color: MonitorPalette.accentAmber, duration: 1.2)
    }

    @objc private func retryTapped() {
        hapticLight.impactOccurred()
        startCurrentMode()
    }

    @objc private func toggleFullScreen() {
        hapticLight.impactOccurred()
        settings.layoutMode = settings.layoutMode.next()
        settings.save()
        UIView.animate(withDuration: 0.24, delay: 0, usingSpringWithDamping: 0.88, initialSpringVelocity: 0.4, options: [], animations: {
            self.applyLayout(for: self.view.bounds.size)
            self.view.layoutIfNeeded()
        })
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        if gesture.state == .changed {
            currentZoom = max(1.0, min(4.0, currentZoom * gesture.scale))
            gesture.scale = 1.0
            applyTransformAndToggles()
        }
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard currentZoom > 1.01 else { return }
        let t = gesture.translation(in: previewContainer)
        panOffset.x += t.x
        panOffset.y += t.y
        gesture.setTranslation(.zero, in: previewContainer)
        let maxX = max(0, previewContainer.bounds.width * (currentZoom - 1.0) / 2.0)
        let maxY = max(0, previewContainer.bounds.height * (currentZoom - 1.0) / 2.0)
        panOffset.x = min(max(panOffset.x, -maxX), maxX)
        panOffset.y = min(max(panOffset.y, -maxY), maxY)
        let sx = settings.anamorphic.scaleX * currentZoom * (settings.flipHorizontal ? -1 : 1)
        let sy = currentZoom * (settings.flipVertical ? -1 : 1)
        previewTransformView.transform = CGAffineTransform(translationX: panOffset.x, y: panOffset.y).scaledBy(x: sx, y: sy)
    }

    @objc private func resetZoom() {
        hapticLight.impactOccurred()
        currentZoom = 1.0
        panOffset = .zero
        applyTransformAndToggles()
        showToast("ZOOM 1.0x", color: MonitorPalette.accentAmber, duration: 1.0)
    }

    @objc private func toggleFlip() {
        settings.flipHorizontal.toggle()
        settings.save()
        applyTransformAndToggles()
        showToast(settings.flipHorizontal ? "MIRROR ON" : "MIRROR OFF", color: MonitorPalette.accentAmber, duration: 1.0)
    }

    @objc private func selfTimerTapped() {
        if selfTimerRemaining > 0 {
            selfTimerWorkItem?.cancel()
            selfTimerRemaining = 0
            timerButton.isActiveTool = false
            timerButton.setValue("10s")
            showToast("SELF-TIMER CANCELLED", color: MonitorPalette.textMuted, duration: 1.2)
            return
        }
        selfTimerRemaining = 10
        timerButton.isActiveTool = true
        stepSelfTimer()
    }

    private func stepSelfTimer() {
        guard selfTimerRemaining > 0 else {
            timerButton.isActiveTool = false
            timerButton.setValue("10s")
            photoTapped()
            return
        }
        timerButton.setValue("\(selfTimerRemaining)s")
        showToast("PHOTO IN \(selfTimerRemaining)s", color: MonitorPalette.accentCyan, duration: 0.9)
        selfTimerRemaining -= 1
        let item = DispatchWorkItem { [weak self] in
            self?.stepSelfTimer()
        }
        selfTimerWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: item)
    }

    @objc private func cycleTimelapse() {
        timelapseTimer?.invalidate()
        timelapseTimer = nil
        timelapseIndex = (timelapseIndex + 1) % timelapseIntervals.count
        let interval = timelapseIntervals[timelapseIndex]
        applyTransformAndToggles()
        if interval > 0 {
            showToast("TIMELAPSE EVERY \(Int(interval))s", color: MonitorPalette.accentAmber, duration: 1.6)
            timelapseTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
                self?.photoTapped()
            }
        } else {
            showToast("TIMELAPSE OFF", color: MonitorPalette.textMuted, duration: 1.2)
        }
    }

    @objc private func toggleZebra() { settings.showZebra.toggle(); settings.save(); applyTransformAndToggles() }
    @objc private func toggleFalseColor() { settings.showFalseColor.toggle(); settings.save(); applyTransformAndToggles() }
    @objc private func togglePeaking() { settings.showPeaking.toggle(); settings.save(); applyTransformAndToggles() }
    @objc private func cycleScopeMode() { settings.scopeMode = settings.scopeMode.next(); settings.save(); applyTransformAndToggles() }
    @objc private func cycleGuide() { settings.aspectGuide = settings.aspectGuide.next(); settings.save(); applyTransformAndToggles() }
    @objc private func cycleAnamorphic() { settings.anamorphic = settings.anamorphic.next(); settings.save(); applyTransformAndToggles() }

    @objc private func cycleLook() {
        settings.lookPreset = settings.lookPreset.next()
        settings.save()
        applyTransformAndToggles()
        showToast("LOOK: \(settings.lookPreset.label)", color: MonitorPalette.accentAmber, duration: 1.3)
    }

    @objc private func toggleLevel() {
        settings.showLevel.toggle()
        settings.save()
        updateLevelSensor()
        applyTransformAndToggles()
    }

    @objc private func snapTapped() {
        guard let img = previewImageView.image ?? lastRawFrame else {
            showToast("NO LIVE FRAME TO SNAP", color: MonitorPalette.accentRed)
            return
        }
        // Shutter flash animation
        flashOverlay.alpha = 0.85
        UIView.animate(withDuration: 0.25) { self.flashOverlay.alpha = 0.0 }
        hapticMedium.impactOccurred()

        let status = PHPhotoLibrary.authorizationStatus()
        if status == .authorized {
            UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
            showToast("STILL SAVED TO PHOTOS", color: MonitorPalette.accentGreen)
        } else if status == .notDetermined {
            PHPhotoLibrary.requestAuthorization { [weak self] newStatus in
                DispatchQueue.main.async {
                    if newStatus == .authorized {
                        UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                        self?.showToast("STILL SAVED TO PHOTOS", color: MonitorPalette.accentGreen)
                    } else {
                        self?.shareImageFallback(img)
                    }
                }
            }
        } else {
            shareImageFallback(img)
        }
    }

    private func shareImageFallback(_ image: UIImage) {
        let vc = UIActivityViewController(activityItems: [image], applicationActivities: nil)
        if let pop = vc.popoverPresentationController {
            pop.sourceView = snapButton
            pop.sourceRect = snapButton.bounds
        }
        present(vc, animated: true)
    }

    @objc private func markerTapped() {
        if exposure.isRecording {
            currentTakeStarred = true
            currentTakeMarkers.append(recSeconds)
            markerButton.isActiveTool = true
            hapticNote.notificationOccurred(.success)
            showToast(String(format: "★ CIRCLE TAKE • MARK %02d:%02d", recSeconds / 60, recSeconds % 60), color: MonitorPalette.accentAmber)
        } else if !takeLog.isEmpty {
            let idx = takeLog.count - 1
            takeLog[idx].isGoodTake.toggle()
            TakeLogStore.save(takeLog)
            let starred = takeLog[idx].isGoodTake
            showToast(starred ? "★ LAST TAKE STARRED" : "STAR REMOVED", color: MonitorPalette.accentAmber, duration: 1.5)
        } else {
            showToast("START REC TO DROP MARKERS", color: MonitorPalette.textMuted, duration: 1.5)
        }
    }

    @objc private func photoTapped() {
        flashOverlay.alpha = 0.72
        UIView.animate(withDuration: 0.22) { self.flashOverlay.alpha = 0.0 }
        hapticMedium.impactOccurred()
        switch settings.mode {
        case .wifi:
            activeWiFiTransport.takePhoto()
            showToast("SHUTTER TRIGGERED (WI-FI)", color: MonitorPalette.accentCyan, duration: 1.4)
        case .usb:
            usbClient.takePhoto()
            showToast("SHUTTER TRIGGERED (USB)", color: MonitorPalette.accentCyan, duration: 1.4)
        case .bluetooth:
            if settings.brand == .canon { breRemote.takePhoto() }
            showToast("SHUTTER TRIGGERED (BR-E1)", color: MonitorPalette.accentCyan, duration: 1.4)
        case .testChart:
            showToast("TEST CHART: PHOTO", color: MonitorPalette.accentAmber, duration: 1.2)
        }
    }

    @objc private func proxyTapped() {
        hapticMedium.impactOccurred()
        if proxyRecorder.isRecording {
            proxyButton.isActiveTool = false
            proxyButton.setValue("PROXY")
            proxyRecorder.finish { [weak self] msg in
                self?.showToast(msg.uppercased(), color: MonitorPalette.accentGreen, duration: 2.2)
            }
        } else {
            proxyRecorder.begin()
            proxyButton.isActiveTool = true
            proxyButton.setValue("STOP")
            showToast("PROXY REC STARTED (H.264)", color: MonitorPalette.accentRed, duration: 1.8)
        }
    }

    @objc private func focusNearTapped() {
        hapticLight.impactOccurred()
        switch settings.mode {
        case .wifi: activeWiFiTransport.focus(step: -1)
        case .usb: usbClient.focus(step: -1)
        default: break
        }
        showToast("FOCUS NEAR", color: MonitorPalette.accentCyan, duration: 0.8)
    }

    @objc private func focusFarTapped() {
        hapticLight.impactOccurred()
        switch settings.mode {
        case .wifi: activeWiFiTransport.focus(step: 1)
        case .usb: usbClient.focus(step: 1)
        default: break
        }
        showToast("FOCUS FAR", color: MonitorPalette.accentCyan, duration: 0.8)
    }

    @objc private func recordTapped() {
        hapticMedium.impactOccurred()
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
            if settings.brand == .canon {
                breRemote.toggleRecord()
            } else {
                bleClient.sendRecordTrigger(start: !exposure.isRecording)
            }
            exposure.isRecording.toggle()
            updateRecordingUI()
        case .testChart:
            exposure.isRecording.toggle()
            updateRecordingUI()
        }
    }

    private func updateRecordingUI() {
        let rec = exposure.isRecording
        UIView.animate(withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.65, initialSpringVelocity: 0.8, options: [], animations: {
            self.recordInner.layer.cornerRadius = rec ? 6 : 21
            self.recordInner.transform = rec ? CGAffineTransform(scaleX: 0.72, y: 0.72) : .identity
            self.previewContainer.layer.borderColor = rec ? MonitorPalette.accentRed.cgColor : MonitorPalette.border.cgColor
        })
        fullScreenTallyDot.isHidden = !(settings.layoutMode == .fullScreen && rec)
        setPulse(on: fullScreenTallyDot, active: rec)

        if rec {
            recSeconds = 0
            currentTakeMarkers = []
            currentTakeStarred = false
            markerButton.isActiveTool = false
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
            codec: exposure.codec,
            isGoodTake: currentTakeStarred,
            markers: currentTakeMarkers
        )
        takeLog.append(entry)
        TakeLogStore.save(takeLog)
        markerButton.isActiveTool = false
        refreshHUDLabels()
    }

    @objc private func openSettings() {
        hapticLight.impactOccurred()
        let vc = SettingsViewController()
        vc.delegate = self
        vc.settings = settings
        vc.modalPresentationStyle = .formSheet
        present(vc, animated: true)
    }

    @objc private func openReport() {
        hapticLight.impactOccurred()
        let vc = CameraReportViewController()
        vc.takes = takeLog
        vc.onClear = { [weak self] in
            self?.takeLog.removeAll()
            TakeLogStore.save([])
            self?.refreshHUDLabels()
        }
        vc.modalPresentationStyle = .formSheet
        present(vc, animated: true)
    }

    private func presentPicker(title: String, options: [String], path: String, source: UIView) {
        let alert = UIAlertController(title: "\(settings.brand.name) • \(title)", message: nil, preferredStyle: .actionSheet)
        for opt in options {
            alert.addAction(UIAlertAction(title: opt, style: .default) { [weak self] _ in
                guard let self = self else { return }
                self.hapticLight.impactOccurred()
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
                if path == "tv" || path == "fps", let angle = self.exposure.shutterAngleText {
                    self.showToast("SHUTTER ANGLE: \(angle)", color: MonitorPalette.accentCyan, duration: 1.6)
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
}

// MARK: - Delegates

extension MonitorViewController: CameraTransportDelegate {
    func transportDidUpdateStatus(_ status: String, isConnected: Bool) {
        updateStatus(status, color: isConnected ? MonitorPalette.accentGreen : MonitorPalette.accentAmber, pulse: !isConnected)
        if isConnected {
            waitingOverlay.isHidden = hasReceivedRealFrame
            hapticNote.notificationOccurred(.success)
            showToast("CONNECTED: \(status)", color: MonitorPalette.accentGreen, duration: 1.8)
        }
    }
    func transportDidReceiveFrame(_ image: UIImage) { ingestFrame(image) }
    func transportDidUpdateState(_ state: CameraExposureState) {
        let recChanged = state.isRecording != exposure.isRecording
        exposure = state
        refreshHUDLabels()
        if recChanged { updateRecordingUI() }
    }
    func transportDidFailWithError(_ message: String) {
        hapticNote.notificationOccurred(.warning)
        showToast(message, color: MonitorPalette.accentRed, duration: 3.2)
    }
}

extension MonitorViewController: USBCameraClientDelegate {
    func usbDidUpdateStatus(_ status: String, isConnected: Bool) {
        updateStatus(status, color: isConnected ? MonitorPalette.accentGreen : MonitorPalette.accentAmber, pulse: !isConnected)
        if isConnected {
            waitingOverlay.isHidden = hasReceivedRealFrame
            hapticNote.notificationOccurred(.success)
            showToast("USB CONNECTED: \(status)", color: MonitorPalette.accentGreen, duration: 1.8)
        }
    }
    func usbDidReceiveFrame(_ image: UIImage) { ingestFrame(image) }
    func usbDidUpdateState(_ state: CameraExposureState) {
        let recChanged = state.isRecording != exposure.isRecording
        exposure = state
        refreshHUDLabels()
        if recChanged { updateRecordingUI() }
    }
    func usbDidFailWithError(_ message: String) {
        hapticNote.notificationOccurred(.warning)
        showToast(message, color: MonitorPalette.accentRed, duration: 3.2)
    }
}

extension MonitorViewController: BluetoothCameraClientDelegate {
    func bleDidUpdateStatus(_ status: String, isConnected: Bool) {
        updateStatus(status, color: isConnected ? MonitorPalette.accentGreen : MonitorPalette.accentAmber, pulse: !isConnected)
        if isConnected {
            hapticNote.notificationOccurred(.success)
            showToast("BLE LINKED: \(status)", color: MonitorPalette.accentGreen, duration: 1.8)
        }
    }
    func bleDidDiscoverCamera(name: String, brandHint: String) {
        exposure.modelName = "\(brandHint) \(name)"
        refreshHUDLabels()
        showToast("FOUND \(brandHint) \(name)", color: MonitorPalette.accentCyan, duration: 2.0)
    }
    func bleDidFailWithError(_ message: String) {
        hapticNote.notificationOccurred(.warning)
        showToast(message, color: MonitorPalette.accentRed, duration: 3.0)
    }
}

extension MonitorViewController: SettingsViewControllerDelegate {
    func settingsDidApply(_ settings: MonitorSettings) {
        self.settings = settings
        updateLevelSensor()
        applyTransformAndToggles()
        applyLayout(for: view.bounds.size)
        startCurrentMode()
    }
}

extension MonitorViewController: CanonBRERemoteDelegate {
    func breDidUpdateStatus(_ status: String, isConnected: Bool) {
        updateStatus(status, color: isConnected ? MonitorPalette.accentGreen : MonitorPalette.accentAmber, pulse: !isConnected)
        if isConnected {
            hapticNote.notificationOccurred(.success)
            showToast("CANON BR-E1 PAIRED", color: MonitorPalette.accentGreen, duration: 2.0)
        }
    }
    func breDidFail(_ message: String) {
        hapticNote.notificationOccurred(.warning)
        showToast(message, color: MonitorPalette.accentRed, duration: 2.8)
    }
}
