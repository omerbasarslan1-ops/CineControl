import UIKit

protocol SettingsViewControllerDelegate: AnyObject {
    func settingsDidApply(_ settings: MonitorSettings)
}

final class SettingsViewController: UIViewController {

    weak var delegate: SettingsViewControllerDelegate?
    var settings = MonitorSettings()

    private let brandControl = UISegmentedControl(items: CameraBrand.allCases.map { $0.name })
    private let modeControl = UISegmentedControl(items: ConnectionMode.allCases.map { $0.title })
    private let hostField = UITextField()
    private let portField = UITextField()
    private let zebraSlider = UISlider()
    private let zebraLabel = UILabel()
    private let peakingColorControl = UISegmentedControl(items: PeakingColor.allCases.map { $0.label })
    private let anamorphicControl = UISegmentedControl(items: AnamorphicMode.allCases.map { $0.label })
    private let waveformSwitch = UISwitch()
    private let histogramSwitch = UISwitch()
    private let safeAreaSwitch = UISwitch()
    private let flipHSwitch = UISwitch()
    private let flipVSwitch = UISwitch()
    private let confirmStopSwitch = UISwitch()
    private let infoLabel = UILabel()

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = MonitorPalette.background
        setupUI()
    }

    private func setupUI() {
        let title = UILabel()
        title.text = "CINECONTROL CONFIG"
        title.font = MonitorPalette.monoFont(size: 16, weight: .bold)
        title.textColor = MonitorPalette.textPrimary

        let applyBtn = UIButton(type: .system)
        applyBtn.setTitle("Apply", for: .normal)
        applyBtn.titleLabel?.font = MonitorPalette.monoFont(size: 15, weight: .bold)
        applyBtn.setTitleColor(MonitorPalette.accentAmber, for: .normal)
        applyBtn.addTarget(self, action: #selector(applyTapped), for: .touchUpInside)

        let topBar = UIStackView(arrangedSubviews: [title, applyBtn])
        topBar.axis = .horizontal
        topBar.distribution = .equalSpacing
        topBar.alignment = .center

        brandControl.selectedSegmentIndex = settings.brand.rawValue
        brandControl.tintColor = MonitorPalette.accentAmber
        brandControl.addTarget(self, action: #selector(brandChanged), for: .valueChanged)

        modeControl.selectedSegmentIndex = settings.mode.rawValue
        modeControl.tintColor = MonitorPalette.accentCyan
        modeControl.addTarget(self, action: #selector(updateInfo), for: .valueChanged)

        configureField(hostField, placeholder: "IP Address", text: settings.host)
        configureField(portField, placeholder: "Port", text: "\(settings.port)")
        portField.keyboardType = .numberPad

        let netRow = UIStackView(arrangedSubviews: [
            labeled("Camera IP Address", hostField),
            labeled("Port", portField)
        ])
        netRow.axis = .horizontal
        netRow.spacing = 12
        netRow.distribution = .fillProportionally

        zebraSlider.minimumValue = 70
        zebraSlider.maximumValue = 100
        zebraSlider.value = settings.zebraThreshold
        zebraSlider.minimumTrackTintColor = MonitorPalette.accentAmber
        zebraSlider.addTarget(self, action: #selector(zebraChanged), for: .valueChanged)
        zebraLabel.text = "Zebra Threshold: \(Int(round(settings.zebraThreshold)))% IRE"
        zebraLabel.font = MonitorPalette.monoFont(size: 12, weight: .medium)
        zebraLabel.textColor = MonitorPalette.textPrimary

        peakingColorControl.selectedSegmentIndex = settings.peakingColor.rawValue
        peakingColorControl.tintColor = MonitorPalette.accentGreen

        anamorphicControl.selectedSegmentIndex = settings.anamorphic.rawValue
        anamorphicControl.tintColor = MonitorPalette.accentAmber

        waveformSwitch.isOn = settings.showWaveform
        waveformSwitch.onTintColor = MonitorPalette.accentGreen
        histogramSwitch.isOn = settings.showHistogram
        histogramSwitch.onTintColor = MonitorPalette.accentAmber
        safeAreaSwitch.isOn = settings.showSafeAreas
        safeAreaSwitch.onTintColor = MonitorPalette.accentAmber
        flipHSwitch.isOn = settings.flipHorizontal
        flipHSwitch.onTintColor = MonitorPalette.accentCyan
        flipVSwitch.isOn = settings.flipVertical
        flipVSwitch.onTintColor = MonitorPalette.accentCyan
        confirmStopSwitch.isOn = settings.confirmBeforeStop
        confirmStopSwitch.onTintColor = MonitorPalette.accentRed

        infoLabel.numberOfLines = 0
        infoLabel.font = UIFont.systemFont(ofSize: 12)
        infoLabel.textColor = MonitorPalette.textMuted
        updateInfo()

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)

        let stack = UIStackView(arrangedSubviews: [
            topBar,
            labeled("Camera Brand", brandControl),
            labeled("Connection Transport", modeControl),
            netRow,
            infoLabel,
            zebraLabel,
            zebraSlider,
            labeled("Focus Peaking Color", peakingColorControl),
            labeled("Anamorphic De-Squeeze", anamorphicControl),
            switchRow("Luma Waveform / RGB Parade", waveformSwitch),
            switchRow("Histogram", histogramSwitch),
            switchRow("Safe Areas & Crosshair", safeAreaSwitch),
            switchRow("Flip Horizontal (Mirror)", flipHSwitch),
            switchRow("Flip Vertical (Invert)", flipVSwitch),
            switchRow("Confirm Before Stop Recording", confirmStopSwitch)
        ])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: safe.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -28),
            stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -40)
        ])
    }

    private func configureField(_ field: UITextField, placeholder: String, text: String) {
        field.placeholder = placeholder
        field.text = text
        field.textColor = MonitorPalette.textPrimary
        field.backgroundColor = MonitorPalette.surfaceElevated
        field.font = MonitorPalette.monoFont(size: 13, weight: .medium)
        field.layer.cornerRadius = 8
        field.layer.borderWidth = 1
        field.layer.borderColor = MonitorPalette.border.cgColor
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 1))
        field.leftViewMode = .always
        field.heightAnchor.constraint(equalToConstant: 40).isActive = true
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
    }

    private func labeled(_ title: String, _ control: UIView) -> UIStackView {
        let lbl = UILabel()
        lbl.text = title.uppercased()
        lbl.font = MonitorPalette.monoFont(size: 9.5, weight: .bold)
        lbl.textColor = MonitorPalette.textMuted
        let st = UIStackView(arrangedSubviews: [lbl, control])
        st.axis = .vertical
        st.spacing = 5
        return st
    }

    private func switchRow(_ title: String, _ toggle: UISwitch) -> UIStackView {
        let lbl = UILabel()
        lbl.text = title
        lbl.font = MonitorPalette.monoFont(size: 12.5, weight: .medium)
        lbl.textColor = MonitorPalette.textPrimary
        let row = UIStackView(arrangedSubviews: [lbl, toggle])
        row.axis = .horizontal
        row.alignment = .center
        row.distribution = .equalSpacing
        return row
    }

    @objc private func brandChanged() {
        let brand = CameraBrand(rawValue: brandControl.selectedSegmentIndex) ?? .canon
        hostField.text = brand.defaultHost
        portField.text = "\(brand.defaultPort)"
        updateInfo()
    }

    @objc private func zebraChanged() {
        zebraLabel.text = "Zebra Threshold: \(Int(round(zebraSlider.value)))% IRE"
    }

    @objc private func updateInfo() {
        let brand = CameraBrand(rawValue: brandControl.selectedSegmentIndex) ?? .canon
        let mode = ConnectionMode(rawValue: modeControl.selectedSegmentIndex) ?? .demo
        switch mode {
        case .demo:
            infoLabel.text = "Demo Feed renders an animated \(brand.name) cinema test chart with color bars, skin-tone patch, and moving highlights to test every scope and overlay."
        case .wifi:
            infoLabel.text = "[\(brand.wifiProtocolLabel)] \(brand.setupInstructions)"
        case .usb:
            if USBCameraClient.isSupportedOnDevice {
                infoLabel.text = "USB PTP (iOS 13–26): Supported on this device. Connect \(brand.name) with a Lightning-to-USB-3 Camera Adapter or USB-C data cable."
            } else {
                infoLabel.text = "USB PTP is NOT available on iOS 12.5.8 (ImageCaptureCore requires iOS 13+). Switch to Wi-Fi or Bluetooth (BLE) on iPad mini 2."
            }
        case .bluetooth:
            infoLabel.text = "Bluetooth LE (iOS 12–26): Works on both iPad mini 2 and iPhone 13. Put your \(brand.name) camera into Bluetooth pairing mode, then tap Apply to scan and link remote shutter/record."
        }
    }

    @objc private func applyTapped() {
        settings.brand = CameraBrand(rawValue: brandControl.selectedSegmentIndex) ?? .canon
        settings.mode = ConnectionMode(rawValue: modeControl.selectedSegmentIndex) ?? .demo
        settings.host = hostField.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? (hostField.text!.trimmingCharacters(in: .whitespacesAndNewlines))
            : settings.brand.defaultHost
        settings.port = Int(portField.text ?? "") ?? settings.brand.defaultPort
        settings.zebraThreshold = zebraSlider.value
        settings.peakingColor = PeakingColor(rawValue: peakingColorControl.selectedSegmentIndex) ?? .green
        settings.anamorphic = AnamorphicMode(rawValue: anamorphicControl.selectedSegmentIndex) ?? .off
        settings.showWaveform = waveformSwitch.isOn
        settings.showHistogram = histogramSwitch.isOn
        settings.showSafeAreas = safeAreaSwitch.isOn
        settings.flipHorizontal = flipHSwitch.isOn
        settings.flipVertical = flipVSwitch.isOn
        settings.confirmBeforeStop = confirmStopSwitch.isOn
        settings.save()
        delegate?.settingsDidApply(settings)
        dismiss(animated: true)
    }
}
