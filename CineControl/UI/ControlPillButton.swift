import UIKit

final class ControlPillButton: UIButton {

    private let titleCaption = UILabel()
    private let valueLabel = UILabel()

    var activeColor: UIColor = MonitorPalette.accentAmber {
        didSet { updateAppearance() }
    }

    var isActiveTool: Bool = false {
        didSet { updateAppearance() }
    }

    init(caption: String, value: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        layer.cornerRadius = 8
        layer.borderWidth = 1

        titleCaption.text = caption.uppercased()
        titleCaption.font = MonitorPalette.monoFont(size: 8.5, weight: .bold)
        titleCaption.textColor = MonitorPalette.textMuted
        titleCaption.textAlignment = .center
        titleCaption.isUserInteractionEnabled = false

        valueLabel.text = value
        valueLabel.font = MonitorPalette.monoFont(size: 12, weight: .bold)
        valueLabel.textColor = MonitorPalette.textPrimary
        valueLabel.textAlignment = .center
        valueLabel.adjustsFontSizeToFitWidth = true
        valueLabel.minimumScaleFactor = 0.65
        valueLabel.isUserInteractionEnabled = false

        let stack = UIStackView(arrangedSubviews: [titleCaption, valueLabel])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 1
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 40)
        ])

        updateAppearance()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setValue(_ value: String) {
        valueLabel.text = value
    }

    private func updateAppearance() {
        if isActiveTool {
            backgroundColor = activeColor.withAlphaComponent(0.18)
            layer.borderColor = activeColor.cgColor
            valueLabel.textColor = activeColor
        } else {
            backgroundColor = MonitorPalette.surfaceElevated
            layer.borderColor = MonitorPalette.border.cgColor
            valueLabel.textColor = MonitorPalette.textPrimary
        }
    }
}
