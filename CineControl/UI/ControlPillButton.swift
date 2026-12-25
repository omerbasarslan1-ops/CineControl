import UIKit

final class ControlPillButton: UIButton {

    private let titleCaption = UILabel()
    private let valueLabel = UILabel()
    private let impact = UIImpactFeedbackGenerator(style: .light)

    var activeColor: UIColor = MonitorPalette.accentAmber {
        didSet { updateAppearance(animated: true) }
    }

    var isActiveTool: Bool = false {
        didSet { updateAppearance(animated: true) }
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(
                withDuration: isHighlighted ? 0.08 : 0.28,
                delay: 0,
                usingSpringWithDamping: isHighlighted ? 1.0 : 0.62,
                initialSpringVelocity: isHighlighted ? 0.0 : 0.8,
                options: [.allowUserInteraction, .beginFromCurrentState],
                animations: {
                    self.transform = self.isHighlighted
                        ? CGAffineTransform(scaleX: 0.93, y: 0.93)
                        : .identity
                    self.alpha = self.isHighlighted ? 0.85 : 1.0
                }
            )
            if isHighlighted {
                impact.prepare()
                impact.impactOccurred()
            }
        }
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

        updateAppearance(animated: false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setValue(_ value: String) {
        if valueLabel.text != value {
            UIView.transition(with: valueLabel, duration: 0.14, options: .transitionCrossDissolve, animations: {
                self.valueLabel.text = value
            })
        }
    }

    private func updateAppearance(animated: Bool) {
        let apply = {
            if self.isActiveTool {
                self.backgroundColor = self.activeColor.withAlphaComponent(0.20)
                self.layer.borderColor = self.activeColor.cgColor
                self.valueLabel.textColor = self.activeColor
                self.titleCaption.textColor = self.activeColor.withAlphaComponent(0.85)
            } else {
                self.backgroundColor = MonitorPalette.surfaceElevated
                self.layer.borderColor = MonitorPalette.border.cgColor
                self.valueLabel.textColor = MonitorPalette.textPrimary
                self.titleCaption.textColor = MonitorPalette.textMuted
            }
        }
        if animated {
            UIView.animate(withDuration: 0.18, delay: 0, options: [.allowUserInteraction], animations: apply)
        } else {
            apply()
        }
    }
}
